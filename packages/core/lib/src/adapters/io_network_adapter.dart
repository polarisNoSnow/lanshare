import 'dart:async';
import 'dart:io';

import 'package:platform_contracts/platform_contracts.dart';

/// 基于 dart:io 的通用网卡枚举。
///
/// Windows、Android、macOS 的差异只在于“如何知道网络变了”，
/// 枚举本身完全一致，因此下沉到这里，三端共用一份实现。
/// 需要系统级网络事件通知的平台可以在外层包一层，不必重写枚举逻辑。
class IoNetworkAdapter implements NetworkAdapter {
  IoNetworkAdapter({this.pollInterval = const Duration(seconds: 5)});

  /// 轮询间隔。地址列表变化频率极低，5 秒一次的代价可以忽略。
  final Duration pollInterval;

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

  @override
  Stream<NetworkSnapshot> watch() async* {
    var current = await snapshot();
    yield current;
    var signature = _signature(current);

    while (true) {
      await Future<void>.delayed(pollInterval);
      current = await snapshot();
      final next = _signature(current);
      if (next != signature) {
        signature = next;
        yield current;
      }
    }
  }

  String _signature(NetworkSnapshot snapshot) => snapshot.activeAddresses.join(',');
}