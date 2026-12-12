import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_status.dart';
import 'package:kanaru/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:kanaru/src/lyrics/ui/lyrics_card.dart';
import 'package:kanaru/src/lyrics/ui/lyrics_for_track_body.dart';
import 'package:kanaru/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:material_ui/material_ui.dart';

import 'lyrics_ui_host.dart';
import 'now_playing_lyric_host.dart';
import 'online/online_ui_overrides.dart';

const _network = LyricsLookupFailed(reason: LookupFailReason.network, asked: 1);
const _miss = LyricsNotFound(asked: 1, off: 0);
const _toast = 'Lyrics turned on for this song';

/// The line and the card do the same in every state.
final _blocks = <(String, Type, Widget Function(VoidCallback openLyrics))>[
  (
    'line',
    NowPlayingLyricLine,
    (open) => NowPlayingLyricLine(onOpenLyrics: open),
  ),
  ('card', LyricsCard, (open) => LyricsCard(onOpen: open)),
];

/// Frames without waiting for a ring that never stops.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  for (final (name, type, build) in _blocks) {
    group(name, () {
      final block = find.byType(type);

      Future<LyricBlockHost> open(
        WidgetTester tester,
        TrackLyrics lyrics, {
        TrackLyrics? afterSearch,
      }) async {
        final host = LyricBlockHost(lyrics)..afterSearch = afterSearch;
        await host.pump(tester, build);
        return host;
      }

      for (final (state, lyrics) in [
        ('synced lyrics', LyricsShown(syncedLyrics(3))),
        ('lyrics without times', LyricsShown(plainLyrics(3))),
        ('loading', const LyricsLoading()),
        ('searching', const LyricsSearching(1)),
        ('paused', LyricsLookupPaused(DateTime(2030, 1, 1, 21, 5))),
        (
          'a song that cannot be searched',
          const LyricsNone(reason: LyricsNoneReason.notSearchable),
        ),
      ]) {
        testWidgets('$state: opens the lyrics screen', (tester) async {
          final host = await open(tester, lyrics);
          await tester.tap(block);
          expect(host.lyricsScreens, 1);
        });
      }

      for (final (state, lyrics) in [
        ('not found', _miss),
        ('every source off', const LyricsNotFound(asked: 0, off: 1)),
        ('instrumental', LyricsInstrumental(onlineLyrics().online!)),
      ]) {
        testWidgets('$state: opens "Lyrics for this song", once', (
          tester,
        ) async {
          final host = await open(tester, lyrics);
          await tester.tap(block);
          await tester.tap(block, warnIfMissed: false);
          await _settle(tester);
          expect(find.byType(LyricsForTrackBody), findsOneWidget);
          expect(host.lyricsScreens, 0);
        });
      }

      for (final (what, after) in <(String, TrackLyrics)>[
        ('it is searched in place', const LyricsSearching(1)),
        ('a remembered miss shows', _miss),
      ]) {
        testWidgets('automatic search off: $what', (tester) async {
          final host = await open(
            tester,
            const LyricsNone(),
            afterSearch: after,
          );
          await tester.tap(block);
          await tester.pump();
          // The second tap of a double tap does not act on the new row.
          await tester.tap(block);
          await _settle(tester);
          expect(host.searched, {const TrackId(1)});
          expect(host.lyricsScreens, 0);
          expect(find.byType(LyricsForTrackBody), findsNothing);
        });
      }

      testWidgets('automatic search off and nothing changes: the lyrics '
          'screen opens', (tester) async {
        final host = await open(tester, const LyricsNone());
        await tester.tap(block);
        expect(host.searched, {const TrackId(1)});
        expect(host.lyricsScreens, 1);
      });

      for (final reason in [
        LookupFailReason.network,
        LookupFailReason.noAnswer,
      ]) {
        testWidgets('failed, ${reason.name}: looked up again, once', (
          tester,
        ) async {
          final host = await open(
            tester,
            LyricsLookupFailed(reason: reason, asked: 1),
          );
          await tester.tap(block);
          await tester.tap(block);
          expect(host.retried, [const TrackId(1)]);
          host.later();
          await tester.tap(block);
          expect(host.retried, hasLength(2));
          expect(host.lyricsScreens, 0);
        });
      }

      testWidgets('needs configuration: Settings at the online sources', (
        tester,
      ) async {
        await open(
          tester,
          const LyricsLookupFailed(
            reason: LookupFailReason.needsConfig,
            asked: 1,
          ),
        );
        await tester.tap(block);
        await _settle(tester);
        expect(find.text('settings sources'), findsOneWidget);
        expect(block, findsNothing);
      });

      testWidgets('no source: the plugin store, lyrics plugins', (
        tester,
      ) async {
        await open(tester, const LyricsNoSource());
        await tester.tap(block);
        await _settle(tester);
        expect(find.text('store lyrics'), findsOneWidget);
      });

      testWidgets('turned off: on again, one write, and a toast', (
        tester,
      ) async {
        final host = await open(tester, const LyricsOff(null));
        host.choices.gate = Completer();
        await tester.tap(block);
        host.later();
        await tester.tap(block);
        await tester.pump();
        expect(host.choices.calls, ['clear:1']);
        expect(find.text(_toast), findsNothing);
        host.choices.gate!.complete();
        await _settle(tester);
        expect(find.text(_toast), findsOneWidget);
      });

      testWidgets('turned off, the write fails: no toast, and it can be '
          'tried again', (tester) async {
        final host = await open(tester, const LyricsOff(null));
        host.choices.gate = Completer();
        await tester.tap(block);
        host.choices.gate!.completeError(StateError('refused'));
        await _settle(tester);
        expect(find.text(_toast), findsNothing);
        expect(tester.takeException(), isNull);
        host.choices.gate = null;
        host.later();
        await tester.tap(block);
        await _settle(tester);
        expect(find.text(_toast), findsOneWidget);
      });

      testWidgets('turned off, another song comes before the write ends: no '
          'toast', (tester) async {
        final host = await open(tester, const LyricsOff(null));
        host.choices.gate = Completer();
        await tester.tap(block);
        host.play(2, const LyricsSearching(1));
        host.choices.gate!.complete();
        await _settle(tester);
        expect(host.choices.calls, ['clear:1']);
        expect(find.text(_toast), findsNothing);
      });

      testWidgets('turned off, the page is gone before the write ends: '
          'nothing more', (tester) async {
        final host = await open(tester, const LyricsOff(null));
        host.choices.gate = Completer();
        await tester.tap(block);
        host.router.go('/settings/plugins');
        await _settle(tester);
        expect(block, findsNothing);
        host.choices.gate!.complete();
        await _settle(tester);
        expect(find.text(_toast), findsNothing);
        expect(tester.takeException(), isNull);
      });

      for (final (state, lyrics) in <(String, TrackLyrics)>[
        ('automatic search off', const LyricsNone()),
        ('failed', _network),
        ('not found', _miss),
        ('turned off', const LyricsOff(null)),
        ('no source', const LyricsNoSource()),
      ]) {
        testWidgets('$state: a tap on the row of a song that just changed '
            'does nothing', (tester) async {
          final host = await open(tester, lyrics);
          // The new song is there, its frame is not.
          host.play(2, lyrics);
          await tester.tap(block);
          await _settle(tester);
          expect(host.searched, isEmpty);
          expect(host.retried, isEmpty);
          expect(host.choices.calls, isEmpty);
          expect(host.lyricsScreens, 0);
          expect(host.location, '/');
          expect(find.byType(LyricsForTrackBody), findsNothing);
        });
      }

      testWidgets('an action whose state just went does nothing', (
        tester,
      ) async {
        final host = await open(tester, _network);
        host.play(1, LyricsShown(syncedLyrics(2)));
        await tester.tap(block);
        expect(host.retried, isEmpty);
        expect(host.lyricsScreens, 0);
      });

      testWidgets('nothing loaded: no button', (tester) async {
        final handle = tester.ensureSemantics();
        final host = await open(tester, const LyricsNone());
        host.stop();
        await tester.pump();
        expect(find.text('No lyrics on this device'), findsNothing);
        expect(
          tester.getSemantics(block),
          isNot(isSemantics(hasTapAction: true)),
        );
        expect(tester.getSemantics(block), isSemantics(isButton: false));
        await tester.tap(block, warnIfMissed: false);
        expect(host.lyricsScreens, 0);
        expect(host.searched, isEmpty);
        handle.dispose();
      });

      testWidgets('a screen reader hears the state and what a tap does', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final host = await open(tester, _network);
        Matcher button(String label, String hint) => isSemantics(
          label: label,
          isButton: true,
          hasTapAction: true,
          onTapHint: hint,
        );
        expect(
          tester.getSemantics(block),
          button(
            'Lyrics · Network error while searching. Try again',
            'Try again',
          ),
        );
        host.play(1, const LyricsSearching(1));
        await tester.pump();
        expect(
          tester.getSemantics(block),
          button('Lyrics · Searching for lyrics…', 'Open the lyrics screen'),
        );
        // The action is in the name too: iOS ignores the tap hint.
        host.play(1, LyricsShown(plainLyrics(3)));
        await tester.pump();
        expect(
          tester.getSemantics(block),
          button(
            // The card names the source of lyrics that show; the line the state.
            name == 'card'
                ? 'Lyrics · LRC file. Show all'
                : 'Lyrics · Lyrics don’t follow the song. Show all',
            'Show all',
          ),
        );
        handle.dispose();
      });
    });
  }
}
