enum NoticeKind { info, success, error }

/// 一次性界面反馈，由 Controller 推给 UI 层用 SnackBar 呈现。
class AppNotice {
  const AppNotice(this.message, this.kind);

  final String message;
  final NoticeKind kind;
}
