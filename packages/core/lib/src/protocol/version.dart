/// 协议版本。主版本号相同即可互通，次版本号用于能力位扩展。
const String kProtocolVersion = '1.0';

/// 控制与数据传输端口。
const int kDefaultControlPort = 45873;

/// UDP 心跳端口与组播组，作为 mDNS 被过滤时的兜底发现通道。
const int kDefaultDiscoveryPort = 45872;
const String kDefaultMulticastGroup = '239.255.72.72';

bool isCompatibleVersion(String remote, {String local = kProtocolVersion}) {
  final localParts = local.split('.');
  final remoteParts = remote.split('.');
  if (localParts.isEmpty || remoteParts.isEmpty) return false;
  final localMajor = int.tryParse(localParts.first);
  final remoteMajor = int.tryParse(remoteParts.first);
  if (localMajor == null || remoteMajor == null) return false;
  return localMajor == remoteMajor;
}
