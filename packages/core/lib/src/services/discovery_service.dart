import 'dart:async';

import 'package:platform_contracts/platform_contracts.dart';

import '../domain/device.dart';
import '../domain/device_registry.dart';
import 'heartbeat_service.dart';
import 'mdns_service.dart';

/// 把 mDNS 与 UDP 心跳两路结果合并进同一张设备表。
///
/// 这里只做编排，去重、离线判定、排序都在 [DeviceRegistry] 内完成，
/// 因此三端看到的设备列表行为完全一致。
///
/// 两路通道互为补充：任一通道收到通告即可发现设备，
/// 某一路被防火墙或系统策略拦截时另一路仍然有效。
class DiscoveryService {
  DiscoveryService({
    required this.adapter,
    required this.heartbeat,
    required this.registry,
    this.mdns,
  });

  final DiscoveryAdapter adapter;
  final HeartbeatService heartbeat;
  final DeviceRegistry registry;
  final MdnsService? mdns;

  StreamSubscription<PeerAnnouncement>? _adapterSubscription;
  StreamSubscription<PeerAnnouncement>? _heartbeatSubscription;
  StreamSubscription<PeerAnnouncement>? _mdnsSubscription;
  bool _started = false;

  Stream<List<Device>> get devices => registry.devices;

  Stream<DeviceEvent> get events => registry.events;

  List<Device> get snapshot => registry.snapshot;

  Future<void> start() async {
    if (_started) return;
    _started = true;

    _adapterSubscription = adapter.browse().listen(registry.observe);
    _heartbeatSubscription = heartbeat.peers.listen(registry.observe);
    _mdnsSubscription = mdns?.peers.listen(registry.observe);

    await adapter.publish(heartbeat.self);
    await mdns?.start();
    await heartbeat.start();
  }

  /// 改名后同时更新 mDNS TXT 记录与心跳内容，对端下一次刷新即可看到新名字。
  Future<void> rename(String deviceName) async {
    final next = heartbeat.self.copyWith(name: deviceName);
    heartbeat.updateSelf(next);
    await mdns?.announceUpdated(next);
    await adapter.publish(next);
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;

    await _adapterSubscription?.cancel();
    await _heartbeatSubscription?.cancel();
    await _mdnsSubscription?.cancel();
    _adapterSubscription = null;
    _heartbeatSubscription = null;
    _mdnsSubscription = null;

    await adapter.unpublish();
    await mdns?.stop();
    await heartbeat.stop();
  }
}
