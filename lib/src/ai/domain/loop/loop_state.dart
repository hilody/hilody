/// What the chat is doing right now, for the screen.
enum TurnState {
  idle,
  streaming,
  runningTools,
  awaitingConfirm,
  error;

  /// Whether a turn is under way, waiting for the user included.
  bool get isRunning => switch (this) {
    streaming || runningTools || awaitingConfirm => true,
    idle || error => false,
  };
}
