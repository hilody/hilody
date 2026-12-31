import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/hilody_bootstrap.dart';
import 'package:hilody/src/ai/domain/chat_core.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/state/chat_core_provider.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/fonts/data/font_registrar.dart';
import 'package:hilody/src/library/ui/menus/ask_ai_entry.dart';
import 'package:hilody/src/plugins/state/chat_plugins_usable_provider.dart';

import '../../database/support/test_db.dart';
import '../../support/app_harness.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';
import 'chat_harness.dart';

class _Core implements ChatCore {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #toolProviders
      ? const <Never>[]
      : super.noSuchMethod(invocation);
}

/// Registers [core] as the app's chat engine.
class _CoreExtension implements HilodyExtension {
  _CoreExtension(this.core);

  final ChatCore? core;

  @override
  String get id => 'test-chat-core';

  @override
  void register(ExtensionRegistry registry) =>
      registry.addOverride(chatCoreProvider.overrideWithValue(core));
}

/// Builds the real app root with [core] as its engine and hands its ref to
/// [check].
Future<void> _withRoot(
  WidgetTester tester,
  ChatCore? core,
  void Function(WidgetRef ref) check,
) async {
  final db = openTestDb();
  addTearDown(() => tester.runAsync(db.close));
  final dir = await tester.runAsync(
    () => Directory.systemTemp.createTemp('chat-core-'),
  );
  addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));
  late WidgetRef capturedRef;

  await tester.pumpWidget(
    buildHilodyRoot(
      started: BootstrapResult(
        nativeVersions: 'test',
        paths: TestAppPaths.single(dir!),
        settings: MemorySettingsStore(),
        deviceId: 'test-device',
        database: db,
        registry: ExtensionRegistry()..install([_CoreExtension(core)]),
      ),
      fontRegistrar: FontRegistrar(),
      resolveWindowMode: () async => false,
      edgeToEdge: false,
      child: Consumer(
        builder: (_, ref, _) {
          capturedRef = ref;
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  try {
    await tester.pump();
    check(capturedRef);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(pumpEventQueue);
    await tester.pump(const Duration(milliseconds: 1));
  }
}

void main() {
  test('the app has no chat engine of its own', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(chatCoreProvider), isNull);
  });

  testWidgets('the app harness uses the engine an extension registers', (
    tester,
  ) async {
    final core = _Core();
    final container = await pumpHilodyApp(
      tester,
      chatEngine: false,
      extensions: [...builtInExtensions, _CoreExtension(core)],
    );
    expect(container.read(chatCoreProvider), same(core));
  });

  testWidgets('the app root uses the engine an extension registers', (
    tester,
  ) async {
    final core = _Core();
    await _withRoot(tester, core, (ref) {
      expect(ref.read(chatCoreProvider), same(core));
      expect(ref.read(askAiEntryProvider), isNotNull);
      expect(ref.read(chatPluginsUsableProvider), isTrue);
    });
  });

  testWidgets('the app root offers no chat without an engine', (tester) async {
    await _withRoot(tester, null, (ref) {
      expect(ref.read(askAiEntryProvider), isNull);
      expect(ref.read(chatPluginsUsableProvider), isFalse);
    });
  });

  test('without an engine no chat is created, deleted or renamed', () async {
    final t = await ChatHarness.create(withoutEngine: true);
    addTearDown(t.dispose);
    final kept = await t.store.create(
      title: 'kept',
      permission: AiPermission.ask,
    );

    await expectLater(t.session.newConversation(), throwsStateError);
    await expectLater(t.session.delete(kept.id), throwsStateError);
    await expectLater(t.session.rename(kept.id, 'new'), throwsStateError);
    expect(await t.session.send('hi'), isA<SendFailed>());

    final rows = await t.h.db.select(t.h.db.aiConversations).get();
    expect([for (final row in rows) (row.id, row.title)], [(kept.id, 'kept')]);
  });
}
