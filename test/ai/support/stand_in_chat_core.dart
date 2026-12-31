import 'dart:async';

import 'package:hilody/src/ai/domain/chat_core.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/driver_results.dart';
import 'package:hilody/src/ai/domain/loop/loop_ports.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/output/chat_outcome.dart';
import 'package:hilody/src/ai/domain/send_result.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool_registry.dart';

import 'stand_in_tools.dart';

typedef DriverScript = Future<void> Function(StandInChatDriver driver);

/// A chat engine that runs nothing: it records what the app asks of it, and a
/// test scripts what its drivers report back.
class StandInChatCore extends ChatCore {
  StandInChatCore();

  /// Every command in order, as `<command> <conversation id>`.
  final log = <String>[];
  final requests = <PrepareRequest>[];
  final drivers = <StandInChatDriver>[];

  /// The driver made last.
  StandInChatDriver get driverNow => drivers.last;

  /// The answers given to cards, and what every one of them returns.
  final answers =
      <({String command, String callId, List<int>? shownTrackIds})>[];
  CardAnswer answer = CardAnswer.notPending;

  /// What [prepare] refuses with, while set.
  SendResult? failure;

  /// Leaves out the data that follows each chip, which no engine may do.
  bool dropChipData = false;

  Completer<void>? holdDispose;

  /// In place of writing recovery: call [StandInChatDriver.recovered] to
  /// report it written.
  DriverScript? onRecover;
  DriverScript? onInspect;
  DriverScript? onStop;

  /// The turn of an accepted message; it has ended at once when unset.
  DriverScript? onSend;

  @override
  Iterable<AiToolProvider> get toolProviders => const [standInToolProvider];

  @override
  ChatDriver driver({
    required int conversationId,
    required LoopStore store,
    required ModelRoundRunner runner,
    required LoopEnvironment env,
    bool recoveryPending = false,
    void Function()? onRecovered,
    void Function(Object error, StackTrace stack)? onInternalError,
  }) {
    final driver = StandInChatDriver(
      this,
      conversationId: conversationId,
      store: store,
      env: env,
      recoveryPending: recoveryPending,
      onRecovered: onRecovered,
    );
    drivers.add(driver);
    return driver;
  }

  @override
  Future<PreparedMessage> prepare(PrepareRequest request) async {
    requests.add(request);
    log.add('prepare ${request.conversation.id}');
    final refusal = failure;
    if (refusal != null) return PreparedMessage.failed(refusal);
    final skill = request.skill;
    return PreparedMessage.ok([
      if (skill != null)
        SkillPart(
          source: skill.source,
          id: skill.id,
          name: skill.name,
          tools: skill.tools,
          content: [TextPart(skill.instructions)],
        ),
      for (final chip in request.chips) ...[
        chip,
        if (!dropChipData)
          DataPart(
            source: switch (chip.kind) {
              ChipKind.nowPlaying => DataSource.nowPlaying,
              ChipKind.album => DataSource.album,
              _ => DataSource.track,
            },
            text: 'data of ${chip.label}',
          ),
      ],
      if (request.text.isNotEmpty) TextPart(request.text),
    ], request.text);
  }
}

class StandInChatDriver extends ChatDriver {
  StandInChatDriver(
    this.core, {
    required this.conversationId,
    required this.store,
    required this.env,
    required this.recoveryPending,
    this.onRecovered,
  });

  final StandInChatCore core;
  final LoopStore store;
  final LoopEnvironment env;
  final void Function()? onRecovered;

  @override
  final int conversationId;

  @override
  bool recoveryPending;

  @override
  TurnState turnState = TurnState.idle;

  @override
  ChatOutcomeView? lastView;

  final _states = StreamController<TurnState>.broadcast();
  final _live = StreamController<({int messageId, String text})>.broadcast();
  bool closed = false;

  /// Whether a [runExclusive] body is running.
  bool get exclusive => _exclusive > 0;
  var _exclusive = 0;

  /// Runs before the body of each [runExclusive].
  Future<void> Function()? beforeExclusive;

  @override
  Stream<TurnState> get states => _states.stream;

  @override
  Stream<({int messageId, String text})> get liveText => _live.stream;

  void emit(TurnState state, {ChatOutcomeView? view}) {
    turnState = state;
    lastView = view;
    if (!closed) _states.add(state);
  }

  void emitLive(int messageId, String text) {
    if (!closed) _live.add((messageId: messageId, text: text));
  }

  /// Reports recovery as written.
  void recovered() {
    recoveryPending = false;
    onRecovered?.call();
  }

  void _log(String command) => core.log.add('$command $conversationId');

  @override
  Future<DriverStart> send(List<AiPart> parts) async {
    if (closed) return const DriverClosed();
    if (exclusive) return const DriverBusy();
    _log('send');
    final id = await store.appendUser(conversationId, parts);
    return DriverStarted(
      core.onSend?.call(this) ?? Future<void>.value(),
      userMessageId: id,
    );
  }

  @override
  Future<DriverStart> retry() async {
    _log('retry');
    return const DriverClosed();
  }

  @override
  Future<CardAnswer> allow(String callId, {List<int>? shownTrackIds}) async {
    _log('allow');
    core.answers.add((
      command: 'allow',
      callId: callId,
      shownTrackIds: shownTrackIds,
    ));
    return core.answer;
  }

  @override
  Future<CardAnswer> deny(String callId) async {
    _log('deny');
    core.answers.add((command: 'deny', callId: callId, shownTrackIds: null));
    return core.answer;
  }

  @override
  Future<void> stop() async {
    _log('stop');
    await core.onStop?.call(this);
  }

  @override
  Future<T?> runExclusive<T>(Future<T> Function() body) async {
    if (closed) return null;
    _log('runExclusive');
    _exclusive++;
    try {
      await beforeExclusive?.call();
      return await body();
    } finally {
      _exclusive--;
    }
  }

  @override
  Future<void> applyPermission() async => _log('applyPermission');

  @override
  Future<void> recover() async {
    _log('recover');
    final script = core.onRecover;
    if (script != null) return script(this);
    recovered();
  }

  @override
  Future<void> inspect() async {
    _log('inspect');
    await core.onInspect?.call(this);
  }

  @override
  Future<void> flushLive() async => _log('flushLive');

  @override
  Future<void> dispose() async {
    _log('dispose');
    closed = true;
    await core.holdDispose?.future;
    _log('disposed');
    unawaited(_states.close());
    unawaited(_live.close());
  }
}
