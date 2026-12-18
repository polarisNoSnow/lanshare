import 'dart:convert';
import 'dart:io';

import 'package:platform_contracts/platform_contracts.dart';

/// Android 设置持久化，与身份文件同目录：应用私有 `files/lanshare/settings.json`。
class AndroidSettingsAdapter implements SettingsAdapter {
  static File _settingsFile() {
    // Android 上 systemTemp 是 /data/user/0/<pkg>/cache，父目录即应用私有根。
    final root = Directory.systemTemp.parent.path;
    return File('$root/files/lanshare/settings.json');
  }

  @override
  Future<String?> readSaveDirectory() async {
    final file = _settingsFile();
    if (!await file.exists()) return null;

    try {
      final map = jsonDecode(await file.readAsString()) as Map<String, Object?>;
      final value = map['saveDirectory'] as String?;
      return (value == null || value.isEmpty) ? null : value;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeSaveDirectory(String? path) async {
    final file = _settingsFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode(<String, Object?>{
        'saveDirectory': (path == null || path.isEmpty) ? null : path,
      }),
    );
  }
}