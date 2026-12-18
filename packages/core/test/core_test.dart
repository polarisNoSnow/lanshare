import 'dart:typed_data';

import 'package:lanshare_core/core.dart';
import 'package:platform_contracts/platform_contracts.dart';
import 'package:test/test.dart';

void main() {
  group('FrameCodec', () {
    test('编码后能完整解回', () {
      final frame = Frame.json(
        FrameType.offer,
        '0123456789abcdef0123456789abcdef',
        {'name': 'a.txt'},
      );

      final frames = FrameDecoder().add(FrameCodec.encode(frame));

      expect(frames, hasLength(1));
      expect(frames.single.type, FrameType.offer);
      expect(frames.single.sessionId, '0123456789abcdef0123456789abcdef');
      expect(frames.single.jsonBody['name'], 'a.txt');
    });

    test('分片到达时能拼回完整帧', () {
      final encoded = FrameCodec.encode(Frame(
        type: FrameType.data,
        payload: Uint8List.fromList(List<int>.filled(1000, 7)),
      ));

      final decoder = FrameDecoder();
      expect(decoder.add(encoded.sublist(0, 10)), isEmpty);

      final frames = decoder.add(encoded.sublist(10));
      expect(frames, hasLength(1));
      expect(frames.single.payload, hasLength(1000));
    });

    test('魔数不正确时抛出协议异常', () {
      expect(
        () => FrameDecoder().add(Uint8List(32)),
        throwsA(isA<ProtocolException>()),
      );
    });
  });

  group('TransferStateMachine', () {
    test('正常路径可走完', () {
      final machine = TransferStateMachine();

      expect(machine.apply(TransferEvent.offer), TransferState.offering);
      expect(machine.apply(TransferEvent.offerDelivered), TransferState.waitingAccept);
      expect(machine.apply(TransferEvent.accept), TransferState.transferring);
      expect(machine.apply(TransferEvent.finish), TransferState.verifying);
      expect(machine.apply(TransferEvent.verifyPassed), TransferState.completed);
      expect(machine.isTerminal, isTrue);
    });

    test('非法迁移会被拒绝', () {
      final machine = TransferStateMachine();
      expect(
        () => machine.apply(TransferEvent.accept),
        throwsA(isA<InvalidTransferTransition>()),
      );
    });
  });

  group('DeviceRegistry', () {
    test('同一 deviceId 换地址只更新不重建', () async {
      final registry = DeviceRegistry(clock: () => DateTime(2026, 1, 1, 12));

      registry.observe(const PeerAnnouncement(
        deviceId: 'device-a',
        name: '工作机',
        platform: AppPlatform.windows,
        port: 45873,
        host: '192.168.1.10',
      ));
      registry.observe(const PeerAnnouncement(
        deviceId: 'device-a',
        name: '工作机',
        platform: AppPlatform.windows,
        port: 45873,
        host: '192.168.1.11',
      ));

      expect(registry.snapshot, hasLength(1));
      expect(registry.snapshot.single.host, '192.168.1.11');

      await registry.dispose();
    });
  });

  group('sanitizeFileName', () {
    test('拦截路径穿越与绝对路径', () {
      expect(sanitizeFileName('../../etc/passwd'), 'passwd');
      expect(sanitizeFileName(r'C:\Windows\system32\evil.dll'), 'evil.dll');
      expect(sanitizeFileName('..'), 'received_file');
    });
  });
}
