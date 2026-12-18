import 'models.dart';

/// 本机网络环境。
///
/// 实现要点：枚举全部非回环网卡（用于多网卡同时加入组播），
/// 并在网络切换、IP 变更、热点开关时通过 [watch] 推送新快照。
abstract interface class NetworkAdapter {
  Future<NetworkSnapshot> snapshot();

  Stream<NetworkSnapshot> watch();
}
