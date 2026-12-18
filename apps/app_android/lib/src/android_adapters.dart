import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:platform_contracts/platform_contracts.dart';

/// Android 设备身份。
///
/// 私有目录直接由 dart:io 推导：Android 上 `Directory.systemTemp` 是
/// `/data/user/0/<pkg>/cache`，父目录即应用私有根，无需 path_provider 插件。
class AndroidDeviceInfoAdapter implements DeviceInfoAdapter {
  AndroidDeviceInfoAdapter({String? identityFile})
      : _file = File(identityFile ?? '${_privateRoot()}/files/lanshare/identity.json');

  final File _file;
  DeviceIdentity? _cached;

  static String _privateRoot() => Directory.systemTemp.parent.path;

  @override
  Future<DeviceIdentity> loadIdentity() async {
    if (_cached != null) return _cached!;

    final overrideId = Platform.environment['LANSHARE_DEVICE_ID'];
    final overrideName = Platform.environment['LANSHARE_DEVICE_NAME'];

    if (await _file.exists()) {
      try {
        final map = jsonDecode(await _file.readAsString()) as Map<String, Object?>;
        final id = map['deviceId'] as String?;
        if (id != null && id.isNotEmpty) {
          final savedName = map['name'] as String?;
          return _cached = DeviceIdentity(
            deviceId: id,
            deviceName: overrideName != null && overrideName.isNotEmpty
                ? overrideName
                : (savedName ?? _defaultName()),
            platform: AppPlatform.android,
            model: Platform.operatingSystemVersion,
          );
        }
      } catch (_) {
        // 配置损坏时重新生成，不阻断启动。
      }
    }

    final identity = DeviceIdentity(
      deviceId: overrideId != null && overrideId.isNotEmpty ? overrideId : _newDeviceId(),
      deviceName: overrideName != null && overrideName.isNotEmpty
          ? overrideName
          : _defaultName(),
      platform: AppPlatform.android,
      model: Platform.operatingSystemVersion,
    );
    await _persist(identity);
    return _cached = identity;
  }

  @override
  Future<DeviceIdentity> rename(String deviceName) async {
    final current = await loadIdentity();
    final next = current.copyWith(deviceName: deviceName);
    await _persist(next);
    return _cached = next;
  }

  Future<void> _persist(DeviceIdentity identity) async {
    await _file.parent.create(recursive: true);
    await _file.writeAsString(
      jsonEncode(<String, Object?>{'deviceId': identity.deviceId, 'name': identity.deviceName}),
    );
  }

  String _defaultName() => 'Android 设备';

  String _newDeviceId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }
}

/// Android 权限。
///
/// 应用专属目录无需申请存储权限，因此默认返回 notRequired。
/// 若要写入公共 Download 目录，生产环境应接入 permission_handler
/// 处理 Android 9 及以下的 WRITE_EXTERNAL_STORAGE，以及 13+ 的通知权限。
class AndroidPermissionAdapter implements PermissionAdapter {
  @override
  Future<PermissionState> check(PermissionKind kind) async => PermissionState.notRequired;

  @override
  Future<PermissionState> request(PermissionKind kind) async => PermissionState.notRequired;

  @override
  Future<bool> openSettings(PermissionKind kind) async => false;
}

/// 当前版本不做系统通知，状态反馈由应用内横幅承担。
class AndroidNotificationAdapter implements NotificationAdapter {
  @override
  Future<void> showIncoming(IncomingTransferNotice notice) async {}

  @override
  Future<void> showResult(TransferResultNotice notice) async {}
}

/// 前后台切换事件。退到后台时核心层会暂停心跳并挂起传输。
class AndroidLifecycleAdapter implements LifecycleAdapter {
  AndroidLifecycleAdapter() {
    _observer = _LifecycleObserver(_controller.add);
    WidgetsBinding.instance.addObserver(_observer);
  }

  final StreamController<AppLifecycleEvent> _controller =
      StreamController<AppLifecycleEvent>.broadcast();
  late final _LifecycleObserver _observer;

  @override
  Stream<AppLifecycleEvent> watch() => _controller.stream;

  Future<void> dispose() async {
    WidgetsBinding.instance.removeObserver(_observer);
    await _controller.close();
  }
}

class _LifecycleObserver with WidgetsBindingObserver {
  _LifecycleObserver(this._emit);

  final void Function(AppLifecycleEvent event) _emit;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _emit(AppLifecycleEvent.resumed);
      case AppLifecycleState.paused:
        _emit(AppLifecycleEvent.paused);
      case AppLifecycleState.detached:
        _emit(AppLifecycleEvent.detached);
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        break;
    }
  }
}

/// Android 上的 mDNS 需要 NsdManager 插件，当前退化为 UDP 心跳。
///
/// 注意：Android 默认过滤组播包，需在 WifiManager 上持有 MulticastLock
/// 才能稳定收到心跳，而该锁只能通过原生插件获取。
/// 接入 MulticastLock 前，Android 端的心跳发送正常、接收可能被系统丢弃。
class AndroidDiscoveryAdapter implements DiscoveryAdapter {
  final StreamController<PeerAnnouncement> _peers =
      StreamController<PeerAnnouncement>.broadcast();

  @override
  Future<void> publish(PeerAnnouncement self) async {}

  @override
  Stream<PeerAnnouncement> browse() => _peers.stream;

  @override
  Future<void> unpublish() async {
    if (!_peers.isClosed) await _peers.close();
  }
}