import 'dart:io';

const Set<String> _windowsReservedNames = {
  'CON', 'PRN', 'AUX', 'NUL',
  'COM1', 'COM2', 'COM3', 'COM4', 'COM5', 'COM6', 'COM7', 'COM8', 'COM9',
  'LPT1', 'LPT2', 'LPT3', 'LPT4', 'LPT5', 'LPT6', 'LPT7', 'LPT8', 'LPT9',
};

/// 只保留文件名部分并剔除危险字符。
///
/// 对端可以随意构造 OFFER 里的文件名，这里必须拦住 `../` 与绝对路径，
/// 否则接收端会写到目标目录之外。
String sanitizeFileName(String raw) {
  final segments = raw.replaceAll('\\', '/').split('/');
  var name = segments.last.trim();
  name = name.replaceAll(RegExp(r'[\x00-\x1F<>:"|?*]'), '_');
  if (name.isEmpty || name == '.' || name == '..') return 'received_file';

  final dot = name.indexOf('.');
  final stem = (dot > 0 ? name.substring(0, dot) : name).toUpperCase();
  if (_windowsReservedNames.contains(stem)) return '_$name';
  return name;
}

String joinPath(String directory, String name) {
  if (directory.endsWith('/') || directory.endsWith('\\')) return '$directory$name';
  return '$directory${Platform.pathSeparator}$name';
}

/// 重名时生成 “name (1).ext”，避免静默覆盖已有文件。
Future<String> uniqueFilePath({
  required String directory,
  required String fileName,
  required Future<bool> Function(String path) exists,
}) async {
  final candidate = joinPath(directory, fileName);
  if (!await exists(candidate)) return candidate;

  final dot = fileName.lastIndexOf('.');
  final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
  final extension = dot > 0 ? fileName.substring(dot) : '';
  for (var index = 1; index < 1000; index++) {
    final next = joinPath(directory, '$stem ($index)$extension');
    if (!await exists(next)) return next;
  }
  return joinPath(directory, '$stem-${DateTime.now().millisecondsSinceEpoch}$extension');
}
