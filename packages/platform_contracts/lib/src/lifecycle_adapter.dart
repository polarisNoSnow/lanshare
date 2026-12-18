import 'models.dart';

/// 前后台切换与休眠事件。核心层据此暂停传输并在回到前台后重连续传。
abstract interface class LifecycleAdapter {
  Stream<AppLifecycleEvent> watch();
}
