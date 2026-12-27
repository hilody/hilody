import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_panel.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/playback/ui/current_track_cover.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/screens/now_playing/ui/track_navigation.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ui/support/chat_ui_support.dart';
import '../library/home/data/home_fixture.dart';
import '../database/support/test_db.dart';
import '../library/ui/support/ui_harness.dart' show unmountApp;
import 'support/bubble_support.dart';

final _page = find.byType(MobileNowPlaying);

final _album = AlbumKey('eminem', 'recovery');

Future<ProviderContainer> _app(
  WidgetTester tester, {
  bool Function()? hasTrack,
  int hideAfter = 0,
}) async {
  final c = await pumpBubbleApp(
    tester,
    hideAfter: hideAfter,
    hasTrack: hasTrack,
    nowPlaying: const NowPlaying(
      entryId: 1,
      trackId: TrackId(1),
      index: 0,
      length: 1,
    ),
    overrides: [
      ...chatUiOverrides(session: FakeChatSession()),
      chatHostOverride,
      trackInfoProvider.overrideWith(
        (ref, id) => Stream.value(
          TrackInfo(
            id: id,
            title: 'Not Afraid',
            artist: 'Eminem',
            album: 'Recovery',
            albumKey: _album,
            status: TrackAvailability.present,
            relPath: 'a.flac',
          ),
        ),
      ),
    ],
  );
  // The song the menu reads, under the id the player reports.
  final db = c.read(appDatabaseProvider);
  await addLibraryTrack(
    db,
    await addSource(db),
    'Not Afraid',
    album: 'Recovery',
    albumArtist: 'Eminem',
    artists: ['Eminem'],
  );
  return c;
}

final _more = find.descendant(
  of: _page,
  matching: find.byWidgetPredicate(
    (w) => w is KIconButton && w.tooltip == 'More',
  ),
);

/// The ⋮ of Now Playing, "Go to", then the page called [name].
Future<void> _goTo(WidgetTester tester, String name) async {
  await tester.tap(_more);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.text('Go to'),
    100,
    scrollable: find
        .descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Go to'));
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byType(BottomSheet).last,
      matching: find.text(name),
    ),
  );
  await tester.pumpAndSettle();
}

/// A page that asks before it drops what was typed, as the tag editor does.
class _Edit extends StatefulWidget {
  const _Edit();

  @override
  State<_Edit> createState() => _EditState();
}

class _EditState extends State<_Edit> {
  final _text = TextEditingController();

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      final drop = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (drop == true && context.mounted) Navigator.pop(context);
    },
    child: Scaffold(body: TextField(controller: _text)),
  );
}

Future<void> _tapPill(WidgetTester tester) async {
  await tester.tapAt(pillBox(tester).centerLeft + const Offset(28, 0));
  await tester.pumpAndSettle();
}

Future<void> _openQueue(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Next up'));
  await tester.pumpAndSettle();
  // The deck page is one pressable laid over its label.
  await tester.tapAt(tester.getCenter(find.text('Next up')));
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

List<String> _stack(ProviderContainer c) => [
  for (final m
      in c.read(routerProvider).routerDelegate.currentConfiguration.matches)
    m.matchedLocation,
];

Future<void> _pushEdit(WidgetTester tester, ProviderContainer c) async {
  final router = c.read(routerProvider);
  unawaited(
    router.routerDelegate.navigatorKey.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const _Edit()),
    ),
  );
  await tester.pumpAndSettle();
}

String _top(ProviderContainer c) => c
    .read(routerProvider)
    .routerDelegate
    .currentConfiguration
    .last
    .matchedLocation;

void main() {
  testWidgets('over the chat: queue, Back, Back returns to the chat with the '
      'draft and no keyboard; the pill comes back where it was', (
    tester,
  ) async {
    final c = await _app(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'half a question');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final rest = pillBox(tester);

    await _tapPill(tester);
    expect(_page, findsOneWidget);
    expect(tester.getRect(_page).top, 0);
    expect(c.read(nowPlayingPanelProvider).open, isFalse);
    expect(pillHidden(tester), isTrue);

    await _openQueue(tester);
    expect(find.byType(QueuePanel), findsOneWidget);
    await _back(tester);
    expect(find.byType(QueuePanel), findsNothing);
    expect(_page, findsOneWidget);
    await _back(tester);
    expect(_page, findsNothing);
    expect(_top(c), '/chat');
    expect(find.text('half a question'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(pillHidden(tester), isFalse);
    expect(pillBox(tester), rest);
    await unmountApp(tester);
  });

  testWidgets('a pull down and Esc close it; the pill is back each time', (
    tester,
  ) async {
    final c = await _app(tester, hideAfter: 3);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    final rest = pillBox(tester);

    await _tapPill(tester);
    // Half way and back: the page stays, nothing is left flying.
    final finger = await tester.startGesture(const Offset(200, 120));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.getRect(_page).top, greaterThan(50));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(_page).top, 0);
    expect(find.byType(KSharedFlight), findsNothing);

    await tester.fling(
      find.byType(MobileNowPlaying),
      const Offset(0, 500),
      2000,
    );
    await tester.pumpAndSettle();
    expect(_page, findsNothing);
    expect(pillHidden(tester), isFalse);
    expect(pillBox(tester), rest);

    await _tapPill(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_page, findsNothing);
    expect(pillHidden(tester), isFalse);
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('an unsaved edit stays under it, and going to the artist asks '
      'first', (tester) async {
    final c = await _app(tester);
    await _pushEdit(tester, c);
    await tester.enterText(find.byType(TextField), 'edited');
    await tester.pumpAndSettle();
    await _tapPill(tester);
    await _back(tester);
    expect(find.text('edited'), findsOneWidget);
    expect(find.text('Keep'), findsNothing);

    await _tapPill(tester);
    await _goTo(tester, 'Eminem');
    expect(_page, findsNothing);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(find.text('edited'), findsOneWidget);
    expect(_top(c), '/');

    await _tapPill(tester);
    await _goTo(tester, 'Eminem');
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(_Edit), findsNothing);
    expect(_top(c), contains('/artists/'));
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  for (final (name, location) in [
    ('Eminem', '/library/artists/'),
    ('Recovery', '/library/albums/'),
  ]) {
    testWidgets(
      'over the chat, going to "$name" leaves the chat and opens its page',
      (tester) async {
        final c = await _app(tester);
        openChatPage(c.read(routerProvider));
        await tester.pumpAndSettle();
        await _tapPill(tester);
        await _goTo(tester, name);
        expect(_page, findsNothing);
        expect(_stack(c), isNot(contains('/chat')));
        expect(_top(c), startsWith(location));
        expect(tester.takeException(), isNull);
        await unmountApp(tester);
      },
    );
  }

  testWidgets('over the chat, a page of an online song opens below, not on '
      'the chat', (tester) async {
    final c = await _app(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    for (final location in ['/settings/plugins', '/settings/about']) {
      await _tapPill(tester);
      goToOnlinePlace(
        tester.element(_page),
        OnlinePlace(location: location, name: 'Eminem'),
        beforeNavigate: tester.widget<MobileNowPlaying>(_page).beforeNavigate,
      );
      await tester.pumpAndSettle();
      expect(_page, findsNothing);
      expect(_stack(c), isNot(contains('/chat')));
      expect(_top(c), location);
      expect(tester.takeException(), isNull);
      openChatPage(c.read(routerProvider));
      await tester.pumpAndSettle();
    }
    await unmountApp(tester);
  });

  testWidgets('a "Go to" of its queue leaves the sheet, the page and the '
      'chat', (tester) async {
    final c = await _app(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await _tapPill(tester);
    await _openQueue(tester);
    final gate =
        tester.widget<QueuePanel>(find.byType(QueuePanel)).beforeNavigate!
            as Future<bool> Function();
    final left = gate();
    await tester.pumpAndSettle();
    expect(await left, isTrue);
    expect(find.byType(QueuePanel), findsNothing);
    expect(_page, findsNothing);
    expect(_stack(c), isNot(contains('/chat')));
    await unmountApp(tester);
  });

  testWidgets('the cover flies from the pill to the page and back, and not '
      'with reduced motion', (tester) async {
    final c = await _app(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    final pill = pillBox(tester).deflate(4);
    final covers = find.descendant(
      of: find.byType(KSharedFlight),
      matching: find.byType(CurrentTrackCover),
    );

    await tester.tapAt(pill.center);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final early = tester.getRect(covers);
    // Out of the pill: still low and small.
    expect(early.center.dy, greaterThan(400));
    expect(early.width, inExclusiveRange(pill.width - 1, 250));
    await tester.pumpAndSettle();
    expect(covers, findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(covers, findsOneWidget);
    await tester.pumpAndSettle();
    expect(covers, findsNothing);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    await tester.tapAt(pill.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(covers, findsNothing);
    await tester.pumpAndSettle();
    expect(tester.getRect(_page).top, 0);
    await unmountApp(tester);
  });

  testWidgets('the minimise button closes it, and the pill is back', (
    tester,
  ) async {
    final c = await _app(tester, hideAfter: 3);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    final rest = pillBox(tester);
    await _tapPill(tester);
    tester.widget<MobileNowPlaying>(_page).onClose();
    await tester.pumpAndSettle();
    expect(_page, findsNothing);
    expect(_top(c), '/chat');
    expect(pillBox(tester), rest);
    await unmountApp(tester);
  });

  testWidgets('the shell opening its own panel replaces the page', (
    tester,
  ) async {
    final c = await _app(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await _tapPill(tester);
    c.read(nowPlayingPanelProvider.notifier).open();
    await tester.pumpAndSettle();
    expect(_page, findsOneWidget);
    expect(_stack(c), isNot(contains('/chat')));
    await unmountApp(tester);
  });

  testWidgets('two quick taps open one page', (tester) async {
    final c = await _app(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    final at = pillBox(tester).centerLeft + const Offset(28, 0);
    await tester.tapAt(at);
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(_page, findsOneWidget);
    await _back(tester);
    expect(_page, findsNothing);
    await unmountApp(tester);
  });

  testWidgets('from a chat opened from Now Playing the pill goes back to it, '
      'and never stacks two', (tester) async {
    final c = await _app(tester);
    final router = c.read(routerProvider);
    // Over the shell's panel.
    await _tapPill(tester);
    expect(c.read(nowPlayingPanelProvider).open, isTrue);
    openChatPage(router);
    await tester.pumpAndSettle();
    await _tapPill(tester);
    expect(_stack(c), isNot(contains('/chat')));
    expect(c.read(nowPlayingPanelProvider).open, isTrue);
    expect(_page, findsOneWidget);
    c.read(nowPlayingPanelProvider.notifier).close();
    await tester.pumpAndSettle();

    // Over the page of its own.
    openChatPage(router);
    await tester.pumpAndSettle();
    await _tapPill(tester);
    router.push('/chat/history');
    await tester.pumpAndSettle();
    await _tapPill(tester);
    expect(_page, findsOneWidget);
    expect(_top(c), '/chat');
    await _back(tester);
    expect(_page, findsNothing);
    await unmountApp(tester);
  });

  testWidgets('the end of the song closes it, also under an open menu', (
    tester,
  ) async {
    var playing = true;
    final c = await _app(tester, hasTrack: () => playing);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await _tapPill(tester);
    await tester.tap(_more);
    await tester.pumpAndSettle();
    playing = false;
    c.invalidate(hasCurrentTrackProvider);
    await tester.pumpAndSettle();
    expect(_page, findsNothing);
    expect(find.text('Sleep timer'), findsNothing);
    expect(_top(c), '/chat');
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('turning the phone keeps it, a desktop window closes it', (
    tester,
  ) async {
    final c = await _app(tester);
    // Not the chat: on a desktop its page goes, and would take this one along.
    await _pushEdit(tester, c);
    await _tapPill(tester);
    tester.view.physicalSize = const Size(800, 400);
    await tester.pumpAndSettle();
    expect(_page, findsOneWidget);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(_page, findsNothing);
    expect(c.read(nowPlayingPanelProvider).open, isFalse);
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });
}
