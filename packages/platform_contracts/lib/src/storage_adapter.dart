/// 接收侧写入句柄。平台实现负责 SAF 授权、权限与路径映射。
abstract interface class WriteSink {
  String get path;

  int get bytesWritten;

  Future<void> write(List<int> data);

  Future<void> flush();

  Future<void> close();

  /// 失败回滚时删除半成品文件。
  Future<void> delete();
}

abstract interface class StorageAdapter {
  Future<String> defaultSaveDirectory();

  /// 返回可用字节数。空间不足时由核心层拒绝传输并回 DISK_FULL。
  Future<int> freeBytes(String directory);

  Future<bool> exists(String path);

  /// 打开写入句柄，目录不存在时自动创建。
  /// 文件被占用或无权限时应抛出异常，由核心层映射为
  /// FILE_LOCKED / PERMISSION_DENIED。
  Future<WriteSink> openSink(String path);
}
