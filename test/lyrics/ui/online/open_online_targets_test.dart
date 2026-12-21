import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/lyrics_choice_commands.dart';
import 'package:hilody/src/lyrics/state/online/online_commands_provider.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/online/open_online_targets.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_header.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/memory_settings_store.dart';
import '../picker/picker_harness.dart';
import 'modal_harness.dart';
import 'online_ui_overrides.dart';

/// Opens what "Tìm lời trực tuyến…" opens, with [sources] installed.
Future<void> _open(
  WidgetTester tester, {
  required bool loaded,
  required List<String> sources,
  Size size = const Size(400, 800),
}) async {
  final container = ProviderContainer(
    overrides: [
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      trackLyricsProvider.overrideWith((ref, id) => const LyricsNone()),
      playingLyricsProvider.overrideWith(
        (ref) => const PlayingLyrics(
          entryId: 1,
          trackId: TrackId(1),
          lyrics: LyricsNone(),
        ),
      ),
      lyricsChoiceCommandsProvider.overrideWithValue(RecordingChoiceCommands()),
      onlineLyricsCommandsProvider.overrideWithValue(RecordingOnlineCommands()),
      ...onlineUiOverrides(
        loaded: loaded,
        sources: [for (final s in sources) lyricsSource(s)],
      ),
      ...pickerOverrides(),
    ],
  );
  addTearDown(container.dispose);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: TextButton(
            onPressed: () => openFindOnline(context, const TrackId(1)),
            child: const Text('find'),
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.text('find'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

final _back = find.descendant(
  of: find.byType(PickerHeader),
  matching: find.byIcon(KIcons.back),
);
final _close = find.descendant(
  of: find.byType(PickerHeader),
  matching: find.byIcon(KIcons.close),
);

void main() {
  testWidgets('no lyrics plugin installed: "Lyrics for this song" opens', (
    tester,
  ) async {
    await _open(tester, loaded: true, sources: const []);
    expect(find.text('Lyrics for this song'), findsOneWidget);
    expect(_back, findsNothing);
  });

  testWidgets(
    'with a lyrics plugin: standalone picker opens with ✕ only (no ←), Back returns to lyrics area',
    (tester) async {
      await _open(tester, loaded: true, sources: ['lrclib']);
      expect(find.text('Choose lyrics'), findsOneWidget);
      expect(_back, findsNothing);
      expect(_close, findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Choose lyrics'), findsNothing);
      expect(find.text('Lyrics for this song'), findsNothing);
      expect(find.text('find'), findsOneWidget);
    },
  );

  testWidgets(
    'plugins not read yet: not "none", standalone picker opens with ✕ only',
    (tester) async {
      await _open(tester, loaded: false, sources: const []);
      expect(find.text('Choose lyrics'), findsOneWidget);
      expect(_back, findsNothing);
      expect(_close, findsOneWidget);
    },
  );

  testWidgets(
    'desktop: standalone picker opens with ✕ only (no ←), ✕ returns to lyrics area',
    (tester) async {
      await _open(
        tester,
        loaded: true,
        sources: ['lrclib'],
        size: const Size(1300, 800),
      );
      expect(find.text('Choose lyrics'), findsOneWidget);
      expect(_back, findsNothing);
      expect(_close, findsOneWidget);

      await tester.tap(_close);
      await tester.pumpAndSettle();
      expect(find.text('Choose lyrics'), findsNothing);
      expect(find.text('Lyrics for this song'), findsNothing);
      expect(find.text('find'), findsOneWidget);
    },
  );
}
