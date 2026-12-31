part of 'playthroughs.dart';

/// What completes a nearly whole stored copy after its playback: the link the
/// playthrough already has, and nothing else. A failure, a 403 included, just
/// ends the work; no new link is asked for.
class _FillOpener implements UpstreamOpener {
  _FillOpener(this._r, this._p);

  final Playthroughs _r;
  final Playthrough _p;

  @override
  Future<BodyResult<ChunkResult>> open(
    UpstreamTarget target,
    int start,
    int? end, {
    required CancelToken cancel,
    required Duration deadline,
    bool Function()? takeRequest,
  }) async {
    final answer = _p.answer;
    final view = _r.installs.view(_p.installId);
    if (answer == null ||
        view == null ||
        view.installedAt != _p.gen ||
        await _r.gate.locked(_p.installId) == GateAnswer.locked) {
      return const Err(null);
    }
    final origin = UpstreamTarget(answer.url, answer.headers);
    return PluginUpstreamOpener(
      origin,
      view.site,
      _r.http,
      _r.limits,
      _r.clock.now,
      onNoStore: () => _p.cacheSession?.forbid(),
    ).open(
      origin,
      start,
      // One request is at most a chunk; the reader asks for the rest.
      end == null ? null : math.min(end, start + _r.limits.chunkBytes - 1),
      cancel: cancel,
      deadline: deadline,
      takeRequest: takeRequest,
    );
  }
}
