import 'dart:async';

import 'package:logging/logging.dart';

import '../../../plugins/data/run/plugin_runner.dart';
import '../../../plugins/domain/run/run_outcome.dart';
import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/home_answer.dart';
import '../../domain/contract/genre_list.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_detail.dart';
import '../../domain/contract/online_output_exception.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/failure/run_outcome_failures.dart';
import 'install_run_queue.dart';

typedef RefreshAlbums = Future<void> Function(
  String installId,
  Iterable<OnlineCard> cards,
);

Iterable<OnlineCard> _pageCards(Object? answer) sync* {
  final sections = switch (answer) {
    PageRead(:final page) ||
    HomeRead(answer: HomePage(:final page)) => page.sections,
    DetailRead(:final detail) => detail.sections,
    _ => const <PageSection>[],
  };
  for (final section in sections) {
    yield* section.cards;
  }
  // Prefer the primary track list over any repeated recommendations.
  if (answer is DetailRead) yield* answer.detail.tracks;
  if (answer is OnlineCard) yield answer;
}

/// True for a run the caller's cancel ended. A queue cut ends the run this
/// way too, so a cut preemptible call uses it to tell "cut, run again" from
/// a finished run.
bool endedByCaller(RunOutcome outcome) =>
    outcome is RunCancelled && outcome.reason == RunCancelReason.caller;

/// A page with no card in any section and no section that loads its cards
/// later.
bool pageReadIsEmpty(PageRead read) =>
    read.page.sections.every((s) => s.cards.isEmpty && s.lazy == null);

/// A home answer with no card, lazy section or tab.
bool homeReadIsEmpty(HomeRead read) => switch (read.answer) {
  HomePage(:final page) => page.sections.every(
    (s) => s.cards.isEmpty && s.lazy == null,
  ),
  HomeTabs(:final tabs) => tabs.isEmpty,
};

bool genreReadIsEmpty(GenreListRead read) =>
    read.list.groups.every((g) => g.genres.isEmpty);

/// Finishes a queued run: a call cancelled while it waited is abandoned and
/// background work cut twice is `busy`; a run goes to [finish].
Future<OnlineResult<T>> finishQueued<T>(
  QueueResult<RunOutcome> result,
  Future<OnlineResult<T>> Function(RunOutcome outcome) finish,
) => switch (result) {
  QueueRan(:final value) => finish(value),
  QueueCancelled() => Future.value(OnlineAbandoned<T>()),
  QueuePreempted() => Future.value(
    OnlineFailed<T>(OnlineFailure(OnlineFailureKind.busy)),
  ),
};

/// Turns the outcome of a run into the online result: the failure of the
/// contract's table, or the value [read] makes of the output. A rejected
/// output (and a note about dropped parts) is reported to [runner] unless
/// [report] is false. With [readerErrorUsesSticky] a reader error shows the
/// run's own failure when it had one, else `invalidOutput`. An empty answer
/// with a failure inside the run is that failure, never "no results"; a
/// non-empty one counts.
Future<OnlineResult<T>> finishOnlineRun<T>(
  PluginRunner runner,
  String installId,
  String script,
  RunOutcome outcome,
  OnlineScriptRole role,
  Future<T> Function(String json) read, {
  bool Function(T value)? isEmpty,
  String? Function(T value)? notes,
  RefreshAlbums? refreshAlbums,
  bool report = true,
  bool readerErrorUsesSticky = false,
}) async {
  switch (decideOnlineRun(outcome, role: role)) {
    case OnlineRunAbandoned():
      return OnlineAbandoned<T>();
    case OnlineRunFailed(:final failure):
      return OnlineFailed<T>(failure);
    case OnlineRunData(:final json, :final sticky):
      final T value;
      try {
        value = await read(json);
      } on OnlineOutputException catch (e) {
        if (report) runner.reportRejectedOutput(installId, script, e.reason);
        // A browse answer that cannot be read after a failure inside the
        // run shows that failure (the report is made either way).
        if (readerErrorUsesSticky && sticky != null) {
          return OnlineFailed<T>(sticky);
        }
        return const OnlineFailed(
          OnlineFailure(OnlineFailureKind.invalidOutput),
        );
      }
      final summary = notes?.call(value);
      if (report && summary != null) {
        runner.reportRejectedOutput(installId, script, summary);
      }
      if (sticky != null && (isEmpty?.call(value) ?? false)) {
        return OnlineFailed<T>(sticky);
      }
      if (refreshAlbums != null) {
        unawaited(
          Future<void>.sync(() => refreshAlbums(installId, _pageCards(value)))
              .catchError((Object e) {
                Logger('online.albums')
                    .warning('album refresh failed: ${e.runtimeType}');
              }),
        );
      }
      return OnlineOk<T>(value);
  }
}

/// The search text trimmed; throws [ArgumentError] unless it is 1 to
/// [maxQueryRunes] code points.
String checkedQuery(String query) {
  final text = query.trim();
  final length = text.runes.length;
  if (length < 1 || length > maxQueryRunes) {
    throw ArgumentError('query must be 1-$maxQueryRunes code points');
  }
  return text;
}
