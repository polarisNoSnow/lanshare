import 'models.dart';

/// 存储、通知、本地网络（macOS 15+）与电池优化白名单（Android）。
abstract interface class PermissionAdapter {
  Future<PermissionState> check(PermissionKind kind);

  Future<PermissionState> request(PermissionKind kind);

  /// 用户选择“不再询问”后跳转系统设置页。
  Future<bool> openSettings(PermissionKind kind);
}
