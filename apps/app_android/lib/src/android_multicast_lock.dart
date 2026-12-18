import 'package:flutter/services.dart';

/// Android 组播锁的 Dart 侧封装。
///
/// Android 默认丢弃入站组播包，不持锁时 mDNS 与 UDP 心跳都只能发、
/// 收不到对端通告，表现为“设备列表永远是空的”。
/// 锁由原生侧申请，见 MainActivity.kt 中的 `lanshare/multicast` 通道。
class AndroidMulticastLock {
  const AndroidMulticastLock();

  static const MethodChannel _channel = MethodChannel('lanshare/multicast');

  /// 返回是否成功加锁。部分设备没有 WiFi 模块时会失败，
  /// 此时发现通道退化为仅发送，不应阻断启动。
  Future<bool> acquire() async {
    try {
      return await _channel.invokeMethod<bool>('acquire') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> release() async {
    try {
      await _channel.invokeMethod<void>('release');
    } on PlatformException {
      // 退出路径上的失败无需处理。
    } on MissingPluginException {
      // 原生侧未注册时忽略。
    }
  }
}