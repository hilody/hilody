part of 'player_controller.dart';

/// Skips are told together when their entries share one of these.
enum _SkipGroup {
  missing,
  unreadable,
  unavailable,
  removed,
  locked,
  gone,
  refused,
  format,
}

/// One entry that was passed over.
typedef _Skip = ({
  int entryId,
  TrackId? trackId,
  _SkipGroup group,
  UnplayableReason reason,
  RemoteFailureCause? cause,
  String? code,
  String? sourceName,
  RemoteOrigin? origin,
});

/// Entries passed over since a song last opened or the user acted: one notice
/// stands for all of them, under the first one's title.
class _SkipRun {
  _SkipRun(this.title, _Skip first)
    : group = first.group,
      reason = first.reason,
      cause = first.cause,
      sourceName = first.sourceName,
      origin = first.origin,
      code = first.code;

  final String title;
  final Set<int> entryIds = {};

  /// Null once the reasons differ.
  _SkipGroup? group;
  final UnplayableReason reason;
  final RemoteFailureCause? cause;
  String? sourceName;
  RemoteOrigin? origin;
  String? code;

  void add(_Skip s) {
    entryIds.add(s.entryId);
    final g = group;
    if (g == null) return;
    const ofSource = {_SkipGroup.gone, _SkipGroup.refused, _SkipGroup.format};
    const notThere = {_SkipGroup.gone, _SkipGroup.missing};
    if (g == s.group &&
        (!ofSource.contains(g) || (origin == s.origin && cause == s.cause))) {
      if (s.code != null) code = s.code;
    } else if (g == _SkipGroup.gone &&
        s.group == _SkipGroup.missing &&
        origin != null &&
        s.origin == origin) {
      // The scan of that source already knows this one is gone.
    } else if (notThere.contains(g) && notThere.contains(s.group)) {
      // Mixed origins: neutral words instead of blaming one account.
      group = _SkipGroup.missing;
      sourceName = null;
      origin = null;
    } else {
      group = null;
    }
  }

  PlaybackNotice get notice => switch (group) {
    null => TrackSkipped(title, null, entryIds.length),
    _SkipGroup.missing => TrackSkipped(
      title,
      UnplayableReason.missing,
      entryIds.length,
    ),
    _SkipGroup.unreadable => TrackFailed(title, count: entryIds.length),
    _SkipGroup.unavailable ||
    _SkipGroup.removed ||
    _SkipGroup.locked => TrackSkipped(title, reason, entryIds.length),
    _SkipGroup.gone || _SkipGroup.refused || _SkipGroup.format => TrackFailed(
      title,
      sourceName: sourceName,
      cause: cause,
      code: code,
      count: entryIds.length,
    ),
  };
}

/// What happens to a song that could not play.
extension _Failure on PlayerController {
  /// Forgets the run of failures: a song opened or the user acted.
  void _endFailRun() {
    _skipRun = null;
    _failuresInRow = 0;
  }

  _Skip _unplayableSkip(
    int entryId,
    TrackId trackId,
    UnplayableReason reason,
    RemoteOrigin? origin,
  ) => (
    entryId: entryId,
    trackId: trackId,
    group: switch (reason) {
      UnplayableReason.missing ||
      UnplayableReason.noMount ||
      UnplayableReason.unknownTrack => _SkipGroup.missing,
      UnplayableReason.cue => _SkipGroup.unreadable,
      UnplayableReason.remote ||
      UnplayableReason.hidden ||
      UnplayableReason.removedSource => _SkipGroup.unavailable,
      UnplayableReason.sourceRemoved => _SkipGroup.removed,
      UnplayableReason.proLocked => _SkipGroup.locked,
    },
    reason: reason,
    cause: null,
    code: null,
    sourceName: null,
    origin: origin,
  );

  _Skip _failedSkip(int entryId, PlayFailure failure, RemoteOrigin? origin) => (
    entryId: entryId,
    trackId: _trackOfEntry(entryId),
    group: switch (failure.kind) {
      PlayFailureKind.fileMissing => _SkipGroup.missing,
      PlayFailureKind.fileUnreadable => _SkipGroup.unreadable,
      PlayFailureKind.gone => _SkipGroup.gone,
      PlayFailureKind.format => _SkipGroup.format,
      PlayFailureKind.refused ||
      PlayFailureKind.busy ||
      PlayFailureKind.offline => _SkipGroup.refused,
    },
    reason: UnplayableReason.missing,
    cause: failure.cause,
    code: failure.code,
    sourceName: failure.sourceName,
    origin: origin,
  );

  PlayFailure _remoteFailure(
    RemoteFailureCause? cause,
    String sourceName,
    String? code,
  ) => PlayFailure(
    switch (cause) {
      RemoteFailureCause.gone => PlayFailureKind.gone,
      RemoteFailureCause.formatUnsupported => PlayFailureKind.format,
      RemoteFailureCause.linkRefused ||
      RemoteFailureCause.other ||
      null => PlayFailureKind.refused,
    },
    cause: cause ?? RemoteFailureCause.other,
    sourceName: sourceName,
    code: code,
  );

  TrackId? _trackOfEntry(int entryId) {
    final index = _queue.indexOfEntry(entryId);
    return index < 0 ? null : _queue.items[index].trackId;
  }

  Future<String> _titleOf(TrackId? id) async =>
      id == null ? '' : _titles.titleOf(id);

  /// Every skip goes through here: it joins the run and tells it once.
  Future<void> _noteSkipped(List<_Skip> skips) async {
    var run = _skipRun;
    if (run == null) {
      final title = await _titleOf(skips.first.trackId);
      if (_abandoned) return;
      run = _skipRun = _SkipRun(title, skips.first);
    }
    skips.forEach(run.add);
    _notice(run.notice);
  }

  /// Why the local file of [token] did not open: it asks the disk only after
  /// a failure, never before an open.
  Future<PlayFailure> _fileFailureOf(EngineToken token) async {
    final path = _localPath[token];
    final gone =
        path != null && await _fileCheck(path) == LocalFileState.missing;
    return PlayFailure(
      gone ? PlayFailureKind.fileMissing : PlayFailureKind.fileUnreadable,
    );
  }
}
