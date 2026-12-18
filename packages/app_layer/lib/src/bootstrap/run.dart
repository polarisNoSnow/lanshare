import 'package:flutter/widgets.dart';

import '../app.dart';
import 'app_bootstrap.dart';
import 'platform_adapters.dart';

/// 各平台 main() 唯一需要调用的一行。
///
/// 三端启动流程完全一致，差异只来自传入的 [adapters]。
Future<void> runLanShare({
  required PlatformAdapters adapters,
  Future<String?> Function()? pickFile,
  void Function(String message)? onDebug,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = await AppBootstrap(adapters: adapters, onDebug: onDebug).start();
  runApp(LanShareApp(controller: controller, pickFile: pickFile));
}
