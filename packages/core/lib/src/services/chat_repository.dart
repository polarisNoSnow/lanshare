import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:platform_contracts/platform_contracts.dart';

import '../domain/chat_message.dart';
import '../domain/transfer_error.dart';

/// 聊天与传输历史的唯一持有者。
///
/// 只做三件事：维护内存里的消息顺序、驱动消息状态迁移、把变更落到本地存储。
/// 落盘策略是"每次变更立即写"，不做批量延迟——人手打字的消息量下，
/// 全量重写一份 JSON 的成本远低于丢一条消息的代价。
class ChatRepository {
  ChatRepository({required this.store, this.onError});

  /// 存储键。实际文件名由平台实现决定，这里只保证同一份数据用同一个键。
  static const String storageKey = 'chat';

  static const int _schemaVersion = 1;

  final LocalStoreAdapter store;

  /// 落盘失败时的诊断回调。存储不可写不应该阻断聊天，只记录即可。
  final void Function(Object error)? onError;

  final List<ChatMessage> _messages = <ChatMessage>[];
  final Map<String, int> _indexById = <String, int>{};

  /// 已经写入过的文件会话，避免同一次传输重复生成记录。
  final Set<String> _fileSessions = <String>{};

  Future<void> _writeQueue = Future<void>.value();
  bool _loaded = false;

  /// 全部消息，按发生时间升序。
  List<ChatMessage> get messages => List<ChatMessage>.unmodifiable(_messages);

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;

    String? raw;
    try {
      raw = await store.read(storageKey);
    } catch (error) {
      onError?.call(error);
      return;
    }
    if (raw == null || raw.isEmpty) return;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) return;
      final list = decoded['messages'];
      if (list is! List) return;

      for (final item in list) {
        if (item is! Map) continue;
        var message = ChatMessage.fromJson(item.cast<String, Object?>());
        if (message.id.isEmpty || message.peerDeviceId.isEmpty) continue;

        // 上次进程结束时还停留在"发送中"的消息，不可能再收到确认，
        // 直接标成失败让用户手动重试，而不是永远转圈。
        if (message.state == ChatDeliveryState.sending) {
          message = message.copyWith(
            state: ChatDeliveryState.failed,
            errorCode: TransferErrorCode.networkInterrupted.wireCode,
          );
        }
        if (_indexById.containsKey(message.id)) continue;

        _indexById[message.id] = _messages.length;
        _messages.add(message);
        final sessionId = message.sessionId;
        if (sessionId != null && sessionId.isNotEmpty) _fileSessions.add(sessionId);
      }
      _messages.sort((a, b) => a.sentAt.compareTo(b.sentAt));
      _reindex();
    } catch (error) {
      // 文件损坏时按"没有历史"继续，不能因为一条脏数据打不开应用。
      onError?.call(error);
      _messages.clear();
      _indexById.clear();
      _fileSessions.clear();
    }
  }

  List<ChatMessage> messagesWith(String peerDeviceId) => _messages
      .where((message) => message.peerDeviceId == peerDeviceId)
      .toList(growable: false);

  ChatMessage? byId(String id) {
    final index = _indexById[id];
    return index == null ? null : _messages[index];
  }

  /// 会话摘要，按最后一条消息时间倒序。离线设备同样返回，
  /// 否则历史记录就没有入口。
  List<ChatConversation> conversations(Set<String> onlineDeviceIds) {
    final latest = <String, ChatMessage>{};
    for (final message in _messages) {
      final current = latest[message.peerDeviceId];
      if (current == null || message.sentAt.isAfter(current.sentAt)) {
        latest[message.peerDeviceId] = message;
      }
    }

    final result = latest.values
        .map((message) => ChatConversation(
              peerDeviceId: message.peerDeviceId,
              peerName: message.peerName,
              lastMessage: message,
              online: onlineDeviceIds.contains(message.peerDeviceId),
            ))
        .toList()
      ..sort((a, b) => b.lastMessage.sentAt.compareTo(a.lastMessage.sentAt));
    return result;
  }

  /// 写入一条待发送的文本消息，返回处于 sending 状态的快照。
  ChatMessage addOutgoingText({
    required String peerDeviceId,
    required String peerName,
    required String text,
    DateTime? sentAt,
  }) {
    final message = ChatMessage(
      id: _newId(),
      peerDeviceId: peerDeviceId,
      peerName: peerName,
      kind: ChatMessageKind.text,
      text: text,
      sentAt: sentAt ?? DateTime.now(),
      state: ChatDeliveryState.sending,
    );
    _append(message);
    _persist();
    return message;
  }

  /// 接收一条对端消息。同一个 id 重复到达（发送端重试、确认丢失）时返回 null，
  /// 保证不会出现重复气泡。
  ChatMessage? addIncoming(ChatMessage message) {
    if (message.id.isEmpty) return null;
    if (_indexById.containsKey(message.id)) return null;
    _append(message);
    _persist();
    return message;
  }

  /// 记录一次文件传输终态。同一 sessionId 只记一次。
  ChatMessage? addFileRecord({
    required String sessionId,
    required String peerDeviceId,
    required String peerName,
    required String fileName,
    required int sizeBytes,
    required bool outgoing,
    required bool succeeded,
    TransferErrorCode? errorCode,
    DateTime? finishedAt,
  }) {
    if (sessionId.isEmpty) return null;
    if (!_fileSessions.add(sessionId)) return null;
    if (_indexById.containsKey(sessionId)) return null;

    final message = ChatMessage(
      id: sessionId,
      peerDeviceId: peerDeviceId,
      peerName: peerName,
      kind: ChatMessageKind.file,
      text: fileName,
      sizeBytes: sizeBytes,
      outgoing: outgoing,
      sentAt: finishedAt ?? DateTime.now(),
      state: succeeded ? ChatDeliveryState.sent : ChatDeliveryState.failed,
      errorCode: succeeded ? null : (errorCode ?? TransferErrorCode.unknown).wireCode,
      sessionId: sessionId,
    );
    _append(message);
    _persist();
    return message;
  }

  /// 重试前把消息拉回 sending，让界面立刻从"失败"切回"发送中"。
  bool markSending(String id) => _update(
        id,
        (message) => message.copyWith(state: ChatDeliveryState.sending, clearError: true),
      );

  bool markSent(String id) => _update(
        id,
        (message) => message.copyWith(state: ChatDeliveryState.sent, clearError: true),
      );

  bool markFailed(String id, {required TransferErrorCode code, String? detail}) => _update(
        id,
        (message) => message.copyWith(
          state: ChatDeliveryState.failed,
          errorCode: code.wireCode,
        ),
      );

  /// 等待所有排队中的写入完成。退出前调用，避免最后一条消息没落盘。
  Future<void> flush() => _writeQueue;

  bool _update(String id, ChatMessage Function(ChatMessage message) transform) {
    final index = _indexById[id];
    if (index == null) return false;
    final current = _messages[index];
    final next = transform(current);
    if (identical(next, current)) return false;
    _messages[index] = next;
    _persist();
    return true;
  }

  void _append(ChatMessage message) {
    _indexById[message.id] = _messages.length;
    _messages.add(message);
  }

  void _reindex() {
    _indexById
      ..clear()
      ..addEntries(
        _messages.asMap().entries.map((entry) => MapEntry(entry.value.id, entry.key)),
      );
  }

  void _persist() {
    final payload = jsonEncode(<String, Object?>{
      'version': _schemaVersion,
      'messages': _messages.map((message) => message.toJson()).toList(),
    });

    // 串行化写入：两条消息同时落盘时，后写的必须基于最新快照，
    // 否则并发写会让文件内容互相覆盖。
    _writeQueue = _writeQueue.then((_) => store.write(storageKey, payload)).catchError(
      (Object error) {
        onError?.call(error);
      },
    );
  }

  String _newId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }
}