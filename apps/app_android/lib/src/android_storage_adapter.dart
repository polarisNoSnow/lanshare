import 'dart:io';

import 'package:platform_contracts/platform_contracts.dart';

class AndroidStorageAdapter implements StorageAdapter {
  @override
  Future<String> defaultSaveDirectory() async {
    for (final candidate in _candidates()) {
      try {
        final directory = Directory(candidate);
        await directory.create(recursive: true);
        return directory.path;
      } catch (_) {
        // 该目录不可写，继续尝试下一个。
      }
    }
    return Directory.systemTemp.path;
  }

  /// 优先使用应用专属外部目录：Android 10+ 免权限，且在文件管理器里可见。
  /// 公共 Download 目录需要存储权限，放在后面兜底。
  List<String> _candidates() {
    final packages = _packageName();
    return <String>[
      if (packages.isNotEmpty) '/storage/emulated/0/Android/data/$packages/files/Download',
      '/storage/emulated/0/Download',
      '${Directory.systemTemp.parent.path}/files/Download',
    ];
  }

  /// 从 `/data/user/0/<pkg>/cache` 反推包名，避免硬编码。
  String _packageName() {
    final parts = Directory.systemTemp.path.split('/');
    final index = parts.indexOf('cache');
    if (index >= 2) return parts[index - 1];
    return '';
  }

  @override
  Future<int> freeBytes(String directory) async {
    // Android 没有暴露配额 API，用 df -k 读取分区剩余空间。
    try {
      final result = await Process.run('df', <String>['-k', directory]);
      final lines = (result.stdout as String).trim().split('\n');
      if (lines.length >= 2) {
        final columns = lines.last.split(RegExp(r'\s+'));
        if (columns.length >= 4) {
          final availableKb = int.tryParse(columns[3]);
          if (availableKb != null) return availableKb * 1024;
        }
      }
    } catch (_) {
      // df 不可用时按乐观值放行，真实空间不足会由写入异常兜底。
    }
    return 1 << 40;
  }

  @override
  Future<bool> exists(String path) => File(path).exists();

  @override
  Future<WriteSink> openSink(String path) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final handle = await file.open(mode: FileMode.write);
    return _FileWriteSink(file, handle);
  }
}

class _FileWriteSink implements WriteSink {
  _FileWriteSink(this.file, this._handle);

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