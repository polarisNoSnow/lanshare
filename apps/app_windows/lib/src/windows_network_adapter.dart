import 'dart:async';
import 'dart:io';

import 'package:platform_contracts/platform_contracts.dart';

/// Windows 网卡枚举。
///
/// 过滤回环与未启用地址；VPN 虚拟网卡保留，因为跨网段直连时会用到。
class WindowsNetworkAdapter implements NetworkAdapter {
  @override
  Future<NetworkSnapshot> snapshot() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );

    return NetworkSnapshot(
      interfaces: interfaces
          .map(
            (interface) => NetworkInterfaceInfo(
              name: interface.name,
              addresses: interface.addresses.map((address) => address.address).toList(),
            ),
          )
          .toList(),
    );
  }

  /// 网络切换、IP 变更、插拔网线时推送新快照。
  ///
  /// 这里用轮询而非系统事件：Windows 的 NetworkChange 通知需要原生插件，
  /// 而地址列表变化频率极低，5 秒一次的代价可以忽略。
  @override
  Stream<NetworkSnapshot> watch() async* {
    var last = _signature(await snapshot());
    yield await snapshot();

    while (true) {
      await Future<void>.delayed(const Duration(seconds: 5));
      final current = await snapshot();
      final signature = _signature(current);
      if (signature != last) {
        last = signature;
        yield current;
      }
    }
  }

  String _signature(NetworkSnapshot snapshot) =>
      snapshot.activeAddresses.join(',');
}