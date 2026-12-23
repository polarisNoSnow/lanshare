import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:platform_contracts/platform_contracts.dart';

/// macOS 设备身份。存放在 ~/Library/Application Support/LanShare/。
class MacosDeviceInfoAdapter implements DeviceInfoAdapter {
  MacosDeviceInfoAdapter({String? identityFile})
      : _file = File(identityFile ?? '${_supportDirectory()}/identity.json');

  final File _file;
  DeviceIdentity? _cached;

  static String _supportDirectory() {
    final home = Platform.environment['HOME'] ?? Directory.current.path;
    return '$home/Library/Application Support/LanShare';
  }

  @override
  Future<DeviceIdentity> loadIdentity() async {
    if (_cached != null) return _cached!;

    if (await _file.exists()) {
      try {
        final map = jsonDecode(await _file.readAsString()) as Map<String, Object?>;
        final id = map['deviceId'] as String?;
        final name = map['name'] as String?;
        if (id != null && id.isNotEmpty && name != null && name.isNotEmpty) {
          return _cached = DeviceIdentity(
            deviceId: id,
            deviceName: name,
            platform: AppPlatform.macos,
            model: Platform.operatingSystemVersion,
          );
        }
      } catch (_) {
        // 配置损坏时重新生成。
      }
    }

    final identity = DeviceIdentity(
      deviceId: _newDeviceId(),
      deviceName: _defaultName(),
      platform: AppPlatform.macos,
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

  String _defaultName() {
    final host = Platform.localHostname;
    return host.isEmpty ? 'Mac' : host;
  }

  String _newDeviceId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }
}

/// macOS 权限。
///
/// macOS 15 起首次监听端口会弹出“本地网络”授权，由系统在 TCC 中处理，
/// 应用侧无法预先询问，因此这里统一返回 granted；
/// 若用户在系统设置里拒绝，真实连接失败会走 PERMISSION_DENIED 错误链路。
class MacosPermissionAdapter implements PermissionAdapter {
  @override
  Future<PermissionState> check(PermissionKind kind) async => PermissionState.granted;

  @override
  Future<PermissionState> request(PermissionKind kind) async => PermissionState.granted;

  @override
  Future<bool> openSettings(PermissionKind kind) async {
    // 直接打开“隐私与安全性”面板，用户可自行定位本地网络条目。
    final result = await Process.run(
      'open',
      <String>['x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork'],
    );
    return result.exitCode == 0;
  }
}

/// 当前版本不做系统通知，状态反馈由应用内横幅承担。
class MacosNotificationAdapter implements NotificationAdapter {
  @override
  Future<void> showIncoming(IncomingTransferNotice notice) async {}

  @override
  Future<void> showResult(TransferResultNotice notice) async {}
}

class MacosLifecycleAdapter implements LifecycleAdapter {
  MacosLifecycleAdapter() {
    _observer = _MacosLifecycleObserver(_controller.add);
    WidgetsBinding.instance.addObserver(_observer);
  }

  final StreamController<AppLifecycleEvent> _controller =
      StreamController<AppLifecycleEvent>.broadcast();
  late final _MacosLifecycleObserver _observer;

  @override
  Stream<AppLifecycleEvent> watch() => _controller.stream;

  Future<void> dispose() async {
    WidgetsBinding.instance.removeObserver(_observer);
    await _controller.close();
  }
}

class _MacosLifecycleObserver with WidgetsBindingObserver {
  _MacosLifecycleObserver(this._emit);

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

/// macOS 上的 mDNS 需要 DNSServiceRegister / DNSServiceBrowse，
/// 当前退化为 UDP 心跳，macOS 不做组播过滤，心跳可双向工作。
class MacosDiscoveryAdapter implements DiscoveryAdapter {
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

class MacosStorageAdapter implements StorageAdapter {
  @override
  Future<String> defaultSaveDirectory() async {
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      final downloads = Directory('$home/Downloads');
      if (await downloads.exists()) return downloads.path;
      return home;
    }
    return Directory.current.path;
  }

  @override
  Future<int> freeBytes(String directory) async {
    try {
      final result = await Process.run('df', <String>['-k', directory]);
      final lines = (result.stdout as String).trim().split('\n');
      if (lines.length >= 2) {
        final columns = lines.last.split(RegExp(r'\s+'));
        if (columns.length >= 4) {
          final availableKb = int.tryParse(columns[3]);
          if (availableKb != null) return availableKb * 1024;
        }
      }
    } catch (_) {
      // df 不可用时按乐观值放行。
    }
    return 1 << 40;
  }

  @override
  Future<bool> exists(String path) => File(path).exists();

  @override
  Future<WriteSink> openSink(String path) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final handle = await file.open(mode: FileMode.write);
    return _FileWriteSink(file, handle);
  }
}

class _FileWriteSink implements WriteSink {
  _FileWriteSink(this.file, this._handle);

  final File file;
  final RandomAccessFile _handle;
  int _written = 0;
  bool _closed = false;

  @override
  String get path => file.path;

  @override
  int get bytesWritten => _written;

  @override
  Future<void> write(List<int> data) async {
    await _handle.writeFrom(data);
    _written += data.length;
  }

  @override
  Future<void> flush() async {
    if (_closed) return;
    await _handle.flush();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _handle.close();
  }

  @override
  Future<void> delete() async {
    try {
      await close();
    } catch (_) {
      // 句柄可能已关闭。
    }
    if (await file.exists()) await file.delete();
  }
}

/// macOS 设置持久化：~/Library/Application Support/LanShare/settings.json。
class MacosSettingsAdapter implements SettingsAdapter {
  static File _settingsFile() {
    final home = Platform.environment['HOME'] ?? Directory.current.path;
    return File('$home/Library/Application Support/LanShare/settings.json');
  }

  @override
  Future<String?> readSaveDirectory() async {
    final file = _settingsFile();
    if (!await file.exists()) return null;

    try {
      final map = jsonDecode(await file.readAsString()) as Map<String, Object?>;
      final value = map['saveDirectory'] as String?;
      return (value == null || value.isEmpty) ? null : value;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeSaveDirectory(String? path) async {
    final file = _settingsFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode(<String, Object?>{
        'saveDirectory': (path == null || path.isEmpty) ? null : path,
      }),
    );
  }
}

/// 聊天记录与传输历史：~/Library/Application Support/LanShare/store/<key>.json。
class MacosLocalStoreAdapter implements LocalStoreAdapter {
  MacosLocalStoreAdapter({String? directory})
      : _directory = directory ?? _defaultDirectory();

  final String _directory;

  static String _defaultDirectory() {
    final home = Platform.environment['HOME'] ?? Directory.current.path;
    return '$home/Library/Application Support/LanShare/store';
  }

  File _file(String key) => File('$_directory/${_safeKey(key)}.json');

  @override
  Future<String?> read(String key) async {
    final file = _file(key);
    if (!await file.exists()) return null;
    try {
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    final file = _file(key);
    await file.parent.create(recursive: true);

    // 先写临时文件再替换，进程中断不会留下半截 JSON。
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(value, flush: true);
    if (await file.exists()) await file.delete();
    await temp.rename(file.path);
  }

  String _safeKey(String key) => key.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
}

/// 用 osascript 调系统文件面板，无需第三方插件。
/// 用户取消时 osascript 返回非零退出码，这里返回 null。
Future<String?> pickFileWithDialog() async {
  const script = 'POSIX path of (choose file with prompt "Select a file to send")';
  try {
    final result = await Process.run('osascript', <String>['-e', script]);
    if (result.exitCode != 0) return null;
    final path = (result.stdout as String).trim();
    return path.isEmpty ? null : path;
  } catch (_) {
    return null;
  }
}