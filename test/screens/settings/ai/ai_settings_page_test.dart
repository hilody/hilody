import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/output/chat_readiness.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/screens/plugins/store/store_page.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/hilody_ui_finders.dart';
import '../../../support/memory_settings_store.dart';
import '../support/settings_host.dart';
import 'ai_settings_host.dart';

/// Where the top page is, also after a push.
String _location(SettingsHarness h) =>
    h.router.routerDelegate.currentConfiguration.last.matchedLocation;

void main() {
  testWidgets('sections in order', (tester) async {
    await openAiSettings(tester, services: [service('a')]);
    final tops = [
      for (final t in [
        'AI services',
        'Permission',
        'General instructions',
        'Tools',
        'Prompt templates',
        'Chat history',
      ])
        tester.getTopLeft(find.text(t)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(tops.toSet(), hasLength(6));
    expect(find.text('AI chat'), findsOneWidget);
  });

  group('services', () {
    testWidgets('a ready service shows its model, the last used one says so', (
      tester,
    ) async {
      final store = MemorySettingsStore();
      await store.write('ai.last_plugin', 'a');
      await openAiSettings(
        tester,
        store: store,
        services: [
          service('a', name: 'Gemini', model: 'gemini-2.5-flash'),
          service('b', name: 'Other', model: 'm-2'),
        ],
      );
      expect(find.text('gemini-2.5-flash · last used'), findsOneWidget);
      expect(find.text('m-2'), findsOneWidget);
    });

    testWidgets('services list shows needs-key in error colour', (
      tester,
    ) async {
      await openAiSettings(
        tester,
        services: [service('k', readiness: const ChatNeedsKey())],
      );
      final style = tester.widget<Text>(find.text('Needs API key')).style;
      expect(
        style?.color,
        Theme.of(tester.element(find.text('Needs API key'))).colorScheme.error,
      );
    });

    testWidgets('other needs are told in words, in error colour', (
      tester,
    ) async {
      await openAiSettings(
        tester,
        services: [
          service('m', readiness: const ChatNeedsModel()),
          service(
            'c',
            readiness: const ChatNeedsConfig(['Endpoint', 'Region']),
          ),
        ],
      );
      expect(find.text('Needs setup: Model'), findsOneWidget);
      expect(find.textContaining('No model chosen'), findsNothing);
      expect(find.text('Needs setup: Endpoint, Region'), findsOneWidget);
    });

    testWidgets('a tap on a service opens its plugin page', (tester) async {
      final h = await openAiSettings(
        tester,
        services: [service('p 1', name: 'Gemini')],
      );
      await tester.tap(find.text('Gemini'));
      await tester.pumpAndSettle();
      expect(_location(h), '/settings/plugins/p/p%201');
    });

    testWidgets('add service opens the store filtered to AI', (tester) async {
      final h = await openAiSettings(tester);
      await tester.tap(find.text('Add AI service'));
      await tester.pumpAndSettle();
      expect(_location(h), '/settings/plugins');
      expect(tester.widget<StorePage>(find.byType(StorePage)).kind, 'aiChat');
    });

    testWidgets('no service: the empty note and the add row', (tester) async {
      await openAiSettings(tester);
      expect(find.textContaining('No AI service installed'), findsOneWidget);
      expect(find.text('Add AI service'), findsOneWidget);
    });

    testWidgets('while loading there is no empty note', (tester) async {
      await openAiSettings(tester, services: null);
      expect(find.textContaining('No AI service installed'), findsNothing);
      expect(find.text('Add AI service'), findsOneWidget);
    });

    testWidgets('removed last-used plugin shows the fallback line', (
      tester,
    ) async {
      final store = MemorySettingsStore();
      await store.write('ai.last_plugin', 'gone');
      await openAiSettings(
        tester,
        store: store,
        removedNames: {'gone': 'Gemini'},
        services: [service('x', name: 'OpenAI-compatible')],
      );
      expect(
        find.text(
          'The service you used last (Gemini) was removed. New chats use '
          'OpenAI-compatible until you pick another service in the chat.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('last used'), findsNothing);
    });

    testWidgets('the fallback line names the plugin the engine picks', (
      tester,
    ) async {
      final store = MemorySettingsStore();
      await store.write('ai.last_plugin', 'gone');
      await openAiSettings(
        tester,
        store: store,
        removedNames: {'gone': 'Gemini'},
        nextPlugin: 'y',
        services: [
          service('x', name: 'First'),
          service('y', name: 'Second'),
        ],
      );
      expect(find.textContaining('New chats use Second'), findsOneWidget);
    });

    testWidgets('no fallback line when the engine has no answer', (
      tester,
    ) async {
      final store = MemorySettingsStore();
      await store.write('ai.last_plugin', 'gone');
      await openAiSettings(
        tester,
        store: store,
        removedNames: {'gone': 'Gemini'},
        nextPlugin: null,
        services: [service('x')],
      );
      expect(find.textContaining('was removed'), findsNothing);
    });

    testWidgets('an installed last-used plugin has no fallback line', (
      tester,
    ) async {
      final store = MemorySettingsStore();
      await store.write('ai.last_plugin', 'x');
      await openAiSettings(tester, store: store, services: [service('x')]);
      expect(find.textContaining('was removed'), findsNothing);
    });
  });

  group('permission', () {
    testWidgets('default permission selection via bySemanticsSelected', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final h = await openAiSettings(tester);
      await tester.tap(find.text('Default permission for new chats'));
      await tester.pumpAndSettle();
      expect(bySemanticsSelected('Ask first'), findsWidgets);
      expect(bySemanticsSelected('Read only'), findsNothing);
      await tester.tap(find.text('Read only'));
      await tester.pumpAndSettle();
      expect(h.store.read('ai.default_permission'), 'readOnly');
      handle.dispose();
    });

    testWidgets('picking Tự động shows the default-scope confirm', (
      tester,
    ) async {
      final h = await openAiSettings(tester);
      await tester.tap(find.text('Default permission for new chats'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Automatic'));
      await tester.pumpAndSettle();
      expect(find.text('Turn on Automatic for new chats?'), findsOneWidget);
      // Cancel: the picker stays open and nothing is saved.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Makes changes without asking'), findsOneWidget);
      expect(h.store.read('ai.default_permission'), isNull);
      await tester.tap(find.text('Automatic'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn on Automatic'));
      await tester.pumpAndSettle();
      expect(h.store.read('ai.default_permission'), 'auto');
      expect(h.store.read('ai.auto_ask'), isNull);
      expect(find.text('New chats: Automatic'), findsOneWidget);
    });

    testWidgets('with the question turned off, Automatic applies at once', (
      tester,
    ) async {
      final store = MemorySettingsStore();
      await store.write('ai.auto_ask', false);
      await openAiSettings(tester, store: store);
      await tester.tap(find.text('Default permission for new chats'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Automatic'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(store.read('ai.default_permission'), 'auto');
    });
  });

  group('instructions', () {
    testWidgets('instructions counter and 2000 limit persist', (tester) async {
      final h = await openAiSettings(tester);
      final field = find.byType(TextField);
      expect(find.text('0 / 2,000'), findsOneWidget);
      await tester.enterText(field, 'Answer briefly');
      await tester.pump();
      expect(find.text('14 / 2,000'), findsOneWidget);
      expect(h.store.read('ai.instructions'), 'Answer briefly');
      await tester.enterText(field, 'x' * 2100);
      await tester.pump();
      expect((h.store.read('ai.instructions') as String).length, 2000);
      expect(find.text('2,000 / 2,000'), findsOneWidget);
    });

    testWidgets(
      'multi-code-point characters ending at 2000 code points are kept whole, '
      'one more is rejected',
      (tester) async {
        final h = await openAiSettings(tester);
        final field = find.byType(TextField);
        final controller = tester.widget<TextField>(field).controller!;
        // Thumbs-up with a skin tone: one character, two code points.
        final whole = '👍🏽' * 1000;
        await tester.enterText(field, whole);
        await tester.pump();
        expect(whole.runes.length, 2000);
        expect(h.store.read('ai.instructions'), whole);
        expect(controller.text, whole);
        // One more character (1001 characters, 2002 code points): the field
        // lets it in, the section rejects it and keeps the text.
        await tester.enterText(field, '$whole👍🏽');
        await tester.pump();
        expect(controller.text, whole);
        expect(h.store.read('ai.instructions'), whole);
      },
    );
  });

  group('instructions limit', () {
    testWidgets('an edit passing 2000 code points is rejected, not cut', (
      tester,
    ) async {
      final h = await openAiSettings(tester);
      final field = find.byType(TextField);
      await tester.enterText(field, 'a' * 1999);
      await tester.pump();
      final controller = tester.widget<TextField>(field).controller!;
      // One character of two code points in the middle: 2001 code points,
      // 2000 characters (the field lets it in).
      await tester.enterText(field, '${'a' * 1000}👍🏽${'a' * 999}');
      await tester.pump();
      expect(controller.text, 'a' * 1999);
      expect(h.store.read('ai.instructions'), 'a' * 1999);
    });

    testWidgets('pasting over the limit into an empty field is rejected', (
      tester,
    ) async {
      final h = await openAiSettings(tester);
      final field = find.byType(TextField);
      final controller = tester.widget<TextField>(field).controller!;
      // 2001 code points in 2000 characters: the field lets it in.
      await tester.enterText(field, '${'a' * 1000}👍🏽${'a' * 999}');
      await tester.pump();
      expect(controller.text, isEmpty);
      expect(h.store.read('ai.instructions'), anyOf(isNull, isEmpty));
    });

    testWidgets('the field is named by the section title', (tester) async {
      final handle = tester.ensureSemantics();
      await openAiSettings(tester);
      final node = tester.getSemantics(find.byType(TextField));
      expect(node.label, contains('General instructions'));
      expect(isSemantics(isTextField: true).matches(node, {}), isTrue);
      handle.dispose();
    });
  });

  group('tools', () {
    testWidgets('the always-sent variables row carries the variable icon', (
      tester,
    ) async {
      await openAiSettings(tester, location: SettingsPaths.aiTools);
      final row = find.ancestor(
        of: find.text('Send variables even when a tool is off'),
        matching: find.byType(KSwitchRow),
      );
      expect(
        find.descendant(of: row, matching: find.byIcon(KIcons.variable)),
        findsOneWidget,
      );
    });

    testWidgets('each tool switch writes its own key', (tester) async {
      final handle = tester.ensureSemantics();
      final h = await openAiSettings(tester, location: SettingsPaths.aiTools);
      const titles = {
        AiToolGroup.nowPlaying: 'Now playing',
        AiToolGroup.queue: 'Queue',
        AiToolGroup.librarySearch: 'Search the library',
        AiToolGroup.lyrics: 'Lyrics',
        AiToolGroup.trackInfo: 'Song info',
        AiToolGroup.listeningStats: 'Listening stats',
        AiToolGroup.playlists: 'Playlist list',
        AiToolGroup.onlineSources: 'Online music sources',
        AiToolGroup.playControl: 'Playback control',
        AiToolGroup.queueEdit: 'Edit queue',
        AiToolGroup.playlistCreate: 'Create playlist',
        AiToolGroup.playlistEdit: 'Edit playlist',
      };
      // No tool searches the web yet, so that group has no switch.
      final visible = [
        for (final g in AiToolGroup.values)
          if (g != AiToolGroup.webSearch) g,
      ];
      expect(find.text('Web search'), findsNothing);
      expect(titles.keys, containsAll(visible));
      var written = <String>{};
      for (final g in visible) {
        expect(byToggledState(titles[g]!), findsOneWidget);
        await tester.tap(find.text(titles[g]!));
        await tester.pumpAndSettle();
        expect(h.store.read(g.fullKey), false, reason: g.fullKey);
        expect(byToggledState(titles[g]!, on: false), findsOneWidget);
        written.add(g.fullKey);
        // Only the keys tapped so far exist.
        for (final other in visible) {
          expect(
            h.store.read(other.fullKey) != null,
            written.contains(other.fullKey),
            reason: other.fullKey,
          );
        }
      }
      handle.dispose();
    });

    testWidgets(
      'Nguồn nhạc online row sits after Danh sách playlist, toggles ai.tools.online_sources, no count text',
      (tester) async {
        final handle = tester.ensureSemantics();
        final h = await openAiSettings(
          tester,
          location: SettingsPaths.aiTools,
          locale: const Locale('vi'),
          size: const Size(360, 1800),
        );
        final playlistsRow = find.text('Danh sách playlist');
        final onlineTitle = find.text('Nguồn nhạc online');
        final writeGroup = find.text('Sửa dữ liệu · theo quyền của cuộc');
        expect(onlineTitle, findsOneWidget);
        expect(
          find.text(
            'Tìm và xem nhạc trên nguồn bạn đã cài. '
            'Chữ tìm được gửi tới nguồn đó; nguồn đã đăng nhập thì tài khoản đi kèm.',
          ),
          findsOneWidget,
        );
        expect(
          tester.getTopLeft(playlistsRow).dy,
          lessThan(tester.getTopLeft(onlineTitle).dy),
        );
        expect(
          tester.getTopLeft(onlineTitle).dy,
          lessThan(tester.getTopLeft(writeGroup).dy),
        );
        // No count text anywhere (the switches only).
        expect(find.textContaining('/ 12'), findsNothing);
        expect(find.textContaining(RegExp(r'\d đang bật')), findsNothing);

        final row = find.ancestor(
          of: onlineTitle,
          matching: find.byType(KSwitchRow),
        );
        expect(
          find.descendant(of: row, matching: find.byIcon(KIcons.onlineSearch)),
          findsOneWidget,
        );
        expect(tester.getSize(row).height, greaterThanOrEqualTo(48));

        // Default on; tapping toggles ai.tools.online_sources to false and back.
        expect(byToggledState('Nguồn nhạc online', on: true), findsOneWidget);
        await tester.tap(onlineTitle);
        await tester.pumpAndSettle();
        expect(h.store.read('ai.tools.online_sources'), false);
        expect(byToggledState('Nguồn nhạc online', on: false), findsOneWidget);
        await tester.tap(onlineTitle);
        await tester.pumpAndSettle();
        expect(h.store.read('ai.tools.online_sources'), true);
        expect(byToggledState('Nguồn nhạc online', on: true), findsOneWidget);
        handle.dispose();
      },
    );

    testWidgets('read and write groups are headed', (tester) async {
      final handle = tester.ensureSemantics();
      await openAiSettings(tester, location: SettingsPaths.aiTools);
      for (final heading in [
        'Read',
        'Edits data · follows the chat permission',
      ]) {
        expect(
          tester.getSemantics(find.text(heading)),
          isSemantics(label: heading, isHeader: true),
        );
      }
      handle.dispose();
      expect(
        find.textContaining('variables {{now_playing}}, {{title}}'),
        findsOneWidget,
      );
      expect(find.text('Add, remove'), findsOneWidget);
      expect(
        find.text('Names, song counts and the songs in each playlist'),
        findsOneWidget,
      );
    });

    testWidgets('listening stats locked when history off', (tester) async {
      final store = MemorySettingsStore();
      await store.write('playback.history_enabled', false);
      await openAiSettings(
        tester,
        location: SettingsPaths.aiTools,
        store: store,
      );
      const reason = 'Turn on “Record listening history” in Playback first';
      // The desc line stays; the locked reason is added under it.
      expect(find.text('History, most played'), findsOneWidget);
      expect(find.text(reason), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('History, most played')).dy,
        lessThan(tester.getTopLeft(find.text(reason)).dy),
      );
      await tester.tap(find.text('Listening stats'));
      await tester.pumpAndSettle();
      expect(store.read('ai.tools.listening_stats'), isNull);
    });

    testWidgets('with the history on, listening stats is a normal switch', (
      tester,
    ) async {
      await openAiSettings(tester, location: SettingsPaths.aiTools);
      expect(find.textContaining('Record listening history'), findsNothing);
    });

    testWidgets('varBypass toggles without a dialog', (tester) async {
      final h = await openAiSettings(tester, location: SettingsPaths.aiTools);
      await tester.tap(find.text('Send variables even when a tool is off'));
      await tester.pumpAndSettle();
      expect(h.store.read('ai.var_bypass'), true);
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  testWidgets('root row opens /settings/ai', (tester) async {
    final h = await openAiSettings(
      tester,
      location: SettingsPaths.root,
      size: const Size(400, 1600),
    );
    expect(
      find.text('AI services, permissions, tools, skills, prompts, history'),
      findsOneWidget,
    );
    await tester.tap(find.text('AI chat'));
    await tester.pumpAndSettle();
    expect(_location(h), '/settings/ai');
    expect(find.text('AI services'), findsOneWidget);
    expect(find.byType(SetupSection), findsWidgets);
  });
}
