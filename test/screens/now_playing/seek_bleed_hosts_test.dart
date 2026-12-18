import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/translation/track_translation_notifier.dart';
import 'package:hilody/src/lyrics/state/translation/translation_providers.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/plugin_seek_style.dart';
import 'package:hilody/src/playback/state/installed_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/ui/playback_time_label.dart';
import 'package:hilody/src/playback/ui/playback_waveform_seek_bar.dart';
import 'package:hilody/src/screens/now_playing/state/desktop_view.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_lyrics_strip.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_track_column.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_controls.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_draw_views.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_plugin_sheet.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_preview_card.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../lyrics/ui/lyrics_ui_host.dart' show syncedLyrics;
import '../../playback/support/seek_style_fixtures.dart';
import '../../shell/support/desktop_now_playing_host.dart';
import '../../shell/support/player_panel_harness.dart';
import '../../support/async_settle.dart';
import '../settings/support/settings_host.dart';
import 'support/lyrics_block.dart';

double _seekBarBleed(WidgetTester tester, Finder scope) {
  final wave = find.descendant(
    of: scope,
    matching: find.byType(KWaveformSeekBar),
  );
  if (wave.evaluate().isNotEmpty) {
    return tester.widget<KWaveformSeekBar>(wave.first).skinBleed;
  }
  final flat = find.descendant(
    of: scope,
    matching: find.byType(KFlatStyledSeekBar),
  );
  if (flat.evaluate().isNotEmpty) {
    return tester.widget<KFlatStyledSeekBar>(flat.first).skinBleed;
  }
  final squig = find.descendant(
    of: scope,
    matching: find.byType(KSquiggleSeekBar),
  );
  if (squig.evaluate().isNotEmpty) {
    return tester.widget<KSquiggleSeekBar>(squig.first).skinBleed;
  }
  final strands = find.descendant(
    of: scope,
    matching: find.byType(KStrandsSeekBar),
  );
  return tester.widget<KStrandsSeekBar>(strands.first).skinBleed;
}

class _IdleTranslation extends TrackTranslation {
  _IdleTranslation(super.trackId);

  @override
  TranslationView build() => TranslationView.idle;
}

class _InstalledStyles extends InstalledSeekStylesNotifier {
  _InstalledStyles(this.styles);

  final List<InstalledSeekStyle> styles;

  @override
  AsyncValue<InstalledSeekStyles> build() =>
      AsyncData(InstalledSeekStyles(styles));
}

void main() {
  testWidgets(
    'Now Playing phone passes skinBleed 24 and widens above KPanelFade',
    (tester) async {
      await pumpPlayerPanel(tester, size: const Size(390, 844));
      await openNowPlaying(tester);

      final controls = tester.widget<NowPlayingSeekControls>(
        find.descendant(
          of: find.byType(MobileNowPlaying),
          matching: find.byType(NowPlayingSeekControls),
        ),
      );
      expect(controls.skinBleed, seekSkinBleedPage);
      expect(controls.skinBleed, 24);
      expect(_seekBarBleed(tester, find.byType(MobileNowPlaying)), 24);

      // KPanelFade above NowPlayingSeekSlot must be widened by 2 * 24 over the
      // column width so its RepaintBoundary and OpacityLayer never clip bleed.
      final columnWidth = tester
          .getSize(find.byType(NowPlayingSeekControls))
          .width;
      final fadeFinder = find.ancestor(
        of: find.descendant(
          of: find.byType(MobileNowPlaying),
          matching: find.byType(NowPlayingSeekSlot),
        ),
        matching: find.byType(KPanelFade),
      );
      expect(fadeFinder, findsOneWidget);
      expect(
        tester.getSize(fadeFinder).width,
        closeTo(columnWidth + 2 * seekSkinBleedPage, 0.01),
      );
    },
  );

  testWidgets('Lyrics screen phone passes skinBleed 24', (tester) async {
    final lyrics = LyricsShown(syncedLyrics(40));
    await pumpPlayerPanel(
      tester,
      size: const Size(390, 844),
      overrides: [
        playingLyricsProvider.overrideWith(
          (ref) => PlayingLyrics(
            entryId: 1,
            trackId: const TrackId(1),
            lyrics: lyrics,
          ),
        ),
        playingLyricsLineProvider.overrideWith((ref) => 5),
        trackLyricsProvider.overrideWith((ref, id) => lyrics),
        trackTranslationProvider.overrideWith2((id) => _IdleTranslation(id)),
      ],
    );
    await openNowPlaying(tester);
    await tapLyrics(tester);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settleIo(tester);

    expect(find.byType(LyricsScreen), findsOneWidget);
    final controls = tester.widget<NowPlayingSeekControls>(
      find.descendant(
        of: find.byType(LyricsScreen),
        matching: find.byType(NowPlayingSeekControls),
      ),
    );
    expect(controls.skinBleed, seekSkinBleedPage);
    expect(controls.skinBleed, 24);
    expect(_seekBarBleed(tester, find.byType(LyricsScreen)), 24);
  });

  testWidgets('Desktop track column passes 24; lyrics strip passes 8 without '
      'overlapping elapsed or total boxes', (tester) async {
    final host = await pumpDesktopShell(
      tester,
      size: const Size(1280, 800),
      play: false,
    );
    await host.run(tester, () async {
      await host.h.play();
      await host.h.c.pause();
    });
    host.container.read(nowPlayingPanelProvider.notifier).open();
    await tester.pump();
    await settleSlide(tester);
    await settleIo(tester);

    // Split view: DesktopTrackColumn passes 24 (splitColumnPadding.left).
    expect(find.byType(DesktopTrackColumn), findsOneWidget);
    final colSlot = tester.widget<NowPlayingSeekSlot>(
      find.descendant(
        of: find.byType(DesktopTrackColumn),
        matching: find.byType(NowPlayingSeekSlot),
      ),
    );
    expect(colSlot.skinBleed, splitColumnPadding.left);
    expect(colSlot.skinBleed, 24);
    expect(_seekBarBleed(tester, find.byType(DesktopTrackColumn)), 24);

    // Lyrics-only view: DesktopLyricsStrip passes 8 (KStripPlan.timeGap), and
    // the widened seek frame stays between elapsed.right and total.left.
    host.container
        .read(nowPlayingViewModeProvider.notifier)
        .show(NowPlayingViewMode.lyricsOnly);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final strip = find.byType(DesktopLyricsStrip);
    expect(strip, findsOneWidget);
    final stripSlot = tester.widget<NowPlayingSeekSlot>(
      find.descendant(of: strip, matching: find.byType(NowPlayingSeekSlot)),
    );
    expect(stripSlot.skinBleed, KStripPlan.timeGap);
    expect(stripSlot.skinBleed, 8);
    expect(_seekBarBleed(tester, strip), 8);

    final times = find.descendant(
      of: strip,
      matching: find.byType(PlaybackTimeLabel),
    );
    expect(times, findsNWidgets(2));
    final elapsedRect = tester.getRect(times.first);
    final totalRect = tester.getRect(times.last);
    final widenedBarRect = tester.getRect(
      find.descendant(
        of: strip,
        matching: find.byType(PlaybackWaveformSeekBar),
      ),
    );
    expect(widenedBarRect.left, greaterThanOrEqualTo(elapsedRect.right - 0.01));
    expect(widenedBarRect.right, lessThanOrEqualTo(totalRect.left + 0.01));
    // And the widened bar actually bleeds 8 dp past the inner slot on each side.
    final slotRect = tester.getRect(
      find.descendant(of: strip, matching: find.byType(NowPlayingSeekSlot)),
    );
    expect(widenedBarRect.left, closeTo(slotRect.left - 8, 0.01));
    expect(widenedBarRect.right, closeTo(slotRect.right + 8, 0.01));
  });

  testWidgets('Settings preview card and plugin customise sheet pass 12; '
      'style cards keep 0', (tester) async {
    final snail = sampleStyle('snail');
    await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      size: const Size(420, 900),
      reduceMotion: true,
      overrides: [
        installedSeekStylesProvider.overrideWith(
          () => _InstalledStyles([snail]),
        ),
      ],
    );
    await settleIo(tester);

    // Settings preview card passes 12.
    expect(find.byType(SeekPreviewCard), findsOneWidget);
    expect(_seekBarBleed(tester, find.byType(SeekPreviewCard)), 12);

    // Plugin card preview (SeekDrawPreview) keeps 0.
    expect(find.byType(SeekDrawPreview), findsOneWidget);
    expect(_seekBarBleed(tester, find.byType(SeekDrawPreview)), 0);

    // Open plugin customise sheet via long-press on the plugin card.
    await tester.ensureVisible(find.text(snail.name));
    await tester.pump();
    await tester.longPress(find.text(snail.name));
    await tester.pumpAndSettle();

    expect(find.byType(SeekBarPluginSheet), findsOneWidget);
    expect(_seekBarBleed(tester, find.byType(SeekBarPluginSheet)), 12);

    // Verify no narrow RepaintBoundary between the sheet's KSeekSkinLayer and
    // KCustomiseSheetFrame's DecoratedBox preview container.
    final layer = find.descendant(
      of: find.byType(SeekBarPluginSheet),
      matching: find.byType(KSeekSkinLayer),
    );
    expect(layer, findsOneWidget);
    final layerBox = tester.renderObject<RenderBox>(layer);
    final barBox = tester.renderObject<RenderBox>(
      find.descendant(
        of: find.byType(SeekBarPluginSheet),
        matching: find.byType(KSeekGestureArea),
      ),
    );
    expect(layerBox.size.width, closeTo(barBox.size.width + 24, 0.01));
  });
}
