import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/library/ui/info/song_info_hero.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show Size, Text;

import 'song_info_fixtures.dart';
import 'song_info_harness.dart';
import 'song_info_online_rig.dart';
import 'song_info_online_support.dart';

RemoteSources _gone(String name, {String? account}) => RemoteSources({
  'inst-1': RemoteSourceEntry(
    name: name,
    live: false,
    account: account,
    locked: false,
  ),
});

void main() {
  for (final (shell, size) in shells) {
    group('online song, $shell', () {
      testWidgets('Source group replaces File, in order, with no file field', (
        tester,
      ) async {
        await openOnline(tester, size: size);
        expect(find.text('Source'), findsOneWidget);
        expect(find.text('File'), findsNothing);
        for (final gone in ['Path', 'Music folder', 'Size', 'Modified']) {
          expect(find.text(gone), findsNothing, reason: gone);
        }
        final labels = ['Plugin', 'Link', 'Track ID', 'Added'];
        double? last;
        for (final l in labels) {
          final at = rowLabel('Source', l);
          expect(at, findsOneWidget, reason: l);
          final y = tester.getTopLeft(at).dy;
          if (last != null) expect(y, greaterThan(last), reason: l);
          last = y;
        }
        expect(find.text('D7KyD'), findsOneWidget);
        expect(
          find.text('https://music.audius.co/the-weeknd/blinding-lights'),
          findsOneWidget,
        );
        expect(link('Audius'), findsOneWidget);
        expect(find.byType(KSourceAvatar), findsOneWidget);
        expect(tester.getSize(find.byType(KSourceAvatar)), const Size(20, 20));
      });

      testWidgets('artists and album link to the plugin pages', (tester) async {
        await openOnline(tester, size: size);
        expect(link('The Weeknd'), findsOneWidget);
        expect(link('Doja Cat'), findsOneWidget);
        expect(link('After Hours'), findsOneWidget);
        // The text between stays plain, in the same line.
        expect(find.text(', '), findsOneWidget);
        expect(
          tester.getCenter(link('The Weeknd')).dy,
          closeTo(tester.getCenter(find.text(', ')).dy, 12),
        );
      });

      testWidgets('one linked artist keeps the plain rest in its line', (
        tester,
      ) async {
        await openOnline(
          tester,
          size: size,
          details: onlineDetails(artistText: 'The Weeknd ft. Someone'),
          facts: const OnlineSongLinks(
            artists: [
              OnlineTextPiece(
                'The Weeknd',
                place: OnlinePlace(location: '/a', name: 'The Weeknd'),
              ),
              OnlineTextPiece(' ft. Someone'),
            ],
          ),
        );
        expect(link('The Weeknd'), findsOneWidget);
        expect(find.text(' ft. Someone'), findsOneWidget);
        expect(link('Someone'), findsNothing);
      });

      testWidgets('nothing linked: plain text that copies, no library link', (
        tester,
      ) async {
        await openOnline(
          tester,
          size: size,
          facts: linkedFacts(artists: false, album: false),
        );
        expect(find.byType(KTextLink).evaluate().map((e) => e.widget), [
          isA<KTextLink>().having((w) => w.text, 'text', 'Audius'),
        ]);
        expect(find.text('The Weeknd, Doja Cat'), findsOneWidget);
        expect(find.text('After Hours'), findsOneWidget);
      });

      testWidgets('without the port the texts are plain and there is no link', (
        tester,
      ) async {
        await openOnline(tester, size: size, facts: const OnlineSongLinks());
        // The port answered nothing: the stored text is the row.
        expect(find.text('The Weeknd, Doja Cat'), findsOneWidget);
        expect(find.text('Link'), findsNothing);
        expect(link('After Hours'), findsNothing);
      });

      testWidgets('the hero line is text, not links', (tester) async {
        await openOnline(tester, size: size);
        expect(
          find.descendant(
            of: find.byType(SongInfoHero),
            matching: find.byType(KTextLink),
          ),
          findsNothing,
        );
        expect(find.text('The Weeknd, Doja Cat · After Hours'), findsWidgets);
      });

      testWidgets('no ids, no web link: the Link row is not there', (
        tester,
      ) async {
        await openOnline(
          tester,
          size: size,
          details: onlineDetails(webUrl: null),
          facts: linkedFacts(artists: false, album: false, webLink: null),
        );
        expect(find.text('Link'), findsNothing);
        expect(find.text('Plugin'), findsOneWidget);
        expect(find.text('Track ID'), findsOneWidget);
      });
    });

    group('before the sources are known, $shell', () {
      testWidgets('no Plugin row, no notice, no error, then the row comes', (
        tester,
      ) async {
        final r = await openOnline(
          tester,
          size: size,
          sources: RemoteSources.unknown,
        );
        expect(rowLabel('Source', 'Plugin'), findsNothing);
        expect(find.text('Unknown'), findsNothing);
        expect(find.textContaining('removed'), findsNothing);
        expect(find.byType(KInlineNotice), findsNothing);
        expect(find.byType(KSourceAvatar), findsNothing);
        // The rest of the group is there.
        expect(rowLabel('Source', 'Track ID'), findsOneWidget);

        r.sources(availableSources());
        await tester.pump();
        expect(rowLabel('Source', 'Plugin'), findsOneWidget);
        expect(link('Audius'), findsOneWidget);
        expect(find.byType(KInlineNotice), findsNothing);
      });

      testWidgets('"Unknown" only once the answer is there without a name', (
        tester,
      ) async {
        final r = await openOnline(
          tester,
          size: size,
          sources: RemoteSources.unknown,
        );
        r.sources(RemoteSources({}));
        await tester.pump();
        expect(
          find.descendant(
            of: infoGroup('Source'),
            matching: find.text('Unknown'),
          ),
          findsOneWidget,
        );
      });
    });

    group('audio of an online song, $shell', () {
      testWidgets('stored facts only: no bit depth, no ReplayGain', (
        tester,
      ) async {
        await openOnline(tester, size: size);
        for (final l in ['Duration', 'Format', 'Bitrate', 'Sample rate']) {
          expect(rowLabel('Audio', l), findsOneWidget, reason: l);
        }
        expect(find.text('Bit depth'), findsNothing);
        expect(find.text('ReplayGain'), findsNothing);
        expect(find.text('16-bit'), findsNothing);
      });

      testWidgets('the eye never brings the bit depth back', (tester) async {
        final r = await openOnline(
          tester,
          size: size,
          details: onlineDetails(bitDepth: null, format: null),
        );
        r.h.settings.write('library.song_info_show_empty', true);
        await tester.pump();
        expect(find.text('Format'), findsOneWidget);
        expect(find.text('Bit depth'), findsNothing);
        expect(find.text('ReplayGain'), findsNothing);
        expect(find.text('Unknown'), findsWidgets);
      });

      testWidgets('the eye count leaves the bit depth out', (tester) async {
        // Empty: album artist, genre, composer, date, track, disc, language,
        // comment (tags) and no format fields are empty here; the bit depth
        // is empty too but is not a field of a stream.
        final r = await openOnline(
          tester,
          size: size,
          details: onlineDetails(bitDepth: null),
        );
        final eye = find.byWidgetPredicate(
          (w) =>
              w is KIconButton &&
              (w.tooltip.startsWith('Show ') &&
                  w.tooltip.endsWith('empty fields')),
        );
        final shown = tester.widget<KIconButton>(eye).tooltip;
        final n = int.parse(RegExp(r'\d+').firstMatch(shown)!.group(0)!);
        r.h.settings.write('library.song_info_show_empty', true);
        await tester.pump();
        expect(find.text('Unknown'), findsNWidgets(n));
      });

      testWidgets('no "Never played" note in the audio group', (tester) async {
        await openOnline(
          tester,
          size: size,
          details: onlineDetails(format: null),
        );
        expect(
          find.descendant(
            of: infoGroup('Audio'),
            matching: find.text('Never played'),
          ),
          findsNothing,
        );
      });

      testWidgets('the hero chips leave the bit depth out', (tester) async {
        await openOnline(tester, size: size);
        expect(
          find.descendant(
            of: find.byType(SongInfoHero),
            matching: find.text('MP3'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(SongInfoHero),
            matching: find.textContaining('bit'),
          ),
          findsNothing,
        );
      });
    });

    group('notice of a removed plugin, $shell', () {
      testWidgets('repository install: name, what stays, reinstall', (
        tester,
      ) async {
        // The port, not the page, drops the pages of a removed plugin.
        await openOnline(
          tester,
          size: size,
          sources: _gone('Audius'),
          facts: linkedFacts(artists: false, album: false),
        );
        expect(find.text('Plugin Audius removed'), findsOneWidget);
        expect(
          find.text(
            'The song stays in your playlists, Favorites and History with the '
            'saved info. Install Audius again to play this song.',
          ),
          findsOneWidget,
        );
        // The row: plain name, a warning, a grey tile, no link.
        expect(link('Audius'), findsNothing);
        expect(find.byType(KSourceAvatar), findsNothing);
        expect(
          find.descendant(
            of: infoGroup('Source'),
            matching: find.text('Audius'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: infoGroup('Source'),
            matching: find.text('Plugin removed'),
          ),
          findsOneWidget,
        );
        // Artists and album have no plugin to open any more.
        expect(link('The Weeknd'), findsNothing);
      });

      testWidgets('file install: no reinstall sentence', (tester) async {
        await openOnline(
          tester,
          size: size,
          details: onlineDetails(account: 'acct'),
          sources: _gone('Audius', account: 'acct'),
        );
        expect(find.text('Plugin Audius removed'), findsOneWidget);
        expect(
          find.text(
            'The song stays in your playlists, Favorites and History with the '
            'saved info.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Install'), findsNothing);
      });

      testWidgets('no name known: natural sentences, no gap', (tester) async {
        await openOnline(tester, size: size, sources: RemoteSources({}));
        expect(find.text('Plugin removed'), findsWidgets);
        expect(
          find.text(
            'The song stays in your playlists, Favorites and History with the '
            'saved info. Install the plugin again to play this song.',
          ),
          findsOneWidget,
        );
        final texts = tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data ?? '')
            .where((t) => t.contains('  ') || t.contains('{'));
        expect(texts, isEmpty);
        // The row says it does not know the name.
        expect(
          find.descendant(
            of: infoGroup('Source'),
            matching: find.text('Unknown'),
          ),
          findsOneWidget,
        );
      });

      testWidgets('it wins over the notice for few tags', (tester) async {
        await openOnline(
          tester,
          size: size,
          details: onlineDetails(
            title: 'track07',
            artistText: null,
            album: null,
            path: '/m/track07.mp3',
          ),
          sources: _gone('Audius'),
        );
        expect(find.text('Plugin Audius removed'), findsOneWidget);
        expect(find.text('This file has almost no tags'), findsNothing);
      });

      testWidgets('a locked source gets no notice and a normal link', (
        tester,
      ) async {
        await openOnline(tester, size: size, sources: lockedSources());
        expect(find.textContaining('removed'), findsNothing);
        expect(find.textContaining('Hilody Pro'), findsNothing);
        expect(link('Audius'), findsOneWidget);
        expect(link('The Weeknd'), findsOneWidget);
        expect(find.byType(KSourceAvatar), findsOneWidget);
      });

      testWidgets('the link still shows for a removed plugin', (tester) async {
        await openOnline(tester, size: size, sources: _gone('Audius'));
        expect(
          find.text('https://music.audius.co/the-weeknd/blinding-lights'),
          findsOneWidget,
        );
        expect(byTooltip('Open on Audius'), findsOneWidget);
      });
    });
  }

  testWidgets('a local song: File group, no Source, the port never asked', (
    tester,
  ) async {
    await openOnline(tester, details: fullDetails(id: 7));
    expect(find.text('File'), findsOneWidget);
    expect(find.text('Source'), findsNothing);
    expect(find.text('Bit depth'), findsOneWidget);
    expect(find.text('ReplayGain'), findsOneWidget);
    expect(link('Bùi Lan Hương'), findsWidgets);
    expect(asked, isEmpty);
  });

  testWidgets('opening an online song starts no plugin and no request', (
    tester,
  ) async {
    final r = await openOnline(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(r.opener.opened, isEmpty);
    expect(tester.takeException(), isNull);
  });
}

Finder byTooltip(String tooltip) => find.byWidgetPredicate(
  (w) => w is KIconButton && w.tooltip == tooltip,
  description: 'button "$tooltip"',
);
