import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The run a [SourceProblem] belongs to: one song of an install
/// (`music.stream`), or with a null [songId] its search and source pages.
typedef SourceRun = ({String installId, String? songId});

/// One of the app's own buttons on a pause notice.
enum SourceProblemButton { retry, next }

/// An extension's own words for a failure of a source, shown in place of the
/// app's. The app's own buttons stay beside [onAction].
class SourceProblem {
  const SourceProblem({
    required this.text,
    required this.shortText,
    this.actionLabel,
    this.onAction,
    this.only,
  }) : assert((actionLabel == null) == (onAction == null));

  /// The sentence of the notice and of the error frame.
  final String Function(BuildContext context) text;

  /// A few words: a song row, the mini player, the title of an error frame.
  final String Function(BuildContext context) shortText;

  /// The one action; both are null when there is none. [onAction] gets a
  /// context under the app's navigator, and answers true when what was missing
  /// is there now: the reader then runs its own retry.
  final String Function(BuildContext context)? actionLabel;
  final Future<bool> Function(BuildContext context)? onAction;

  /// The one button of the app the pause notice keeps. Null: the next song
  /// beside an action (else retry), both without one. With no next song, retry
  /// stands for [SourceProblemButton.next]. An error frame keeps its retry.
  final SourceProblemButton? only;

  /// Runs [onAction], then [retry] if it may help now and the reader is still
  /// there.
  Future<void> act(BuildContext context, VoidCallback? retry) async {
    if (await onAction!(context) && context.mounted) retry?.call();
  }
}

/// Scripts that are neither a song's link nor a page the user looks at; every
/// other one of a source is a page of it (a tab's script has any name).
const _silentScripts = {'music.suggest', 'music.lyrics'};

/// What extensions attached, by run. A reader shows one only for the failure
/// its run ended in; a new run of the same thing drops it, and so does
/// [detach].
///
/// An extension calls [attach] and [detach] only; [runStarted] and [forget]
/// are the app's own, public because the export takes the whole file.
class SourceProblems extends Notifier<Map<SourceRun, SourceProblem>> {
  @override
  Map<SourceRun, SourceProblem> build() => const {};

  void attach(String installId, SourceProblem problem, {String? songId}) =>
      state = {...state, (installId: installId, songId: songId): problem};

  /// Takes back what [attach] gave the same run, once what it tells of is
  /// over (a song whose answer came late).
  void detach(String installId, {String? songId}) =>
      _drop((installId: installId, songId: songId));

  /// A run of a script of [installId] starts.
  void runStarted(String installId, String script, Object? input) {
    if (_silentScripts.contains(script)) return;
    final String? songId;
    if (script != 'music.stream') {
      songId = null;
    } else if (input case {'id': final String id}) {
      songId = id;
    } else {
      return;
    }
    _drop((installId: installId, songId: songId));
  }

  void _drop(SourceRun run) {
    if (state.containsKey(run)) state = {...state}..remove(run);
  }

  /// The plugin was removed.
  void forget(String installId) {
    if (!state.keys.any((run) => run.installId == installId)) return;
    state = {...state}..removeWhere((run, _) => run.installId == installId);
  }
}

final sourceProblemsProvider =
    NotifierProvider<SourceProblems, Map<SourceRun, SourceProblem>>(
      SourceProblems.new,
    );
