export 'driver_results.dart';

import 'dart:async';

import '../../../plugins/domain/package/chat_spec.dart';
import '../chat_core.dart';
import '../conversation/ai_message.dart';
import '../conversation/parts.dart';
import '../input/system_prompt.dart';
import '../output/ai_error_code.dart';
import '../output/chat_outcome.dart';
import '../permission.dart';
import '../tools/ai_tool.dart';
import 'card_answers.dart';
import 'card_results.dart';
import 'chat_loop.dart';
import 'driver_results.dart';
import 'flight_gate.dart';
import 'loop_actions.dart';
import 'loop_context.dart';
import 'loop_ports.dart';
import 'loop_state.dart';
import 'may_execute.dart';
import 'model_round.dart';
import 'round_halt.dart';
import 'tool_batch.dart';
import 'turn_inspector.dart';

/// Runs the turns of one conversation. One in-flight future at most: a
/// second trigger while it runs is dropped, so two model rounds never run
/// at once. Pure Dart; the store, the plugin runner and the settings come in
/// as ports.
///
/// The flight ends when the turn is done, failed, stopped, or waits for the
/// user's answer on a card. Allow, Deny and Retry start the next flight.
/// Nothing starts a model round on its own after launch.
class LoopDriver implements ChatDriver {
  LoopDriver({
    required this.conversationId,
    required LoopStore store,
    required ModelRoundRunner runner,
    required LoopEnvironment env,
    DateTime Function()? now,
    Duration toolTimeout = defaultToolTimeout,
    Duration writeGrace = const Duration(seconds: 5),
    Duration liveFlushInterval = const Duration(seconds: 1),
    String Function()? newBoundary,
    this.onInternalError,
    this._recoveryPending = false,
    this._onRecovered,
    this.loop = const ChatLoop(),
  }) : _store = store,
       _env = env,
       _runner = runner {
    _ctx = LoopContext(
      conversationId: conversationId,
      store: store,
      runner: runner,
      env: env,
      now: now ?? DateTime.now,
      toolTimeout: toolTimeout,
      writeGrace: writeGrace,
      newBoundary: newBoundary ?? newChatBoundary,
      report: _report,
      emitLive: (id, text) {
        if (!_live.isClosed) _live.add((messageId: id, text: text));
      },
      liveFlushInterval: liveFlushInterval,
    );
    _round = ModelRound(_ctx);
    _tools = ToolBatch(_ctx);
    _cards = CardAnswers(_ctx);
    _inspector = TurnInspector(
      ctx: _ctx,
      loop: loop,
      cards: _cards,
      blocked: _inspectBlocked,
      epoch: () => _inspectEpoch,
      setState: _setState,
      setView: (v) => _lastView = v,
      report: _report,
    );
  }

  @override
  final int conversationId;
  final ChatLoop loop;
  final LoopStore _store;
  final LoopEnvironment _env;
  final ModelRoundRunner _runner;
  final void Function()? _onRecovered;

  /// Called with every failure the driver caught instead of throwing.
  final void Function(Object error, StackTrace stack)? onInternalError;
  late final LoopContext _ctx;
  late final ModelRound _round;
  late final ToolBatch _tools;
  late final CardAnswers _cards;
  late final TurnInspector _inspector;

  final _states = StreamController<TurnState>.broadcast();
  final _live = StreamController<({int messageId, String text})>.broadcast();
  TurnState _state = TurnState.idle;
  ChatOutcomeView? _lastView;

  final _gate = FlightGate();
  bool _disposed = false;
  bool _recoveryPending;

  /// The stop comes from the user's Stop (not a switch, open or dispose).
  bool _userStop = false;

  /// Incremented on every user Stop so an answer whose write overlapped a Stop
  /// cannot kick a fresh flight after that Stop finishes.
  int _stopEpoch = 0;

  /// True while a user Stop close is in flight (before failure can record Stop
  /// debt). Answers that start during this window see the stop even if their
  /// write commits before debt is recorded.
  bool _stopClosing = false;

  /// Monotonic counter incremented on every flight claim, user Stop, or
  /// disposal so an overlapping `inspect()` discards stale results.
  int _inspectEpoch = 0;

  @override
  TurnState get turnState => _state;

  /// Changes of [turnState].
  @override
  Stream<TurnState> get states => _states.stream;

  /// Streamed text of the round in flight, so the list need not rebuild per
  /// delta.
  @override
  Stream<({int messageId, String text})> get liveText => _live.stream;

  /// The card the last round ended with (an error or a block), if any.
  @override
  ChatOutcomeView? get lastView => _lastView;

  /// Whether startup restart recovery for this conversation has not yet
  /// committed.
  @override
  bool get recoveryPending => _recoveryPending;

  /// The one in-flight future; null when no turn runs.
  Future<void>? get inFlight => _gate.current?.future;

  // ── Triggers ───────────────────────────────────────────────────────────

  /// Sends a user message and runs the turn. Refused ([DriverBusy]) while a
  /// turn is in flight. Cards still pending are denied: they are valid until
  /// the next user message.
  @override
  Future<DriverStart> send(List<AiPart> parts) async {
    if (_disposed) return const DriverClosed();
    final flight = _reserve();
    if (flight == null) return const DriverBusy();
    final int id;
    try {
      if (_recoveryPending && !(await _recoverInFlight()).ok) {
        final queuedStop = _gate.userStopPending || _userStop;
        if (queuedStop) _markStopDebt();
        _lastView = internalErrorView;
        _setState(TurnState.error);
        if (queuedStop) {
          _gate.consumeUserStop();
        } else {
          _gate.clearUserStop();
        }
        _release(flight);
        return const DriverFailed();
      }
      id = (await _store.closeOpenCards(
        conversationId,
        skipParts: _newMessageSkipParts,
        appendUser: parts,
      ))!;
    } on Object catch (e, s) {
      _report(e, s);
      final queuedStop = _gate.userStopPending || _userStop;
      if (queuedStop) {
        _markStopDebt();
        _lastView = internalErrorView;
        _setState(TurnState.error);
        _gate.consumeUserStop();
        _release(flight);
        return const DriverFailed();
      }
      final woke = _gate.takeWake();
      _gate.clearUserStop();
      _release(flight);
      if (woke && _gate.startNow()) _kick();
      return const DriverFailed();
    }
    _clearStopDebt();
    unawaited(_fly(flight));
    return DriverStarted(flight.future, userMessageId: id);
  }

  /// Goes on with the latest turn: runs the round that failed or was
  /// stopped, runs calls the user allowed, or starts the next round.
  @override
  Future<DriverStart> retry() async {
    if (_disposed) return const DriverClosed();
    final flight = _reserve();
    if (flight == null) return const DriverBusy();
    unawaited(
      _fly(
        flight,
        body: () async {
          final hadStopDebt = _hasStopDebt;
          if (_recoveryPending) {
            final res = await _recoverInFlight();
            if (!res.ok) {
              _lastView = internalErrorView;
              await _finish(TurnState.error);
              return;
            }
            if (hadStopDebt && !res.interrupted) {
              await _finish(TurnState.idle, endTurn: true);
              return;
            }
          } else if (hadStopDebt) {
            final outcome = await _closeStopDebt(checkInterrupted: true);
            if (outcome == _StopCloseOutcome.failed) {
              _lastView = internalErrorView;
              await _finish(TurnState.error);
              return;
            }
            if (outcome == _StopCloseOutcome.stopped) {
              await _finish(TurnState.idle, endTurn: true);
              return;
            }
          }
          try {
            await _healStrayStreaming();
          } on Object catch (e, s) {
            _report(e, s);
          }
          await _pump(fromRetry: true);
        },
      ),
    );
    return DriverStarted(flight.future);
  }

  /// The user allows the pending call [callId]. The Allow is bound to the
  /// call as stored now (its name and arguments, in this conversation; the
  /// tool does not run if they differ at execution) and, when [shownTrackIds]
  /// is passed from a previewed card, restricts writes to those songs.
  @override
  Future<CardAnswer> allow(String callId, {List<int>? shownTrackIds}) async {
    if (!await _ensureReadyForAnswer()) return CardAnswer.notPending;
    final stopEpoch = _stopEpoch;
    final sawStop = _userStopActive;
    final found = await _cards.pendingCard(callId);
    if (found == null) return CardAnswer.notPending;
    final (snap, card, call) = found;
    if (cardExpired(card.createdAt, _ctx.now())) {
      final res = await _cards.answer(
        card,
        call,
        expiredText,
        ConfirmStatus.expired,
      );
      if (res == AnswerWrite.failed) return CardAnswer.notPending;
      if (res == AnswerWrite.moved) {
        final AiMessage? fresh;
        try {
          fresh = await _cards.openCardById(card.id);
        } on Object catch (e, s) {
          _report(e, s);
          return CardAnswer.notPending;
        }
        if (fresh == null || fresh.state != AiMessageState.pending) {
          return CardAnswer.notPending;
        }
        final retryCall = callOf(fresh);
        if (retryCall == null ||
            await _cards.answer(
                  fresh,
                  retryCall,
                  expiredText,
                  ConfirmStatus.expired,
                ) !=
                AnswerWrite.won) {
          return CardAnswer.notPending;
        }
      }
      // The answer may have been the last one the turn waited for.
      _kickAfterAnswer(callId, stopEpoch, sawStop);
      return CardAnswer.expired;
    }
    final tool = _env.registry.byName(call.name);
    if (tool != null &&
        tool.risk == ToolRisk.write &&
        snap.conversation.permission == AiPermission.readOnly) {
      await _cards.answer(
        card,
        call,
        notAllowedNowText(ExecRefusal.readOnly),
        ConfirmStatus.denied,
        reason: ExecRefusal.readOnly.code,
      );
      return CardAnswer.refused;
    }
    final won = await _store.approve(
      card.id,
      approvalHash: callHash(call),
      approvedTrackIds: shownTrackIds?.toSet().toList(),
    );
    if (!won) return CardAnswer.notPending;
    _kickAfterAnswer(callId, stopEpoch, sawStop);
    return CardAnswer.accepted;
  }

  /// The user declines the pending call [callId]; the model is told.
  @override
  Future<CardAnswer> deny(String callId) async {
    if (!await _ensureReadyForAnswer()) return CardAnswer.notPending;
    final stopEpoch = _stopEpoch;
    final sawStop = _userStopActive;
    final found = await _cards.pendingCard(callId);
    if (found == null) return CardAnswer.notPending;
    final (_, card, call) = found;
    final res = await _cards.answer(
      card,
      call,
      deniedByUserText,
      ConfirmStatus.denied,
      reason: 'user',
    );
    if (res == AnswerWrite.failed) return CardAnswer.notPending;
    if (res == AnswerWrite.moved) {
      final AiMessage? fresh;
      try {
        fresh = await _cards.openCardById(card.id);
      } on Object catch (e, s) {
        _report(e, s);
        return CardAnswer.notPending;
      }
      if (fresh == null || fresh.state != AiMessageState.pending) {
        return CardAnswer.notPending;
      }
      final retryCall = callOf(fresh);
      if (retryCall == null ||
          await _cards.answer(
                fresh,
                retryCall,
                deniedByUserText,
                ConfirmStatus.denied,
                reason: 'user',
              ) !=
              AnswerWrite.won) {
        return CardAnswer.notPending;
      }
    }
    _kickAfterAnswer(callId, stopEpoch, sawStop);
    return CardAnswer.accepted;
  }

  /// Stops the turn: the text streamed so far stays, a write that has not
  /// started writing is cancelled before it mutates, a write already writing
  /// finishes (up to the tool timeout plus the write grace; a hung write past
  /// the grace cannot be killed in Dart, only kept from running anything after
  /// it), later calls are `skipped`, and no next round starts. Completes when
  /// the turn future has ended. While a switch ([runExclusive]) holds the
  /// gate, it may also wait for the short switch body queued before it. Must
  /// not be awaited from inside a [runExclusive] body.
  @override
  Future<void> stop() async {
    if (_disposed) return;
    _stopEpoch++;
    _inspectEpoch++;
    if (_gate.busy) {
      _gate.userStopPending = true; // the releaser acts on it
      await _stopActive(byUser: true);
      await _gate.current?.future; // the parked-stop flight, if started
      return;
    }
    final parked = _reserve();
    if (parked == null) {
      _gate.userStopPending = true;
      await _stopActive(byUser: true);
      await _gate.current?.future;
      return;
    }
    await _fly(parked, body: _stopBody);
  }

  Future<void> _stopBody({
    bool priorError = false,
    ChatOutcomeView? priorView,
  }) async {
    if (_recoveryPending) {
      if (!(await _recoverInFlight(forStop: true)).ok) {
        _lastView = internalErrorView;
        await _finish(TurnState.error);
        return;
      }
    } else if (!await _closeStopped()) {
      _lastView = internalErrorView;
      await _finish(TurnState.error);
      return;
    }
    if (priorError) {
      _lastView = priorView;
      await _finish(TurnState.error, endTurn: true);
      return;
    }
    await _finish(TurnState.idle, endTurn: true);
  }

  /// Acts on a user Stop recorded while the gate was taken (call right after
  /// releasing it): drops waiting answers and ends the turn.
  Future<void> _endPendingUserStop() async {
    _stopEpoch++;
    _inspectEpoch++;
    _gate.consumeUserStop();
    if (_disposed) {
      _markStopDebt();
      return;
    }
    final priorError = _state == TurnState.error;
    final priorView = _lastView;
    final parked = _reserve();
    if (parked == null) {
      _markStopDebt();
      return;
    }
    await _fly(
      parked,
      body: () => _stopBody(priorError: priorError, priorView: priorView),
    );
  }

  /// Runs [body] while no turn step runs and none can start. A round or tool
  /// run in flight is stopped and awaited first; a turn that only waits on
  /// cards is left as it is. Null when the driver is closed.
  ///
  /// The [body] must not await [stop] or [dispose]: both wait for the gate
  /// the body holds, so the await never completes.
  @override
  Future<T?> runExclusive<T>(Future<T> Function() body) async {
    if (_disposed) return null;
    var flight = _reserve(clearView: false);
    _gate.exclusiveWaiting++;
    try {
      while (flight == null) {
        await _stopActive();
        if (_disposed) return null;
        flight = _reserve(clearView: false);
      }
    } finally {
      _gate.exclusiveWaiting--;
    }
    try {
      return await body();
    } finally {
      _release(flight);
      if (_gate.userStopPending) {
        await _endPendingUserStop();
      } else {
        // An answer that landed during the body found the gate taken: run it.
        final woke = _gate.takeWake() | _gate.takeDeferred();
        if (woke) {
          if (_gate.startNow()) _kick();
        } else if (_state != TurnState.error || _lastView == null) {
          await inspect();
        }
      }
    }
  }

  /// Stops the flight in flight, if any, and waits for it.
  Future<void> _stopActive({bool byUser = false}) async {
    final flight = _gate.current;
    if (flight == null) return;
    if (byUser) _userStop = true;
    _ctx.stopRequested = true;
    _runner.cancel();
    await flight.future;
  }

  /// The chat's permission was changed to read-only: write calls still
  /// pending or allowed and not run are denied at once. While restart recovery
  /// or an uncommitted Stop is still outstanding, cleanup waits behind it so
  /// original cards are never overwritten before recovery or Stop commits.
  @override
  Future<void> applyPermission() async {
    if ((_recoveryPending || _hasStopDebt) &&
        !await _ensureReadyForAnswer(waitDuringStopClose: true)) {
      return;
    }
    await _cards.denyOpenWrites();
    await inspect();
  }

  /// Skips open cards of the latest round when restart recovery finds an
  /// unstarted `allowed` card (D5 + D6) or an interrupted barrier from a
  /// partial recovery, in one transaction. A round with only `pending` cards
  /// stays untouched. Call once per conversation per app run before its first
  /// armed action; on failure, recovery stays pending and the driver ends in
  /// error with [internalErrorView] so no armed action can run old calls.
  Future<bool> recoverAfterRestart() async {
    if (_disposed) return false;
    final flight = _reserve();
    if (flight == null) return false;
    var ok = false;
    await _fly(
      flight,
      body: () async {
        final hadStopDebt = _hasStopDebt;
        ok = (await _recoverInFlight()).ok;
        if (!ok) {
          _lastView = internalErrorView;
          await _finish(TurnState.error);
        } else if (hadStopDebt) {
          await _finish(TurnState.idle, endTurn: true);
        }
      },
    );
    return ok;
  }

  /// Attempts to commit an uncommitted session-scoped Stop once before
  /// inspecting the conversation (for example when opening a conversation
  /// whose previous driver failed to close its cards on Stop). On failure,
  /// leaves the driver in [TurnState.error] with [internalErrorView] and the
  /// Stop debt intact.
  Future<bool> settlePendingStop() async {
    if (_disposed || !_hasStopDebt) return true;
    final flight = _reserve();
    if (flight == null) return false;
    var ok = false;
    await _fly(
      flight,
      body: () async {
        if (!_hasStopDebt) {
          ok = true;
          return;
        }
        ok = await _closeStopped();
        if (!ok) {
          _lastView = internalErrorView;
          await _finish(TurnState.error);
          return;
        }
        await _finish(TurnState.idle, endTurn: true);
      },
    );
    return ok;
  }

  @override
  Future<void> recover() =>
      _recoveryPending ? recoverAfterRestart() : settlePendingStop();

  Future<bool> _ensureReadyForAnswer({bool waitDuringStopClose = false}) async {
    while (_recoveryPending ||
        (_hasStopDebt && (waitDuringStopClose || !_stopClosing))) {
      if (_disposed) return false;
      final flight = _reserve();
      if (flight == null) {
        await _gate.current?.future;
        if (!_recoveryPending && !_hasStopDebt) return !_disposed;
        continue;
      }
      var ok = false;
      await _fly(
        flight,
        body: () async {
          final hadStopDebt = _hasStopDebt;
          if (_recoveryPending) {
            if (!(await _recoverInFlight()).ok) {
              _lastView = internalErrorView;
              await _finish(TurnState.error);
              return;
            }
            ok = true;
            if (hadStopDebt) {
              await _finish(TurnState.idle, endTurn: true);
            }
            return;
          }
          if (hadStopDebt) {
            if (!await _closeStopped()) {
              _lastView = internalErrorView;
              await _finish(TurnState.error);
              return;
            }
            ok = true;
            await _finish(TurnState.idle, endTurn: true);
            return;
          }
          ok = true;
        },
      );
      if (!ok) return false;
      await inspect();
    }
    return !_disposed;
  }

  Future<({bool ok, bool interrupted})> _recoverInFlight({
    bool forStop = false,
  }) async {
    final prevClosing = _stopClosing;
    if (forStop) _stopClosing = true;
    final stopToken = (forStop || _hasStopDebt) ? _markStopDebt() : null;
    try {
      final snap = await _ctx.snapshot();
      final transcript = snap?.transcript;
      final stopping = stopToken != null;
      if (snap == null || transcript == null) {
        if (stopToken != null) _clearStopDebt(token: stopToken);
        _recoveryPending = false;
        _onRecovered?.call();
        return (ok: true, interrupted: false);
      }
      final interrupted = _hasInterruptedBarrier(transcript);
      final targets = _recoveryTargets(transcript);
      if (targets.isNotEmpty) {
        final String text;
        final String? reason;
        if (transcript.hitLimit) {
          text = limitSkippedText;
          reason = null;
        } else if (transcript.hitTooLarge) {
          text = tooLargeSkippedText;
          reason = AiErrorCode.tooLarge.wire;
        } else {
          final last = transcript.assistants.lastOrNull;
          final cards = last == null
              ? transcript.rows
              : transcript.cardsOf(last);
          final halt = haltedRoundSkip(cards);
          text = halt?.text ?? interruptedSkippedText;
          reason = halt != null ? halt.reason : 'interrupted';
        }
        await _store.closeOpenCards(
          conversationId,
          skipParts: (card) {
            final call = callOf(card);
            if (call == null) return null;
            return skippedParts(
              card,
              call,
              text,
              reason: reason,
              isSource: _ctx.isSourceCall(call),
            );
          },
        );
        if (stopToken != null) _clearStopDebt(token: stopToken);
      } else if (stopping) {
        await _store.closeOpenCards(
          conversationId,
          skipParts: _stoppedSkipParts,
        );
        _clearStopDebt(token: stopToken);
      } else if (snap.conversation.permission == AiPermission.readOnly) {
        await _cards.denyOpenWrites();
      }
      // Keep answers gated until deferred read-only cleanup finishes; the
      // recovery flight does not pump wakes recorded while it holds the gate.
      _recoveryPending = false;
      _onRecovered?.call();
      return (ok: true, interrupted: interrupted);
    } on Object catch (e, s) {
      _report(e, s);
      _recoveryPending = true;
      return (ok: false, interrupted: false);
    } finally {
      _stopClosing = prevClosing;
    }
  }

  bool _hasInterruptedBarrier(LoopTranscript transcript) {
    final last = transcript.assistants.lastOrNull;
    final cards = last == null ? transcript.rows : transcript.cardsOf(last);
    for (final c in cards) {
      if (c.role == AiMessageRole.tool && c.state == AiMessageState.running) {
        return true;
      }
      if (isInterruptedBarrier(c)) return true;
    }
    return false;
  }

  List<AiMessage> _recoveryTargets(LoopTranscript transcript) {
    if (transcript.hitLimit || transcript.hitTooLarge) {
      return [
        for (final r in transcript.rows)
          if (r.role == AiMessageRole.tool &&
              (r.state == AiMessageState.allowed ||
                  r.state == AiMessageState.pending))
            r,
      ];
    }
    final last = transcript.assistants.lastOrNull;
    final cards = last == null ? transcript.rows : transcript.cardsOf(last);
    final open = [
      for (final c in cards)
        if (c.role == AiMessageRole.tool &&
            (c.state == AiMessageState.allowed ||
                c.state == AiMessageState.pending))
          c,
    ];
    if (open.isEmpty) return const [];
    final hasAllowedOrRunning = cards.any(
      (c) =>
          c.role == AiMessageRole.tool &&
          (c.state == AiMessageState.allowed ||
              c.state == AiMessageState.running),
    );
    if (hasAllowedOrRunning) return open;
    final halt = haltedRoundSkip(cards);
    if (halt != null && halt.reason == 'interrupted') return open;
    return const [];
  }

  /// Reads the stored turn and sets [turnState] without running anything
  /// (call it when a conversation opens). Cards past 24 hours are marked
  /// expired. Returns what a tap could do next; null while a turn runs,
  /// restart recovery is pending, an uncommitted Stop debt stays open, or a
  /// flight or Stop supersedes the inspection.
  @override
  Future<LoopAction?> inspect() => _inspector.inspect();

  /// Writes the streamed text so far (the app goes to the background).
  @override
  Future<void> flushLive() => _round.flushLive();

  /// Closes the driver: a round or tool run in flight is stopped and awaited
  /// (calls that did not run are skipped), cards waiting for an answer stay
  /// pending. Nothing starts after this is called. Must not be awaited from
  /// inside a [runExclusive] body.
  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _inspectEpoch++;
    await _stopActive();
    await _states.close();
    await _live.close();
  }

  // ── Flight ─────────────────────────────────────────────────────────────

  /// Claims the single flight, or null when one is running.
  Completer<void>? _reserve({bool clearView = true}) => _gate.reserve(
    onClaim: () {
      _inspectEpoch++;
      _ctx.stopRequested = false;
      _userStop = false;
      if (clearView) _lastView = null;
    },
  );

  bool _inspectBlocked() =>
      _disposed ||
      _gate.busy ||
      _recoveryPending ||
      _hasStopDebt ||
      _gate.userStopPending;

  bool get _userStopActive =>
      _stopClosing || _gate.userStopPending || _userStop;

  bool get _hasStopDebt => _env.stopDebt.hasDebt(conversationId);

  /// Kicks the pump after an answer write commits unless a user Stop
  /// overlapped the answer (including while queued behind a switch or flight)
  /// and already finished cleanly (without debt). When Stop debt is present,
  /// still kicks so `_pump` retries the Stop close.
  void _kickAfterAnswer(String callId, int stopEpoch, bool sawStop) {
    final stoppedDuringWrite =
        sawStop || _userStopActive || _stopEpoch != stopEpoch;
    if (!stoppedDuringWrite || _hasStopDebt) _kick(callId);
  }

  int _markStopDebt() => _env.stopDebt.mark(conversationId);

  void _clearStopDebt({int? token}) =>
      _env.stopDebt.clear(conversationId, token: token);

  List<AiPart>? _interruptedSkipParts(AiMessage card) {
    final call = callOf(card);
    if (call == null) return null;
    return skippedParts(
      card,
      call,
      interruptedSkippedText,
      reason: 'interrupted',
      isSource: _ctx.isSourceCall(call),
    );
  }

  List<AiPart>? _stoppedSkipParts(AiMessage card) {
    final call = callOf(card);
    if (call == null) return null;
    return [
      ...skippedParts(
        card,
        call,
        stoppedByUserText,
        status: ConfirmStatus.denied,
        reason: 'stopped',
        isSource: _ctx.isSourceCall(call),
      ),
      const ErrorPart(code: batchStoppedCode, kind: 'stopped'),
    ];
  }

  List<AiPart>? _newMessageSkipParts(AiMessage card) {
    final call = callOf(card);
    if (call == null) return null;
    return skippedParts(
      card,
      call,
      newMessageText,
      status: ConfirmStatus.deniedByNewMessage,
      isSource: _ctx.isSourceCall(call),
    );
  }

  Future<bool> _closeStopped() async =>
      await _closeStopDebt() != _StopCloseOutcome.failed;

  Future<_StopCloseOutcome> _closeStopDebt({
    bool checkInterrupted = false,
  }) async {
    final prevClosing = _stopClosing;
    _stopClosing = true;
    final token = _markStopDebt();
    try {
      var interrupted = false;
      if (checkInterrupted) {
        final snap = await _ctx.snapshot();
        final transcript = snap?.transcript;
        if (transcript != null && _hasInterruptedBarrier(transcript)) {
          interrupted = true;
        }
      }
      await _store.closeOpenCards(
        conversationId,
        skipParts: interrupted ? _interruptedSkipParts : _stoppedSkipParts,
      );
      _clearStopDebt(token: token);
      return interrupted
          ? _StopCloseOutcome.interrupted
          : _StopCloseOutcome.stopped;
    } on Object catch (e, s) {
      _report(e, s);
      return _StopCloseOutcome.failed;
    } finally {
      _stopClosing = prevClosing;
    }
  }

  void _release(Completer<void> flight) {
    _userStop = false;
    _gate.release(flight);
  }

  /// A user answer arrived: start a flight, or tell the one running to look
  /// again before it parks.
  void _kick([String? callId]) {
    if (_disposed) return;
    final flight = _reserve();
    if (flight == null) {
      _gate.wakeRunning(callId ?? '');
      return;
    }
    unawaited(_fly(flight));
  }

  Future<void> _fly(
    Completer<void> flight, {
    Future<void> Function()? body,
  }) async {
    try {
      await (body ?? _pump)();
    } on Object catch (e, s) {
      _report(e, s);
      _lastView = internalErrorView;
      _setState(TurnState.error);
    } finally {
      _round.resetLost();
      _release(flight);
      if (_gate.userStopPending) {
        await _endPendingUserStop();
      } else if (_gate.stopParked && _gate.takeWake() && _gate.startNow()) {
        // A wake after a parking stop branch's last look runs now; any
        // other wake is left alone.
        _kick();
      }
    }
  }

  Future<void> _pump({bool fromRetry = false}) async {
    final hadStopDebt = _hasStopDebt;
    if (_recoveryPending) {
      final res = await _recoverInFlight();
      if (!res.ok) {
        _lastView = internalErrorView;
        await _finish(TurnState.error);
        return;
      }
      if (hadStopDebt) {
        await _finish(TurnState.idle, endTurn: true);
        return;
      }
    }
    if (_hasStopDebt) {
      if (!await _closeStopped()) {
        _lastView = internalErrorView;
        await _finish(TurnState.error);
        return;
      }
      await _finish(TurnState.idle, endTurn: true);
      return;
    }
    var continueInterrupted = fromRetry;
    String? lastProgressKey;
    while (true) {
      final snap = await _ctx.snapshot();
      final transcript = snap?.transcript;
      if (snap == null || transcript == null) {
        _setState(TurnState.idle);
        return;
      }
      if (_ctx.stopRequested) {
        // Answers recorded before the read are covered by it; an Allow that
        // shows as an allowed card there is skipped, so its wake goes too.
        _gate.takeWake();
        final userAtStart = _userStop;
        if (userAtStart) {
          final closed = await _closeStopped();
          _gate.clearUserStop();
          if (!closed) {
            _lastView = internalErrorView;
            await _finish(TurnState.error);
            return;
          }
          await _finish(
            TurnState.idle,
            endTurn: true,
            turnId: transcript.turnId,
          );
          return;
        }
        final skipped = await _cards.skipAllowed(
          stoppedByUserText,
          ConfirmStatus.denied,
          onRead: (open) => _gate.dropWakesFor({
            for (final c in open)
              if (c.state == AiMessageState.allowed) ?callOf(c)?.id,
          }),
        );
        if (_userStop) {
          // Stop came in during switch cleanup: close every open card
          // atomically with the user-stop marker.
          final closed = await _closeStopped();
          _gate.clearUserStop();
          if (!closed) {
            _lastView = internalErrorView;
            await _finish(TurnState.error);
            return;
          }
          await _finish(
            TurnState.idle,
            endTurn: true,
            turnId: transcript.turnId,
          );
          return;
        }
        if (!skipped) {
          _lastView = internalErrorView;
          await _finish(TurnState.error);
          return;
        }
        final waiting =
            _gate.hasWake ||
            (await _store.openCards(conversationId)).isNotEmpty;
        if (waiting) {
          _gate.stopParked = true;
          await _finish(TurnState.awaitingConfirm);
        } else {
          await _finish(
            TurnState.idle,
            endTurn: true,
            turnId: transcript.turnId,
          );
        }
        return;
      }
      final plugin = await _env.plugin(snap.conversation);
      final settings = await _env.settings();
      final action = loop.next(
        transcript,
        settings,
        plugin?.capabilities ?? const ChatCapabilities(),
        armed: true,
        now: _ctx.now(),
        continueInterrupted: continueInterrupted,
      );
      final progressKey = _progressFingerprint(snap, action);
      if (progressKey != null && progressKey == lastProgressKey) {
        _report(
          StateError(
            'AI loop action ${action.runtimeType} made no progress '
            '(conversation=$conversationId, revision=${snap.revision})',
          ),
          StackTrace.current,
        );
        _lastView = internalErrorView;
        await _finish(TurnState.error);
        return;
      }
      lastProgressKey = progressKey;
      switch (action) {
        case Done(:final limitReached, :final tooLarge):
          if (limitReached) _lastView = limitReachedView;
          if (tooLarge) _lastView = tooLargeView;
          await _finish(
            limitReached || tooLarge ? TurnState.error : TurnState.idle,
            endTurn: true,
            turnId: transcript.turnId,
          );
          return;
        case NeedsUserTap():
          await _finish(TurnState.idle);
          return;
        case ExpireCards(:final cardIds):
          if (!await _cards.expire(snap, cardIds)) {
            _lastView = internalErrorView;
            await _finish(TurnState.error);
            return;
          }
        case AwaitConfirms():
          // An answer that came in meanwhile is picked up here (the flight
          // is released in the same step); a stop is handled at the top. Keep
          // continueInterrupted across a wake in the same retry pump until the
          // first model attempt.
          if (_ctx.stopRequested || _gate.takeWake()) {
            continue;
          }
          _setState(TurnState.awaitingConfirm);
          _release(_gate.current!);
          return;
        case HealRunning(:final cards):
          // Never loop on a row that cannot be moved.
          if (!await _tools.healRunning(cards)) {
            _lastView = internalErrorView;
            await _finish(TurnState.error);
            return;
          }
        case SkipCards(
          :final cards,
          :final text,
          :final reason,
          :final haltTurn,
        ):
          if (!await _tools.skipCards(cards, text: text, reason: reason)) {
            _lastView = internalErrorView;
            await _finish(TurnState.error);
            return;
          }
          if (haltTurn) {
            _lastView = null;
            await _finish(
              TurnState.idle,
              endTurn: true,
              turnId: transcript.turnId,
            );
            return;
          }
        case RunTools(:final cards):
          _setState(TurnState.runningTools);
          switch (await _tools.run(cards)) {
            case BatchEnd.done:
              break;
            case BatchEnd.limit:
              _lastView = limitReachedView;
              await _finish(
                TurnState.error,
                endTurn: true,
                turnId: transcript.turnId,
              );
              return;
            case BatchEnd.halt:
              _lastView = null;
              await _finish(
                TurnState.idle,
                endTurn: true,
                turnId: transcript.turnId,
              );
              return;
            case BatchEnd.failed:
              _lastView = internalErrorView;
              await _finish(TurnState.error);
              return;
          }
        case RunModel():
          continueInterrupted = false;
          _setState(TurnState.streaming);
          final result = await _round.run(snap, action);
          if (!result.goOn) {
            _lastView = result.view;
            await _finish(
              result.state,
              endTurn: true,
              turnId: transcript.turnId,
            );
            return;
          }
      }
    }
  }

  Future<void> _finish(
    TurnState state, {
    bool endTurn = false,
    int? turnId,
  }) async {
    if (endTurn) {
      final id = turnId ?? (await _ctx.snapshot())?.transcript?.turnId;
      if (id != null) {
        try {
          await _store.endTurn(id);
        } on Object catch (e, s) {
          _report(e, s);
        }
      }
    }
    _setState(state);
  }

  // ── Cards ──────────────────────────────────────────────────────────────

  /// A message left `streaming` that no round of this app owns is closed.
  Future<void> _healStrayStreaming() async {
    final snap = await _ctx.snapshot();
    final last = snap?.transcript?.assistants.lastOrNull;
    if (last != null && last.state == AiMessageState.streaming) {
      await _store.endRound(last.id, to: AiMessageState.stopped);
    }
  }

  void _setState(TurnState state) {
    if (_state == state) return;
    _state = state;
    if (!_states.isClosed) _states.add(state);
  }

  void _report(Object error, StackTrace stack) {
    final sink = onInternalError;
    if (sink != null) sink(error, stack);
  }
}

enum _StopCloseOutcome { failed, stopped, interrupted }

/// Fingerprint of a guarded pump action and the latest turn's row states.
/// Returns null for actions bounded elsewhere ([RunModel]) or intentionally
/// repeatable on wakes ([AwaitConfirms]) and terminal actions.
String? _progressFingerprint(LoopSnapshot snap, LoopAction action) {
  final kind = switch (action) {
    ExpireCards() => 'expire',
    HealRunning() => 'heal',
    SkipCards() => 'skip',
    RunTools() => 'run',
    _ => null,
  };
  if (kind == null) return null;
  final turn = snap.turn;
  final rows = <AiMessage>[
    if (turn != null) turn.user.message,
    if (turn != null) ...[for (final r in turn.rows) r.message],
  ]..sort((a, b) => a.id.compareTo(b.id));
  final states = [for (final r in rows) '${r.id}:${r.state.wire}'].join(',');
  return '$kind|${snap.revision}|$states';
}
