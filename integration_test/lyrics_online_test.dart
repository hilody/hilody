import 'package:flutter/widgets.dart' show Navigator, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:hilody/src/lyrics/state/online/streaming_lyrics_sources_provider.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/lyrics_for_track_body.dart';
import 'package:hilody/src/lyrics/ui/lyrics_source_button.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_preview_page.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';

import '../test/lyrics/support/fake_plugin_runner.dart';
import 'support/harness.dart';

/// Online lyrics on the real app, Linux or phone, with a scripted lyrics
/// plugin instead of a real one: the automatic lookup shows a result, "Không
/// đúng bài" moves to the next one, and the Chọn lời picker (search, choose,
/// "Dùng lời này") keeps a result as the song's own copy. One launch: the
/// window starts narrow (mobile shell: sheets, the preview page) and is
/// widened at the end (desktop shell: dialog with the preview beside the
/// list). Asserts state (providers, semantics, widget types), never pixels.
///
/// Run: `tool/integration_test.sh linux integration_test/lyrics_online_test.dart`
/// (through the main checkout's `main-build.sh`).

const _pluginId = 'fake-lrclib';

/// The song of the fixture without lyrics: tags "IT No Lyrics" by "Hilody
/// Fixture". The scripted results carry no length, so only an exact title and
/// artist is believed; the three results below all have them.
const _title = 'IT No Lyrics';
const _artist = 'Hilody Fixture';

Map<String, Object?> _item(String id, String title, String lyrics) => {
  'id': id,
  'title': title,
  'artist': _artist,
  'lyrics': lyrics,
};

/// The plugin: the automatic `search` (the song's tags) answers two copies,
/// the manual one (free text) answers a live and an acoustic version.
void _script(FakePluginRunner runner) {
  runner.on(_pluginId, 'lyrics.search', (request, _) {
    final input = request.input;
    final manual = input is Map && input.containsKey('text');
    return searchAnswer(
      manual
          ? [
              _item('r3', '$_title (Live)', '[00:00.50]Live first line'),
              _item('r4', '$_title (Acoustic)', '[00:00.50]Acoustic line'),
            ]
          : [
              _item('r1', _title, '[00:00.50]Online first line'),
              _item('r2', _title, '[00:00.50]Second copy line'),
            ],
    );
  });
}

Finder _iconButton(String tooltip) =>
    find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == tooltip);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('online lyrics: lookup, wrong song, picker, keep', (
    tester,
  ) async {
    Logger.root.level = Level.WARNING;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 900);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();

    final runner = FakePluginRunner();
    _script(runner);
    final app = await startHilody(
      tester,
      overrides: [
        pluginRunnerProvider.overrideWithValue(runner),
        lyricsSourcesLoadedProvider.overrideWithValue(true),
        streamingLyricsSourcesProvider.overrideWithValue(const {}),
        lyricsSourcesProvider.overrideWithValue(const [
          LyricsSource(
            id: _pluginId,
            name: 'LRCLIB',
            version: 1,
            origin: LyricsSourceOrigin.repo,
            enabled: true,
          ),
        ]),
      ],
    );
    final container = app.container;
    final player = container.read(playerControllerProvider);
    container.read(lyricsAutoSearchProvider.notifier).set(true);
    final noneId = TrackId((await app.trackIdsByTitle())[_title]!);
    // The automatic lookup runs only while something watches the playing
    // track's lyrics (in the app: the Now Playing card or the lyrics screen).
    // The library page shown here watches nothing, and a bare `read` of the
    // auto-dispose provider drops it at once, which cancels the lookup's
    // start timer. This listener stands in for the Now Playing card.
    final watching = container.listen(trackLyricsProvider(noneId), (_, _) {});
    addTearDown(watching.close);

    AppLocalizations l10n() =>
        AppLocalizations.of(tester.element(find.byType(Navigator).first));
    OnlineLyricsRef? shown() =>
        switch (container.read(trackLyricsProvider(noneId))) {
          LyricsShown(:final lyrics) => lyrics.online,
          _ => null,
        };
    Future<void> waitShown(String remoteId, OnlineHow how) => app.pumpUntil(
      () => shown()?.remoteId == remoteId && shown()?.how == how,
      what: 'online lyrics $remoteId ($how) to show',
      timeout: const Duration(seconds: 20),
    );
    final modal = find.byType(LyricsForTrackBody);
    Future<void> waitOpen(Finder f, String what) => app.pumpUntil(
      () => f.evaluate().isNotEmpty,
      what: what,
      timeout: const Duration(seconds: 15),
    );
    Future<void> waitGone(Finder f, String what) => app.pumpUntil(
      () => f.evaluate().isEmpty,
      what: what,
      timeout: const Duration(seconds: 15),
    );

    await player.playTracks([
      noneId,
    ], context: const PlayContext(PlayContextKind.songs));
    await app.pumpUntil(
      () => container.read(nowPlayingProvider).value?.trackId == noneId,
      what: 'the song without lyrics to be playing',
    );
    await player.pause();

    // The lookup found a result by itself: a copy of the cache, not kept.
    await waitShown('r1', OnlineHow.auto);
    expect(
      runner.calls.any(
        (c) =>
            c.script == 'lyrics.search' &&
            (c.input as Map).containsKey('title'),
      ),
      isTrue,
    );

    // ============ mobile shell: the modal is a sheet, the picker a sheet ====
    await tester.tap(find.byType(MiniPlayer));
    await waitOpen(find.byType(MobileNowPlaying), 'mobile Now Playing');
    final lyricsTile = find.descendant(
      of: find.byType(KMenuActionBar),
      matching: find.text(l10n().libraryMenuBarLyrics),
    );
    Future<void> openModalFromMore() async {
      await tester.tap(_iconButton(l10n().playbackMore));
      await waitOpen(lyricsTile.hitTestable(), 'the song menu');
      await tester.tap(lyricsTile);
      await waitOpen(modal, 'Lời cho bài này');
    }

    Future<void> closeMenu() async {
      await waitOpen(
        lyricsTile.hitTestable(),
        'the song menu under the lyrics',
      );
      await tester.binding.handlePopRoute();
      await waitGone(lyricsTile, 'the song menu to close');
    }

    // "Không đúng bài": refuses r1, the lookup goes on to the next one.
    await openModalFromMore();
    expect(find.text(l10n().lyricsChoiceReject), findsOneWidget);
    await tester.tap(find.text(l10n().lyricsChoiceReject));
    await waitGone(modal, 'the modal to close after refusing');
    await waitShown('r2', OnlineHow.auto);
    await closeMenu();

    // Picker: "Tìm lời trực tuyến…" switches the modal to it.
    await openModalFromMore();
    await tester.tap(find.text(l10n().lyricsFindOnline));
    await waitOpen(find.text(l10n().lyricsPickerTitle), 'the picker');
    expect(modal, findsNothing);
    await waitOpen(
      find.textContaining('$_title (Live)'),
      'the manual search results',
    );
    expect(
      runner.calls.any(
        (c) =>
            c.script == 'lyrics.search' &&
            (c.input as Map)['text'] == '$_title $_artist',
      ),
      isTrue,
      reason: 'the field starts as "title artist" and searches at once',
    );
    // A tap opens the preview page; Back goes to the list, a tap again and
    // "Dùng lời này" keeps it.
    await tester.tap(find.textContaining('$_title (Live)'));
    await waitOpen(find.byType(PickerPreviewPage), 'the preview page');
    await tester.binding.handlePopRoute();
    await waitGone(find.byType(PickerPreviewPage), 'Back from the preview');
    expect(find.text(l10n().lyricsPickerTitle), findsOneWidget);
    await tester.tap(find.textContaining('$_title (Live)'));
    await waitOpen(find.byType(PickerPreviewPage), 'the preview page again');
    final use = find.widgetWithText(KModalButton, l10n().lyricsPickerUse);
    // Enabled is not enough: the fake answers at once, so the button can be
    // on before the preview sheet has finished sliding in (still below the
    // screen edge, where a tap misses).
    await app.pumpUntil(
      () =>
          use.hitTestable().evaluate().isNotEmpty &&
          isSemantics(isEnabled: true).matches(tester.getSemantics(use), {}),
      what: 'Dùng lời này to be enabled and on screen',
    );
    await tester.tap(use);
    await waitGone(find.text(l10n().lyricsPickerTitle), 'the picker to close');
    await waitShown('r3', OnlineHow.kept);
    await waitGone(lyricsTile, 'choosing lyrics closes the menu too');
    expect(find.byType(MobileNowPlaying), findsOneWidget);

    // ============ desktop shell: widen the window ===========================
    tester.view.physicalSize = const Size(1400, 900);
    await app.pumpUntil(
      () => container.read(nowPlayingPanelProvider).covered,
      what: 'the desktop Now Playing panel after widening',
    );
    await waitOpen(find.byType(DesktopNowPlaying), 'desktop Now Playing');
    Future<void> openModalFromButton() async {
      await tester.tap(find.byType(LyricsSourceButton));
      await waitOpen(modal, 'Lời cho bài này (desktop)');
    }

    // Refusing the kept copy: the lookup shows the next result again.
    await openModalFromButton();
    await tester.tap(find.text(l10n().lyricsChoiceReject));
    await waitGone(modal, 'the modal to close after refusing (desktop)');
    await waitShown('r2', OnlineHow.auto);

    // The picker is a dialog: list on the left, the lyrics beside it.
    await openModalFromButton();
    await tester.tap(find.text(l10n().lyricsFindOnline));
    await waitOpen(find.text(l10n().lyricsPickerTitle), 'the picker (desktop)');
    await waitOpen(
      find.textContaining('$_title (Acoustic)'),
      'the manual search results (desktop)',
    );
    await tester.tap(find.textContaining('$_title (Acoustic)'));
    await waitOpen(find.text('Acoustic line'), 'the preview beside the list');
    final useDesktop = find.widgetWithText(
      KModalButton,
      l10n().lyricsPickerUse,
    );
    await app.pumpUntil(
      () =>
          useDesktop.hitTestable().evaluate().isNotEmpty &&
          isSemantics(isEnabled: true)
              .matches(tester.getSemantics(useDesktop), {}),
      what: 'Dùng lời này to be enabled and on screen (desktop)',
    );
    await tester.tap(useDesktop);
    await waitGone(
      find.text(l10n().lyricsPickerTitle),
      'the picker to close (desktop)',
    );
    await waitShown('r4', OnlineHow.kept);

    semantics.dispose();
  });
}
