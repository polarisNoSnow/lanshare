import 'dart:typed_data';

import 'dns_codec.dart';

/// 解析后的单条资源记录。
class MdnsRecord {
  const MdnsRecord({
    required this.name,
    required this.type,
    required this.rdataOffset,
    required this.rdataLength,
    required this.payload,
  });

  /// 已归一化（小写、无结尾点）的记录名。
  final String name;
  final int type;
  final int rdataOffset;
  final int rdataLength;
  final Uint8List payload;

  /// PTR 记录的目标实例名。
  String? get targetName {
    if (rdataOffset >= payload.length) return null;
    return DnsCodec.decodeName(payload, rdataOffset).name;
  }
}

/// SRV 记录解析结果。
class SrvData {
  const SrvData(this.port, this.target);

  final int port;

  /// 已归一化的目标主机名。
  final String target;
}

/// 最小化的 mDNS 报文容器。
///
/// 只解析服务发现需要的部分：问题列表以及 PTR / SRV / TXT / A 记录。
/// 独立成类是为了可以脱离网络直接单测——报文解析是最容易出错的一环。
class MdnsMessage {
  MdnsMessage({
    required this.isQuery,
    required this.questionNames,
    required this.records,
    required this.payload,
  });

  final bool isQuery;

  /// 已归一化的问题名。
  final List<String> questionNames;
  final List<MdnsRecord> records;
  final Uint8List payload;

  static MdnsMessage? parse(Uint8List data) {
    if (data.length < 12) return null;

    final flags = DnsCodec.readUint16(data, 2);
    final questionCount = DnsCodec.readUint16(data, 4);
    final answerCount = DnsCodec.readUint16(data, 6);
    final authorityCount = DnsCodec.readUint16(data, 8);
    final additionalCount = DnsCodec.readUint16(data, 10);

    var offset = 12;
    final questions = <String>[];
    for (var index = 0; index < questionCount; index++) {
      final result = DnsCodec.decodeName(data, offset);
      questions.add(DnsCodec.normalize(result.name));
      offset = result.nextOffset + 4; // 跳过 TYPE 与 CLASS
      if (offset > data.length) return null;
    }

    final records = <MdnsRecord>[];
    final total = answerCount + authorityCount + additionalCount;
    for (var index = 0; index < total; index++) {
      final nameResult = DnsCodec.decodeName(data, offset);
      offset = nameResult.nextOffset;
      if (offset + 10 > data.length) break;

      final type = DnsCodec.readUint16(data, offset);
      offset += 4; // TYPE(2) + CLASS(2)
      offset += 4; // TTL
      final rdataLength = DnsCodec.readUint16(data, offset);
      offset += 2;
      final rdataOffset = offset;
      offset += rdataLength;
      if (offset > data.length) break;

      records.add(MdnsRecord(
        name: DnsCodec.normalize(nameResult.name),
        type: type,
        rdataOffset: rdataOffset,
        rdataLength: rdataLength,
        payload: data,
      ));
    }

    return MdnsMessage(
      isQuery: (flags & 0x8000) == 0,
      questionNames: questions,
      records: records,
      payload: data,
    );
  }

  bool queriesAny(String name) => questionNames.contains(name);

  Iterable<MdnsRecord> recordsOfType(int type) =>
      records.where((record) => record.type == type);

  Map<String, String>? txtOf(String instance) {
    for (final record in recordsOfType(DnsType.txt)) {
      if (record.name == instance) {
        return DnsCodec.decodeTxt(payload, record.rdataOffset, record.rdataLength);
      }
    }
    return null;
  }

  SrvData? srvOf(String instance) {
    for (final record in recordsOfType(DnsType.srv)) {
      if (record.name != instance) continue;
      if (record.rdataOffset + 6 > payload.length) return null;
      final port = DnsCodec.readUint16(payload, record.rdataOffset + 4);
      final target = DnsCodec.decodeName(payload, record.rdataOffset + 6).name;
      return SrvData(port, DnsCodec.normalize(target));
    }
    return null;
  }

  String? addressOf(String hostName) {
    for (final record in recordsOfType(DnsType.a)) {
      if (record.name != hostName) continue;
      if (record.rdataOffset + 4 > payload.length) return null;
      return payload.sublist(record.rdataOffset, record.rdataOffset + 4).join('.');
    }
    return null;
  }
}