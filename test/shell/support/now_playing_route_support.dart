import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../ai/ui/support/chat_ui_support.dart';
import '../../database/support/test_db.dart';
import '../../library/home/data/home_fixture.dart';
import 'bubble_support.dart';
import 'minimised_support.dart' show settleFrames;

final routePage = find.byType(MobileNowPlaying);

final routeAlbum = AlbumKey('eminem', 'recovery');

Future<ProviderContainer> pumpRouteApp(
  WidgetTester tester, {
  bool Function()? hasTrack,
  int hideAfter = 0,
  String? Function()? coverKey,
  List<Override> overrides = const [],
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
            albumKey: routeAlbum,
            status: TrackAvailability.present,
            relPath: 'a.flac',
            coverKey: coverKey?.call(),
          ),
        ),
      ),
      ...overrides,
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

final routeMore = find.descendant(
  of: routePage,
  matching: find.byWidgetPredicate(
    (w) => w is KIconButton && w.tooltip == 'More',
  ),
);

/// The icon button named [tooltip].
Finder iconButton(String tooltip) =>
    find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == tooltip);

/// The ⋮ of Now Playing (or [more]), "Go to", then the page called [name].
Future<void> goToFromMenu(
  WidgetTester tester,
  String name, {
  Finder? more,
}) async {
  await tester.tap(more ?? routeMore);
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
  // Bounded: the ring of a busy chat left in the round button never settles.
  await settleFrames(tester);
}

/// A page that asks before it drops what was typed, as the tag editor does.
class EditPage extends StatefulWidget {
  const EditPage({super.key});

  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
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

Future<void> tapPill(WidgetTester tester) async {
  await tester.tapAt(pillBox(tester).centerLeft + const Offset(28, 0));
  await tester.pumpAndSettle();
}

Future<void> openRouteQueue(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Next up'));
  await tester.pumpAndSettle();
  // The deck page is one pressable laid over its label.
  await tester.tapAt(tester.getCenter(find.text('Next up')));
  await tester.pumpAndSettle();
}

Future<void> systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

List<String> routeStack(ProviderContainer c) => [
  for (final m
      in c.read(routerProvider).routerDelegate.currentConfiguration.matches)
    m.matchedLocation,
];

Future<void> pushEdit(WidgetTester tester, ProviderContainer c) async {
  final router = c.read(routerProvider);
  unawaited(
    router.routerDelegate.navigatorKey.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const EditPage()),
    ),
  );
  await tester.pumpAndSettle();
}

String topLocation(ProviderContainer c) => c
    .read(routerProvider)
    .routerDelegate
    .currentConfiguration
    .last
    .matchedLocation;
