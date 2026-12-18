import 'dart:typed_data';

import 'package:lanshare_core/core.dart';
import 'package:test/test.dart';

/// 按 mDNS 响应格式拼一条报文，用于验证解析器。
Uint8List buildResponse({
  required String instanceName,
  required String hostName,
  required int port,
  required Map<String, String> txt,
  required List<int> address,
}) {
  final builder = BytesBuilder(copy: false);
  DnsCodec.writeUint16(builder, 0);
  DnsCodec.writeUint16(builder, 0x8400);
  DnsCodec.writeUint16(builder, 0);
  DnsCodec.writeUint16(builder, 1); // PTR
  DnsCodec.writeUint16(builder, 0);
  DnsCodec.writeUint16(builder, 3); // SRV + TXT + A

  void writeRecord(String name, int type, Uint8List rdata) {
    builder.add(DnsCodec.encodeName(name));
    DnsCodec.writeUint16(builder, type);
    DnsCodec.writeUint16(builder, 0x8001);
    DnsCodec.writeUint32(builder, 120);
    DnsCodec.writeUint16(builder, rdata.length);
    builder.add(rdata);
  }

  writeRecord(
    MdnsService.serviceType,
    DnsType.ptr,
    DnsCodec.encodeName(instanceName),
  );

  final srv = BytesBuilder(copy: false);
  DnsCodec.writeUint16(srv, 0);
  DnsCodec.writeUint16(srv, 0);
  DnsCodec.writeUint16(srv, port);
  srv.add(DnsCodec.encodeName(hostName));
  writeRecord(instanceName, DnsType.srv, srv.toBytes());

  writeRecord(instanceName, DnsType.txt, DnsCodec.encodeTxt(txt));
  writeRecord(hostName, DnsType.a, Uint8List.fromList(address));

  return builder.toBytes();
}

void main() {
  group('DNS 名称', () {
    test('编码后能原样解码', () {
      const name = '_lanshare._tcp.local';
      final encoded = DnsCodec.encodeName(name);
      final decoded = DnsCodec.decodeName(encoded, 0);
      expect(decoded.name, name);
      expect(decoded.nextOffset, encoded.length);
    });

    test('支持压缩指针', () {
      // 先放一个完整域名，再放一个指向它的指针。
      final builder = BytesBuilder(copy: false);
      builder.add(DnsCodec.encodeName('local'));
      final pointerOffset = builder.length;
      builder
        ..addByte(0xC0)
        ..addByte(0x00);

      final data = builder.toBytes();
      final decoded = DnsCodec.decodeName(data, pointerOffset);
      expect(decoded.name, 'local');
      expect(decoded.nextOffset, pointerOffset + 2);
    });

    test('规范化去除结尾点并转小写', () {
      expect(DnsCodec.normalize('_LanShare._TCP.local.'), '_lanshare._tcp.local');
    });
  });

  group('TXT 记录', () {
    test('键值对往返', () {
      final encoded = DnsCodec.encodeTxt(<String, String>{
        'id': 'abc123',
        'name': '客厅电脑',
        'pf': 'windows',
      });
      final decoded = DnsCodec.decodeTxt(encoded, 0, encoded.length);
      expect(decoded['id'], 'abc123');
      expect(decoded['name'], '客厅电脑');
      expect(decoded['pf'], 'windows');
    });
  });

  group('mDNS 报文', () {
    test('解析出 PTR / SRV / TXT / A 并还原设备信息', () {
      final instance = 'abc123.${MdnsService.serviceType}';
      const host = 'lanshare-abc123.local';
      final data = buildResponse(
        instanceName: instance,
        hostName: host,
        port: 45873,
        txt: <String, String>{
          'id': 'abc123',
          'name': '书房 Mac',
          'pf': 'macos',
          'v': '1.0',
        },
        address: <int>[192, 168, 1, 5],
      );

      final message = MdnsMessage.parse(data);
      expect(message, isNotNull);
      expect(message!.isQuery, isFalse);

      final normalizedInstance = DnsCodec.normalize(instance);
      final txt = message.txtOf(normalizedInstance);
      final srv = message.srvOf(normalizedInstance);
      expect(txt?['name'], '书房 Mac');
      expect(txt?['id'], 'abc123');
      expect(srv?.port, 45873);
      expect(message.addressOf(srv!.target), '192.168.1.5');
    });

    test('识别查询报文并匹配服务类型', () {
      final builder = BytesBuilder(copy: false);
      DnsCodec.writeUint16(builder, 0);
      DnsCodec.writeUint16(builder, 0);
      DnsCodec.writeUint16(builder, 1);
      DnsCodec.writeUint16(builder, 0);
      DnsCodec.writeUint16(builder, 0);
      DnsCodec.writeUint16(builder, 0);
      builder.add(DnsCodec.encodeName(MdnsService.serviceType));
      DnsCodec.writeUint16(builder, DnsType.ptr);
      DnsCodec.writeUint16(builder, 1);

      final message = MdnsMessage.parse(builder.toBytes());
      expect(message, isNotNull);
      expect(message!.isQuery, isTrue);
      expect(
        message.queriesAny(DnsCodec.normalize(MdnsService.serviceType)),
        isTrue,
      );
      expect(message.queriesAny('_other._tcp.local'), isFalse);
    });

    test('截断报文不会抛异常', () {
      final data = buildResponse(
        instanceName: 'abc.${MdnsService.serviceType}',
        hostName: 'lanshare-abc.local',
        port: 1,
        txt: const <String, String>{'id': 'abc'},
        address: <int>[10, 0, 0, 1],
      );
      final truncated = data.sublist(0, data.length ~/ 2);
      expect(() => MdnsMessage.parse(truncated), returnsNormally);
    });
  });
}