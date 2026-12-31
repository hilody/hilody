part of 'pump_source.dart';

/// Reading an opened chunk, and the head fetched again.
extension PumpRead on PumpSource {
  void _progress() {
    _sinceProgress = 0;
    _budget.refill();
    onProgress();
  }

  /// Reads at most [limit] bytes of [open] into [sink], stopping at the end
  /// of the answer. [got] is the bytes read (some even when it ends in a
  /// [Setback]); [end] is done, over (the body ended) or the setback. An
  /// early end of the answer and a read that stays idle are transient.
  Future<({int got, Attempt end})> consume(
    ChunkOpen open,
    int limit,
    Future<void> Function(Uint8List bytes) sink,
  ) async {
    final handle = open.handle;
    final span = math.min(limit, open.end - open.start + 1);
    var skip = handle.rangeHonoured ? 0 : open.start;
    var got = 0;
    Setback transient() =>
        _setback(refusal(ProxyRefusal.stall), _gen, transient: true);
    Setback seekUnsupported() => Setback(
      refusal(SequentialRefusal.seekUnsupported),
      gen: _gen,
      partial: true,
    );
    while (got < span) {
      await resumed();
      if (gone()) return (got: got, end: const AttemptOver());
      if (deadline.left() <= Duration.zero) {
        // A full-GET seek that cannot reach its offset in time is a seek
        // refusal, not a stall: retrying restarts the discard from zero.
        return (got: got, end: skip > 0 ? seekUnsupported() : transient());
      }
      final read = await handle.read(
        maxBytes: math.min(_hub.limits.readBytes, skip + span - got),
        wait: deadline.cap(_hub.limits.stall),
      );
      // Our own close fails the read: that is no network failure.
      if (gone()) return (got: got, end: const AttemptOver());
      switch (read) {
        case Err(:final error):
          final failure = error;
          return (
            got: got,
            end: failure == null
                ? const AttemptOver()
                : _setback(failure, _gen),
          );
        case Ok(:final value):
          if (value.isIdle || value.done) {
            return (got: got, end: skip > 0 ? seekUnsupported() : transient());
          }
          final discard = math.min(skip, value.bytes.length);
          skip -= discard;
          if (discard == value.bytes.length) continue;
          final bytes = discard == 0 && value.bytes.length <= span - got
              ? value.bytes
              : Uint8List.sublistView(
                  value.bytes,
                  discard,
                  math.min(value.bytes.length, discard + span - got),
                );
          got += bytes.length;
          if (bytes.isNotEmpty && !open.fromStore) _p.noteFed();
          await sink(bytes);
          if (gone()) return (got: got, end: const AttemptOver());
          // Bytes from disk refill no budget and end no run of failed tries.
          if (open.fromStore) continue;
          _sinceProgress += bytes.length;
          if (_sinceProgress >= _hub.limits.minChunkProgress) _progress();
      }
    }
    // A hole in the stored copy is smaller than a chunk: filled whole, it
    // costs no budget, or many of them would end a healthy body.
    if (open.endsAtStored) grant(1);
    return (got: got, end: const AttemptDone());
  }

  /// The head again, checked against the digest of what was sniffed, through
  /// [recover] like any body read. Null when the body is over or the bytes
  /// differ (that is a cut).
  Future<Uint8List?> refetchHead(PumpRecover recover) async {
    final want = _p.headLength;
    final all = BytesBuilder(copy: false);
    var stored = false;
    final done = await recover.run(() async {
      while (all.length < want) {
        final from = all.length;
        final to = math.min(from + _hub.limits.chunkBytes, want) - 1;
        final o = await open(from, to);
        final chunk = o.chunk;
        if (chunk == null) return o.stop!;
        stored = stored || chunk.fromStore;
        final r = await consume(chunk, to - from + 1, (b) async => all.add(b));
        closeHandle();
        if (r.end is! AttemptDone) return r.end;
      }
      return const AttemptDone();
    });
    if (!done) return null;
    final bytes = all.takeBytes();
    final same = await _p.headMatches(bytes);
    if (gone()) return null;
    if (same) {
      _p.headFromStore = stored;
      return bytes;
    }
    recover.fail(refusal(ProxyRefusal.headChanged));
    return null;
  }
}
