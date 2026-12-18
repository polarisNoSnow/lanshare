import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:platform_contracts/platform_contracts.dart';

/// 当前没有需要授权的系统能力，全部返回 notRequired。
class WindowsPermissionAdapter implements PermissionAdapter {
  @override
  Future<PermissionState> check(PermissionKind kind) async =>
      PermissionState.notRequired;

  @override
  Future<PermissionState> request(PermissionKind kind) async =>
      PermissionState.notRequired;

  @override
  Future<bool> openSettings(PermissionKind kind) async => false;
}

/// 应用在前台时由 UI 弹窗承担提示职责，这里保持空实现。
class WindowsNotificationAdapter implements NotificationAdapter {
  @override
  Future<void> showIncoming(IncomingTransferNotice notice) async {}

  @override
  Future<void> showResult(TransferResultNotice notice) async {}
}

/// 前后台切换。桌面端主要关心窗口最小化与系统休眠。
class WindowsLifecycleAdapter implements LifecycleAdapter {
  WindowsLifecycleAdapter() {
    _observer = _LifecycleObserver(_controller);
  }

  final StreamController<AppLifecycleEvent> _controller =
      StreamController<AppLifecycleEvent>.broadcast();
  late final _LifecycleObserver _observer;

  Stream<AppLifecycleEvent> get events => _controller.stream;

  void attach() {
    WidgetsBinding.instance.addObserver(_observer);
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(_observer);
    if (!_controller.isClosed) _controller.close();
  }

  @override
  Stream<AppLifecycleEvent> watch() => _controller.stream;
}

class _LifecycleObserver with WidgetsBindingObserver {
  _LifecycleObserver(this._controller);

  final StreamController<AppLifecycleEvent> _controller;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_controller.isClosed) return;
    switch (state) {
      case AppLifecycleState.resumed:
        _controller.add(AppLifecycleEvent.resumed);
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        break;
      case AppLifecycleState.paused:
        _controller.add(AppLifecycleEvent.paused);
        break;
      case AppLifecycleState.detached:
        _controller.add(AppLifecycleEvent.detached);
        break;
    }
  }
}

/// 设备身份持久化。写入 %APPDATA%\LanShare\identity.json，无需额外依赖。
///
/// 支持用环境变量 LANSHARE_DEVICE_ID / LANSHARE_DEVICE_NAME 覆盖，
/// 用于同机启动多个实例做联调：否则两个实例共用同一份身份文件，
/// deviceId 相同会被对方当成自身心跳而互相不可见。
class WindowsDeviceInfoAdapter implements DeviceInfoAdapter {
  WindowsDeviceInfoAdapter({String? identityFile})
      : _file = identityFile == null ? _identityFile() : File(identityFile);

  final File _file;
  DeviceIdentity? _cached;

  static File _identityFile() {
    final appData = Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    return File('$appData\\LanShare\\identity.json');
  }

  @override
  Future<DeviceIdentity> loadIdentity() async {
    if (_cached != null) return _cached!;

    // 身份覆盖优先级：命令行参数 > 环境变量 > 持久化文件。
    // 同机多实例联调必须能区分身份，否则会被对方当成自身心跳。
    final args = _parseArgs(Platform.executableArguments);
    final overrideId = args['device-id'] ?? Platform.environment['LANSHARE_DEVICE_ID'];
    final overrideName = args['device-name'] ?? Platform.environment['LANSHARE_DEVICE_NAME'];
    if (overrideId != null && overrideId.isNotEmpty) {
      return _cached = DeviceIdentity(
        deviceId: overrideId,
        deviceName: (overrideName == null || overrideName.isEmpty)
            ? _defaultName()
            : overrideName,
        platform: AppPlatform.windows,
        model: Platform.operatingSystemVersion,
      );
    }

    if (await _file.exists()) {
      try {
        final content = await _file.readAsString();
        final deviceId = _extract(content, 'deviceId');
        final name = _extract(content, 'name');
        if (deviceId.isNotEmpty && name.isNotEmpty) {
          return _cached = DeviceIdentity(
            deviceId: deviceId,
            deviceName: name,
            platform: AppPlatform.windows,
            model: Platform.operatingSystemVersion,
          );
        }
      } catch (_) {
        // 配置文件损坏时重新生成，不阻断启动。
      }
    }

    final identity = DeviceIdentity(
      deviceId: _newDeviceId(),
      deviceName: _defaultName(),
      platform: AppPlatform.windows,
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
      '{"deviceId":"${identity.deviceId}","name":"${_escape(identity.deviceName)}"}',
    );
  }

  String _defaultName() {
    final host = Platform.localHostname;
    return host.isEmpty ? 'Windows 设备' : host;
  }

  String _newDeviceId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  String _extract(String json, String key) {
    final match = RegExp('"$key"\\s*:\\s*"([^"]*)"').firstMatch(json);
    return match?.group(1) ?? '';
  }

  String _escape(String value) => value.replaceAll('\\', '\\\\').replaceAll('"', '\\"');

  /// 解析 --key=value 形式的参数。
  static Map<String, String> _parseArgs(List<String> args) {
    final result = <String, String>{};
    for (final arg in args) {
      if (!arg.startsWith('--')) continue;
      final body = arg.substring(2);
      final separator = body.indexOf('=');
      if (separator <= 0) continue;
      result[body.substring(0, separator)] = body.substring(separator + 1);
    }
    return result;
  }
}