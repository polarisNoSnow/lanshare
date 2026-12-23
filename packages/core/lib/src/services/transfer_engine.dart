import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:platform_contracts/platform_contracts.dart';

import '../domain/chat_message.dart';
import '../domain/device.dart';
import '../domain/incoming_offer.dart';
import '../domain/transfer_error.dart';
import '../domain/transfer_session.dart';
import '../domain/transfer_state_machine.dart';
import '../protocol/frame.dart';
import '../protocol/messages.dart';
import '../protocol/version.dart';
import '../util/paths.dart';
import 'incoming_transfer.dart';
import 'outgoing_transfer.dart';
import 'peer_connection.dart';

/// 传输引擎：负责建立连接、驱动会话状态机、编排发送与接收。
///
/// 平台差异全部落在 [StorageAdapter] 之后，本类不出现任何平台分支；
/// 会话状态只经由 [TransferStateMachine] 迁移，UI 侧无法伪造状态。
class TransferEngine {
  TransferEngine({
    required this.identity,
    required this.storage,
    this.controlPort = kDefaultControlPort,
    this.handshakeTimeout = const Duration(seconds: 5),
  });

  final DeviceIdentity identity;
  final StorageAdapter storage;
  final int controlPort;
  final Duration handshakeTimeout;

  /// 用户自定义的接收目录。为 null 时使用平台默认目录。
  /// 由上层在启动时从配置读取并写入，引擎本身不关心配置存在哪里。
  String? saveDirectoryOverride;

  ServerSocket? _server;
  final StreamController<TransferSession> _sessionUpdates =
      StreamController<TransferSession>.broadcast();
  final StreamController<IncomingOffer> _offers =
      StreamController<IncomingOffer>.broadcast();
  final StreamController<ChatMessage> _incomingChats =
      StreamController<ChatMessage>.broadcast();
  final Map<String, TransferSession> _sessions = <String, TransferSession>{};
  final Map<String, TransferStateMachine> _machines = <String, TransferStateMachine>{};
  final Map<String, _ReceivingSession> _receiving = <String, _ReceivingSession>{};
  final Map<String, OutgoingTransfer> _outgoing = <String, OutgoingTransfer>{};

  int get port => _server?.port ?? controlPort;

  Stream<TransferSession> get sessionUpdates => _sessionUpdates.stream;

  /// 待用户确认的入站请求流。
  Stream<IncomingOffer> get incomingOffers => _offers.stream;

  /// 收到的文本/文件消息。聊天与文件传输共用控制端口，不额外占端口。
  Stream<ChatMessage> get incomingChats => _incomingChats.stream;

  List<TransferSession> get sessions => List<TransferSession>.unmodifiable(_sessions.values);

  Future<void> start() async {
    if (_server != null) return;
    _server = await _bindControlSocket();
    _server!.listen(_handleSocket, onError: (Object _) {});
  }

  /// 端口被占用时顺延，最多尝试 10 个。
  /// 同机多实例联调、以及与其他程序抢端口都靠这一步，实际端口通过 [port] 通告。
  Future<ServerSocket> _bindControlSocket() async {
    Object? lastError;
    for (var offset = 0; offset < 10; offset++) {
      try {
        return await ServerSocket.bind(InternetAddress.anyIPv4, controlPort + offset);
      } on SocketException catch (error) {
        lastError = error;
      }
    }
    throw lastError ?? const SocketException('无法绑定控制端口');
  }

  Future<void> stop() async {
    await _server?.close();
    _server = null;
    final pending = _receiving.values.toList();
    _receiving.clear();
    for (final item in pending) {
      await item.connection.close();
    }
  }

  Future<void> dispose() async {
    await stop();
    if (!_sessionUpdates.isClosed) await _sessionUpdates.close();
    if (!_offers.isClosed) await _offers.close();
    if (!_incomingChats.isClosed) await _incomingChats.close();
  }

  /// 发送端发起传输。失败不抛异常，而是返回带错误码的终态会话，UI 直接展示原因。
  Future<TransferSession> sendFile({required Device target, required String filePath}) async {
    final file = File(filePath);
    final size = await file.length();
    final sessionId = _newSessionId();
    final segments = file.uri.pathSegments;

    _machines[sessionId] = TransferStateMachine();
    _sessions[sessionId] = TransferSession(
      sessionId: sessionId,
      direction: TransferDirection.send,
      peerDeviceId: target.deviceId,
      peerName: target.name,
      fileName: segments.isEmpty ? file.path : segments.last,
      totalBytes: size,
    );
    _advance(sessionId, TransferEvent.offer);

    PeerConnection? connection;
    try {
      final socket = await Socket.connect(target.host, target.port, timeout: handshakeTimeout);
      connection = PeerConnection(socket);

      connection.send(Frame.json(
        FrameType.hello,
        sessionId,
        HelloMessage(
          deviceId: identity.deviceId,
          name: identity.deviceName,
          platform: identity.platform,
          protoVersion: kProtocolVersion,
        ).toJson(),
      ));

      final helloAck = await connection.frames
          .firstWhere((frame) => frame.type == FrameType.helloAck)
          .timeout(handshakeTimeout);
      if (helloAck.jsonBody['ok'] != true) {
        throw const TransferError(TransferErrorCode.protocolMismatch);
      }

      _advance(sessionId, TransferEvent.offerDelivered);

      final transfer = OutgoingTransfer(
        connection: connection,
        session: _sessions[sessionId]!,
        filePath: filePath,
        onAccepted: () => _advance(sessionId, TransferEvent.accept),
        onProgress: (transferred, bytesPerSecond, eta) =>
            _updateProgress(sessionId, transferred, bytesPerSecond, eta),
      );
      _outgoing[sessionId] = transfer;

      await transfer.run();

      _advance(sessionId, TransferEvent.finish);
      _advance(sessionId, TransferEvent.verifyPassed);
    } catch (error) {
      _fail(sessionId, mapToTransferError(error));
    } finally {
      _outgoing.remove(sessionId)?.dispose();
      connection?.dispose();
    }
    return _sessions[sessionId]!;
  }

  /// 发送一条文本消息。
  ///
  /// 复用文件传输的控制端口与握手流程：连上 → hello → chat → 等 chatAck → 关闭。
  /// 用短连接而不是长连接，是为了让移动端进后台后没有"需要恢复的连接"这个状态，
  /// 失败直接落到消息状态上，用户点重试即可。
  Future<ChatSendResult> sendChat({
    required Device target,
    required ChatMessage message,
  }) async {
    PeerConnection? connection;
    try {
      final socket = await Socket.connect(target.host, target.port, timeout: handshakeTimeout);
      connection = PeerConnection(socket);

      // 直接用消息 id 当会话标识：重试时同一个 id 仍能对上，
      // 也方便日志里把一条消息的两次尝试串起来。
      connection.send(Frame.json(
        FrameType.hello,
        message.id,
        HelloMessage(
          deviceId: identity.deviceId,
          name: identity.deviceName,
          platform: identity.platform,
          protoVersion: kProtocolVersion,
        ).toJson(),
      ));

      final helloAck = await connection.frames
          .firstWhere((frame) => frame.type == FrameType.helloAck)
          .timeout(handshakeTimeout);
      if (helloAck.jsonBody['ok'] != true) {
        throw const TransferError(TransferErrorCode.protocolMismatch);
      }

      connection.send(Frame.json(FrameType.chat, message.id, message.toWireJson()));
      final ack = await connection.frames
          .firstWhere((frame) => frame.type == FrameType.chatAck)
          .timeout(handshakeTimeout);
      if (ack.jsonBody['id'] != message.id) {
        throw const TransferError(TransferErrorCode.timeout);
      }
      return const ChatSendResult.ok();
    } catch (error) {
      return ChatSendResult.failed(mapToTransferError(error));
    } finally {
      connection?.dispose();
    }
  }

  /// 用户对入站请求作出选择。空间不足、路径不可写等失败原因会回传给发送端。
  Future<void> respondToOffer(String sessionId, {required bool accept}) async {
    final receiving = _receiving[sessionId];
    if (receiving == null) return;

    if (!accept) {
      receiving.connection.send(Frame.json(
        FrameType.offerResponse,
        sessionId,
        const OfferResponseMessage(accepted: false).toJson(),
      ));
      _advance(sessionId, TransferEvent.reject);
      _receiving.remove(sessionId);
      await receiving.connection.close();
      return;
    }

    try {
      final directory = saveDirectoryOverride ?? await storage.defaultSaveDirectory();
      final free = await storage.freeBytes(directory);
      if (free < receiving.offer.file.sizeBytes) {
        throw const TransferError(TransferErrorCode.diskFull);
      }

      final safeName = sanitizeFileName(receiving.offer.file.name);
      final targetPath = await uniqueFilePath(
        directory: directory,
        fileName: safeName,
        exists: storage.exists,
      );
      final sink = await storage.openSink(targetPath);

      receiving.transfer = IncomingTransfer(
        connection: receiving.connection,
        session: receiving.session,
        sink: sink,
        onProgress: (transferred, bytesPerSecond, eta) =>
            _updateProgress(sessionId, transferred, bytesPerSecond, eta),
      );

      _advance(sessionId, TransferEvent.accept);
      receiving.connection.send(Frame.json(
        FrameType.offerResponse,
        sessionId,
        const OfferResponseMessage(accepted: true).toJson(),
      ));
    } catch (error) {
      final mapped = mapToTransferError(error);
      receiving.connection.send(Frame.json(
        FrameType.offerResponse,
        sessionId,
        OfferResponseMessage(accepted: false, errorCode: mapped.code.wireCode).toJson(),
      ));
      _fail(sessionId, mapped);
      _receiving.remove(sessionId);
      await receiving.connection.close();
    }
  }

  /// 取消会话：对端会收到 CANCEL 并删除半成品。
  Future<void> cancel(String sessionId) async {
    _outgoing.remove(sessionId)?.cancel();

    final receiving = _receiving.remove(sessionId);
    if (receiving != null) {
      receiving.connection.send(Frame(type: FrameType.cancel, sessionId: sessionId));
      await receiving.transfer?.deletePartial();
      await receiving.connection.close();
    }
    _cancelSession(sessionId);
  }

  Future<void> _handleSocket(Socket socket) async {
    final connection = PeerConnection(socket);
    var peerId = '';
    var peerName = socket.remoteAddress.address;

    try {
      await for (final frame in connection.frames) {
        switch (frame.type) {
          case FrameType.hello: {
            final hello = HelloMessage.fromJson(frame.jsonBody);
            peerId = hello.deviceId;
            peerName = hello.name;
            final compatible = isCompatibleVersion(hello.protoVersion);
            connection.send(Frame.json(FrameType.helloAck, frame.sessionId, {
              'ok': compatible,
              'ver': kProtocolVersion,
              'device_id': identity.deviceId,
              'name': identity.deviceName,
            }));
            if (!compatible) {
              await connection.close();
              return;
            }
            break;
          }

          case FrameType.offer: {
            if (peerId.isEmpty) {
              await connection.close();
              return;
            }
            final offer = OfferMessage.fromJson(frame.jsonBody);
            final machine = TransferStateMachine();
            machine.apply(TransferEvent.offer);
            final state = machine.apply(TransferEvent.offerDelivered);

            final session = TransferSession(
              sessionId: frame.sessionId,
              direction: TransferDirection.receive,
              peerDeviceId: peerId,
              peerName: peerName,
              fileName: offer.file.name,
              totalBytes: offer.file.sizeBytes,
              state: state,
            );
            final incoming = IncomingOffer(
              sessionId: frame.sessionId,
              peerDeviceId: peerId,
              peerName: peerName,
              file: offer.file,
              receivedAt: DateTime.now(),
            );

            _machines[frame.sessionId] = machine;
            _sessions[frame.sessionId] = session;
            _receiving[frame.sessionId] =
                _ReceivingSession(connection: connection, offer: incoming, session: session);
            _emit(session);
            if (!_offers.isClosed) _offers.add(incoming);
            break;
          }

          case FrameType.data: {
            final receiving = _receiving[frame.sessionId];
            final transfer = receiving?.transfer;
            if (receiving == null || transfer == null) break;
            try {
              await transfer.onData(frame);
            } catch (error) {
              await _abortReceiving(receiving, mapToTransferError(error));
            }
            break;
          }

          case FrameType.complete: {
            final receiving = _receiving[frame.sessionId];
            final transfer = receiving?.transfer;
            if (receiving == null || transfer == null) break;
            _advance(frame.sessionId, TransferEvent.finish);
            try {
              await transfer.finish(CompleteMessage.fromJson(frame.jsonBody));
              _advance(frame.sessionId, TransferEvent.verifyPassed);
            } catch (error) {
              await _abortReceiving(receiving, mapToTransferError(error));
            } finally {
              _receiving.remove(frame.sessionId);
              await connection.close();
            }
            break;
          }

          case FrameType.cancel: {
            final receiving = _receiving.remove(frame.sessionId);
            if (receiving == null) break;
            await receiving.transfer?.deletePartial();
            _cancelSession(frame.sessionId);
            break;
          }

          case FrameType.chat: {
            if (peerId.isEmpty) {
              await connection.close();
              return;
            }
            final message = ChatMessage.fromWireJson(
              frame.jsonBody,
              peerDeviceId: peerId,
              fallbackPeerName: peerName,
            );
            if (message.id.isEmpty) break;

            // 先回执再上抛：回执表示本进程确实收下了这条消息。
            // 落盘由上层异步完成，不让磁盘 IO 拖慢确认，
            // 因此"已送达"语义是"对方进程收到"，不是"对方已读"。
            connection.send(Frame.json(
              FrameType.chatAck,
              frame.sessionId,
              <String, Object?>{'id': message.id},
            ));
            if (!_incomingChats.isClosed) _incomingChats.add(message);
            break;
          }

          case FrameType.chatAck: {
            // 发送端在 sendChat 内部直接消费该帧，走不到这里。
            break;
          }

          default:
            break;
        }
      }
    } catch (_) {
      // 连接级异常在下方 finally 中按会话回落为网络中断。
    } finally {
      final owned = _receiving.values
          .where((item) => item.connection == connection)
          .toList();
      for (final receiving in owned) {
        _receiving.remove(receiving.session.sessionId);
        await receiving.transfer?.deletePartial();
        final current = _sessions[receiving.session.sessionId];
        if (current != null && current.isActive) {
          _fail(receiving.session.sessionId,
              const TransferError(TransferErrorCode.networkInterrupted));
        }
      }
      connection.dispose();
    }
  }

  Future<void> _abortReceiving(_ReceivingSession receiving, TransferError error) async {
    await receiving.transfer?.fail(error);
    _fail(receiving.session.sessionId, error);
    _receiving.remove(receiving.session.sessionId);
    await receiving.connection.close();
  }

  void _advance(String sessionId, TransferEvent event) {
    final machine = _machines[sessionId];
    final current = _sessions[sessionId];
    if (machine == null || current == null) return;
    // 网络回调可能晚于终态到达，非法迁移直接忽略而不是抛出打断事件循环。
    if (!machine.canApply(event)) return;
    final next = current.copyWith(state: machine.apply(event));
    _sessions[sessionId] = next;
    _emit(next);
  }

  void _fail(String sessionId, TransferError error) {
    final current = _sessions[sessionId];
    if (current == null) return;
    final machine = _machines[sessionId];

    var state = TransferState.failed;
    if (machine != null) {
      if (error.code == TransferErrorCode.cancelled &&
          machine.canApply(TransferEvent.cancel)) {
        state = machine.apply(TransferEvent.cancel);
      } else if (machine.canApply(TransferEvent.fail)) {
        state = machine.apply(TransferEvent.fail);
      }
    }

    final next = current.copyWith(state: state, error: error);
    _sessions[sessionId] = next;
    _emit(next);
  }

  void _cancelSession(String sessionId) {
    final current = _sessions[sessionId];
    if (current == null) return;
    final machine = _machines[sessionId];

    var state = TransferState.cancelled;
    if (machine != null && machine.canApply(TransferEvent.cancel)) {
      state = machine.apply(TransferEvent.cancel);
    }

    final next = current.copyWith(
      state: state,
      error: const TransferError(TransferErrorCode.cancelled),
    );
    _sessions[sessionId] = next;
    _emit(next);
  }

  void _updateProgress(
    String sessionId,
    int transferredBytes,
    double bytesPerSecond,
    Duration? eta,
  ) {
    final current = _sessions[sessionId];
    if (current == null) return;
    final next = current.copyWith(
      transferredBytes: transferredBytes,
      bytesPerSecond: bytesPerSecond,
      eta: eta,
    );
    _sessions[sessionId] = next;
    _emit(next);
  }

  void _emit(TransferSession session) {
    if (!_sessionUpdates.isClosed) _sessionUpdates.add(session);
  }

  String _newSessionId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }
}

class _ReceivingSession {
  _ReceivingSession({
    required this.connection,
    required this.offer,
    required this.session,
  });

  final PeerConnection connection;
  final IncomingOffer offer;
  final TransferSession session;
  IncomingTransfer? transfer;
}
