import 'dart:io';

import 'package:platform_contracts/platform_contracts.dart';

class WindowsStorageAdapter implements StorageAdapter {
  @override
  Future<String> defaultSaveDirectory() async {
    final profile = Platform.environment['USERPROFILE'];
    if (profile != null && profile.isNotEmpty) {
      final downloads = Directory('$profile\\Downloads');
      if (await downloads.exists()) return downloads.path;
      return profile;
    }
    return Directory.current.path;
  }

  @override
  Future<int> freeBytes(String directory) async {
    // Dart 无跨平台磁盘配额 API，这里按驱动器盘符查询剩余空间。
    final letter = directory.substring(0, 1).toUpperCase();
    final result = await Process.run(
      'powershell',
      <String>['-NoProfile', '-Command', '(Get-PSDrive -Name $letter).Free'],
    );
    final text = (result.stdout as String).trim();
    return int.tryParse(text) ?? 1 << 40;
  }

  @override
  Future<bool> exists(String path) => File(path).exists();

  @override
  Future<WriteSink> openSink(String path) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final handle = await file.open(mode: FileMode.write);
    return _WindowsWriteSink(file, handle);
  }
}

class _WindowsWriteSink implements WriteSink {
  _WindowsWriteSink(this.file, this._handle);

  final File file;
  final RandomAccessFile _handle;
  int _written = 0;
  bool _closed = false;

  @override
  String get path => file.path;

  @override
  int get bytesWritten => _written;

  @override
  Future<void> write(List<int> data) async {
    await _handle.writeFrom(data);
    _written += data.length;
  }

  @override
  Future<void> flush() async {
    if (_closed) return;
    await _handle.flush();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _handle.close();
  }

  @override
  Future<void> delete() async {
    try {
      await close();
    } catch (_) {
      // 句柄可能已关闭。
    }
    if (await file.exists()) await file.delete();
  }
}