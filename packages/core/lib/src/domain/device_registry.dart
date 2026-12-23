import 'dart:async';

import 'package:platform_contracts/platform_contracts.dart';

import 'device.dart';

/// 局域网设备表。
///
/// 以 deviceId 为主键合并 mDNS 与 UDP 心跳结果：同一设备 IP 变化时只更新
/// endpoint，不会产生“离线又上线”的抖动；超过 [offlineTimeout] 未收到心跳即移除。
class DeviceRegistry {
  DeviceRegistry({
    this.offlineTimeout = const Duration(seconds: 9),
    Duration sweepInterval = const Duration(seconds: 1),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _sweeper = Timer.periodic(sweepInterval, (_) => _sweep());
  }

  final Duration offlineTimeout;
  final DateTime Function() _clock;
  final Map<String, Device> _devices = <String, Device>{};
  final StreamController<List<Device>> _listController =
      StreamController<List<Device>>.broadcast();
  final StreamController<DeviceEvent> _eventController =
      StreamController<DeviceEvent>.broadcast();
  late final Timer _sweeper;
  String _lastSignature = '';

  Stream<List<Device>> get devices => _listController.stream;

  Stream<DeviceEvent> get events => _eventController.stream;

  List<Device> get snapshot {
    final list = _devices.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return List<Device>.unmodifiable(list);
  }

  /// 合并一条通告。[host] 为空时使用通告自带的地址（UDP 场景由调用方回填）。
  void observe(PeerAnnouncement peer, {String? host}) {
    final address = host ?? peer.host;
    if (address == null || address.isEmpty || peer.port <= 0) return;

    final existing = _devices[peer.deviceId];
    final device = Device(
      deviceId: peer.deviceId,
      name: peer.name,
      platform: peer.platform,
      host: address,
      port: peer.port,
      protoVersion: peer.protoVersion,
      lastSeen: _clock(),
    );

    if (existing == null) {
      _devices[peer.deviceId] = device;
      _emitEvent(DeviceEvent(DeviceEventType.joined, device));
    } else {
      final changed = existing.name != device.name ||
          existing.host != device.host ||
          existing.port != device.port;
      _devices[peer.deviceId] = device;
      if (changed) _emitEvent(DeviceEvent(DeviceEventType.updated, device));
    }
    _emitList();
  }

  void forget(String deviceId) {
    final removed = _devices.remove(deviceId);
    if (removed == null) return;
    _emitEvent(DeviceEvent(DeviceEventType.left, removed));
    _emitList();
  }

  /// 清空设备表。手动刷新连接后调用，避免残留带旧端口或旧地址的条目——
  /// 那些条目在刷新后是连不上的，留着只会让用户点了发送就失败。
  void clear() {
    if (_devices.isEmpty) return;
    final removed = _devices.values.toList();
    _devices.clear();
    for (final device in removed) {
      _emitEvent(DeviceEvent(DeviceEventType.left, device));
    }
    // 清空后 signature 是空串，与初始值相同会被去重逻辑跳过，这里直接推一次。
    _lastSignature = '';
    if (!_listController.isClosed) _listController.add(snapshot);
  }

  void _sweep() {
    if (_devices.isEmpty) return;
    final now = _clock();
    final expired = _devices.values
        .where((device) => now.difference(device.lastSeen) > offlineTimeout)
        .toList();
    if (expired.isEmpty) return;
    for (final device in expired) {
      _devices.remove(device.deviceId);
      _emitEvent(DeviceEvent(DeviceEventType.left, device));
    }
    _emitList();
  }

  void _emitEvent(DeviceEvent event) {
    if (!_eventController.isClosed) _eventController.add(event);
  }

  /// 心跳每 3 秒一次，只在列表内容真正变化时才推送，避免 UI 无意义重建。
  void _emitList() {
    final list = snapshot;
    final signature =
        list.map((device) => '${device.deviceId}@${device.host}:${device.port}#${device.name}').join('|');
    if (signature == _lastSignature) return;
    _lastSignature = signature;
    if (!_listController.isClosed) _listController.add(list);
  }

  Future<void> dispose() async {
    _sweeper.cancel();
    await _listController.close();
    await _eventController.close();
  }
}
