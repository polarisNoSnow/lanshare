import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:platform_contracts/platform_contracts.dart';

import '../protocol/version.dart';

/// UDP 组播心跳。
///
/// 与 mDNS 并行工作：任一路径能发现设备即可。mDNS 被安全软件或企业网过滤时，
/// 这里仍然能维持设备在线状态。
class HeartbeatService {
  HeartbeatService({
    required PeerAnnouncement self,
    this.group = kDefaultMulticastGroup,
    this.port = kDefaultDiscoveryPort,
    this.interval = const Duration(seconds: 3),
    this.onDebug,
  }) : _self = self;

  /// 发现端口池。
  ///
  /// Windows 上多个 socket 绑定同一端口并加入同一组播组时，
  /// 组播包只会投递给**最后加入**的那个 socket，其余实例收不到对方的通告。
  /// 因此每个实例独占池内一个端口、并向池内全部端口发送，
  /// 这样同机多实例、以及一机多网卡场景都能互相发现。
  static const List<int> portPool = <int>[45872, 45873, 45874, 45875];

  final String group;
  final int port;
  final Duration interval;

  /// 发现通道的诊断输出。桌面端没有控制台，排查“看不到设备”时靠它定位。
  final void Function(String message)? onDebug;

  int _joinedInterfaces = 0;
  int _sentCount = 0;
  int _receivedCount = 0;
  int _boundPort = 0;

  int get boundPort => _boundPort;

  PeerAnnouncement _self;
  RawDatagramSocket? _socket;
  Timer? _timer;
  final StreamController<PeerAnnouncement> _peers =
      StreamController<PeerAnnouncement>.broadcast();

  PeerAnnouncement get self => _self;

  Stream<PeerAnnouncement> get peers => _peers.stream;

  Future<void> start() async {
    if (_socket != null) return;

    // 组播端口被占用时放弃心跳通道，mDNS 与直连仍然可用，
    // 不应因为发现通道失败就把整个应用卡死在启动阶段。
    try {
      final candidates = <int>[port, ...portPool.where((item) => item != port)];
      RawDatagramSocket? socket;
      for (final candidate in candidates) {
        try {
          // reuseAddress 必须为 false，否则两个实例会“都在”同一端口
          // 而只有最后一个能收到组播。
          socket = await RawDatagramSocket.bind(
            InternetAddress.anyIPv4,
            candidate,
            reuseAddress: false,
          );
          _boundPort = candidate;
          break;
        } on SocketException {
          continue;
        }
      }
      if (socket == null) {
        onDebug?.call('HEARTBEAT no free port in pool $candidates');
        return;
      }

      _socket = socket;
      socket.broadcastEnabled = true;
      onDebug?.call('HEARTBEAT bound port=$_boundPort');

      final multicast = InternetAddress(group);
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final interface in interfaces) {
        try {
          socket.joinMulticast(multicast, interface);
          _joinedInterfaces++;
          onDebug?.call('HEARTBEAT join ok iface=${interface.name} '
              '${interface.addresses.map((a) => a.address).join(",")}');
        } catch (error) {
          onDebug?.call('HEARTBEAT join failed iface=${interface.name}: $error');
        }
      }
      onDebug?.call('HEARTBEAT joined=$_joinedInterfaces/${interfaces.length}');

      socket.listen(_onEvent, onError: (Object error) {
        onDebug?.call('HEARTBEAT socket error: $error');
      });
      _broadcast();
      _timer = Timer.periodic(interval, (_) => _broadcast());
    } catch (error) {
      onDebug?.call('HEARTBEAT start failed: $error');
      _socket = null;
    }
  }

  void updateSelf(PeerAnnouncement next) {
    _self = next;
    _broadcast();
  }

  void _onEvent(RawSocketEvent event) {
    final socket = _socket;
    if (socket == null || event != RawSocketEvent.read) return;

    // 一次 read 事件可能对应多个排队的数据报，必须取到 null 为止，
    // 否则剩下的包不会再触发新事件，表现就是“设备时有时无”。
    while (true) {
      final datagram = socket.receive();
      if (datagram == null) return;
      _handleDatagram(datagram);
    }
  }

  void _handleDatagram(Datagram datagram) {
    _receivedCount++;
    try {
      final decoded = jsonDecode(utf8.decode(datagram.data, allowMalformed: true));
      if (decoded is! Map<String, Object?>) return;
      final deviceId = decoded['id'] as String?;
      if (deviceId == null || deviceId.isEmpty) return;
      if (deviceId == _self.deviceId) {
        onDebug?.call('HEARTBEAT self packet from ${datagram.address.address}');
        return;
      }
      if (_receivedCount <= 5) {
        onDebug?.call('HEARTBEAT peer packet id=$deviceId '
            'from=${datagram.address.address}:${datagram.port}');
      }

      final peer = PeerAnnouncement(
        deviceId: deviceId,
        name: decoded['name'] as String? ?? '未知设备',
        platform: AppPlatform.fromWire(decoded['platform'] as String?),
        port: (decoded['port'] as num?)?.toInt() ?? 0,
        protoVersion: decoded['ver'] as String? ?? kProtocolVersion,
        host: datagram.address.address,
      );
      if (!_peers.isClosed) _peers.add(peer);
    } catch (_) {
      // 同网段的杂包直接丢弃，不应打断发现流程。
    }
  }

  void _broadcast() {
    final socket = _socket;
    if (socket == null) return;
    final payload = utf8.encode(jsonEncode({
      'id': _self.deviceId,
      'name': _self.name,
      'platform': _self.platform.wireName,
      'port': _self.port,
      'ver': _self.protoVersion,
    }));
    try {
      // 向池内每个端口各发一份，保证独占不同端口的实例都能收到。
      final targetPorts = <int>{_boundPort == 0 ? port : _boundPort, ...portPool};
      final address = InternetAddress(group);
      for (final target in targetPorts) {
        socket.send(payload, address, target);
      }
      _sentCount++;
      if (_sentCount == 1) {
        onDebug?.call('HEARTBEAT first send -> $group ports=$targetPorts');
      }
    } catch (error) {
      onDebug?.call('HEARTBEAT send failed: $error');
    }
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    _socket?.close();
    _socket = null;
  }

  Future<void> dispose() async {
    await stop();
    if (!_peers.isClosed) await _peers.close();
  }
}
