import 'dart:io';

import 'package:platform_contracts/platform_contracts.dart';

/// 聊天记录与传输历史，与身份、设置同目录：`%APPDATA%\LanShare\store\<key>.json`。
class WindowsLocalStoreAdapter implements LocalStoreAdapter {
  WindowsLocalStoreAdapter({String? directory})
      : _directory = directory ?? _defaultDirectory();

  final String _directory;

  static String _defaultDirectory() {
    final appData = Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    return '$appData\\LanShare\\store';
  }

  File _file(String key) => File('$_directory\\${_safeKey(key)}.json');

  @override
  Future<String?> read(String key) async {
    final file = _file(key);
    if (!await file.exists()) return null;
    try {
      return await file.readAsString();
    } catch (_) {
      // 文件被占用或编码异常时按"没有历史"处理，不能因此打不开应用。
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    final file = _file(key);
    await file.parent.create(recursive: true);

    // 先写临时文件再替换。进程在写到一半时被杀掉，也不会把
    // 上一份可用记录截断成半截 JSON。
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(value, flush: true);
    if (await file.exists()) await file.delete();
    await temp.rename(file.path);
  }

  /// key 只会是 `chat` 这类简单标识，这里仍做一次过滤，
  /// 避免将来传入手滑的路径分隔符导致写到目录外。
  String _safeKey(String key) => key.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
}