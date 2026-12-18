import 'package:crypto/crypto.dart';

/// 收集 chunked conversion 输出的单个摘要。
class DigestSink implements Sink<Digest> {
  Digest? _value;

  Digest get value {
    final digest = _value;
    if (digest == null) throw StateError('摘要尚未生成');
    return digest;
  }

  @override
  void add(Digest data) => _value = data;

  @override
  void close() {}
}
