/// 跨端共享的数据模型。
///
/// 本包刻意不依赖 Flutter 与 dart:io，保证契约层可以在纯 Dart 环境中单测，
/// 也保证核心业务层不会被某个平台的类型污染。
library;

/// 平台标识。新增平台时只在此处追加枚举值，其余代码无需改动。
enum AppPlatform {
  windows('windows'),
  android('android'),
  macos('macos'),
  unknown('unknown');

  const AppPlatform(this.wireName);

  /// 协议与配置中使用的稳定标识，不随 UI 文案变化。
  final String wireName;

  static AppPlatform fromWire(String? value) {
    for (final platform in AppPlatform.values) {
      if (platform.wireName == value) return platform;
    }
    return AppPlatform.unknown;
  }
}

/// 本机身份。deviceId 首次启动生成并持久化，是设备列表去重的唯一主键。
class DeviceIdentity {
  const DeviceIdentity({
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    this.model = '',
  });

  final String deviceId;
  final String deviceName;
  final AppPlatform platform;
  final String model;

  DeviceIdentity copyWith({String? deviceName, String? model}) => DeviceIdentity(
        deviceId: deviceId,
        deviceName: deviceName ?? this.deviceName,
        platform: platform,
        model: model ?? this.model,
      );
}

/// 设备上线通告，mDNS 与 UDP 心跳共用同一结构。
class PeerAnnouncement {
  const PeerAnnouncement({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.port,
    this.protoVersion = '1.0',
    this.host,
  });

  final String deviceId;
  final String name;
  final AppPlatform platform;

  /// 控制与数据传输端口。
  final int port;
  final String protoVersion;

  /// 地址。mDNS 由实现方解析后填入，UDP 心跳由接收方用数据报源地址补齐。
  final String? host;

  PeerAnnouncement copyWith({String? name, String? host, int? port}) => PeerAnnouncement(
        deviceId: deviceId,
        name: name ?? this.name,
        platform: platform,
        port: port ?? this.port,
        protoVersion: protoVersion,
        host: host ?? this.host,
      );
}

/// 单块网卡及其地址。枚举时需过滤 loopback、VPN 与虚拟网卡。
class NetworkInterfaceInfo {
  const NetworkInterfaceInfo({
    required this.name,
    required this.addresses,
    this.isLoopback = false,
  });

  final String name;
  final List<String> addresses;
  final bool isLoopback;
}

class NetworkSnapshot {
  const NetworkSnapshot({required this.interfaces});

  final List<NetworkInterfaceInfo> interfaces;

  List<String> get activeAddresses =>
      interfaces.where((item) => !item.isLoopback).expand((item) => item.addresses).toList();

  bool get isConnected => activeAddresses.isNotEmpty;
}

enum PermissionKind { storage, notification, localNetwork, batteryOptimization }

enum PermissionState { granted, denied, permanentlyDenied, notRequired }

enum AppLifecycleEvent { resumed, paused, detached }

/// 接收确认的系统级通知内容（应用在前台时用对话框，退到后台时用通知）。
class IncomingTransferNotice {
  const IncomingTransferNotice({
    required this.peerName,
    required this.fileName,
    required this.sizeBytes,
  });

  final String peerName;
  final String fileName;
  final int sizeBytes;
}

class TransferResultNotice {
  const TransferResultNotice({
    required this.fileName,
    required this.succeeded,
    this.errorMessage,
  });

  final String fileName;
  final bool succeeded;
  final String? errorMessage;
}
