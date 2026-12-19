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
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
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
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_preview_card.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_previews.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_skin_sheet.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../integration_test/support/seek_bleed_bounds.dart';
import '../../lyrics/ui/lyrics_ui_host.dart' show syncedLyrics;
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

class _InstalledSkinStyles extends InstalledSkinSeekStylesNotifier {
  _InstalledSkinStyles(this.styles);

  final List<InstalledSkinSeekStyle> styles;

  @override
  AsyncValue<InstalledSkinSeekStyles> build() =>
      AsyncData(InstalledSkinSeekStyles(styles));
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

  testWidgets(
    'Settings preview card and skin customise sheet pass 12; style cards keep 0',
    (tester) async {
      final snail = InstalledSkinSeekStyle(
        installId: 'skin-${1.toRadixString(16).padLeft(32, '0')}',
        name: 'Snail',
        version: 1,
        sha256: 'sha-snail',
        revision: 1,
        spec: const SeekbarSpec(
          track: FlatTrack(),
          primary: SkinRgbColor(0xFF4FD8),
          glow: 4,
        ),
      );
      await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        size: const Size(420, 900),
        reduceMotion: true,
        overrides: [
          installedSkinSeekStylesProvider.overrideWith(
            () => _InstalledSkinStyles([snail]),
          ),
        ],
      );
      await settleIo(tester);

      // Settings preview card passes 12.
      expect(find.byType(SeekPreviewCard), findsOneWidget);
      expect(_seekBarBleed(tester, find.byType(SeekPreviewCard)), 12);

      // Built-in style card previews (SeekStylePreview) keep bleed 0, and
      // installed skin cards render static preview images rather than live
      // SeekDrawPreview widgets.
      expect(find.byType(SeekStylePreview), findsWidgets);
      for (
        var i = 0;
        i < find.byType(SeekStylePreview).evaluate().length;
        i++
      ) {
        expect(_seekBarBleed(tester, find.byType(SeekStylePreview).at(i)), 0);
      }
      expect(find.byType(SeekDrawPreview), findsNothing);

      // Open skin customise sheet via long-press on the skin card.
      await tester.ensureVisible(find.text(snail.name));
      await tester.pump();
      await tester.longPress(find.text(snail.name));
      await tester.pumpAndSettle();

      expect(find.byType(SeekBarSkinSheet), findsOneWidget);
      expect(_seekBarBleed(tester, find.byType(SeekBarSkinSheet)), 12);

      // Verify the sheet's KSeekSkinLayer is widened by 2 * 12 over the inner
      // gesture area and no narrow RepaintBoundary sits between the layer and
      // KCustomiseSheetFrame.
      final layer = find.descendant(
        of: find.byType(SeekBarSkinSheet),
        matching: find.byType(KSeekSkinLayer),
      );
      expect(layer, findsOneWidget);
      final layerBox = tester.renderObject<RenderBox>(layer);
      final barBox = tester.renderObject<RenderBox>(
        find.descendant(
          of: find.byType(SeekBarSkinSheet),
          matching: find.byType(KSeekGestureArea),
        ),
      );
      expect(layerBox.size.width, closeTo(barBox.size.width + 24, 0.01));

      final layerRect = layerBox.localToGlobal(Offset.zero) & layerBox.size;
      final sheetStop = tester.renderObject(find.byType(KCustomiseSheetFrame));
      var sawBoundary = false;
      RenderObject? node = layerBox.parent;
      while (node != null) {
        if (node is RenderRepaintBoundary) {
          sawBoundary = true;
          final rect = node.localToGlobal(Offset.zero) & node.size;
          expect(rect.left, lessThanOrEqualTo(layerRect.left + 0.01));
          expect(rect.right, greaterThanOrEqualTo(layerRect.right - 0.01));
        }
        if (identical(node, sheetStop)) break;
        node = node.parent;
      }
      expect(sawBoundary, isTrue);
    },
  );

  group('seekBleedFrameFor / skinLayerFitsBleedFrame selfcheck helper', () {
    const inner = Rect.fromLTWH(40, 100, 300, 72);

    test('host bleed constants match 24 / 8 / 12', () {
      expect(SeekBleedHost.page.bleed, 24);
      expect(SeekBleedHost.strip.bleed, 8);
      expect(SeekBleedHost.card.bleed, 12);
    });

    for (final host in SeekBleedHost.values) {
      test('${host.name}: accepts widened layer, rejects overflow', () {
        final frame = seekBleedFrameFor(inner, host);
        expect(frame.left, inner.left - host.bleed);
        expect(frame.right, inner.right + host.bleed);
        expect(frame.top, inner.top);
        expect(frame.bottom, inner.bottom);

        expect(
          skinLayerFitsBleedFrame(layer: frame, inner: inner, host: host),
          isTrue,
        );
        // Exceeding left, right, top, or bottom past tolerance must fail.
        expect(
          skinLayerFitsBleedFrame(
            layer: Rect.fromLTRB(
              frame.left - 1,
              frame.top,
              frame.right,
              frame.bottom,
            ),
            inner: inner,
            host: host,
          ),
          isFalse,
        );
        expect(
          skinLayerFitsBleedFrame(
            layer: Rect.fromLTRB(
              frame.left,
              frame.top,
              frame.right + 1,
              frame.bottom,
            ),
            inner: inner,
            host: host,
          ),
          isFalse,
        );
        expect(
          skinLayerFitsBleedFrame(
            layer: Rect.fromLTRB(
              frame.left,
              frame.top - 1,
              frame.right,
              frame.bottom,
            ),
            inner: inner,
            host: host,
          ),
          isFalse,
        );
        expect(
          skinLayerFitsBleedFrame(
            layer: Rect.fromLTRB(
              frame.left,
              frame.top,
              frame.right,
              frame.bottom + 1,
            ),
            inner: inner,
            host: host,
          ),
          isFalse,
        );
      });
    }
  });
}
