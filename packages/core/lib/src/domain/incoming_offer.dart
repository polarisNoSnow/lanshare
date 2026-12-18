import 'file_entry.dart';

/// 待用户确认的入站请求。展示要素齐全：谁发、发什么、多大。
class IncomingOffer {
  const IncomingOffer({
    required this.sessionId,
    required this.peerDeviceId,
    required this.peerName,
    required this.file,
    required this.receivedAt,
  });

  final String sessionId;
  final String peerDeviceId;
  final String peerName;
  final FileEntry file;
  final DateTime receivedAt;
}
