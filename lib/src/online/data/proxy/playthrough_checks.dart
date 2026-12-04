part of 'playthroughs.dart';

/// The re-checks and the bulk ends of [Playthroughs]: what the registry
/// decides about a GET, a dropped install or a dead server. A drop or a
/// server death records the failure and ends the playthrough, but never
/// releases its record: the engine may still be playing the buffered bytes,
/// and its later release settles the hold.
extension PlaythroughChecks on Playthroughs {
  /// Whether the GET or chunk of [url] may be served now. A lock, a drop or
  /// an unknown gate is recorded before it answers no.
  Future<bool> servableNow(String url) async {
    final p = _live[url];
    // A dead stream answers no without a new record: its cut is the record.
    if (p == null || p.ended || p.refs <= 0 || p.dead != null) return false;
    final answer = await gate.locked(p.installId);
    if (p.ended) return false;
    final view = installs.view(p.installId);
    if (view == null || view.installedAt != p.gen) {
      fail(url, p.seq, p.installId, ProxyRefusal.sourceRemoved);
      return false;
    }
    final why = gateRefusal(answer);
    if (why != null) {
      fail(url, p.seq, p.installId, why);
      return false;
    }
    return true;
  }

  /// An install was removed or reinstalled: its playthroughs end.
  void dropInstall(String installId) =>
      _endWhere((p) => p.installId == installId, ProxyRefusal.sourceRemoved);

  /// The server died: every playthrough ends, busy; the next open is afresh.
  void endAll() => _endWhere((_) => true, ProxyRefusal.serverDown);

  void _endWhere(bool Function(Playthrough) test, ProxyRefusal why) {
    for (final p in _live.values.where(test).toList()) {
      // A prepared stream nobody counts has nothing to record.
      if (!p.prepareOnly) fail(p.url, p.seq, p.installId, why);
      p.end();
    }
  }

  /// Playthroughs of [installId] whose shared open has not finished.
  int resolving(String installId) => _live.values
      .where((p) => p.installId == installId && !p.opened.isCompleted)
      .length;

  /// Prepare-only playthroughs of [installId] still opening.
  int resolvingPrepares(String installId) => _live.values
      .where(
        (p) =>
            p.installId == installId && p.prepareOnly && !p.opened.isCompleted,
      )
      .length;

  /// Ends the prepare-only playthroughs of [installId] (cancelling a run in
  /// flight, recording nothing). [resolvingOnly] spares the opened ones;
  /// [exceptUrl] is spared too.
  void endPrepares(
    String installId, {
    required bool resolvingOnly,
    String? exceptUrl,
  }) {
    for (final p in _live.values.toList()) {
      if (p.installId == installId &&
          p.url != exceptUrl &&
          p.prepareOnly &&
          !(resolvingOnly && p.opened.isCompleted)) {
        p.end();
      }
    }
  }

  /// Makes room for a new prepare: keeps at most
  /// `preparedPerInstall - 1` older prepare-only playthroughs of the install.
  void makeRoomForPrepare(String installId) {
    final old = _live.values
        .where((p) => p.installId == installId && p.prepareOnly)
        .toList();
    for (var i = 0; i <= old.length - limits.preparedPerInstall; i++) {
      old[i].end();
    }
  }

  InstallView? view(ProxyTarget t) {
    final view = installs.view(t.installId);
    return view != null && view.installedAt == t.gen ? view : null;
  }

  RemoteOpenOptions? removed(String url, OpenCall call, ProxyTarget t) =>
      fail(url, call.seq, t.installId, ProxyRefusal.sourceRemoved);

  /// Records the failure and returns null.
  RemoteOpenOptions? fail(
    String url,
    int seq,
    String installId,
    ProxyRefusal why,
  ) {
    memory.record(
      url,
      failureOfRefusal(
        why,
        installId: installId,
        sourceName: installs.nameOf(installId) ?? '',
      ),
      seq: seq,
    );
    return null;
  }
}
