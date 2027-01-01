import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

import '../../../plugins/data/run/run_cancel.dart';
import '../../data/match/play_matcher.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/match/play_candidate.dart';
import '../../domain/match/play_result.dart';

final _log = Logger('online.match');

/// The lookups behind one "choose version" sheet. Writes nothing and plays
/// nothing; [dispose] cancels what runs.
class VersionSearch extends ChangeNotifier {
  VersionSearch(
    this._matcher,
    this.wanted, {
    required this.sources,
    List<PlayMatch<PlayVersion>> seed = const [],
    Map<String, OnlineFailure> failed = const {},
  }) : versions = [...seed],
       failed = {...failed};

  final PlayMatcher _matcher;
  final WantedSong wanted;

  /// The installs that play, best first.
  final List<String> sources;

  /// Only ever appended to by one round, so a shown row never moves.
  final List<PlayMatch<PlayVersion>> versions;
  final Map<String, OnlineFailure> failed;

  /// Installs asked and not yet answered, in order.
  final pending = <String>{};

  bool get busy => pending.isNotEmpty || _library;
  bool _library = false;
  var _cancel = RunCancel();

  /// The Library and every source again, for [wanted] or the user's [query].
  void askAll([String? query]) {
    _cancel.cancel();
    final cancel = _cancel = RunCancel();
    final own = query?.trim();
    final text = own == null || own.isEmpty ? null : own;
    versions.clear();
    failed.clear();
    pending
      ..clear()
      ..addAll(sources);
    _library = true;
    notifyListeners();
    unawaited(_askLibrary(text, cancel));
    final queue = [...sources];
    Future<void> worker() async {
      while (queue.isNotEmpty && !cancel.isCancelled) {
        await _askSource(queue.removeAt(0), text, cancel);
      }
    }

    for (var i = 0; i < math.min(sourcesAtOnce, sources.length); i++) {
      unawaited(worker());
    }
  }

  /// Only [installId] again, with the words of the round it failed in.
  void retry(String installId, [String? query]) {
    failed.remove(installId);
    pending.add(installId);
    notifyListeners();
    final own = query?.trim();
    unawaited(
      _askSource(installId, own == null || own.isEmpty ? null : own, _cancel),
    );
  }

  Future<void> _askLibrary(String? query, RunCancel cancel) async {
    var found = <PlayMatch<PlayVersion>>[];
    try {
      found = await _matcher.libraryVersions(wanted, query: query);
    } on Object catch (e) {
      _log.warning('a library lookup failed: ${e.runtimeType}');
    }
    if (cancel.isCancelled) return;
    _library = false;
    _add(found, query);
  }

  Future<void> _askSource(
    String installId,
    String? query,
    RunCancel cancel,
  ) async {
    final answer = await _matcher.versionsFrom(
      installId,
      wanted,
      query: query,
      cancel: cancel,
    );
    if (cancel.isCancelled) return;
    pending.remove(installId);
    if (answer.failure case final failure?) failed[installId] = failure;
    _add(answer.versions, query);
  }

  /// The app's own lookup keeps five versions of the song per place; the
  /// user's words show everything.
  void _add(List<PlayMatch<PlayVersion>> found, String? query) {
    versions.addAll(
      query == null ? found.where((m) => m.sameSong).take(5) : found,
    );
    notifyListeners();
  }

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }
}
