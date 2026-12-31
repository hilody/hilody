import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart' show routerProvider;
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/domain/send_result.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/skills/skill_paths.dart';

import '../support/app_harness.dart';
import 'data/conversation_store_fixtures.dart';
import 'state/chat_harness.dart';
import 'support/chat_core_absent.dart';

/// Two chats, one card waiting for an answer, one row still streaming and one
/// skill. Returns the chats' ids.
Future<(int, int)> _seed(AppDatabase db) async {
  final store = ConversationStore(db);
  addTearDown(store.dispose);
  final first = await newChat(store, title: 'one');
  await addUser(store, first.id);
  await toolRound(store, first.id, callId: 'c1', needsConfirm: true);
  final second = await newChat(store, title: 'two');
  await addUser(store, second.id);
  await addStreaming(store, second.id, live: 'half an answ');
  await db
      .into(db.aiSkills)
      .insert(
        AiSkillsCompanion.insert(
          name: 'Mine',
          description: 'd',
          instructions: 'i',
          createdAt: 1,
          updatedAt: 1,
        ),
      );
  return (first.id, second.id);
}

/// Every row of every `ai_*` table.
Future<Map<String, List<Map<String, Object?>>>> _aiRows(AppDatabase db) async {
  final tables = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND substr(name, 1, 3) = 'ai_' ORDER BY name",
      )
      .get();
  return {
    for (final table in tables)
      table.read<String>('name'): [
        for (final row
            in await db
                .customSelect(
                  'SELECT * FROM "${table.read<String>('name')}" '
                  'ORDER BY rowid',
                )
                .get())
          row.data,
      ],
  };
}

void main() {
  for (final MapEntry(key: shell, value: width) in shellWidths.entries) {
    testWidgets('$shell: using the app changes no chat or skill row', (
      tester,
    ) async {
      final container = await pumpHilodyApp(
        tester,
        width: width,
        chatEngine: false,
        overrides: withoutChatEngine(),
      );
      final db = container.read(appDatabaseProvider);
      await _seed(db);
      final before = await _aiRows(db);
      final router = container.read(routerProvider);

      for (final path in [
        '/chat',
        SettingsPaths.root,
        SettingsPaths.ai,
        SettingsPaths.aiSkills,
        SettingsPaths.aiPrompts,
        SkillPaths.home,
        '/',
      ]) {
        router.go(path);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      // Leaving the app runs the flush hooks.
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(await _aiRows(db), before);
    });
  }

  test('no session command changes a chat or skill row', () async {
    final t = await ChatHarness.create(withoutEngine: true);
    addTearDown(t.dispose);
    final (first, second) = await _seed(t.h.db);
    final before = await _aiRows(t.h.db);
    expect(before['ai_conversations'], hasLength(2));

    await expectLater(t.session.newConversation(), throwsStateError);
    await expectLater(t.session.open(first), throwsStateError);
    await expectLater(t.session.delete(second), throwsStateError);
    await expectLater(t.session.deleteAll(), throwsStateError);
    await expectLater(t.session.rename(first, 'new'), throwsStateError);
    await expectLater(t.session.switchPlugin(t.installId), throwsStateError);
    expect(await t.session.send('hi'), isA<SendFailed>());

    expect(await _aiRows(t.h.db), before);
  });
}
