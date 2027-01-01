import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../foundation/async/serial_chain.dart';
import '../../library/state/play/play_requests.dart';
import '../../plugins/domain/package/chat_spec.dart';
import '../../plugins/domain/package/plugin_kind.dart';
import '../../plugins/state/plugin_logs_provider.dart';
import '../../plugins/state/plugin_run_provider.dart';
import '../../plugins/state/plugin_store_providers.dart';
import '../../database/database.dart';
import '../../plugins/data/store/plugin_row_types.dart';
import '../data/chat_turn_runner.dart';
import '../data/conversation_store.dart';
import '../data/loop_store_adapter.dart';
import '../domain/chat_core.dart';
import '../domain/conversation/parts.dart';
import '../domain/loop/card_results.dart' show internalErrorView;
import '../domain/loop/driver_results.dart';
import '../domain/loop/loop_ports.dart';
import '../domain/loop/loop_state.dart';
import '../domain/output/chat_readiness.dart';
import '../domain/permission.dart';
import '../domain/variables/mention.dart';
import '../domain/variables/title_rule.dart';
import 'ai_conversation_store_provider.dart';
import 'ai_settings_providers.dart';
import 'chat_attachments.dart';
import 'chat_core_provider.dart';
import 'chat_providers.dart';
import 'chat_send.dart';
import 'chat_session_env.dart';
import 'chat_session_plugin.dart';
import 'chat_session_replay.dart';
import 'chat_session_state.dart';
import 'chat_view/composer_skill.dart';

export 'chat_send.dart';
export 'chat_session_state.dart';
export 'chat_session_replay.dart' show ReplayResult;

final _log = Logger('ai.chat');

/// The one entry of the chat UI: opens conversations and runs their turns.
///
/// Kept alive, so a turn goes on while the user leaves the chat screen. One
/// `ChatDriver` runs the open conversation; opening, deleting or switching
/// plugin first stops the turn and waits for it to end. Every dependency is
/// read when it is needed, never kept.
class ChatSessionController extends Notifier<ChatSessionState> {
  ChatCore? _core;
  ChatDriver? _driver;
  StreamSubscription<TurnState>? _stateSub;
  StreamSubscription<({int messageId, String text})>? _liveSub;
  final _live = StreamController<({int messageId, String text})>.broadcast();
  ({int messageId, String text})? _lastLive;
  final SerialChain _queue = SerialChain();
  Map<String, int>? _knownInstalls;
  bool _swept = false;
  final Set<int> _recoveredConversations = {};
  final Set<int> _liveSaveFailedConversations = {};
  late StopDebtTracker _stopDebt;

  @override
  ChatSessionState build() {
    _core = ref.read(chatCoreProvider);
    _stopDebt = ref.read(aiStopDebtProvider);
    _stopDebt.addListener(_syncSessionState);
    ref.onDispose(() {
      _stopDebt.removeListener(_syncSessionState);
      unawaited(_closeDriver(notify: false));
      unawaited(_live.close());
    });
    // Without an engine nothing of the chat is read or written.
    if (_core == null) return const ChatSessionState();
    // A plugin that was removed or installed again leaves provider blobs
    // that no later request may send: flatten those turns.
    ref.listen(installedPluginsProvider, (_, next) {
      final rows = next.value;
      if (rows == null) return;
      unawaited(_clearBlobsOfChangedInstalls(rows));
      unawaited(_exclusive(_bindFirstPlugin));
    }, fireImmediately: true);
    return const ChatSessionState();
  }

  // ── Streams for the UI ─────────────────────────────────────────────────

  /// Streamed text of the round in flight.
  Stream<({int messageId, String text})> get liveText => _live.stream;

  /// The text streamed so far into [messageId], if it is the live message.
  String? liveTextOf(int messageId) =>
      _lastLive?.messageId == messageId ? _lastLive!.text : null;

  // ── Conversations ──────────────────────────────────────────────────────

  /// Opens a new empty conversation and returns its id. The open conversation,
  /// when still empty, is kept as it is (the user may have chosen its plugin
  /// in view). Otherwise the newest empty one from the store is reused and
  /// rebound to the current default plugin and model, like a new chat, so a
  /// changed default or a removed plugin never leaves it stale; it also takes
  /// the current default permission, as a brand-new chat does.
  Future<int> newConversation() => _exclusive(() async {
    final current = state.conversationId;
    if (current != null &&
        await _store.conversation(current) != null &&
        await _store.latestSeq(current) == 0) {
      _skillChoices.remove(current);
      return current;
    }
    await _closeDriver();
    // Reuse the newest empty conversation (left by an earlier launch) rather
    // than adding another one; rebind plugin and model and take the permission
    // to the current defaults.
    final empty = await _store.latestEmpty();
    if (empty != null) {
      final row = await defaultChatRow(ref);
      await _store.bind(
        empty.id,
        installId: row?.installId,
        installGeneration: row?.installedAt,
        model: row == null
            ? null
            : await pluginDefaultModel(ref, row.installId),
      );
      await _store.setPermission(
        empty.id,
        ref.read(aiDefaultPermissionProvider),
      );
      _skillChoices.remove(empty.id);
      await _start(empty.id);
      return empty.id;
    }
    return _openNew();
  });

  /// Opens [id]. A round or tool run of the open conversation is stopped
  /// first (received text stays, calls that did not run are skipped); a turn
  /// that only waits on cards keeps them pending. False when it does not
  /// exist.
  Future<bool> open(int id) => _exclusive(() async {
    if (_driver != null && state.conversationId == id) return true;
    if (await _store.conversation(id) == null) return false;
    await _closeDriver();
    await _start(id);
    return true;
  });

  Future<void> rename(int id, String title) async {
    final clean = title.trim();
    if (clean.isEmpty) return;
    _requireCore();
    await _store.rename(id, clean);
  }

  /// Stops its turn, waits for it (the run and the tool being run), deletes
  /// [id]; when it was the open one a new empty conversation opens.
  Future<void> delete(int id) => _exclusive(() async {
    final wasOpen = state.conversationId == id;
    if (wasOpen) await _closeDriver();
    await _store.delete(id);
    _skillChoices.remove(id);
    _recoveredConversations.remove(id);
    _liveSaveFailedConversations.remove(id);
    _stopDebt.clear(id);
    if (wasOpen) await _openNew();
  });

  /// [delete] for every conversation, then clears the run log of every
  /// installed chat plugin.
  Future<void> deleteAll() => _exclusive(() async {
    await _closeDriver();
    await _store.deleteAll();
    _skillChoices.clear();
    _recoveredConversations.clear();
    _liveSaveFailedConversations.clear();
    _stopDebt.clearAll();
    for (final row in await installedChatRows(ref)) {
      try {
        await ref.read(pluginLogOpsProvider).clear(row.installId);
      } on Object catch (e, s) {
        _log.warning('could not clear the plugin log: ${e.runtimeType}', e, s);
      }
    }
    await _openNew();
  });

  // ── The turn ───────────────────────────────────────────────────────────

  /// Sends [text] (variables filled, chips resolved) with the active skill and
  /// runs the turn.
  ///
  /// [mentions] is what [text] names: each chip's data goes where its name
  /// stands. When null, every attached chip goes with the message, and they
  /// are cleared once the send is accepted.
  Future<SendResult> send(
    String text, {
    bool shortVersion = false,
    Map<String, ChipPart>? mentions,
  }) async {
    final chips = mentions == null
        ? ref.read(chatAttachmentsProvider).attached
        : [...mentions.values];
    if (text.trim().isEmpty && chips.isEmpty) return const SendFailed();
    final marked = mentions == null
        ? null
        : MarkedText(text, [...mentions.keys]);
    final choices = ref.read(composerSkillOverridesProvider);
    try {
      if (_driver == null) {
        final shown = state.conversationId;
        final opened = await newConversation();
        // The chat on screen was being closed: the text stays in the field
        // rather than going to another chat without its skill.
        if (shown != null && shown != opened) return const SendFailed();
        // Opening cleared the choice this send still goes by.
        final chosen = choices[opened];
        if (chosen != null) _skillChoices.chooseIfStill(opened, null, chosen);
      }
      final driver = _driver;
      final id = state.conversationId;
      final conversation = id == null ? null : await _store.conversation(id);
      if (driver == null || id == null || conversation == null) {
        return const SendFailed();
      }
      final readiness = await readChatReadiness(ref, conversation);
      if (readiness is! ChatReady) return SendBlocked(readiness);

      final skill = await readSkillFor(ref, id, choices[id]);
      final prepared = await _requireCore().prepare(
        PrepareRequest(
          text: marked?.text ?? text,
          chips: chips,
          skill: skill,
          conversation: conversation,
          store: LoopStoreAdapter(_store),
          env: _env,
          scopes: ref.read(chipScopeProvider),
          maxPartsBytes: _store.limits.partsJsonBytes,
          varBypass: ref.read(aiVarBypassProvider),
          shortVersion: shortVersion,
        ),
      );
      final owner = skill == null
          ? null
          : SkillOwner(conversationId: id, skillId: skill.id, name: skill.name);
      if (prepared.failure != null) {
        return withSkillOwner(prepared.failure!, owner);
      }

      final parts = marked?.place(prepared.parts) ?? prepared.parts;
      final first = !await _store.hasUserMessage(id);
      final start = await driver.send(parts);
      switch (start) {
        case DriverStarted(:final done, :final userMessageId):
          // The message is stored and running: a failure from here on must
          // not report `SendFailed`, or a retry would send it twice.
          try {
            _skillChoices.chooseIfStill(
              id,
              choices[id],
              skill == null ? SkillChoice.none : SkillChoice.skill(skill.id),
            );
            // Only the chips that went with this message: one attached while
            // it was being prepared stays for the next. Named chips stay, so
            // the same name pasted again still means them.
            if (mentions == null) {
              ref.read(chatAttachmentsProvider.notifier).clearAttached(chips);
            }
            if (first && conversation.titleAuto) {
              await _store.setAutoTitle(
                id,
                conversationTitle(
                  marked?.restore(prepared.displayText) ?? prepared.displayText,
                ),
              );
            }
          } on Object catch (e, s) {
            _log.warning('after send failed: ${e.runtimeType}', e, s);
            _log.fine('after send failed, detail: $e', e, s);
          }
          return SendSent(done, userMessageId: userMessageId);
        case DriverBusy():
          return const SendBusy();
        case DriverFailed() || DriverClosed():
          return const SendFailed();
      }
    } on Object catch (e, s) {
      _log.warning('send failed: ${e.runtimeType}', e, s);
      // The full text can hold chat text or request details: never printed
      // in release (only the type is), kept for debug logs.
      _log.fine('send failed, detail: $e', e, s);
      return const SendFailed();
    }
  }

  /// Stops the turn: received text stays, calls that did not run are skipped.
  Future<void> stop() async => _driver?.stop();

  /// Goes on with the latest turn (a failed or stopped round, allowed calls).
  Future<DriverStart> retry() async =>
      await _driver?.retry() ?? const DriverClosed();

  Future<CardAnswer> allow(String callId, {List<int>? shownTrackIds}) async =>
      await _driver?.allow(callId, shownTrackIds: shownTrackIds) ??
      CardAnswer.notPending;

  Future<CardAnswer> deny(String callId) async =>
      await _driver?.deny(callId) ?? CardAnswer.notPending;

  /// Plays again the queue that the call of tool row [messageId] replaced.
  /// Only the latest turn's calls can be undone this way.
  Future<ReplayResult> replayQueue(int messageId) async {
    final id = state.conversationId;
    if (id == null) return ReplayResult.unavailable;
    // reuse-ok: play-request: contract site: number in the synchronous part, isNewest right before playTracks
    final request = ref.read(playRequestsProvider.notifier).begin();
    try {
      return await replayReplacedQueue(
        ref,
        store: _store,
        conversationId: id,
        messageId: messageId,
        request: request,
      );
    } on Object catch (e, s) {
      _log.warning('replay failed: ${e.runtimeType}', e, s);
      return ReplayResult.failed;
    }
  }

  // ── The chat's settings ────────────────────────────────────────────────

  /// Moves the open chat to another installed chat plugin and writes a
  /// plugin-switch line into the transcript. A round or tool run in flight is
  /// stopped first and no turn starts while the chat is rebound. False when
  /// the plugin is not installed.
  Future<bool> switchPlugin(String installId) => _exclusive(() async {
    final id = state.conversationId;
    if (id == null) return false;
    final target = (await installedChatRows(ref))
        .where((r) => r.installId == installId)
        .firstOrNull;
    if (target == null) return false;
    return await _whileIdle(() async {
          final conversation = await _store.conversation(id);
          if (conversation == null) return false;
          await rebindChatPlugin(ref, _store, conversation, target);
          return true;
        }) ??
        false;
  });

  /// Changes the open chat's model (stopping a round in flight first).
  Future<void> switchModel(String model) => _exclusive(() async {
    final id = state.conversationId;
    final clean = model.trim();
    if (id == null || clean.isEmpty) return;
    await _whileIdle(() async {
      final conversation = await _store.conversation(id);
      if (conversation == null) return;
      await _store.bind(
        id,
        installId: conversation.installId,
        installGeneration: conversation.installGeneration,
        model: clean,
      );
    });
  });

  /// Sets the open chat's permission. Read-only denies every pending call
  /// and every allowed call that did not run yet, at once.
  Future<void> setPermission(AiPermission permission) async {
    final id = state.conversationId;
    if (id == null) return;
    await _store.setPermission(id, permission);
    if (permission == AiPermission.readOnly) await _driver?.applyPermission();
  }

  /// Writes the streamed text of the running round to the store (the app
  /// goes to the background or exits).
  Future<void> flush() async => _driver?.flushLive();

  // ── Internals ──────────────────────────────────────────────────────────

  ConversationStore get _store => ref.read(aiConversationStoreProvider);

  ComposerSkillOverrides get _skillChoices =>
      ref.read(composerSkillOverridesProvider.notifier);

  /// Built per call so each driver binds to the current [ref] and captures
  /// app-scoped trackers while [ref] is valid.
  SessionEnvironment get _env => SessionEnvironment(ref);

  /// Runs [op] while the driver runs no turn step and starts none; without a
  /// driver, just runs it.
  Future<T?> _whileIdle<T>(Future<T> Function() op) {
    final driver = _driver;
    return driver == null ? op() : driver.runExclusive(op);
  }

  /// Runs [op] after the earlier switching operations; one at a time.
  /// Handlers a task registers (the driver subscriptions) can fire while that
  /// task still runs (e.g. during `driver.inspect()`); a handler that calls
  /// this must hop to a zone outside the task first.
  Future<T> _exclusive<T>(Future<T> Function() op) => _queue.run(() {
    _requireCore();
    return op();
  });

  /// Throws [StateError] in a build without a chat engine.
  ChatCore _requireCore() =>
      _core ?? (throw StateError('This build has no chat engine'));

  Future<int> _openNew() async {
    final row = await defaultChatRow(ref);
    final conversation = await ref
        .read(aiConversationStoreProvider)
        .create(
          title: '',
          permission: ref.read(aiDefaultPermissionProvider),
          installId: row?.installId,
          installGeneration: row?.installedAt,
          model: row == null
              ? null
              : await pluginDefaultModel(ref, row.installId),
        );
    await _start(conversation.id);
    return conversation.id;
  }

  /// A chat made before any chat plugin was installed takes the first one to
  /// appear. A chat whose plugin was removed keeps its install id and is left.
  Future<void> _bindFirstPlugin() async {
    if (!ref.mounted) return;
    final id = state.conversationId;
    if (id != null) await _bindIfUnbound(id);
  }

  /// A failure leaves the chat unbound, with its note; it still opens.
  Future<void> _bindIfUnbound(int id) async {
    try {
      final conversation = await _store.conversation(id);
      if (conversation == null || conversation.installId != null) return;
      final row = await defaultChatRow(ref);
      if (row != null) {
        await rebindChatPlugin(ref, _store, conversation, row);
      }
    } on Object catch (e, s) {
      _log.warning('could not bind the chat: ${e.runtimeType}', e, s);
    }
  }

  Future<void> _start(int id) async {
    await _bindIfUnbound(id);
    if (!_swept) {
      _swept = true;
      try {
        await ref.read(aiConversationStoreProvider).sweepAfterCrash();
      } on Object catch (e, s) {
        _log.warning('startup sweep failed: ${e.runtimeType}', e, s);
      }
    }
    final needsRecovery = !_recoveredConversations.contains(id);
    final driver = _requireCore().driver(
      conversationId: id,
      store: LoopStoreAdapter(ref.read(aiConversationStoreProvider)),
      runner: ChatTurnRunner(
        runner: ref.read(pluginRunnerProvider),
        idleTimeout: _idleTimeout,
        onStatus: (s) {
          if (ref.mounted) ref.read(chatStreamStatusProvider.notifier).set(s);
        },
      ),
      env: _env,
      recoveryPending: needsRecovery,
      onRecovered: () {
        if (!ref.mounted) return;
        _recoveredConversations.add(id);
        _syncSessionState();
      },
      onInternalError: (e, s) =>
          _log.warning('chat loop failure: ${e.runtimeType}', e, s),
    );
    await driver.recover();
    if (!ref.mounted) {
      await driver.dispose();
      return;
    }
    if (identical(driver.lastView, internalErrorView)) {
      _liveSaveFailedConversations.add(id);
    }
    _driver = driver;
    _stateSub = driver.states.listen(_onTurnState);
    _liveSub = driver.liveText.listen((e) {
      _lastLive = e;
      if (!_live.isClosed) _live.add(e);
    });
    state = ChatSessionState(
      conversationId: id,
      turnState: driver.turnState,
      lastView: driver.lastView,
      hasStopDebt: _stopDebt.hasDebt(id),
      recoveryPending: driver.recoveryPending,
      liveSaveFailed: _liveSaveFailedConversations.contains(id),
    );
    await driver.inspect();
  }

  void _onTurnState(TurnState turn) {
    if (!ref.mounted) return;
    if (turn != TurnState.streaming) {
      ref.read(chatStreamStatusProvider.notifier).clear();
    }
    final driver = _driver;
    final id = state.conversationId;
    if (id != null && driver != null) {
      if (identical(driver.lastView, internalErrorView)) {
        _liveSaveFailedConversations.add(id);
      } else if (turn == TurnState.streaming ||
          (turn == TurnState.idle &&
              driver.lastView == null &&
              !_stopDebt.hasDebt(id) &&
              !driver.recoveryPending)) {
        _liveSaveFailedConversations.remove(id);
      }
    }
    state = ChatSessionState(
      conversationId: id,
      turnState: turn,
      lastView: driver?.lastView,
      hasStopDebt: id != null && _stopDebt.hasDebt(id),
      recoveryPending: driver?.recoveryPending ?? false,
      liveSaveFailed: id != null && _liveSaveFailedConversations.contains(id),
    );
  }

  void _syncSessionState() {
    if (!ref.mounted) return;
    final driver = _driver;
    final id = state.conversationId;
    if (driver == null || id == null || driver.conversationId != id) return;
    final next = ChatSessionState(
      conversationId: id,
      turnState: driver.turnState,
      lastView: driver.lastView,
      hasStopDebt: _stopDebt.hasDebt(id),
      recoveryPending: driver.recoveryPending,
      liveSaveFailed: _liveSaveFailedConversations.contains(id),
    );
    if (next != state) state = next;
  }

  /// Stops the turn and waits for it, then drops the driver.
  Future<void> _closeDriver({bool notify = true}) async {
    final driver = _driver;
    _driver = null;
    await driver?.dispose();
    await _stateSub?.cancel();
    await _liveSub?.cancel();
    _stateSub = _liveSub = null;
    _lastLive = null;
    if (notify && ref.mounted) {
      state = const ChatSessionState();
    }
  }

  Future<Duration> _idleTimeout(String installId) async {
    final rows = ref.read(pluginRowsProvider);
    final row = await rows.liveById(installId);
    final sec = row == null ? null : rows.manifestOf(row)?.chat?.idleTimeoutSec;
    return Duration(seconds: sec ?? chatDefaultIdleTimeoutSec);
  }

  Future<void> _clearBlobsOfChangedInstalls(List<PluginRow> rows) async {
    final now = {
      for (final r in rows)
        if (r.pluginKind == PluginKind.aiChat) r.installId: r.installedAt,
    };
    final before = _knownInstalls;
    _knownInstalls = now;
    if (before == null) return;
    for (final e in before.entries) {
      if (now[e.key] == e.value) continue;
      try {
        await ref
            .read(aiConversationStoreProvider)
            .clearProviderBlobs(installId: e.key);
      } on Object catch (error, s) {
        _log.warning('could not clear blobs: ${error.runtimeType}', error, s);
      }
    }
  }
}

final chatSessionProvider =
    NotifierProvider<ChatSessionController, ChatSessionState>(
      ChatSessionController.new,
      isAutoDispose: false,
    );
