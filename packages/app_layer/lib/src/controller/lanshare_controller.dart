import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:lanshare_core/core.dart';
import 'package:platform_contracts/platform_contracts.dart';

import '../bootstrap/platform_adapters.dart';
import 'app_notice.dart';

/// 唯一的状态持有者：把 core 的事件流折叠成页面可直接渲染的快照。
///
/// 页面不认识 service，service 也不认识 Flutter，两边只在这里交汇一次。
class LanShareController extends ChangeNotifier {
  LanShareController({
    required this.adapters,
    required this.identity,
    required this.engine,
    required this.discovery,
    required this.registry,
    required this.chats,
    String? localAddress,
    String? saveDirectory,
    bool customSaveDirectory = false,
  }) : _selfName = identity.deviceName,
       _localAddress = localAddress,
       _saveDirectory = saveDirectory,
       _customSaveDirectory = customSaveDirectory {
    _devices = registry.snapshot;
    _bind();
  }

  final PlatformAdapters adapters;
  final TransferEngine engine;
  final DiscoveryService discovery;
  final DeviceRegistry registry;

  /// 聊天消息与文件传输历史。所有消息状态迁移都在这里发生，UI 只读。
  final ChatRepository chats;

  DeviceIdentity identity;

  String _selfName;
  String? _localAddress;
  String? _saveDirectory;
  bool _customSaveDirectory;
  List<Device> _devices = const <Device>[];
  final Map<String, TransferSession> _sessions = <String, TransferSession>{};
  final StreamController<AppNotice> _notices = StreamController<AppNotice>.broadcast();

  StreamSubscription<List<Device>>? _deviceSubscription;
  StreamSubscription<TransferSession>? _sessionSubscription;
  StreamSubscription<DeviceEvent>? _eventSubscription;
  StreamSubscription<NetworkSnapshot>? _networkSubscription;
  StreamSubscription<ChatMessage>? _chatSubscription;
  Timer? _progressFlush;
  bool _refreshing = false;

  String get selfName => _selfName;

  String? get localAddress => _localAddress;

  /// 接收文件的实际保存目录。始终有值（自定义或平台默认）。
  String? get saveDirectory => _saveDirectory;

  /// 是否使用了用户自定义目录。用于设置面板显示“恢复默认”的可用状态。
  bool get isCustomSaveDirectory => _customSaveDirectory;

  /// 设置接收目录。传 null 或空串表示恢复平台默认目录。
  ///
  /// 目录在这里既写入引擎（决定实际落盘位置），也写入设置存储（下次启动仍然生效），
  /// 两处必须同时成功，否则会出现“界面显示新目录、实际存到旧目录”的错觉。
  Future<void> setSaveDirectory(String? path) async {
    final trimmed = path?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      final fallback = await adapters.storage.defaultSaveDirectory();
      engine.saveDirectoryOverride = fallback;
      _saveDirectory = fallback;
      _customSaveDirectory = false;
      await adapters.settings?.writeSaveDirectory(null);
    } else {
      engine.saveDirectoryOverride = trimmed;
      _saveDirectory = trimmed;
      _customSaveDirectory = true;
      await adapters.settings?.writeSaveDirectory(trimmed);
    }
    notifyListeners();
  }

  List<Device> get devices => _devices;

  /// 进行中的排前面，已结束的按发生顺序跟在后面。
  List<TransferSession> get sessions {
    final active = <TransferSession>[];
    final finished = <TransferSession>[];
    for (final session in _sessions.values) {
      if (session.isActive) {
        active.add(session);
      } else {
        finished.add(session);
      }
    }
    return List<TransferSession>.unmodifiable(<TransferSession>[...active, ...finished]);
  }

  Stream<IncomingOffer> get offers => engine.incomingOffers;

  Stream<AppNotice> get notices => _notices.stream;

  Future<void> rename(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == _selfName) return;

    identity = await adapters.deviceInfo.rename(trimmed);
    _selfName = identity.deviceName;
    await discovery.rename(_selfName);
    notifyListeners();
  }

  Future<void> sendFile(Device device, String filePath) =>
      engine.sendFile(target: device, filePath: filePath);

  /// 最近会话，按最后一条消息时间倒序。含已离线但仍有历史的设备。
  List<ChatConversation> get conversations {
    final online = _devices.map((device) => device.deviceId).toSet();
    return chats.conversations(online);
  }

  List<ChatMessage> messagesWith(String peerDeviceId) =>
      chats.messagesWith(peerDeviceId);

  Device? deviceById(String deviceId) {
    for (final device in _devices) {
      if (device.deviceId == deviceId) return device;
    }
    return null;
  }

  bool isDeviceOnline(String deviceId) => deviceById(deviceId) != null;

  /// 是否有正在进行的传输。刷新连接会中断它，调用方需要先提示用户。
  bool get hasActiveSession => _sessions.values.any((session) => session.isActive);

  /// 手动刷新连接是否进行中，用于按钮转圈。
  bool get refreshing => _refreshing;

  /// 发送一条文本消息。
  ///
  /// 消息先以 sending 入列表并立即通知 UI（乐观更新），再异步投递：
  /// 成功转 sent，失败转 failed 并保留原因，用户可点重试。
  Future<void> sendText(String peerDeviceId, String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final peer = deviceById(peerDeviceId);
    final message = chats.addOutgoingText(
      peerDeviceId: peerDeviceId,
      peerName: peer?.name ?? _peerNameOf(peerDeviceId) ?? '未知设备',
      text: trimmed,
    );
    notifyListeners();
    await _deliver(message);
  }

  /// 重试一条失败消息。复用原 messageId，对端重复收到时能去重。
  Future<void> retryMessage(String messageId) async {
    final message = chats.byId(messageId);
    if (message == null || !message.canRetry) return;

    chats.markSending(messageId);
    notifyListeners();
    await _deliver(message.copyWith(state: ChatDeliveryState.sending));
  }

  Future<void> _deliver(ChatMessage message) async {
    final peer = deviceById(message.peerDeviceId);
    if (peer == null) {
      // 对方已离线：不必发起连接，直接给出可重试的失败态。
      chats.markFailed(message.id, code: TransferErrorCode.networkInterrupted);
      notifyListeners();
      return;
    }

    final result = await engine.sendChat(target: peer, message: message);
    if (result.succeeded) {
      chats.markSent(message.id);
    } else {
      chats.markFailed(
        message.id,
        code: result.error?.code ?? TransferErrorCode.unknown,
      );
    }
    notifyListeners();
  }

  String? _peerNameOf(String peerDeviceId) {
    final history = chats.messagesWith(peerDeviceId);
    return history.isEmpty ? null : history.last.peerName;
  }

  void _onIncomingChat(ChatMessage message) {
    // 重复投递（发送端重试、确认丢失）在这里被丢掉，不会产生重复气泡。
    if (chats.addIncoming(message) == null) return;
    notifyListeners();
  }

  /// 重建监听端口与发现通道。
  ///
  /// 移动端进程被系统挂起后，组播组成员关系会被收回、ServerSocket 也可能失效，
  /// 表现为"还能发、收不到"。这里把整条链路重来一遍，不必重启应用。
  Future<bool> refreshConnection() async {
    if (_refreshing) return false;
    _refreshing = true;
    notifyListeners();

    try {
      await discovery.stop();
      await engine.stop();
      await engine.start();
      await discovery.restart(port: engine.port);
      // 刷新前拿到的设备条目带着旧端口，留着只会让用户点了发送就失败。
      registry.clear();
      _push(const AppNotice('已重新连接局域网', NoticeKind.success));
      return true;
    } catch (error) {
      _push(AppNotice('重连失败：$error', NoticeKind.error));
      return false;
    } finally {
      _refreshing = false;
      notifyListeners();
    }
  }

  Future<void> respond(String sessionId, {required bool accept}) =>
      engine.respondToOffer(sessionId, accept: accept);

  Future<void> cancel(String sessionId) => engine.cancel(sessionId);

  void _bind() {
    _deviceSubscription = discovery.devices.listen((list) {
      _devices = list;
      notifyListeners();
    });

    _sessionSubscription = engine.sessionUpdates.listen(_onSession);
    _eventSubscription = registry.events.listen(_onDeviceEvent);
    _chatSubscription = engine.incomingChats.listen(_onIncomingChat);

    _networkSubscription = adapters.network.watch().listen((snapshot) {
      final address =
          snapshot.activeAddresses.isEmpty ? null : snapshot.activeAddresses.first;
      if (address == _localAddress) return;
      _localAddress = address;
      notifyListeners();
    });
  }

  void _onSession(TransferSession session) {
    final previous = _sessions[session.sessionId];
    _sessions[session.sessionId] = session;

    final stateChanged = previous?.state != session.state;
    if (!session.isActive || previous == null) {
      notifyListeners();
    } else {
      // 每个分块都会推一次进度，按 120ms 合并，避免高速传输时 UI 空转。
      _progressFlush ??= Timer(const Duration(milliseconds: 120), () {
        _progressFlush = null;
        notifyListeners();
      });
    }

    if (!stateChanged) return;

    // 每次传输进入终态都落一条文件消息，聊天记录因此天然包含传输历史。
    // 记录按 sessionId 去重，重复推送不会产生多余条目。
    if (!session.isActive) {
      final recorded = chats.addFileRecord(
        sessionId: session.sessionId,
        peerDeviceId: session.peerDeviceId,
        peerName: session.peerName,
        fileName: session.fileName,
        sizeBytes: session.totalBytes,
        outgoing: session.direction == TransferDirection.send,
        succeeded: session.state == TransferState.completed,
        errorCode: session.error?.code,
      );
      if (recorded != null) notifyListeners();
    }

    if (session.state == TransferState.completed) {
      _push(AppNotice('${session.fileName} 传输完成', NoticeKind.success));
    } else if (session.state == TransferState.failed) {
      _push(AppNotice(session.error?.userMessage ?? '传输失败', NoticeKind.error));
    }
  }

  void _onDeviceEvent(DeviceEvent event) {
    switch (event.type) {
      case DeviceEventType.joined:
        _push(AppNotice('${event.device.name} 已上线', NoticeKind.info));
        break;
      case DeviceEventType.left:
        _push(AppNotice('${event.device.name} 已离线', NoticeKind.info));
        break;
      case DeviceEventType.updated:
        break;
    }
  }

  void _push(AppNotice notice) {
    if (!_notices.isClosed) _notices.add(notice);
  }

  @override
  void dispose() {
    _progressFlush?.cancel();
    _deviceSubscription?.cancel();
    _sessionSubscription?.cancel();
    _eventSubscription?.cancel();
    _networkSubscription?.cancel();
    _chatSubscription?.cancel();
    // 退出前把排队中的写入排空，最后一条消息才不会丢。
    unawaited(chats.flush());
    _notices.close();
    unawaited(discovery.dispose());
    unawaited(engine.dispose());
    unawaited(registry.dispose());
    super.dispose();
  }
}
