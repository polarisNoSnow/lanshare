/// 本地键值存储，用于聊天记录、传输历史这类应用数据。
///
/// 只约定"读一段文本、写一段文本"：序列化格式与业务语义由上层决定，
/// 平台实现不需要理解数据内容，因此新增平台时实现成本很低。
abstract interface class LocalStoreAdapter {
  /// 读取 [key] 对应的文本。文件不存在或内容损坏时返回 null，
  /// 让调用方以"没有历史"继续，而不是因一条脏数据无法启动。
  Future<String?> read(String key);

  /// 写入 [key] 对应的文本。
  ///
  /// 实现必须保证写入的完整性：进程被中断时不能留下半截内容，
  /// 把上一份可用数据覆盖掉。
  Future<void> write(String key, String value);
}