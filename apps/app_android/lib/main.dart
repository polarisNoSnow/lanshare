import 'dart:io';

import 'package:app_layer/app_layer.dart';
import 'package:flutter/widgets.dart';
import 'package:lanshare_core/core.dart';

import 'src/android_adapters.dart';
import 'src/android_file_picker.dart';
import 'src/android_local_store_adapter.dart';
import 'src/android_multicast_lock.dart';
import 'src/android_settings_adapter.dart';
import 'src/android_storage_adapter.dart';

/// Android 入口。
///
/// 启动前必须先拿到组播锁：Android 默认丢弃入站组播包，
/// 不持锁时 mDNS 与心跳都只能发、收不到，设备列表会一直是空的。
///
/// 文件选择依赖系统文件面板（SAF），需要原生插件；
/// 在接入 file_picker 之前，点击设备会提示“当前平台尚未接入文件选择器”，
/// 不会静默失败。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const multicast = AndroidMulticastLock();
  final locked = await multicast.acquire();

  final lifecycle = AndroidLifecycleAdapter();

  await runLanShare(
    adapters: PlatformAdapters(
      network: IoNetworkAdapter(),
      discovery: AndroidDiscoveryAdapter(),
      storage: AndroidStorageAdapter(),
      notification: AndroidNotificationAdapter(),
      permission: AndroidPermissionAdapter(),
      deviceInfo: AndroidDeviceInfoAdapter(),
      lifecycle: lifecycle,
      settings: AndroidSettingsAdapter(),
      localStore: AndroidLocalStoreAdapter(),
    ),
    pickFile: pickFileWithDialog,
    onDebug: (message) => stdout.writeln('[lanshare] $message'),
  );

  stdout.writeln('[lanshare] multicast lock=$locked');
}