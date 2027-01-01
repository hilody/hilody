part of 'player_controller.dart';

/// Songs in a row that fail to open before playback stops.
const _failuresBeforeStop = 3;

/// Skips are told together when their entries share one of these.
enum _SkipGroup {
  missing,
  unreadable,
  unavailable,
  removed,
  locked,
  gone,
  restricted,
  live,
  refused,
  format,
  offline,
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
    const ofSource = {
      _SkipGroup.gone,
      _SkipGroup.live,
      _SkipGroup.refused,
      _SkipGroup.format,
    };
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
    _SkipGroup.gone ||
    _SkipGroup.restricted ||
    _SkipGroup.live ||
    _SkipGroup.refused ||
    _SkipGroup.format => TrackFailed(
      title,
      sourceName: sourceName,
      cause: cause,
      code: code,
      count: entryIds.length,
    ),
    _SkipGroup.offline => TrackSkipped(
      title,
      UnplayableReason.offline,
      entryIds.length,
    ),
  };
}

/// What happens to a song that could not play.
extension _Failure on PlayerController {
  /// Forgets the run of failures: a song opened or the user acted.
  void _endFailRun() {
    _skipRun = null;
    _lastFailed = null;
    _otherThanMissing = false;
    _failuresInRow = 0;
  }

  /// The entry of [token] could not open: stop on it when the user asked for
  /// it or no song can be read, else skip it, or stop after
  /// [_failuresBeforeStop] in a row and when no untried entry is left.
  Future<void> _failAt(
    EngineToken token,
    PlayFailure failure, {
    RemoteOrigin? origin,
  }) async {
    final entryId = token.entryId;
    // One failing entry may report twice.
    if (_bad.contains(entryId)) return;
    final trackId = _trackOfEntry(entryId);
    final title = await _titleOf(trackId);
    if (_abandoned) return;
    // Without the permission every song fails: it is not this song's count.
    final noPermission = failure.kind == PlayFailureKind.noPermission;
    if (!noPermission) _failuresInRow++;
    final asked = _stopsOn(entryId);
    _bad.add(entryId);
    if (trackId != null) _mark(trackId, failure);
    _lastFailed = (entryId: entryId, title: title, failure: failure);
    if (failure.kind != PlayFailureKind.fileMissing) _otherThanMissing = true;
    final handed = token == _handedNext;
    // mpv left the current and could not open the next: it is empty.
    if (handed) _makeHandedNextCurrent(token);
    if (asked ||
        noPermission ||
        _failuresInRow >= _failuresBeforeStop ||
        !_hasUntried()) {
      return _stopAtFailure();
    }
    await _noteSkipped([_failedSkip(entryId, failure, origin)]);
    if (_abandoned || (!handed && token != _loaded)) return;
    final i = await _stepIndex(auto: false);
    if (_abandoned) return;
    if (i == null) return _stopAtFailure();
    _jump(i, user: false, notifyRepeatDrop: false);
    final next = _handedNext;
    if (next != null && next.entryId == _queue.currentItem?.entryId) {
      _pairedFailureToken = next;
    }
  }

  /// The asked entry is known to be unplayable before anything opens.
  Future<void> _stopAtUnplayable(QueueItem item, Unplayable u) async {
    final title = await _titleOf(item.trackId);
    if (_abandoned) return;
    final failure = PlayFailure(switch (u.reason) {
      UnplayableReason.missing when u.origin is CloudOrigin =>
        PlayFailureKind.gone,
      UnplayableReason.missing ||
      UnplayableReason.noMount ||
      UnplayableReason.unknownTrack => PlayFailureKind.fileMissing,
      UnplayableReason.cue => PlayFailureKind.fileUnreadable,
      // No name and no source: it also covers a deleted cloud account.
      UnplayableReason.remote => PlayFailureKind.refused,
      UnplayableReason.offline => PlayFailureKind.offline,
      UnplayableReason.hidden ||
      UnplayableReason.removedSource => PlayFailureKind.removedFromLibrary,
      UnplayableReason.sourceRemoved => PlayFailureKind.sourceRemoved,
      UnplayableReason.proLocked => PlayFailureKind.sourceLocked,
      UnplayableReason.sourceLocked => PlayFailureKind.accountLocked,
      UnplayableReason.sourceNotRegistered =>
        PlayFailureKind.accountUnsupported,
    }, sourceName: u.sourceName);
    _mark(item.trackId, failure);
    _lastFailed = (entryId: item.entryId, title: title, failure: failure);
    if (failure.kind != PlayFailureKind.fileMissing) _otherThanMissing = true;
    await _stopAtFailure();
  }

  /// The "next song" of a notice about [entryId]; null when none is left.
  void Function()? _nextAfter(int entryId) =>
      _hasUntried() ? () => _playNextFromNotice(entryId) : null;

  /// Whether playback can still go to an entry that has not failed.
  bool _hasUntried() {
    final current = _queue.current;
    if (current == null) return false;
    final wraps =
        _queue.repeat == RepeatMode.all ||
        _queue.repeat == RepeatMode.allShuffled;
    for (var i = wraps ? 0 : current + 1; i < _queue.length; i++) {
      if (i != current && !_bad.contains(_queue.items[i].entryId)) return true;
    }
    return false;
  }

  /// Rests paused at 0:00 on the last entry that failed, with one notice.
  /// [deadEnd]: everything after it is known to be unplayable.
  Future<void> _stopAtFailure({bool deadEnd = false}) async {
    final last = _lastFailed!;
    final index = _queue.indexOfEntry(last.entryId);
    if (index >= 0 && index != _queue.current) {
      _jump(index, user: false, notifyRepeatDrop: false);
    }
    // Drops the rest of this load's events.
    _generation++;
    _forceReload = true;
    _pairedFailureToken = null;
    _handedSkip = null;
    _intent = PlayIntent.paused;
    _silenceHold = null;
    _rewind();
    _failedStop = true;
    await _halt();
    if (_abandoned) return;
    _saveNow();
    final entryId = last.entryId;
    final kind = last.failure.kind;
    _notice(
      StoppedAtFailure(
        last.title,
        last.failure,
        inRow: _failuresInRow,
        allMissing: !_otherThanMissing,
        next: deadEnd || kind == PlayFailureKind.noPermission
            ? null
            : _nextAfter(entryId),
        // Only a refusal may go another way the second time.
        retry:
            (kind == PlayFailureKind.refused ||
                    kind == PlayFailureKind.restricted) &&
                _failuresInRow < _failuresBeforeStop
            ? _retry
            : null,
      ),
    );
  }

  /// The stop notice's "next song": plays on, unless the user moved already.
  void _playNextFromNotice(int entryId) {
    if (_disposed) return;
    unawaited(
      _cmd(() async {
        if (_queue.currentItem?.entryId != entryId) return;
        final i = await _stepIndex(auto: false);
        if (_abandoned || i == null) return;
        _jump(i);
        _intent = PlayIntent.playing;
      }).then<void>(
        (_) {},
        onError: (Object e) {
          _log.fine('next did not run: ${e.runtimeType}');
        },
      ),
    );
  }

  /// Sets or, with null, clears why [id] could not play.
  void _mark(TrackId id, PlayFailure? failure) {
    final marks = _failures.value;
    if (failure == null ? !marks.containsKey(id) : marks[id] == failure) {
      return;
    }
    final next = {...marks};
    if (failure == null) {
      next.remove(id);
    } else {
      next[id] = failure;
    }
    _failures.add(next);
  }

  void _markBlocked(int entryId, RemoteFailure f) {
    final id = _trackOfEntry(entryId);
    if (id == null) return;
    _mark(
      id,
      PlayFailure(
        f.kind == RemoteFailureKind.offline
            ? PlayFailureKind.offline
            : PlayFailureKind.busy,
        sourceName: f.sourceName,
      ),
    );
  }

  /// A source or network mark goes when another song becomes current.
  void _dropNetworkMarks(TrackId? current) {
    bool stale(TrackId id, PlayFailure f) =>
        id != current &&
        (f.kind == PlayFailureKind.busy ||
            f.kind == PlayFailureKind.offline ||
            f.cause == RemoteFailureCause.insecure);
    final marks = _failures.value;
    if (!marks.entries.any((e) => stale(e.key, e.value))) return;
    _failures.add({...marks}..removeWhere(stale));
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
      UnplayableReason.proLocked ||
      UnplayableReason.sourceNotRegistered ||
      UnplayableReason.sourceLocked => _SkipGroup.locked,
      UnplayableReason.offline => _SkipGroup.offline,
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
      PlayFailureKind.restricted => _SkipGroup.restricted,
      PlayFailureKind.live => _SkipGroup.live,
      PlayFailureKind.format => _SkipGroup.format,
      PlayFailureKind.refused ||
      PlayFailureKind.busy ||
      PlayFailureKind.offline => _SkipGroup.refused,
      // Known before an open, or a stop: never passed over from here.
      PlayFailureKind.removedFromLibrary => _SkipGroup.unavailable,
      PlayFailureKind.sourceRemoved => _SkipGroup.removed,
      PlayFailureKind.sourceLocked ||
      PlayFailureKind.accountLocked ||
      PlayFailureKind.accountUnsupported => _SkipGroup.locked,
      PlayFailureKind.noPermission => _SkipGroup.unreadable,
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
      RemoteFailureCause.restricted => PlayFailureKind.restricted,
      RemoteFailureCause.live => PlayFailureKind.refused,
      RemoteFailureCause.formatUnsupported => PlayFailureKind.format,
      RemoteFailureCause.linkRefused ||
      RemoteFailureCause.insecure ||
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
    final state = path == null ? LocalFileState.found : await _fileCheck(path);
    return PlayFailure(switch (state) {
      LocalFileState.found => PlayFailureKind.fileUnreadable,
      LocalFileState.missing => PlayFailureKind.fileMissing,
      LocalFileState.noPermission => PlayFailureKind.noPermission,
    });
  }
}

/// What a finished scan means for the reasons.
extension _Recheck on PlayerController {
  Future<void> _recheckFiles() =>
      _cmd(reconcile: false, keepsSleepFade: true, () async {
        final ids = [
          for (final MapEntry(:key, :value) in _failures.value.entries)
            // An unreadable file was on the disk when it failed: seeing it
            // again says nothing new.
            if (value.kind == PlayFailureKind.fileMissing ||
                value.kind == PlayFailureKind.noPermission)
              key,
        ];
        if (ids.isEmpty) return;
        final current = _queue.currentItem?.trackId;
        final resolved = await _resolver.resolve([...ids, ?current]);
        // A scan may mark the song that sounds as gone while its file still
        // plays: picking again would cut it.
        final keepsCurrent =
            resolved[current] is LocalFile || resolved[current] is RemoteStream;
        for (final id in ids) {
          final playable = resolved[id];
          if (playable is! LocalFile ||
              await _fileCheck(playable.path) != LocalFileState.found) {
            continue;
          }
          _mark(id, null);
          _bad.removeWhere((entryId) => _trackOfEntry(entryId) == id);
          if (keepsCurrent) _dirty = true;
        }
      });
}
