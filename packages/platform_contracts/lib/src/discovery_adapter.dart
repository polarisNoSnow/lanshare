import 'models.dart';

/// 局域网服务发布与发现（mDNS / DNS-SD）。
///
/// 平台实现：Windows 用 DnsServiceRegister/DnsServiceBrowse，
/// Android 用 NsdManager，macOS 用 NWBrowser/NWListener。
/// 实现方负责把解析到的地址写入 [PeerAnnouncement.host]。
abstract interface class DiscoveryAdapter {
  Future<void> publish(PeerAnnouncement self);

  Stream<PeerAnnouncement> browse();

  Future<void> unpublish();
}
