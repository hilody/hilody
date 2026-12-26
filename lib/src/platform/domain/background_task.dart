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

/// What the system counts the work as; it decides the limits.
enum BackgroundWork {
  /// Moving data. Android 15+ allows six hours a day.
  transfer,

  /// Answering other devices on the home network. No daily limit.
  serve,
}

/// Keeps the app running for long work the user asked for. Each piece of work
/// has a notice of its own; the app stays awake until the last one ends.
abstract interface class BackgroundTasks {
  /// False where the system has no such thing (Linux, iOS): callers skip it.
  bool get supported;

  /// The task named [id]; the same object for the same id.
  BackgroundTask task(String id, {required BackgroundWork work});

  /// Asks once for the right to show notices; later calls do nothing. True when
  /// notices can show.
  Future<bool> askForNotices();
}

abstract interface class BackgroundTask {
  /// Starts, or updates the notice when already running. False when the system
  /// refuses (the app is not on screen): the work goes on as long as the app
  /// lives.
  Future<bool> show(BackgroundNotice notice);

  /// Ends the task. [last] stays as a plain notice the user can swipe away;
  /// without it one left earlier goes too.
  Future<void> end({BackgroundNotice? last});

  /// Of this task only.
  Stream<BackgroundTaskEvent> get events;
}
