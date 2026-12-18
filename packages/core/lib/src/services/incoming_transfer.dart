import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:platform_contracts/platform_contracts.dart';

import '../domain/transfer_error.dart';
import '../domain/transfer_session.dart';
import '../protocol/frame.dart';
import '../protocol/messages.dart';
import '../util/digest_sink.dart';
import 'outgoing_transfer.dart';
import 'peer_connection.dart';
import 'speed_meter.dart';

/// 接收端写入流程：逐块落盘 + 回 ACK + 结束时校验摘要。
///
/// 只有落盘成功才回 ACK，因此 ACK 偏移就是“已安全写入”的水位线，
/// 断点续传可直接以它为起点。
class IncomingTransfer {
  IncomingTransfer({
    required this.connection,
    required this.session,
    required this.sink,
    required this.onProgress,
  });

  final PeerConnection connection;
  final TransferSession session;
  final WriteSink sink;
  final ProgressCallback onProgress;

  final DigestSink _digestSink = DigestSink();
  final SpeedMeter _meter = SpeedMeter();
  ByteConversionSink? _hasher;
  int _received = 0;

  ByteConversionSink get _hashSink =>
      _hasher ??= sha256.startChunkedConversion(_digestSink);

  Future<void> onData(Frame frame) async {
    try {
      await sink.write(frame.payload);
    } catch (error) {
      throw mapToTransferError(error);
    }

    _hashSink.add(frame.payload);
    _received += frame.payload.length;
    _meter.sample(_received, DateTime.now());

    connection.send(Frame.json(
      FrameType.ack,
      session.sessionId,
      AckMessage(bytes: _received).toJson(),
    ));
    onProgress(
      _received,
      _meter.bytesPerSecond,
      _meter.etaFor(session.totalBytes - _received),
    );
  }

  Future<void> finish(CompleteMessage message) async {
    if (_received > 0) _hashSink.close();
    try {
      await sink.flush();
      await sink.close();
    } catch (error) {
      throw mapToTransferError(error);
    }

    final actual = _received == 0
        ? sha256.convert(const <int>[]).toString()
        : _digestSink.value.toString();
    if (message.sha256.isNotEmpty && message.sha256 != actual) {
      await deletePartial();
      throw const TransferError(TransferErrorCode.hashMismatch);
    }

    connection.send(Frame.json(
      FrameType.result,
      session.sessionId,
      const ResultMessage(ok: true).toJson(),
    ));
  }

  Future<void> fail(TransferError error) async {
    await deletePartial();
    connection.send(Frame.json(
      FrameType.result,
      session.sessionId,
      ResultMessage(
        ok: false,
        errorCode: error.code.wireCode,
        detail: error.detail,
      ).toJson(),
    ));
  }

  Future<void> deletePartial() async {
    try {
      await sink.delete();
    } catch (_) {
      // 半成品清理失败不能掩盖原始错误。
    }
  }
}
