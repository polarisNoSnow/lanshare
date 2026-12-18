enum TransferState {
  idle,
  offering,
  waitingAccept,
  transferring,
  paused,
  verifying,
  completed,
  failed,
  cancelled,
}

enum TransferEvent {
  offer,
  offerDelivered,
  accept,
  reject,
  pause,
  resume,
  finish,
  verifyPassed,
  verifyFailed,
  fail,
  cancel,
}

class InvalidTransferTransition implements Exception {
  const InvalidTransferTransition(this.from, this.event);

  final TransferState from;
  final TransferEvent event;

  @override
  String toString() => '非法状态迁移：$from --$event--> ?';
}

/// 传输会话状态机。
///
/// 三端共用同一张迁移表：UI 只发事件、不改状态，行为差异无处产生。
class TransferStateMachine {
  TransferStateMachine({TransferState initial = TransferState.idle}) : _state = initial;

  static const Map<TransferState, Map<TransferEvent, TransferState>> transitions = {
    TransferState.idle: {
      TransferEvent.offer: TransferState.offering,
      TransferEvent.fail: TransferState.failed,
      TransferEvent.cancel: TransferState.cancelled,
    },
    TransferState.offering: {
      TransferEvent.offerDelivered: TransferState.waitingAccept,
      TransferEvent.fail: TransferState.failed,
      TransferEvent.cancel: TransferState.cancelled,
    },
    TransferState.waitingAccept: {
      TransferEvent.accept: TransferState.transferring,
      TransferEvent.reject: TransferState.cancelled,
      TransferEvent.fail: TransferState.failed,
      TransferEvent.cancel: TransferState.cancelled,
    },
    TransferState.transferring: {
      TransferEvent.pause: TransferState.paused,
      TransferEvent.finish: TransferState.verifying,
      TransferEvent.fail: TransferState.failed,
      TransferEvent.cancel: TransferState.cancelled,
    },
    TransferState.paused: {
      TransferEvent.resume: TransferState.transferring,
      TransferEvent.fail: TransferState.failed,
      TransferEvent.cancel: TransferState.cancelled,
    },
    TransferState.verifying: {
      TransferEvent.verifyPassed: TransferState.completed,
      TransferEvent.verifyFailed: TransferState.failed,
      TransferEvent.fail: TransferState.failed,
    },
    TransferState.completed: <TransferEvent, TransferState>{},
    TransferState.failed: <TransferEvent, TransferState>{},
    TransferState.cancelled: <TransferEvent, TransferState>{},
  };

  TransferState _state;

  TransferState get state => _state;

  bool get isTerminal =>
      _state == TransferState.completed ||
      _state == TransferState.failed ||
      _state == TransferState.cancelled;

  bool canApply(TransferEvent event) => transitions[_state]?.containsKey(event) ?? false;

  TransferState apply(TransferEvent event) {
    final next = transitions[_state]?[event];
    if (next == null) throw InvalidTransferTransition(_state, event);
    _state = next;
    return next;
  }
}
