import 'package:platform_contracts/platform_contracts.dart';

/// 列表中的一个对端设备。条目消失即代表离线，因此不再需要 isOnline 字段。
class Device {
  const Device({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.host,
    required this.port,
    required this.protoVersion,
    required this.lastSeen,
  });

  final String deviceId;
  final String name;
  final AppPlatform platform;
  final String host;
  final int port;
  final String protoVersion;
  final DateTime lastSeen;

  Device copyWith({String? name, String? host, int? port, DateTime? lastSeen}) => Device(
        deviceId: deviceId,
        name: name ?? this.name,
        platform: platform,
        host: host ?? this.host,
        port: port ?? this.port,
        protoVersion: protoVersion,
        lastSeen: lastSeen ?? this.lastSeen,
      );
}

enum DeviceEventType { joined, updated, left }

class DeviceEvent {
  const DeviceEvent(this.type, this.device);

  final DeviceEventType type;
  final Device device;
}
