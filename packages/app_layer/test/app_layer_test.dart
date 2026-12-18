import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_layer/app_layer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanshare_core/core.dart';
import 'package:platform_contracts/platform_contracts.dart';

class _MemoryStorage implements StorageAdapter {
  final Map<String, BytesBuilder> files = <String, BytesBuilder>{};

  @override
  Future<String> defaultSaveDirectory() async => 'mem://downloads';

  @override
  Future<int> freeBytes(String directory) async => 1 << 30;

  @override
  Future<bool> exists(String path) async => files.containsKey(path);

  @override
  Future<WriteSink> openSink(String path) async {
    final builder = BytesBuilder(copy: false);
    files[path] = builder;
    return _MemorySink(path, builder);
  }
}

class _MemorySettings implements SettingsAdapter {
  String? directory;

  @override
  Future<String?> readSaveDirectory() async => directory;

  @override
  Future<void> writeSaveDirectory(String? path) async => directory = path;
}

class _MemorySink implements WriteSink {
  _MemorySink(this.path, this._builder);

  final BytesBuilder _builder;

  @override
  final String path;

  int _written = 0;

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
  Future<void> delete() async {}
}

class _NoopNetwork implements NetworkAdapter {
  @override
  Future<NetworkSnapshot> snapshot() async => const NetworkSnapshot(
        interfaces: <NetworkInterfaceInfo>[
          NetworkInterfaceInfo(name: 'eth0', addresses: <String>['192.168.1.10']),
        ],
      );

  @override
  Stream<NetworkSnapshot> watch() => const Stream<NetworkSnapshot>.empty();
}

class _NoopDiscovery implements DiscoveryAdapter {
  @override
  Future<void> publish(PeerAnnouncement self) async {}

  @override
  Stream<PeerAnnouncement> browse() => const Stream<PeerAnnouncement>.empty();

  @override
  Future<void> unpublish() async {}
}

class _MemoryDeviceInfo implements DeviceInfoAdapter {
  DeviceIdentity identity = const DeviceIdentity(
    deviceId: 'local-device',
    deviceName: '本机',
    platform: AppPlatform.windows,
  );

  @override
  Future<DeviceIdentity> loadIdentity() async => identity;

  @override
  Future<DeviceIdentity> rename(String deviceName) async {
    identity = identity.copyWith(deviceName: deviceName);
    return identity;
  }
}

class _NoopNotifications implements NotificationAdapter {
  @override
  Future<void> showIncoming(IncomingTransferNotice notice) async {}

  @override
  Future<void> showResult(TransferResultNotice notice) async {}
}

class _NoopPermissions implements PermissionAdapter {
  @override
  Future<PermissionState> check(PermissionKind kind) async => PermissionState.notRequired;

  @override
  Future<bool> openSettings(PermissionKind kind) async => false;

  @override
  Future<PermissionState> request(PermissionKind kind) async => PermissionState.notRequired;
}

class _NoopLifecycle implements LifecycleAdapter {
  @override
  Stream<AppLifecycleEvent> watch() => const Stream<AppLifecycleEvent>.empty();
}

void main() {
  late Directory workDir;
  late LanShareController controller;
  late _MemoryStorage storage;
  late _MemorySettings settings;
  late DeviceRegistry registry;
  late TransferEngine localEngine;

  setUp(() async {
    workDir = await Directory.systemTemp.createTemp('lanshare_app_');

    storage = _MemoryStorage();
    settings = _MemorySettings();
    localEngine = TransferEngine(
      identity: const DeviceIdentity(
        deviceId: 'local-device',
        deviceName: '本机',
        platform: AppPlatform.windows,
      ),
      storage: storage,
      controlPort: 47200,
    );
    await localEngine.start();

    registry = DeviceRegistry();
    final discovery = DiscoveryService(
      adapter: _NoopDiscovery(),
      heartbeat: HeartbeatService(
        self: PeerAnnouncement(
          deviceId: 'local-device',
          name: '本机',
          platform: AppPlatform.windows,
          port: localEngine.port,
        ),
      ),
      registry: registry,
    );

    controller = LanShareController(
      adapters: PlatformAdapters(
        network: _NoopNetwork(),
        discovery: _NoopDiscovery(),
        storage: storage,
        notification: _NoopNotifications(),
        permission: _NoopPermissions(),
        deviceInfo: _MemoryDeviceInfo(),
        lifecycle: _NoopLifecycle(),
        settings: settings,
      ),
      identity: const DeviceIdentity(
        deviceId: 'local-device',
        deviceName: '本机',
        platform: AppPlatform.windows,
      ),
      engine: localEngine,
      discovery: discovery,
      registry: registry,
      localAddress: '192.168.1.10',
      saveDirectory: 'mem://downloads',
    );
  });

  tearDown(() async {
    controller.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (await workDir.exists()) await workDir.delete(recursive: true);
  });

  test('初始状态使用持久化的设备名与本机地址', () {
    expect(controller.selfName, '本机');
    expect(controller.localAddress, '192.168.1.10');
    expect(controller.devices, isEmpty);
  });

  test('设备上线上报后通知列表变化并产生提示', () async {
    final noticeFuture = controller.notices.first;

    registry.observe(PeerAnnouncement(
      deviceId: 'peer-a',
      name: '同事的电脑',
      platform: AppPlatform.windows,
      port: 45900,
      host: '192.168.1.30',
    ));

    final notice = await noticeFuture;
    expect(notice.message, '同事的电脑 已上线');

    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(controller.devices, hasLength(1));
    expect(controller.devices.single.name, '同事的电脑');
  });

  test('改名会更新自身展示名', () async {
    await controller.rename('会议室主机');
    expect(controller.selfName, '会议室主机');
  });

  test('收到远端文件时进入待确认状态，确认后写入并提示完成', () async {
    final remoteStorage = _MemoryStorage();
    final remote = TransferEngine(
      identity: const DeviceIdentity(
        deviceId: 'peer-b',
        deviceName: '远端',
        platform: AppPlatform.windows,
      ),
      storage: remoteStorage,
      controlPort: 47210,
    );
    await remote.start();

    final file = File('${workDir.path}${Platform.pathSeparator}notes.txt');
    final payload = Uint8List.fromList(List<int>.generate(4096, (i) => i % 200));
    await file.writeAsBytes(payload);

    final offerFuture = localEngine.incomingOffers.first;
    final sendFuture = remote.sendFile(
      target: Device(
        deviceId: 'local-device',
        name: '本机',
        platform: AppPlatform.windows,
        host: '127.0.0.1',
        port: localEngine.port,
        protoVersion: kProtocolVersion,
        lastSeen: DateTime.now(),
      ),
      filePath: file.path,
    );

    final offer = await offerFuture;
    expect(offer.file.name, 'notes.txt');
    expect(offer.file.sizeBytes, payload.length);

    final completedNotice = controller.notices
        .firstWhere((notice) => notice.kind == NoticeKind.success);

    await controller.respond(offer.sessionId, accept: true);
    await sendFuture;

    final notice = await completedNotice;
    expect(notice.message, contains('notes.txt'));

    expect(storage.files, hasLength(1));
    expect(storage.files.values.single.takeBytes(), payload);

    await remote.dispose();
  });

  test('自定义接收目录立即生效、写入设置并可恢复默认', () async {
    expect(controller.saveDirectory, 'mem://downloads');
    expect(controller.isCustomSaveDirectory, isFalse);

    // 前后空格应当被裁掉，否则会拼出带空格的非法路径。
    await controller.setSaveDirectory('  /data/custom  ');
    expect(controller.saveDirectory, '/data/custom');
    expect(controller.isCustomSaveDirectory, isTrue);
    expect(settings.directory, '/data/custom');
    expect(localEngine.saveDirectoryOverride, '/data/custom');

    await controller.setSaveDirectory(null);
    expect(controller.saveDirectory, 'mem://downloads');
    expect(controller.isCustomSaveDirectory, isFalse);
    expect(settings.directory, isNull);
    expect(localEngine.saveDirectoryOverride, 'mem://downloads');
  });

  test('接收文件确实落在自定义目录下', () async {
    await controller.setSaveDirectory('mem://custom');

    final remoteStorage = _MemoryStorage();
    final remote = TransferEngine(
      identity: const DeviceIdentity(
        deviceId: 'peer-c',
        deviceName: '远端',
        platform: AppPlatform.windows,
      ),
      storage: remoteStorage,
      controlPort: 47220,
    );
    await remote.start();

    final file = File('${workDir.path}${Platform.pathSeparator}photo.png');
    final payload = Uint8List.fromList(List<int>.generate(2048, (i) => i % 251));
    await file.writeAsBytes(payload);

    final offerFuture = localEngine.incomingOffers.first;
    final sendFuture = remote.sendFile(
      target: Device(
        deviceId: 'local-device',
        name: '本机',
        platform: AppPlatform.windows,
        host: '127.0.0.1',
        port: localEngine.port,
        protoVersion: kProtocolVersion,
        lastSeen: DateTime.now(),
      ),
      filePath: file.path,
    );

    final offer = await offerFuture;
    await controller.respond(offer.sessionId, accept: true);
    await sendFuture;

    expect(storage.files, hasLength(1));
    expect(storage.files.keys.single, startsWith('mem://custom'));
    expect(storage.files.values.single.takeBytes(), payload);

    await remote.dispose();
  });
}