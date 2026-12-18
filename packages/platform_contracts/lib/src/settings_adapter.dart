/// 用户可调设置的持久化。
///
/// 目前只有“接收文件保存目录”一项。单独成接口而不是塞进 StorageAdapter，
/// 是为了不让存储适配器兼任配置管理，后续加设置项也不必改动已有实现。
abstract class SettingsAdapter {
  /// 返回用户自定义的接收目录；未设置过时返回 null，表示使用平台默认目录。
  Future<String?> readSaveDirectory();

  /// 传 null 表示恢复为平台默认目录。
  Future<void> writeSaveDirectory(String? path);
}