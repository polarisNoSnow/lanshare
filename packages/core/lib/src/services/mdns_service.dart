import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:platform_contracts/platform_contracts.dart';

import '../protocol/dns_codec.dart';
import '../protocol/mdns_message.dart';

/// mDNS（DNS-SD）服务发现。
///
/// 与 UDP 心跳并行工作，两路互为补充：
/// 心跳快但依赖自定义组播端口，容易被企业网策略过滤；
/// mDNS 走标准 5353 端口，系统与安全软件通常已放行。
///
/// 这里自行实现发布与浏览，不依赖第三方包——因为主流 Dart mDNS 库
/// 只提供查询，不提供服务注册，无法完成“被他人发现”这一半。
class MdnsService {
  MdnsService({
    required PeerAnnouncement self,
    this.onDebug,
    this.group = '224.0.0.251',
    this.port = 5353,
    this.queryInterval = const Duration(seconds: 5),
    this.announceInterval = const Duration(seconds: 20),
  }) : _self = self;

  /// 服务类型。改这里等于改协议，必须与三端保持一致。
  static const String serviceType = '_lanshare._tcp.local';

  final String group;
  final int port;
  final Duration queryInterval;
  final Duration announceInterval;

  /// 诊断输出。桌面端没有控制台，排查“看不到设备”时靠它定位。
  final void Function(String message)? onDebug;

  PeerAnnouncement _self;
  RawDatagramSocket? _socket;
  InternetAddress? _localAddress;
  Timer? _queryTimer;
  Timer? _announceTimer;
  final StreamController<PeerAnnouncement> _peers =
      StreamController<PeerAnnouncement>.broadcast();

  PeerAnnouncement get self => _self;

  Stream<PeerAnnouncement> get peers => _peers.stream;

  String get _service => DnsCodec.normalize(serviceType);

  /// 实例名即服务唯一标识，直接用 deviceId 保证不冲突。
  String get _instanceName => '${_self.deviceId}.$serviceType';

  /// A 记录的主机名。DNS-SD 要求 SRV 指向主机名而非裸 IP。
  String get _hostName => 'lanshare-${_self.deviceId.substring(0, min(12, _self.deviceId.length))}.local';

  Future<void> start() async {
    if (_socket != null) return;

    _localAddress = await _resolveLocalAddress();
    if (_localAddress == null) {
      onDebug?.call('MDNS no usable ipv4, channel disabled');
      return;
    }

    try {
      // 系统自带的 mDNS 响应器通常已占用 5353，必须允许重用，
      // 否则只要系统服务在跑，本通道就永远起不来。
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
      );
      _socket = socket;
      socket.multicastHops = 255;

      final multicast = InternetAddress(group);
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      var joined = 0;
      for (final interface in interfaces) {
        try {
          socket.joinMulticast(multicast, interface);
          joined++;
        } catch (error) {
          onDebug?.call('MDNS join failed iface=${interface.name}: $error');
        }
      }
      onDebug?.call('MDNS bound port=$port joined=$joined/${interfaces.length} '
          'ip=${_localAddress!.address}');

      socket.listen(_onEvent, onError: (Object error) {
        onDebug?.call('MDNS socket error: $error');
      });

      _announce();
      _query();
      _queryTimer = Timer.periodic(queryInterval, (_) => _query());
      _announceTimer = Timer.periodic(announceInterval, (_) => _announce());
    } catch (error) {
      onDebug?.call('MDNS start failed: $error');
      _socket = null;
    }
  }

  /// 改名后立即重新通告，对端下一次查询即可看到新名字。
  Future<void> announceUpdated(PeerAnnouncement next) async {
    _self = next;
    _announce();
  }

  /// 停止收发但保留 peer 流：手动刷新连接时需要重新 [start]，
  /// 若在这里关掉流，重启后就再也收不到任何设备。
  Future<void> stop() async {
    _queryTimer?.cancel();
    _announceTimer?.cancel();
    _queryTimer = null;
    _announceTimer = null;
    _socket?.close();
    _socket = null;
  }

  Future<void> dispose() async {
    await stop();
    if (!_peers.isClosed) await _peers.close();
  }

  Future<InternetAddress?> _resolveLocalAddress() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (!address.isLoopback) return address;
      }
    }
    return null;
  }

  void _onEvent(RawSocketEvent event) {
    final socket = _socket;
    if (socket == null || event != RawSocketEvent.read) return;

    while (true) {
      final datagram = socket.receive();
      if (datagram == null) return;
      _handleDatagram(datagram);
    }
  }

  void _handleDatagram(Datagram datagram) {
    try {
      final message = MdnsMessage.parse(datagram.data);
      if (message == null) return;

      if (message.isQuery) {
        // 只响应询问本服务类型的 PTR 查询，避免对无关流量做出应答。
        if (message.queriesAny(_service)) {
          // 随机延迟后应答，降低多设备同时响应造成的碰撞。
          Future<void>.delayed(
            Duration(milliseconds: 20 + Random().nextInt(120)),
            _announce,
          );
        }
        return;
      }

      _collect(message);
    } catch (error) {
      onDebug?.call('MDNS parse failed: $error');
    }
  }

  /// 从一条响应中抽取完整记录并组装设备信息。
  void _collect(MdnsMessage message) {
    final pointers = message.recordsOfType(DnsType.ptr)
        .where((record) => DnsCodec.normalize(record.name) == _service)
        .toList();

    for (final pointer in pointers) {
      final instance = DnsCodec.normalize(pointer.targetName ?? '');
      if (instance.isEmpty) continue;

      // 自己发出的通告会被自身收到，必须按 deviceId 过滤，
      // 否则设备列表里会出现一个连不上的“自己”。
      final txt = message.txtOf(instance);
      final srv = message.srvOf(instance);
      if (srv == null) continue;

      final deviceId = txt?['id'];
      if (deviceId == null || deviceId.isEmpty || deviceId == _self.deviceId) continue;

      final host = message.addressOf(DnsCodec.normalize(srv.target));
      if (host == null || host.isEmpty) continue;

      final announcement = PeerAnnouncement(
        deviceId: deviceId,
        name: txt?['name'] ?? deviceId,
        platform: _parsePlatform(txt?['pf'] ?? ''),
        port: srv.port,
        protoVersion: txt?['v'] ?? '1.0',
        host: host,
      );
      if (_peers.isClosed) return;
      _peers.add(announcement);
    }
  }

  AppPlatform _parsePlatform(String value) {
    for (final item in AppPlatform.values) {
      if (item.name == value) return item;
    }
    return AppPlatform.values.first;
  }

  void _query() {
    final socket = _socket;
    if (socket == null) return;

    final builder = BytesBuilder(copy: false);
    DnsCodec.writeUint16(builder, 0); // ID，mDNS 固定为 0
    DnsCodec.writeUint16(builder, 0); // 标准查询
    DnsCodec.writeUint16(builder, 1); // QDCOUNT
    DnsCodec.writeUint16(builder, 0);
    DnsCodec.writeUint16(builder, 0);
    DnsCodec.writeUint16(builder, 0);

    builder.add(DnsCodec.encodeName(serviceType));
    DnsCodec.writeUint16(builder, DnsType.ptr);
    DnsCodec.writeUint16(builder, 1); // IN

    _send(builder.toBytes());
  }

  void _announce() {
    final socket = _socket;
    final address = _localAddress;
    if (socket == null || address == null) return;

    final txt = DnsCodec.encodeTxt(<String, String>{
      'id': _self.deviceId,
      'name': _self.name,
      'pf': _self.platform.name,
      'v': _self.protoVersion,
    });

    final srvRdata = BytesBuilder(copy: false);
    DnsCodec.writeUint16(srvRdata, 0); // priority
    DnsCodec.writeUint16(srvRdata, 0); // weight
    DnsCodec.writeUint16(srvRdata, _self.port);
    srvRdata.add(DnsCodec.encodeName(_hostName));
    final srvBytes = srvRdata.toBytes();

    final builder = BytesBuilder(copy: false);
    DnsCodec.writeUint16(builder, 0);
    DnsCodec.writeUint16(builder, 0x8400); // 响应 + 权威
    DnsCodec.writeUint16(builder, 0); // QDCOUNT
    DnsCodec.writeUint16(builder, 1); // ANCOUNT：PTR
    DnsCodec.writeUint16(builder, 0); // NSCOUNT
    DnsCodec.writeUint16(builder, 3); // ARCOUNT：SRV + TXT + A

    _writeRecord(builder, serviceType, DnsType.ptr, DnsCodec.encodeName(_instanceName), cacheFlush: false);
    _writeRecord(builder, _instanceName, DnsType.srv, srvBytes);
    _writeRecord(builder, _instanceName, DnsType.txt, txt);
    _writeRecord(builder, _hostName, DnsType.a, Uint8List.fromList(address.rawAddress));

    _send(builder.toBytes());
  }

  void _writeRecord(
    BytesBuilder builder,
    String name,
    int type,
    Uint8List rdata, {
    bool cacheFlush = true,
  }) {
    builder.add(DnsCodec.encodeName(name));
    DnsCodec.writeUint16(builder, type);
    // 最高位是 cache-flush，PTR 不能设置，否则对端会丢掉其他实例。
    DnsCodec.writeUint16(builder, cacheFlush ? 0x8001 : 0x0001);
    DnsCodec.writeUint32(builder, 120); // TTL
    DnsCodec.writeUint16(builder, rdata.length);
    builder.add(rdata);
  }

  void _send(Uint8List payload) {
    final socket = _socket;
    if (socket == null) return;
    try {
      socket.send(payload, InternetAddress(group), port);
    } catch (error) {
      onDebug?.call('MDNS send failed: $error');
    }
  }
}