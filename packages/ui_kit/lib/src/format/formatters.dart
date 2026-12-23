/// 数值展示格式。三端共用一份，避免同一份文件在不同平台上显示成不同单位。
const List<String> _units = <String>['B', 'KB', 'MB', 'GB', 'TB'];

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  var value = bytes.toDouble();
  var index = 0;
  while (value >= 1024 && index < _units.length - 1) {
    value /= 1024;
    index++;
  }
  final digits = index == 0 || value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${_units[index]}';
}

String formatSpeed(double bytesPerSecond) {
  if (bytesPerSecond <= 0) return '--';
  return '${formatBytes(bytesPerSecond.round())}/s';
}

/// 剩余时间：小于 3 秒不再显示数字，避免进度条末尾出现“1 秒”反复跳动。
String formatEta(Duration? eta) {
  if (eta == null) return '计算中…';
  if (eta.inSeconds <= 3) return '即将完成';
  if (eta.inMinutes < 1) return '约 ${eta.inSeconds} 秒';
  if (eta.inHours < 1) {
    final minutes = eta.inMinutes;
    final seconds = eta.inSeconds % 60;
    return seconds == 0 ? '约 $minutes 分钟' : '约 $minutes 分 $seconds 秒';
  }
  return '约 ${eta.inHours} 小时 ${eta.inMinutes % 60} 分';
}

/// 消息气泡上的时间，只到分钟。历史消息跨天时也不需要日期，按时间顺序看即可。
String formatClock(DateTime time) {
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}
