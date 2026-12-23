import 'package:platform_contracts/platform_contracts.dart';

/// 内存实现。
///
/// 两个用途：单测里替掉真实磁盘；以及平台没有提供持久化能力时，
/// 让聊天功能仍然可用，只是重启后不保留历史。
class MemoryLocalStore implements LocalStoreAdapter {
  final Map<String, String> _values = <String, String>{};

  /// 当前内容快照，便于测试断言写入结果。
  Map<String, String> get values => Map<String, String>.unmodifiable(_values);

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }
}