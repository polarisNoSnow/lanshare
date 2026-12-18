import 'dart:convert';
import 'dart:typed_data';

/// DNS 报文中的资源记录类型。
class DnsType {
  static const int a = 1;
  static const int ptr = 12;
  static const int txt = 16;
  static const int srv = 33;
}

/// 域名解码结果：名称 + 该记录之后的偏移。
///
/// mDNS 使用压缩指针，名称可能位于报文其他位置，
/// 因此不能简单按顺序推进游标，必须回传真实的下一条记录起点。
class DnsNameResult {
  const DnsNameResult(this.name, this.nextOffset);

  final String name;
  final int nextOffset;
}

/// DNS 名称与记录的编解码。
///
/// 只实现 mDNS 服务发现用到的部分：PTR / SRV / TXT / A。
/// 报文结构见 RFC 1035，服务发现语义见 RFC 6763。
class DnsCodec {
  /// 编码域名：长度前缀标签，以 0 结尾。
  static Uint8List encodeName(String name) {
    final builder = BytesBuilder(copy: false);
    for (final label in name.split('.')) {
      if (label.isEmpty) continue;
      final bytes = utf8.encode(label);
      builder.addByte(bytes.length);
      builder.add(bytes);
    }
    builder.addByte(0);
    return builder.toBytes();
  }

  /// 解码域名，支持 0xC0 压缩指针。
  static DnsNameResult decodeName(Uint8List data, int offset) {
    final labels = <String>[];
    var position = offset;
    var nextOffset = -1;
    var jumps = 0;

    while (position < data.length) {
      final length = data[position];
      if (length == 0) {
        position += 1;
        break;
      }

      if ((length & 0xC0) == 0xC0) {
        if (position + 1 >= data.length) break;
        final pointer = ((length & 0x3F) << 8) | data[position + 1];
        // 首个指针出现处才是当前记录的真实结尾。
        if (nextOffset < 0) nextOffset = position + 2;
        position = pointer;
        jumps++;
        // 防御恶意报文构造的指针环。
        if (jumps > 16) break;
        continue;
      }

      final end = position + 1 + length;
      if (end > data.length) break;
      labels.add(utf8.decode(data.sublist(position + 1, end), allowMalformed: true));
      position = end;
    }

    return DnsNameResult(labels.join('.'), nextOffset >= 0 ? nextOffset : position);
  }

  /// 去除结尾的点并转小写，用于比较。
  static String normalize(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('.') ? lower.substring(0, lower.length - 1) : lower;
  }

  /// 写入 16 位大端整数。
  static void writeUint16(BytesBuilder builder, int value) {
    builder.addByte((value >> 8) & 0xFF);
    builder.addByte(value & 0xFF);
  }

  /// 写入 32 位大端整数。
  static void writeUint32(BytesBuilder builder, int value) {
    builder.addByte((value >> 24) & 0xFF);
    builder.addByte((value >> 16) & 0xFF);
    builder.addByte((value >> 8) & 0xFF);
    builder.addByte(value & 0xFF);
  }

  static int readUint16(Uint8List data, int offset) =>
      (data[offset] << 8) | data[offset + 1];

  static int readUint32(Uint8List data, int offset) =>
      (data[offset] << 24) | (data[offset + 1] << 16) | (data[offset + 2] << 8) | data[offset + 3];

  /// 编码 TXT 记录内容：一串长度前缀字符串。
  static Uint8List encodeTxt(Map<String, String> values) {
    final builder = BytesBuilder(copy: false);
    values.forEach((key, value) {
      final bytes = utf8.encode('$key=$value');
      // 单条 TXT 字符串上限 255 字节，超出截断而不是让整个报文失效。
      final length = bytes.length > 255 ? 255 : bytes.length;
      builder.addByte(length);
      builder.add(bytes.sublist(0, length));
    });
    return builder.toBytes();
  }

  /// 解析 TXT 记录内容为键值对。没有等号的条目按空值处理。
  static Map<String, String> decodeTxt(Uint8List data, int offset, int length) {
    final result = <String, String>{};
    var position = offset;
    final end = offset + length;

    while (position < end) {
      final itemLength = data[position];
      position += 1;
      if (itemLength == 0 || position + itemLength > end) break;
      final text = utf8.decode(
        data.sublist(position, position + itemLength),
        allowMalformed: true,
      );
      final separator = text.indexOf('=');
      if (separator > 0) {
        result[text.substring(0, separator)] = text.substring(separator + 1);
      } else {
        result[text] = '';
      }
      position += itemLength;
    }

    return result;
  }
}