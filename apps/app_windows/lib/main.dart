import 'dart:async';
import 'dart:io';

import 'package:app_layer/app_layer.dart';
import 'package:lanshare_core/core.dart';
import 'package:flutter/widgets.dart';

import 'src/windows_discovery_adapter.dart';
import 'src/windows_local_store_adapter.dart';
import 'src/windows_platform_adapters.dart';
import 'src/windows_settings_adapter.dart';
import 'src/windows_storage_adapter.dart';

/// 崩溃日志写入临时目录。Windows 桌面端没有控制台，
/// 崩溃后必须能从文件里拿到现场，否则只能靠猜。
void _log(String message) {
  try {
    final file = File('${Directory.systemTemp.path}\\lanshare_trace.log');
    file.writeAsStringSync(
      '${DateTime.now().toIso8601String()} $message\n',
      mode: FileMode.append,
      flush: true,
    );
  } catch (_) {
    // 日志失败不能影响主流程。
  }
}

Future<void> main() async {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      FlutterError.onError = (details) {
        _log('FLUTTER_ERROR ${details.exceptionAsString()}\n${details.stack}');
      };

      _log('BOOT start');

      final lifecycle = WindowsLifecycleAdapter();
      lifecycle.attach();

      final adapters = PlatformAdapters(
        network: IoNetworkAdapter(),
        discovery: WindowsDiscoveryAdapter(),
        storage: WindowsStorageAdapter(),
        notification: WindowsNotificationAdapter(),
        permission: WindowsPermissionAdapter(),
        deviceInfo: WindowsDeviceInfoAdapter(),
        lifecycle: lifecycle,
        settings: WindowsSettingsAdapter(),
        localStore: WindowsLocalStoreAdapter(),
      );

      final controller = await AppBootstrap(adapters: adapters, onDebug: _log).start();
      _log('BOOT name=${controller.selfName} addr=${controller.localAddress}');

      runApp(LanShareApp(
        controller: controller,
        pickFile: () => pickFileWithDialog(onDebug: _log),
      ));
      _log('BOOT ui_attached');
    },
    (error, stack) {
      _log('ZONE_ERROR $error\n$stack');
    },
  );
}