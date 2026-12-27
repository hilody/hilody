import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/state/skins/installed_skin_lyrics_source.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/ui/lyrics_body.dart';
import 'package:hilody/src/lyrics/ui/plain_lyrics_view.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'lyric_playback.dart';
import 'lyrics_ui_host.dart';
import 'now_playing_lyric_host.dart';

LyricsBody _body({
  KLyricsSurface surface = KLyricsSurface.screen,
  VoidCallback? onOpenChoice,
  bool cover = true,
}) => LyricsBody(
  surface: surface,
  coverColumnShown: cover,
  onOpenChoice: onOpenChoice,
);

const _skinId = 'skin-00000000000000000000000000000001';

class _Skin extends InstalledLyricsSkinsSourceNotifier {
  _Skin(this.spec);

  final LyricsSpec spec;

  @override
  AsyncValue<List<InstalledLyricsSkinRecord>> build() => AsyncData([
    InstalledLyricsSkinRecord(
      installId: _skinId,
      name: 'Skin',
      spec: spec,
      scene: null,
      readPreview: null,
      previewLight: null,
      previewDark: null,
      hasUpdate: false,
    ),
  ]);
}

/// The body with [spec] chosen.
Future<LyricsUiHost> _skinned(WidgetTester tester, LyricsSpec spec) async {
  final host = LyricsUiHost(
    lyrics: LyricsShown(syncedLyrics(5)),
    line: 1,
    extra: [
      trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
      installedLyricsSkinsSourceProvider.overrideWith(() => _Skin(spec)),
    ],
  );
  await host.container
      .read(lyricsStyleChoiceProvider.notifier)
      .set(const SkinLyricsStyle(_skinId));
  await host.pump(tester, _body());
  await tester.pump();
  return host;
}

void main() {
  for (final (name, spec) in const [
    (
      'list',
      LyricsSpec(
        kind: LyricsSkinKind.list,
        align: LyricsSkinAlign.start,
        list: LyricsList(),
      ),
    ),
    (
      'route',
      LyricsSpec(kind: LyricsSkinKind.route, align: LyricsSkinAlign.start),
    ),
    (
      'scene',
      LyricsSpec(
        kind: LyricsSkinKind.list,
        align: LyricsSkinAlign.start,
        scene: (
          rest: 'assets/r.png',
          played: 'assets/p.png',
          tileHeight: 360,
          restTint: null,
        ),
      ),
    ),
    // Typed words start at the left without saying so.
    (
      'typed list',
      LyricsSpec(
        kind: LyricsSkinKind.list,
        list: LyricsList(reveal: LyricsReveal.type),
      ),
    ),
  ]) {
    testWidgets("the alignment of a $name skin goes over the user's, "
        'which stays', (tester) async {
      final host = await _skinned(tester, spec);
      await host.container
          .read(lyricsAlignProvider.notifier)
          .set(LyricsAlign.center);
      await tester.pump();
      LyricsAlign align() =>
          tester.widget<SyncedLyricsView>(find.byType(SyncedLyricsView)).align;
      expect(align(), LyricsAlign.start);

      await host.container
          .read(lyricsStyleChoiceProvider.notifier)
          .set(const BuiltinLyricsStyle(LyricsStyle.list));
      await tester.pump();
      expect(align(), LyricsAlign.center);
      expect(host.container.read(lyricsAlignProvider), LyricsAlign.center);
    });
  }

  testWidgets('a plain list skin sets the words in its font', (tester) async {
    await _skinned(
      tester,
      const LyricsSpec(
        kind: LyricsSkinKind.list,
        font: LyricsSkinFont.serif,
        list: LyricsList(),
      ),
    );
    final words = tester.widget<RichText>(
      find
          .descendant(
            of: find.text('Line 1', findRichText: true),
            matching: find.byType(RichText),
            matchRoot: true,
          )
          .first,
    );
    expect(words.text.style!.fontFamily, 'serif');
  });

  testWidgets('the Lyrics tab opens settings at the online sources', (
    tester,
  ) async {
    final host = LyricBlockHost(
      const LyricsLookupFailed(reason: LookupFailReason.needsConfig, asked: 1),
    );
    await host.pump(
      tester,
      (_) => Expanded(child: _body(surface: KLyricsSurface.tab)),
    );
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    expect(find.text('settings sources'), findsOneWidget);
    expect(find.byType(LyricsBody), findsNothing);
  });

  testWidgets('the style applies off the cover only, and a new one rebuilds '
      'the view', (tester) async {
    final host = LyricsUiHost(
      lyrics: LyricsShown(syncedLyrics(5)),
      line: 1,
      extra: [trackInfoProvider.overrideWith((ref, id) => Stream.value(null))],
    );
    await host.pump(tester, _body());
    final before = tester.state(find.byType(SyncedLyricsView));
    LyricsStyle style() =>
        tester.widget<SyncedLyricsView>(find.byType(SyncedLyricsView)).style;
    expect(style(), LyricsStyle.list);

    // The alignment keeps the place of the plain list.
    final align = host.container.read(lyricsAlignProvider.notifier);
    await align.set(LyricsAlign.center);
    await tester.pump();
    expect(tester.state(find.byType(SyncedLyricsView)), same(before));

    await host.container
        .read(lyricsStyleChoiceProvider.notifier)
        .set(BuiltinLyricsStyle(LyricsStyle.chat));
    await tester.pump();
    expect(style(), LyricsStyle.chat);
    final chat = tester.state(find.byType(SyncedLyricsView));
    expect(chat, isNot(same(before)));
    await align.set(LyricsAlign.start);
    await tester.pump();
    expect(tester.state(find.byType(SyncedLyricsView)), isNot(same(chat)));
  });

  testWidgets('the lyrics on the cover stay a list', (tester) async {
    final host = LyricsUiHost(lyrics: LyricsShown(syncedLyrics(5)), line: 1);
    await host.container
        .read(lyricsStyleChoiceProvider.notifier)
        .set(BuiltinLyricsStyle(LyricsStyle.chat));
    await host.pump(tester, _body(surface: KLyricsSurface.cover));
    expect(
      tester.widget<SyncedLyricsView>(find.byType(SyncedLyricsView)).style,
      LyricsStyle.list,
    );
  });

  testWidgets('loading is blank', (tester) async {
    final host = LyricsUiHost();
    await host.pump(tester, _body());
    expect(find.byType(Text), findsNothing);
    expect(find.byType(SyncedLyricsView), findsNothing);
  });

  testWidgets('synced and plain lyrics pick their views', (tester) async {
    final host = LyricsUiHost(lyrics: LyricsShown(syncedLyrics(5)), line: 1);
    await host.pump(tester, _body());
    expect(find.byType(SyncedLyricsView), findsOneWidget);
    host.setLyrics(LyricsShown(plainLyrics(5)));
    await tester.pump();
    expect(find.byType(PlainLyricsView), findsOneWidget);
    expect(find.byType(SyncedLyricsView), findsNothing);
  });

  testWidgets('the next track never shows the last track lines', (
    tester,
  ) async {
    final host = LyricsUiHost(lyrics: LyricsShown(syncedLyrics(5)), line: 1);
    await host.pump(tester, _body());
    expect(find.text('Line 1'), findsOneWidget);
    host.setLyrics(const LyricsLoading(), entryId: 2);
    await tester.pump();
    expect(find.text('Line 1'), findsNothing);
    host.setLyrics(LyricsShown(plainLyrics(3)), entryId: 2);
    await tester.pump();
    expect(find.text('Plain 0'), findsOneWidget);
  });

  testWidgets('none says what is missing, off offers the choice', (
    tester,
  ) async {
    var opened = 0;
    final host = LyricsUiHost(lyrics: const LyricsNone());
    await host.pump(tester, _body(onOpenChoice: () => opened++));
    expect(find.text('No lyrics on this device'), findsOneWidget);
    host.setLyrics(const LyricsOff(null));
    await tester.pump();
    expect(find.text('Lyrics are off for this song'), findsOneWidget);
    await tester.tap(find.text('Lyrics for this song'));
    expect(opened, 1);
  });

  testWidgets('the off sentence follows the surface', (tester) async {
    final host = LyricsUiHost(lyrics: const LyricsOff(null));
    await host.pump(tester, _body(surface: KLyricsSurface.tab));
    expect(
      find.text('Right-click the lyrics button to turn them back on.'),
      findsOneWidget,
    );
    // Without an owner callback there is no button yet.
    expect(find.text('Lyrics for this song'), findsNothing);
  });

  testWidgets('sizes come from the surface and the font scale setting', (
    tester,
  ) async {
    final host = LyricsUiHost(lyrics: LyricsShown(plainLyrics(3)));
    await host.pump(tester, _body());
    double size() => tester.widget<Text>(find.text('Plain 0')).style!.fontSize!;
    expect(size(), closeTo(25 * 0.7, 1e-9));
    await host.container
        .read(lyricsFontScaleProvider.notifier)
        .set(LyricsFontScale.large);
    await tester.pump();
    expect(size(), closeTo(25 * 1.2 * 0.7, 1e-9));
  });

  testWidgets('the tab at 1000 dp with the cover hidden uses 36', (
    tester,
  ) async {
    final host = LyricsUiHost(lyrics: LyricsShown(plainLyrics(3)));
    await host.pump(
      tester,
      _body(surface: KLyricsSurface.tab, cover: false),
      size: const Size(1000, 800),
    );
    expect(
      tester.widget<Text>(find.text('Plain 0')).style!.fontSize,
      closeTo(36 * 0.7, 1e-9),
    );
    expect(tester.getTopLeft(find.text('Plain 0')).dx, closeTo(120, 0.01));
  });

  testWidgets('the dim setting reaches the lines', (tester) async {
    final host = LyricsUiHost(lyrics: LyricsShown(syncedLyrics(5)), line: 1);
    await host.container.read(lyricsDimProvider.notifier).set(LyricsDim.strong);
    await host.pump(tester, _body());
    await tester.pump(const Duration(seconds: 1));
    final style = tester
        .widget<DefaultTextStyle>(
          find
              .ancestor(
                of: find.text('Line 3'),
                matching: find.byType(DefaultTextStyle),
              )
              .first,
        )
        .style;
    expect(style.color!.a, closeTo(0.20, 1e-6));
  });

  testWidgets('over the cover the unsung words keep 80 percent', (
    tester,
  ) async {
    final playback = LyricPlayback();
    addTearDown(playback.dispose);
    const lyrics = Lyrics(
      lines: [
        LyricLine(
          Duration.zero,
          'one',
          words: [LyricWord(Duration.zero, Duration(seconds: 2), 0, 3)],
        ),
      ],
      synced: true,
      origin: LyricsOrigin.lrc,
    );
    final host = LyricsUiHost(
      lyrics: const LyricsShown(lyrics),
      line: 0,
      extra: playback.overrides,
    );
    await host.pump(tester, _body(surface: KLyricsSurface.cover));
    expect(tester.widget<KTextSweep>(find.byType(KTextSweep)).unsung, 0.8);
  });
}
