import 'dart:convert';
import 'dart:io';

import 'package:platform_contracts/platform_contracts.dart';

/// Windows 设置持久化，与身份文件同目录：`%APPDATA%\LanShare\settings.json`。
class WindowsSettingsAdapter implements SettingsAdapter {
  static File _settingsFile() {
    final appData = Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    return File('$appData\\LanShare\\settings.json');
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
      // 配置损坏时退回默认目录，不让一条脏数据阻断启动。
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