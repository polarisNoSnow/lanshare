import 'dart:io';

import 'package:platform_contracts/platform_contracts.dart';

/// 聊天记录与传输历史。
///
/// 落在应用私有目录：Android 上 `Directory.systemTemp` 是
/// `/data/user/0/<pkg>/cache`，父目录即应用私有根，无需申请存储权限。
class AndroidLocalStoreAdapter implements LocalStoreAdapter {
  AndroidLocalStoreAdapter({String? directory})
      : _directory = directory ?? _defaultDirectory();

  final String _directory;

  static String _defaultDirectory() =>
      '${Directory.systemTemp.parent.path}/files/lanshare/store';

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

    // 先写临时文件再替换，避免进程被系统回收时留下半截 JSON。
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(value, flush: true);
    if (await file.exists()) await file.delete();
    await temp.rename(file.path);
  }

  String _safeKey(String key) => key.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
}