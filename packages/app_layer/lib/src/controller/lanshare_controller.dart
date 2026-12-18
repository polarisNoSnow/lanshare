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
  Timer? _progressFlush;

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
    _notices.close();
    unawaited(discovery.stop());
    unawaited(engine.dispose());
    unawaited(registry.dispose());
    super.dispose();
  }
}
