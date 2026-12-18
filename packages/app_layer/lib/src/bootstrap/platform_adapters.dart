import 'package:platform_contracts/platform_contracts.dart';

/// 平台适配器集合。
///
/// 每个 app 只负责构造这个对象，其余初始化流程完全共用。
class PlatformAdapters {
  const PlatformAdapters({
    required this.network,
    required this.discovery,
    required this.storage,
    required this.notification,
    required this.permission,
    required this.deviceInfo,
    required this.lifecycle,
    this.settings,
  });

  final NetworkAdapter network;
  final DiscoveryAdapter discovery;
  final StorageAdapter storage;
  final NotificationAdapter notification;
  final PermissionAdapter permission;
  final DeviceInfoAdapter deviceInfo;
  final LifecycleAdapter lifecycle;

  /// 用户设置持久化。为 null 时表示该平台不支持自定义接收目录。
  final SettingsAdapter? settings;
}
