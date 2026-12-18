import 'dart:io';

import 'package:lanshare_core/core.dart';
import 'package:platform_contracts/platform_contracts.dart';

/// 联调工具：向指定端口直连并发送一个文件。
///
/// 本机双实例联调时，UDP 组播会被 Windows 入站防火墙拦掉，
/// 设备列表可能互相看不到；用本脚本走 TCP 直连可以单独验证传输链路。
///
/// 用法：dart run tool/send_probe.dart <port> <file> [host]
class _NullStorage implements StorageAdapter {
  @override
  Future<String> defaultSaveDirectory() async => Directory.systemTemp.path;

  @override
  Future<int> freeBytes(String directory) async => 1 << 40;

  @override
  Future<bool> exists(String path) async => false;

  @override
  Future<WriteSink> openSink(String path) async =>
      throw UnsupportedError('本工具只发送，不接收');
}

Future<void> main(List<String> args) async {
  if (args.length < 2) {
    stdout.writeln('usage: dart run tool/send_probe.dart <port> <file> [host]');
    exit(64);
  }

  final port = int.parse(args[0]);
  final filePath = args[1];
  final host = args.length > 2 ? args[2] : '127.0.0.1';

  final engine = TransferEngine(
    identity: const DeviceIdentity(
      deviceId: 'probe-sender',
      deviceName: 'Probe',
      platform: AppPlatform.windows,
    ),
    storage: _NullStorage(),
    controlPort: 47900,
  );
  await engine.start();

  stdout.writeln('CONNECT $host:$port file=$filePath');
  final result = await engine.sendFile(
    target: Device(
      deviceId: 'probe-target',
      name: 'ProbeTarget',
      platform: AppPlatform.windows,
      host: host,
      port: port,
      protoVersion: kProtocolVersion,
      lastSeen: DateTime.now(),
    ),
    filePath: filePath,
  );

  stdout.writeln('RESULT state=${result.state} '
      'transferred=${result.transferredBytes}/${result.totalBytes} '
      'error=${result.error?.code.wireCode ?? "none"}');
  await engine.dispose();
  exit(result.state == TransferState.completed ? 0 : 1);
}