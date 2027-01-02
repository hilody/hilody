import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/domain/chat_core.dart';
import 'package:hilody/src/ai/state/ai_conversation_store_provider.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool_registry.dart';
import 'package:hilody/src/ai/state/chat_core_provider.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/tool_env_provider.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/logs/plugin_log_reader.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../plugins/data/install_test_support.dart';
import '../../plugins/domain/chat_test_support.dart';
import '../../plugins/run/support/runner_support.dart';
import '../../support/memory_settings_store.dart';
import '../support/stand_in_chat_core.dart';
import '../domain/tools/fake_tool_env.dart';
import 'scripted_chat_engine.dart';

export 'scripted_chat_engine.dart';

/// A log reader that records the clears.
class RecordingLogReader extends PluginLogReader {
  RecordingLogReader(super.log);

  final cleared = <String>[];

  @override
  Future<void> clearLog(String installId) async => cleared.add(installId);
}

/// The chat session over an in-memory database, a real plugin runner and a
/// scripted streaming engine, with one `ai-chat` plugin installed and ready.
/// Turns run on [standIn] unless a chat engine is passed in.
class ChatHarness {
  ChatHarness._();

  late final InstallHarness h;
  late final RunnerHarness r;
  late final ScriptedChatEngine engine;
  late final RecordingLogReader logs;
  late final ProviderContainer container;
  final standIn = StandInChatCore();

  /// Close it to run the session while no screen listens.
  late final ProviderSubscription<ChatSessionState> sessionListener;
  late final FakePlaybackWrite playbackWrite;
  final settings = MemorySettingsStore();
  final installId = fileInstallId('Chat', 'someone');

  static Future<ChatHarness> create({
    bool ready = true,
    bool installed = true,
    Duration streamWait = const Duration(seconds: 10),
    List<AiTool> tools = const [],
    FakePlaybackWrite? playbackWrite,
    FakeLibrary? library,
    FakePlayback? playback,
    ConversationStore Function(AppDatabase db)? makeStore,
    void Function(Map<String, Object?> json)? manifest,
    ChatCore? core,
    List<AiToolProvider>? toolProviders,
    bool withoutEngine = false,
    List<Override> more = const [],
  }) async {
    final c = ChatHarness._();
    c.playbackWrite = playbackWrite ?? FakePlaybackWrite();
    c.h = InstallHarness();
    c.engine = ScriptedChatEngine();
    c.r = RunnerHarness(c.h, engine: c.engine, streamWait: streamWait);
    if (installed) {
      await c.installPlugin(manifest: manifest);
      if (ready) await c.configure();
    }
    c.logs = RecordingLogReader(c.h.logs);
    final engine = core ?? c.standIn;
    c.container = ProviderContainer(
      overrides: [
        chatCoreProvider.overrideWithValue(withoutEngine ? null : engine),
        appDatabaseProvider.overrideWithValue(c.h.db),
        if (makeStore != null)
          aiConversationStoreProvider.overrideWith((ref) {
            final store = makeStore(c.h.db);
            ref.onDispose(store.dispose);
            return store;
          }),
        settingsStoreProvider.overrideWithValue(c.settings),
        pluginRowsProvider.overrideWithValue(c.h.rows),
        pluginConfigStoreProvider.overrideWithValue(c.h.config),
        pluginRunnerProvider.overrideWithValue(c.r.runner),
        pluginPausesProvider.overrideWithValue(c.r.pauses),
        pluginLogReaderProvider.overrideWithValue(c.logs),
        toolEnvFactoryProvider.overrideWithValue(
          (_) => fakeEnv(
            library: library,
            playback: playback,
            playbackWrite: c.playbackWrite,
          ),
        ),
        aiToolRegistryProvider.overrideWithValue(
          AiToolRegistry([
            ...toolProviders ?? engine.toolProviders,
            BuiltinToolProvider(tools),
          ]),
        ),
        ...more,
      ],
    );
    // Keep the session alive like the app does.
    c.sessionListener = c.container.listen(chatSessionProvider, (_, _) {});
    // Listened here: a session without an engine does not.
    final installs = c.container.listen(
      installedPluginsProvider.future,
      (_, _) {},
    );
    await installs.read();
    installs.close();
    return c;
  }

  Future<void> installPlugin({
    void Function(Map<String, Object?> json)? manifest,
  }) => r.install(
    manifest: chatManifest((m) {
      (m['metadata']! as Map<String, Object?>)['author'] = 'someone';
      manifest?.call(m);
    }),
    extra: {'src/chat.js': 'function execute(req) { return req; }'},
  );

  /// Gives the plugin a key and a model.
  Future<void> configure() async {
    await h.config.setValue(installId, 'apiKeys', 'k');
    await h.config.setValue(installId, 'model', 'gemini-2.5-flash');
  }

  ChatSessionController get session =>
      container.read(chatSessionProvider.notifier);
  ConversationStore get store => container.read(aiConversationStoreProvider);

  /// Sends [text] and waits until the turn parks or ends.
  Future<SendSent> sendAndWait(String text) async {
    final result = await session.send(text);
    if (result is! SendSent) throw StateError('send was $result');
    await result.done;
    return result;
  }

  var _containerDisposed = false;

  /// Disposes the container (the app closing) without the database.
  void disposeContainer() {
    if (_containerDisposed) return;
    _containerDisposed = true;
    container.dispose();
  }

  Future<void> dispose() async {
    disposeContainer();
    r.dispose();
    await h.dispose();
  }
}
