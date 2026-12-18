class _Sample {
  const _Sample(this.at, this.bytes);

  final DateTime at;
  final int bytes;
}

/// 滑动窗口测速。用 3 秒均值而不是瞬时值，UI 上的速度与剩余时间才不会抖动。
class SpeedMeter {
  SpeedMeter({this.window = const Duration(seconds: 3)});

  final Duration window;
  final List<_Sample> _samples = <_Sample>[];

  void sample(int totalBytes, DateTime at) {
    _samples.add(_Sample(at, totalBytes));
    final cutoff = at.subtract(window);
    while (_samples.length > 2 && _samples.first.at.isBefore(cutoff)) {
      _samples.removeAt(0);
    }
  }

  double get bytesPerSecond {
    if (_samples.length < 2) return 0;
    final first = _samples.first;
    final last = _samples.last;
    final seconds = last.at.difference(first.at).inMilliseconds / 1000.0;
    if (seconds <= 0) return 0;
    final delta = last.bytes - first.bytes;
    if (delta <= 0) return 0;
    return delta / seconds;
  }

  /// 速度未知时返回 null，让 UI 显示“计算中”而不是乱跳的数字。
  Duration? etaFor(int remainingBytes) {
    final speed = bytesPerSecond;
    if (speed <= 0 || remainingBytes <= 0) return null;
    return Duration(milliseconds: (remainingBytes / speed * 1000).round());
  }
}
