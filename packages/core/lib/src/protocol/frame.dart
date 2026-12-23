import 'dart:convert';

/// 'LSP1'
const int kFrameMagic = 0x4C535031;
const int kFrameHeaderLength = 26;
const int kMaxPayloadLength = 8 * 1024 * 1024;
const String kEmptySessionId = '00000000000000000000000000000000';

enum FrameType {
  hello(0x01),
  helloAck(0x02),
  offer(0x10),
  offerResponse(0x11),
  data(0x20),
  ack(0x21),
  complete(0x30),
  result(0x31),
  cancel(0x40),
  ping(0x50),
  pong(0x51),
  chat(0x60),
  chatAck(0x61);

  const FrameType(this.code);

  final int code;

  static FrameType? fromCode(int code) {
    for (final type in FrameType.values) {
      if (type.code == code) return type;
    }
    return null;
  }
}

/// 一个协议帧。控制帧与数据帧同构，便于复用同一套编解码。
class Frame {
  Frame({
    required this.type,
    this.sessionId = kEmptySessionId,
    this.flags = 0,
    List<int>? payload,
  }) : payload = payload ?? const <int>[];

  factory Frame.json(FrameType type, String sessionId, Map<String, Object?> body) => Frame(
        type: type,
        sessionId: sessionId,
        payload: utf8.encode(jsonEncode(body)),
      );

  final FrameType type;

  /// 16 字节会话标识的十六进制表示（32 字符）。
  final String sessionId;
  final int flags;
  final List<int> payload;

  Map<String, Object?> get jsonBody {
    if (payload.isEmpty) return const <String, Object?>{};
    final decoded = jsonDecode(utf8.decode(payload));
    return decoded is Map<String, Object?> ? decoded : const <String, Object?>{};
  }
}
