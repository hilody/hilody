import 'dart:async';

import 'package:logging/logging.dart';

import '../../../playback/domain/remote_playback.dart';
import 'attempt.dart';
import 'playthrough.dart';
import 'playthroughs.dart';
import 'proxy_refusal.dart';
import 'recover_action.dart';
import 'silence_deadline.dart';
import 'stream_refresh.dart';

final _log = Logger('online.proxy');

/// What a body does after a failed try: reconnect at the byte it has reached
/// (capped backoff, until the silence deadline), reopen after a refresh, or
/// give up with a record. Only this class and the lock / drop checks of the
/// source end a body with a failure.
class PumpRecover {
  PumpRecover({
    required this.hub,
    required this.p,
    required this.deadline,
    required this.gone,
    required this.cut,
    required this.pos,
  });

  final Playthroughs hub;
  final Playthrough p;
  final SilenceDeadline deadline;
  final bool Function() gone;
  final void Function(RemoteFailure failure, {bool record}) cut;

  final int Function() pos; // next byte the client has not received

  int _attempts = 0;
  RemoteFailure? _lastTransient;
  int? _refreshedGen;
  Timer? _timer;
  Completer<void>? _sleeping;

  /// Bytes went out: the next trouble starts a new incident.
  void progress() {
    _attempts = 0;
    _lastTransient = null;
    _refreshedGen = null;
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    final s = _sleeping;
    _sleeping = null;
    if (s != null && !s.isCompleted) s.complete();
  }

  /// Runs [attempt] until it is done. False when the body is over (cut,
  /// stopped or ended), with the record written before this returns.
  Future<bool> run(Future<Attempt> Function() attempt) async {
    while (!gone()) {
      final a = await attempt();
      if (gone()) return false;
      switch (a) {
        case AttemptDone():
          return true;
        case AttemptOver():
          return false;
        case Setback():
          if (!await _after(a)) return false;
      }
    }
    return false;
  }

  /// Ends the body with [failure], recorded first. A track failure marks the
  /// stream dead (no more upstream requests).
  bool fail(RemoteFailure failure, {bool dead = true}) {
    if (dead && failure.kind == RemoteFailureKind.track) p.dead = failure;
    cut(failure);
    return false;
  }

  /// The refreshed answer is another file: this playthrough serves no more
  /// (the next open sniffs the new variant), but the track is not bad.
  bool _retire() {
    final failure = _plain(RemoteFailureKind.busy, codeSizeChanged);
    p.dead = failure;
    return fail(failure, dead: false);
  }

  /// Another body ended this stream: say so for this one too, and leave a
  /// record when none is left.
  bool _over() {
    final d = p.dead;
    if (d != null && !p.ended) cut(d, record: hub.memory.of(p.url) == null);
    return false;
  }

  RemoteFailure _plain(RemoteFailureKind kind, String code) => plainFailure(
    kind,
    p.installId,
    hub.installs.nameOf(p.installId) ?? '',
    code,
  );

  Future<bool> _after(Setback s) async {
    if (gone()) return false;
    if (s.failure.code == codeUnreachable) {
      p.noteUnreachable();
    } else {
      p.noteSetback();
    }
    if (s.spent) {
      // A spent request budget makes the failing try itself meaningless ("no
      // request left"): the failure before it is the real one. A spent try
      // that is a real retryable failure (the HLS body before the song is
      // open) is itself the last one.
      final last = classifySetback(s) == RecoverAction.retry
          ? s.failure
          : _lastTransient;
      return last != null
          ? fail(last, dead: false)
          : fail(s.failure, dead: !s.partial);
    }
    switch (classifySetback(s)) {
      case RecoverAction.retry:
        return _retry(s);
      case RecoverAction.forbidden:
        return _forbidden(s);
      case RecoverAction.sizeChanged:
        // A refreshed answer may be another variant: busy, the engine
        // reloads at the position. Without a refresh the file is wrong.
        return p.answerGen > 1 ? _retire() : fail(s.failure);
      case RecoverAction.cut:
        return fail(s.failure, dead: !s.partial);
    }
  }

  Future<bool> _retry(Setback s) async {
    final prior = _lastTransient;
    _lastTransient = s.failure;
    final left = deadline.left();
    // A try that only ran into the deadline: keep the failure before it.
    if (left <= Duration.zero) return fail(prior ?? s.failure, dead: false);
    _attempts++;
    final delay = hub.limits.reconnectWait(_attempts);
    _log.info(
      'reconnect $_attempts ${s.failure.code ?? s.failure.kind.name} '
      'at ${pos()} (${p.installId})',
    );
    await _sleep(delay < left ? delay : left);
    if (gone()) return false;
    if (deadline.left() <= Duration.zero) return fail(s.failure, dead: false);
    return true;
  }

  Future<void> _sleep(Duration d) {
    final c = _sleeping = Completer<void>();
    _timer = hub.clock.timer(d, () {
      if (!c.isCompleted) c.complete();
    });
    return c.future.whenComplete(() {
      _timer?.cancel();
      _timer = null;
      _sleeping = null;
    });
  }

  Future<bool> _forbidden(Setback s) async {
    // The request used an older answer: the current one may be fine.
    if (s.gen < p.answerGen) return true;
    final refresh = p.refresh;
    if (_refreshedGen == s.gen || refresh == null) return fail(s.failure);
    final result = await refresh.refresh(
      RefreshCause.forbidden,
      deadline: deadline.at,
    );
    if (gone()) return false;
    _log.info('refresh forbidden ${result.runtimeType} (${p.installId})');
    switch (result) {
      case Refreshed(:final gen):
        _refreshedGen = gen;
        return true;
      case RefreshFailed(:final failure):
        // A refresh that ended on the network, not on the answer, says
        // nothing about the track.
        return switch (classifySetback(Setback(failure, gen: s.gen))) {
          RecoverAction.sizeChanged => _retire(),
          RecoverAction.retry => fail(failure, dead: false),
          _ => fail(failure),
        };
      case RefreshAbandoned():
        return _over();
      case RefreshRefused(:final why):
        switch (why) {
          case RefreshRefusal.ended:
            return _over();
          case RefreshRefusal.noTime:
            return fail(
              _plain(RemoteFailureKind.busy, codeTimeout),
              dead: false,
            );
          case RefreshRefusal.capSpent || RefreshRefusal.earlyDone:
            return fail(s.failure);
        }
    }
  }
}
