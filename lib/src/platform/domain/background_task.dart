/// What the notice of a background task shows. All words come from the caller.
typedef BackgroundNotice = ({
  /// Name of the notice channel in the system settings.
  String channel,
  String title,
  String? text,

  /// 0..1; null with [busy] false draws no bar.
  double? progress,

  /// A bar with no end known yet.
  bool busy,

  /// The one button; null draws none.
  String? action,
});

enum BackgroundTaskEvent {
  /// The button of the notice.
  action,

  /// The notice was tapped; the app is on screen or coming.
  opened,

  /// The system ended the task (its daily time is used up).
  timedOut,
}

/// Keeps the app running for long work the user asked for.
abstract interface class BackgroundTask {
  /// False where the system has no such thing (Linux, iOS): callers skip it.
  bool get supported;

  /// Starts, or updates the notice when already running. False when the system
  /// refuses (the app is not on screen): the work goes on as long as the app
  /// lives.
  Future<bool> show(BackgroundNotice notice);

  /// Ends the task. [last] stays as a plain notice the user can swipe away.
  Future<void> end({BackgroundNotice? last});

  /// Asks once for the right to show notices; later calls do nothing. True when
  /// notices can show.
  Future<bool> askForNotices();

  Stream<BackgroundTaskEvent> get events;
}
