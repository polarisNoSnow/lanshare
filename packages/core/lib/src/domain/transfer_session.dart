import 'transfer_error.dart';
import 'transfer_state_machine.dart';

enum TransferDirection { send, receive }

/// 一次传输会话的不可变快照。UI 只消费快照，不持有可变状态。
class TransferSession {
  const TransferSession({
    required this.sessionId,
    required this.direction,
    required this.peerDeviceId,
    required this.peerName,
    required this.fileName,
    required this.totalBytes,
    this.transferredBytes = 0,
    this.state = TransferState.idle,
    this.error,
    this.bytesPerSecond = 0,
    this.eta,
  });

  final String sessionId;
  final TransferDirection direction;
  final String peerDeviceId;
  final String peerName;
  final String fileName;
  final int totalBytes;
  final int transferredBytes;
  final TransferState state;
  final TransferError? error;

  /// 最近 3 秒滑动窗口均值，单位字节/秒。
  final double bytesPerSecond;

  /// 剩余时间；速度未知时为 null，避免 UI 出现抖动数字。
  final Duration? eta;

  double get progress =>
      totalBytes <= 0 ? 0 : (transferredBytes / totalBytes).clamp(0.0, 1.0).toDouble();

  bool get isActive =>
      state == TransferState.offering ||
      state == TransferState.waitingAccept ||
      state == TransferState.transferring ||
      state == TransferState.paused ||
      state == TransferState.verifying;

  TransferSession copyWith({
    int? transferredBytes,
    TransferState? state,
    TransferError? error,
    double? bytesPerSecond,
    Duration? eta,
  }) =>
      TransferSession(
        sessionId: sessionId,
        direction: direction,
        peerDeviceId: peerDeviceId,
        peerName: peerName,
        fileName: fileName,
        totalBytes: totalBytes,
        transferredBytes: transferredBytes ?? this.transferredBytes,
        state: state ?? this.state,
        error: error ?? this.error,
        bytesPerSecond: bytesPerSecond ?? this.bytesPerSecond,
        eta: eta ?? this.eta,
      );
}
