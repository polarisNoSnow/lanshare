import 'transfer_error.dart';

/// 消息类型。文本与文件共用同一条消息流，保证按时间只有一种先后顺序，
/// 因此"聊天记录"与"文件传输记录"不需要两张表，也就不会出现两处不同步。
enum ChatMessageKind {
  text('text'),
  file('file');

  const ChatMessageKind(this.wireName);

  /// 存储与协议中共用的稳定标识，不随 UI 文案变化。
  final String wireName;

  static ChatMessageKind fromWire(String? value) {
    for (final kind in ChatMessageKind.values) {
      if (kind.wireName == value) return kind;
    }
    return ChatMessageKind.text;
  }
}

/// 消息投递状态。
enum ChatDeliveryState {
  /// 已进入发送流程，尚未收到对端确认。
  sending('sending'),

  /// 对端已确认收到。文件消息的"成功"也用它表示。
  sent('sent'),

  /// 发送失败，可以手动重试。
  failed('failed'),

  /// 本机收到的消息，不需要再投递。
  received('received');

  const ChatDeliveryState(this.wireName);

  final String wireName;

  static ChatDeliveryState fromWire(String? value) {
    for (final state in ChatDeliveryState.values) {
      if (state.wireName == value) return state;
    }
    return ChatDeliveryState.received;
  }
}

/// 一条聊天消息的不可变快照。
///
/// 状态迁移只由 `ChatRepository` 执行，UI 只读，避免界面伪造投递状态。
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.peerDeviceId,
    required this.peerName,
    required this.kind,
    required this.text,
    required this.sentAt,
    required this.state,
    this.outgoing = true,
    this.sizeBytes = 0,
    this.errorCode,
    this.sessionId,
  });

  /// 32 位十六进制。发送端生成，重试时复用同一个值供接收端去重。
  final String id;
  final String peerDeviceId;
  final String peerName;
  final ChatMessageKind kind;

  /// 文本内容；文件消息里是文件名。
  final String text;

  final DateTime sentAt;
  final ChatDeliveryState state;
  final bool outgoing;

  /// 文件消息的字节数，文本消息为 0。
  final int sizeBytes;

  /// 失败原因，取自 [TransferErrorCode.wireCode]，与文件传输共用一套文案。
  final String? errorCode;

  /// 文件消息关联的传输会话，文本消息为 null。
  final String? sessionId;

  bool get isFailed => state == ChatDeliveryState.failed;

  bool get canRetry => outgoing && kind == ChatMessageKind.text && isFailed;

  TransferError? get error =>
      errorCode == null ? null : TransferError(TransferErrorCode.fromWire(errorCode));

  ChatMessage copyWith({
    ChatDeliveryState? state,
    String? errorCode,
    bool clearError = false,
    String? peerName,
    String? sessionId,
  }) =>
      ChatMessage(
        id: id,
        peerDeviceId: peerDeviceId,
        peerName: peerName ?? this.peerName,
        kind: kind,
        text: text,
        sentAt: sentAt,
        state: state ?? this.state,
        outgoing: outgoing,
        sizeBytes: sizeBytes,
        errorCode: clearError ? null : (errorCode ?? this.errorCode),
        sessionId: sessionId ?? this.sessionId,
      );

  /// 线上传输体。只带对端需要的字段，投递状态由发送端本地维护。
  Map<String, Object?> toWireJson() => <String, Object?>{
        'id': id,
        'text': text,
        'sender': peerName,
        'kind': kind.wireName,
        'size': sizeBytes,
        'ts': sentAt.millisecondsSinceEpoch,
      };

  /// [peerDeviceId] 与 [fallbackPeerName] 来自握手阶段的 hello，
  /// 不信任 payload 里的 sender 字段，避免对端伪造显示名。
  factory ChatMessage.fromWireJson(
    Map<String, Object?> json, {
    required String peerDeviceId,
    required String fallbackPeerName,
  }) {
    final kind = ChatMessageKind.fromWire(json['kind'] as String?);
    final sender = json['sender'] as String?;
    return ChatMessage(
      id: json['id'] as String? ?? '',
      peerDeviceId: peerDeviceId,
      peerName: (sender == null || sender.isEmpty) ? fallbackPeerName : sender,
      kind: kind,
      text: json['text'] as String? ?? '',
      sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
      sentAt: DateTime.fromMillisecondsSinceEpoch(
        (json['ts'] as num?)?.toInt() ?? 0,
      ),
      state: ChatDeliveryState.received,
      outgoing: false,
    );
  }

  /// 本地持久化结构。字段比线上多，因为要保留投递状态用于重启恢复。
  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'peerId': peerDeviceId,
        'peerName': peerName,
        'kind': kind.wireName,
        'text': text,
        'size': sizeBytes,
        'outgoing': outgoing,
        'ts': sentAt.millisecondsSinceEpoch,
        'state': state.wireName,
        if (errorCode != null) 'error': errorCode,
        if (sessionId != null) 'session': sessionId,
      };

  factory ChatMessage.fromJson(Map<String, Object?> json) => ChatMessage(
        id: json['id'] as String? ?? '',
        peerDeviceId: json['peerId'] as String? ?? '',
        peerName: json['peerName'] as String? ?? '未知设备',
        kind: ChatMessageKind.fromWire(json['kind'] as String?),
        text: json['text'] as String? ?? '',
        sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
        outgoing: json['outgoing'] == true,
        sentAt: DateTime.fromMillisecondsSinceEpoch(
          (json['ts'] as num?)?.toInt() ?? 0,
        ),
        state: ChatDeliveryState.fromWire(json['state'] as String?),
        errorCode: json['error'] as String?,
        sessionId: json['session'] as String?,
      );
}

/// 一次聊天发送的结果。失败不抛异常，由上层据此更新消息状态。
class ChatSendResult {
  const ChatSendResult.ok()
      : succeeded = true,
        error = null;

  const ChatSendResult.failed(this.error) : succeeded = false;

  final bool succeeded;
  final TransferError? error;
}

/// 一个对端的会话摘要，用于主页"最近会话"列表。
///
/// 离线设备也会出现在这里，否则历史聊天记录就没有入口。
class ChatConversation {
  const ChatConversation({
    required this.peerDeviceId,
    required this.peerName,
    required this.lastMessage,
    required this.online,
  });

  final String peerDeviceId;
  final String peerName;
  final ChatMessage lastMessage;
  final bool online;
}