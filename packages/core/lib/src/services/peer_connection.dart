import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../protocol/frame.dart';
import '../protocol/frame_codec.dart';

/// Socket 与帧解码器之间的薄封装，把字节流还原成 [Frame]。
class PeerConnection {
  PeerConnection(this.socket) {
    _subscription = socket.listen(_onData, onError: _onError, onDone: _onDone);
  }

  final Socket socket;
  final FrameDecoder _decoder = FrameDecoder();
  final StreamController<Frame> _frames = StreamController<Frame>.broadcast();
  final Completer<void> _closed = Completer<void>();
  late final StreamSubscription<Uint8List> _subscription;
  bool _disposed = false;

  Stream<Frame> get frames => _frames.stream;

  Future<void> get closed => _closed.future;

  String get remoteAddress => socket.remoteAddress.address;

  int get remotePort => socket.remotePort;

  void _onData(Uint8List data) {
    if (_frames.isClosed) return;
    try {
      for (final frame in _decoder.add(data)) {
        _frames.add(frame);
      }
    } on ProtocolException catch (error) {
      _frames.addError(error);
    }
  }

  void _onError(Object error) {
    if (!_frames.isClosed) _frames.addError(error);
  }

  void _onDone() {
    if (!_frames.isClosed) _frames.close();
    if (!_closed.isCompleted) _closed.complete();
  }

  void send(Frame frame) {
    if (_disposed) return;
    socket.add(FrameCodec.encode(frame));
  }

  Future<void> close() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await socket.flush();
    } catch (_) {
      // 对端已断开时 flush 会抛错，此处无需上抛。
    }
    try {
      await socket.close();
    } catch (_) {
      // 同上。
    }
  }

  void dispose() {
    if (_disposed) {
      _onDone();
      return;
    }
    _disposed = true;
    _subscription.cancel();
    socket.destroy();
    _onDone();
  }
}
