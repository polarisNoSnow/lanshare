import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../domain/file_entry.dart';
import '../domain/transfer_error.dart';
import '../domain/transfer_session.dart';
import '../protocol/frame.dart';
import '../protocol/messages.dart';
import '../util/digest_sink.dart';
import 'peer_connection.dart';
import 'speed_meter.dart';

typedef ProgressCallback = void Function(
  int transferredBytes,
  double bytesPerSecond,
  Duration? eta,
);

/// 发送端一次传输：OFFER → 等确认 → 分块发送 → COMPLETE → 等回执。
///
/// 窗口控制：未确认字节数达到 [windowBytes] 时阻塞，由接收端 ACK 唤醒。
/// 接收端磁盘慢于网络时会自然限速，而不是把数据堆在内存里。
class OutgoingTransfer {
  OutgoingTransfer({
    required this.connection,
    required this.session,
    required this.filePath,
    required this.onProgress,
    required this.onAccepted,
    this.chunkSize = 512 * 1024,
    this.windowBytes = 4 * 1024 * 1024,
    this.timeout = const Duration(seconds: 30),
  }) {
    _offerResponse.future.ignore();
    _result.future.ignore();
    _cancel.future.ignore();
  }

  final PeerConnection connection;
  final TransferSession session;
  final String filePath;
  final ProgressCallback onProgress;
  final void Function() onAccepted;
  final int chunkSize;
  final int windowBytes;
  final Duration timeout;

  final Completer<OfferResponseMessage> _offerResponse = Completer<OfferResponseMessage>();
  final Completer<ResultMessage> _result = Completer<ResultMessage>();
  final Completer<void> _cancel = Completer<void>();
  final DigestSink _digestSink = DigestSink();

  StreamSubscription<Frame>? _subscription;
  Completer<void>? _ackSignal;
  int _ackedBytes = 0;

  bool get _cancelled => _cancel.isCompleted;

  Future<void> run() async {
    _subscription = connection.frames.listen(_onFrame, onError: _fail, onDone: _onDone);

    connection.send(Frame.json(
      FrameType.offer,
      session.sessionId,
      OfferMessage(
        file: FileEntry(name: session.fileName, sizeBytes: session.totalBytes),
      ).toJson(),
    ));

    final response = await _offerResponse.future.timeout(timeout);
    if (!response.accepted) {
      throw TransferError.fromCode(
        response.errorCode ?? TransferErrorCode.userRejected.wireCode,
      );
    }
    onAccepted();

    final handle = await File(filePath).open();
    final meter = SpeedMeter();
    var sentBytes = 0;
    try {
      final hasher = sha256.startChunkedConversion(_digestSink);
      while (true) {
        if (_cancelled) throw const TransferError(TransferErrorCode.cancelled);
        final chunk = await handle.read(chunkSize);
        if (chunk.isEmpty) break;
        await _awaitWindow(sentBytes);
        connection.send(Frame(
          type: FrameType.data,
          sessionId: session.sessionId,
          payload: chunk,
        ));
        hasher.add(chunk);
        sentBytes += chunk.length;
        meter.sample(sentBytes, DateTime.now());
        onProgress(
          sentBytes,
          meter.bytesPerSecond,
          meter.etaFor(session.totalBytes - sentBytes),
        );
      }
      hasher.close();
    } finally {
      await handle.close();
    }

    final digest = sentBytes == 0
        ? sha256.convert(const <int>[]).toString()
        : _digestSink.value.toString();

    connection.send(Frame.json(
      FrameType.complete,
      session.sessionId,
      CompleteMessage(sha256: digest, sizeBytes: sentBytes).toJson(),
    ));

    final result = await _result.future.timeout(timeout);
    if (!result.ok) {
      throw TransferError(
        TransferErrorCode.fromWire(result.errorCode),
        detail: result.detail,
      );
    }
  }

  void cancel() {
    if (!_cancel.isCompleted) _cancel.complete();
    connection.send(Frame(type: FrameType.cancel, sessionId: session.sessionId));
    _wakeAck();
  }

  /// 未确认字节数达到窗口上限时等待 ACK。Dart 单 isolate 下，
  /// 条件判断与 Completer 赋值之间没有 await，不会漏掉 ACK 唤醒。
  Future<void> _awaitWindow(int sentBytes) async {
    while (sentBytes - _ackedBytes >= windowBytes) {
      if (_cancelled) throw const TransferError(TransferErrorCode.cancelled);
      final signal = _ackSignal ??= Completer<void>();
      await signal.future.timeout(timeout);
    }
  }

  void _onFrame(Frame frame) {
    switch (frame.type) {
      case FrameType.offerResponse:
        if (!_offerResponse.isCompleted) {
          _offerResponse.complete(OfferResponseMessage.fromJson(frame.jsonBody));
        }
        break;
      case FrameType.ack:
        _ackedBytes = AckMessage.fromJson(frame.jsonBody).bytes;
        _wakeAck();
        break;
      case FrameType.result:
        if (!_result.isCompleted) {
          _result.complete(ResultMessage.fromJson(frame.jsonBody));
        }
        break;
      case FrameType.cancel:
        if (!_cancel.isCompleted) _cancel.complete();
        _wakeAck();
        break;
      default:
        break;
    }
  }

  void _wakeAck() {
    final signal = _ackSignal;
    _ackSignal = null;
    if (signal != null && !signal.isCompleted) signal.complete();
  }

  void _fail(Object error) {
    if (!_offerResponse.isCompleted) _offerResponse.completeError(error);
    if (!_result.isCompleted) _result.completeError(error);
    if (!_cancel.isCompleted) _cancel.complete();
    final signal = _ackSignal;
    _ackSignal = null;
    if (signal != null && !signal.isCompleted) signal.completeError(error);
  }

  void _onDone() => _fail(const TransferError(TransferErrorCode.networkInterrupted));

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }
}
