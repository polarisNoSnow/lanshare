import 'models.dart';

abstract interface class NotificationAdapter {
  /// 应用在前台时可直接忽略，由 UI 弹窗承担确认职责。
  Future<void> showIncoming(IncomingTransferNotice notice);

  Future<void> showResult(TransferResultNotice notice);
}
