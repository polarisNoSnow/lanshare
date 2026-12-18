import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:lanshare_core/core.dart';
import 'package:platform_contracts/platform_contracts.dart';
import 'package:test/test.dart';

/// 内存存储：不落真实磁盘，便于断言字节与路径。
class _MemoryStorage implements StorageAdapter {
  final Map<String, BytesBuilder> files = <String, BytesBuilder>{};
  int freeSpace = 1 << 30;
  String directory = 'mem://downloads';

  @override
  Future<String> defaultSaveDirectory() async => directory;

  @override
  Future<int> freeBytes(String directory) async => freeSpace;

  @override
  Future<bool> exists(String path) async => files.containsKey(path);

  @override
  Future<WriteSink> openSink(String path) async {
    final builder = BytesBuilder(copy: false);
    files[path] = builder;
    return _MemorySink(path, builder, () => files.remove(path));
  }
}

class _MemorySink implements WriteSink {
  _MemorySink(this.path, this._builder, this._onDelete);

  final BytesBuilder _builder;
  final void Function() _onDelete;
  int _written = 0;

  @override
  final String path;

  @override
  int get bytesWritten => _written;

  @override
  Future<void> write(List<int> data) async {
    _builder.add(data);
    _written += data.length;
  }

  @override
  Future<void> flush() async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> delete() async => _onDelete();
}

void main() {
  late Directory workDir;
  late TransferEngine sender;
  late TransferEngine receiver;
  late _MemoryStorage receiverStorage;

  setUp(() async {
    workDir = await Directory.systemTemp.createTemp('lanshare_it_');

    receiverStorage = _MemoryStorage();
    receiver = TransferEngine(
      identity: const DeviceIdentity(
        deviceId: 'receiver',
        deviceName: '接收端',
        platform: AppPlatform.windows,
      ),
      storage: receiverStorage,
      controlPort: 47100,
    );
    await receiver.start();

    sender = TransferEngine(
      identity: const DeviceIdentity(
        deviceId: 'sender',
        deviceName: '发送端',
        platform: AppPlatform.windows,
      ),
      storage: _MemoryStorage(),
      controlPort: 47110,
    );
    await sender.start();
  });

  tearDown(() async {
    await sender.dispose();
    await receiver.dispose();
    if (await workDir.exists()) await workDir.delete(recursive: true);
  });

  Device target() => Device(
        deviceId: 'receiver',
        name: '接收端',
        platform: AppPlatform.windows,
        host: '127.0.0.1',
        port: receiver.port,
        protoVersion: kProtocolVersion,
        lastSeen: DateTime.now(),
      );

  Future<File> prepareFile(String name, int size) async {
    final file = File('${workDir.path}${Platform.pathSeparator}$name');
    final bytes = Uint8List.fromList(List<int>.generate(size, (index) => index % 251));
    await file.writeAsBytes(bytes);
    return file;
  }

  test('接收方同意后文件被完整写入且校验通过', () async {
    final payloadSize = 3 * 1024 * 1024 + 12345;
    final file = await prepareFile('report.bin', payloadSize);

    // 接收端确认：必须由外部触发，验证“未确认前不落盘”的协议约束。
    // 完成事件要在发起传输前订阅，broadcast 流不回放历史事件。
    final completedFuture = receiver.sessionUpdates
        .firstWhere((session) => session.state == TransferState.completed);
    final offerFuture = receiver.incomingOffers.first;
    final sendFuture = sender.sendFile(target: target(), filePath: file.path);

    final offer = await offerFuture;
    expect(offer.file.name, 'report.bin');
    expect(offer.file.sizeBytes, payloadSize);
    expect(receiverStorage.files, isEmpty, reason: '确认前不应创建任何文件');

    await receiver.respondToOffer(offer.sessionId, accept: true);

    final result = await sendFuture;
    expect(result.state, TransferState.completed);
    expect(result.transferredBytes, payloadSize);

    final receiverSession = await completedFuture;
    expect(receiverSession.transferredBytes, payloadSize);

    expect(receiverStorage.files, hasLength(1));
    final stored = receiverStorage.files.values.single.takeBytes();
    expect(stored.length, payloadSize);
    expect(stored, await file.readAsBytes());
  });

  test('接收方拒绝时返回 USER_REJECTED 且不创建文件', () async {
    final file = await prepareFile('rejected.bin', 1024);

    final offerFuture = receiver.incomingOffers.first;
    final sendFuture = sender.sendFile(target: target(), filePath: file.path);

    final offer = await offerFuture;
    await receiver.respondToOffer(offer.sessionId, accept: false);

    final result = await sendFuture;
    expect(result.state, isNot(TransferState.completed));
    expect(result.error?.code, TransferErrorCode.userRejected);
    expect(receiverStorage.files, isEmpty);
  });

  test('空间不足时回传 DISK_FULL 而不是笼统失败', () async {
    final file = await prepareFile('huge.bin', 512 * 1024);
    receiverStorage.freeSpace = 1024;

    final offerFuture = receiver.incomingOffers.first;
    final sendFuture = sender.sendFile(target: target(), filePath: file.path);

    final offer = await offerFuture;
    await receiver.respondToOffer(offer.sessionId, accept: true);

    final result = await sendFuture;
    expect(result.error?.code, TransferErrorCode.diskFull);
    expect(receiverStorage.files, isEmpty);
  });

  test('同机两个实例可各自绑定不同端口', () async {
    expect(receiver.port, isNot(sender.port));
  });
}