import 'dart:typed_data';

import 'frame.dart';

class ProtocolException implements Exception {
  const ProtocolException(this.message);

  final String message;

  @override
  String toString() => 'ProtocolException: $message';
}

/// 帧编码：
/// magic(4) | type(1) | flags(1) | sessionId(16) | length(4) | payload(n)
class FrameCodec {
  FrameCodec._();

  static Uint8List encode(Frame frame) {
    final sessionBytes = hexToBytes(frame.sessionId);
    if (sessionBytes.length != 16) {
      throw ArgumentError.value(frame.sessionId, 'sessionId', '必须是 32 位十六进制');
    }
    if (frame.payload.length > kMaxPayloadLength) {
      throw ArgumentError.value(frame.payload.length, 'payload', '超过单帧上限');
    }

    final header = ByteData(kFrameHeaderLength);
    header.setUint32(0, kFrameMagic);
    header.setUint8(4, frame.type.code);
    header.setUint8(5, frame.flags);
    for (var i = 0; i < 16; i++) {
      header.setUint8(6 + i, sessionBytes[i]);
    }
    header.setUint32(22, frame.payload.length);

    final result = Uint8List(kFrameHeaderLength + frame.payload.length);
    result.setRange(0, kFrameHeaderLength, header.buffer.asUint8List());
    result.setRange(kFrameHeaderLength, result.length, frame.payload);
    return result;
  }
}

/// 面向 TCP 字节流的增量解码器：TCP 不保证一次读到一个完整帧。
class FrameDecoder {
  Uint8List _buffer = Uint8List(64 * 1024);
  int _length = 0;

  List<Frame> add(List<int> chunk) {
    _ensureCapacity(_length + chunk.length);
    _buffer.setRange(_length, _length + chunk.length, chunk);
    _length += chunk.length;

    final frames = <Frame>[];
    while (_length >= kFrameHeaderLength) {
      final header = ByteData.sublistView(_buffer, 0, kFrameHeaderLength);
      if (header.getUint32(0) != kFrameMagic) {
        throw const ProtocolException('帧魔数不匹配，可能不是本协议连接');
      }
      final typeCode = header.getUint8(4);
      final type = FrameType.fromCode(typeCode);
      if (type == null) {
        throw ProtocolException('未知帧类型 0x${typeCode.toRadixString(16)}');
      }
      final payloadLength = header.getUint32(22);
      if (payloadLength > kMaxPayloadLength) {
        throw ProtocolException('帧长度异常：$payloadLength');
      }
      final total = kFrameHeaderLength + payloadLength;
      if (_length < total) break;

      frames.add(Frame(
        type: type,
        sessionId: bytesToHex(_buffer, 6, 22),
        flags: header.getUint8(5),
        payload: Uint8List.fromList(_buffer.sublist(kFrameHeaderLength, total)),
      ));

      _length -= total;
      if (_length > 0) {
        _buffer.setRange(0, _length, _buffer, total);
      }
    }
    return frames;
  }

  void _ensureCapacity(int needed) {
    if (needed <= _buffer.length) return;
    var size = _buffer.length;
    while (size < needed) {
      size *= 2;
    }
    final next = Uint8List(size);
    next.setRange(0, _length, _buffer);
    _buffer = next;
  }
}

Uint8List hexToBytes(String hex) {
  if (hex.isEmpty || hex.length.isOdd) return Uint8List(0);
  final result = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < result.length; i++) {
    final value = int.tryParse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    if (value == null) return Uint8List(0);
    result[i] = value;
  }
  return result;
}

String bytesToHex(Uint8List data, [int start = 0, int? end]) {
  final stop = end ?? data.length;
  final builder = StringBuffer();
  for (var i = start; i < stop; i++) {
    builder.write(data[i].toRadixString(16).padLeft(2, '0'));
  }
  return builder.toString();
}
