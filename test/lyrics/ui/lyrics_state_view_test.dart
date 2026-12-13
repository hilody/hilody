import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations_en.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_status.dart';
import 'package:kanaru/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:kanaru/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:kanaru/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:kanaru/src/lyrics/ui/lyrics_state_view.dart';
import 'package:kanaru/src/lyrics/ui/now_playing_lyric_state.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/domain/playable.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'lyrics_ui_host.dart';
import 'lyrics_spinner_finders.dart';

const _instrumental = LyricsInstrumental(
  OnlineLyricsRef(
    providerId: 'lrclib',
    providerName: 'LRCLIB',
    remoteId: 'r',
    how: OnlineHow.auto,
  ),
);

/// Pumps the state view for [lyrics] with every button wired; the callbacks
/// record which one was pressed.
Future<List<String>> _pump(
  WidgetTester tester,
  TrackLyrics lyrics, {
  bool desktop = false,
  bool wired = true,
  double textScale = 1,
  bool disableAnimations = false,
}) async {
  final pressed = <String>[];
  await LyricsUiHost().pump(
    tester,
    LyricsStateView(
      lyrics: lyrics,
      desktop: desktop,
      onOpenChoice: wired ? () => pressed.add('choice') : null,
      onFindOnline: wired ? () => pressed.add('find') : null,
      onOpenSettings: wired ? () => pressed.add('settings') : null,
      onAddSource: wired ? () => pressed.add('add') : null,
    ),
    textScale: textScale,
    disableAnimations: disableAnimations,
  );
  return pressed;
}

Finder _button(String label) => find.ancestor(
  of: find.text(label),
  matching: find.bySubtype<ButtonStyleButton>(),
);

void main() {
  testWidgets('none (not searchable): title and sentence, no button', (
    tester,
  ) async {
    await _pump(
      tester,
      const LyricsNone(reason: LyricsNoneReason.notSearchable),
    );
    expect(find.text('No lyrics'), findsOneWidget);
    expect(
      find.text('No lyrics in the file or in an .lrc file next to the song.'),
      findsOneWidget,
    );
    expect(find.bySubtype<ButtonStyleButton>(), findsNothing);
  });

  testWidgets('a track without a file says the same, with no button', (
    tester,
  ) async {
    await _pump(tester, const LyricsNone(reason: LyricsNoneReason.notPlaying));
    expect(find.text('No lyrics'), findsOneWidget);
    expect(find.bySubtype<ButtonStyleButton>(), findsNothing);
  });

  testWidgets('none with automatic search off: "Search manually…" finds', (
    tester,
  ) async {
    final pressed = await _pump(tester, const LyricsNone());
    expect(
      find.text(
        'No lyrics in the file or in an .lrc file next to the song. '
        'Automatic search is off.',
      ),
      findsOneWidget,
    );
    await tester.tap(_button('Search manually…'));
    expect(pressed, ['find']);
  });

  testWidgets('searching: spinner, title and the number of sources', (
    tester,
  ) async {
    await _pump(tester, const LyricsSearching(2));
    expect(find.text('Searching for lyrics…'), findsOneWidget);
    expect(
      find.text('No lyrics on this device yet · searching 2 enabled sources.'),
      findsOneWidget,
    );
    expect(byLyricsSpinner(), findsOneWidget);
    expect(find.bySubtype<ButtonStyleButton>(), findsNothing);
  });

  testWidgets('searching with animations off: a still arc', (tester) async {
    await _pump(tester, const LyricsSearching(1), disableAnimations: true);
    expect(byLyricsSpinner(), findsOneWidget);
    await expectStill(tester);
    expect(
      find.text('No lyrics on this device yet · searching 1 enabled source.'),
      findsOneWidget,
    );
  });

  testWidgets('not found: sources asked and off, and the find button', (
    tester,
  ) async {
    final pressed = await _pump(tester, const LyricsNotFound(asked: 2, off: 2));
    expect(find.text('Searched, no lyrics found'), findsOneWidget);
    expect(
      find.text('Searched 2 enabled sources. 2 other sources are off.'),
      findsOneWidget,
    );
    await tester.tap(_button('Find lyrics online…'));
    expect(pressed, ['find']);
  });

  testWidgets('not found with no source off drops the second sentence', (
    tester,
  ) async {
    await _pump(tester, const LyricsNotFound(asked: 1, off: 0));
    expect(find.text('Searched 1 enabled source.'), findsOneWidget);
  });

  testWidgets('not found with every source off says so', (tester) async {
    await _pump(tester, const LyricsNotFound(asked: 0, off: 3));
    expect(
      find.text(
        'No lyrics on this device · every online lyrics source is off.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('no lyrics plugin: "Add an online lyrics source"', (
    tester,
  ) async {
    final pressed = await _pump(tester, const LyricsNoSource());
    expect(
      find.text('No lyrics on this device and no online lyrics source yet.'),
      findsOneWidget,
    );
    await tester.tap(_button('Add an online lyrics source'));
    expect(pressed, ['add']);
  });

  testWidgets('the playing source missed and no plugin: says who, offers one', (
    tester,
  ) async {
    final pressed = await _pump(
      tester,
      const LyricsNoSource(missedAt: 'ZingMP3'),
    );
    expect(find.text('No online lyrics source yet'), findsOneWidget);
    expect(
      find.text(
        'ZingMP3 (the playing source) has no lyrics for this song and no '
        'lyrics plugin is installed.',
      ),
      findsOneWidget,
    );
    expect(find.text('Add an online lyrics source'), findsNothing);
    await tester.tap(_button('Install a lyrics plugin'));
    expect(pressed, ['add']);
  });

  testWidgets('instrumental: the button searches again', (tester) async {
    final pressed = await _pump(tester, _instrumental);
    expect(find.text('Instrumental song'), findsOneWidget);
    await tester.tap(_button('Not instrumental? Find lyrics online…'));
    expect(pressed, ['find']);
  });

  group('lookup failed', () {
    final retry = DateTime(2030, 1, 1, 21, 5);

    testWidgets('network: the reason and the retry time', (tester) async {
      final pressed = await _pump(
        tester,
        LyricsLookupFailed(
          reason: LookupFailReason.network,
          asked: 2,
          retryAt: retry,
        ),
      );
      expect(find.text('Network error while searching'), findsOneWidget);
      expect(
        find.text(
          'Network error searching 2 enabled sources · trying again at '
          '21:05.',
        ),
        findsOneWidget,
      );
      // The spinner has stopped: a failed state shows no progress.
      expect(byLyricsSpinner(), findsNothing);
      await tester.tap(_button('Find lyrics online…'));
      expect(pressed, ['find']);
    });

    testWidgets('needs configuration, nothing scheduled: no retry time', (
      tester,
    ) async {
      final pressed = await _pump(
        tester,
        const LyricsLookupFailed(
          reason: LookupFailReason.needsConfig,
          asked: 1,
        ),
      );
      expect(find.text('The sources need setting up.'), findsOneWidget);
      expect(find.text('Find lyrics online…'), findsNothing);
      await tester.tap(_button('Open settings'));
      expect(pressed, ['settings']);
    });

    testWidgets('sources that do not answer', (tester) async {
      await _pump(
        tester,
        LyricsLookupFailed(
          reason: LookupFailReason.noAnswer,
          asked: 1,
          retryAt: retry,
        ),
      );
      expect(find.text('Lyrics sources didn’t answer'), findsOneWidget);
      expect(find.text('Trying again at 21:05.'), findsOneWidget);
      expect(_button('Find lyrics online…'), findsOneWidget);
    });

    testWidgets(
      'no answer without a scheduled retry has only the title and action',
      (tester) async {
        await _pump(
          tester,
          const LyricsLookupFailed(reason: LookupFailReason.noAnswer, asked: 1),
        );
        expect(find.text('Lyrics sources didn’t answer'), findsOneWidget);
        expect(tester.widget<KEmpty>(find.byType(KEmpty)).message, isNull);
        expect(_button('Find lyrics online…'), findsOneWidget);
      },
    );
  });

  testWidgets('paused: until when, and the find button stays', (tester) async {
    final pressed = await _pump(
      tester,
      LyricsLookupPaused(DateTime(2030, 1, 1, 21, 5)),
    );
    expect(find.text('Lyrics sources are busy'), findsOneWidget);
    expect(
      find.text(
        'The lyrics sources are paused until 21:05: the server reported '
        'too many requests. Hilody searches again then.',
      ),
      findsOneWidget,
    );
    await tester.tap(_button('Find lyrics online…'));
    expect(pressed, ['find']);
  });

  testWidgets('a button without its callback is not drawn', (tester) async {
    await _pump(tester, const LyricsNotFound(asked: 1, off: 0), wired: false);
    expect(find.bySubtype<ButtonStyleButton>(), findsNothing);
    await _pump(tester, const LyricsNoSource(), wired: false);
    expect(find.bySubtype<ButtonStyleButton>(), findsNothing);
  });

  testWidgets('off: desktop and mobile say different things', (tester) async {
    await _pump(tester, const LyricsOff(null), desktop: true);
    expect(find.text('Lyrics are off for this song'), findsOneWidget);
    expect(
      find.text('Right-click the lyrics button to turn them back on.'),
      findsOneWidget,
    );
    await _pump(tester, const LyricsOff(null));
    expect(
      find.text('You chose “Don’t show lyrics” in Lyrics for this song.'),
      findsOneWidget,
    );
  });

  testWidgets('off: the button shows only when the owner gives one', (
    tester,
  ) async {
    await _pump(tester, const LyricsOff(null), wired: false);
    expect(find.text('Lyrics for this song'), findsNothing);
    final pressed = await _pump(tester, const LyricsOff(null));
    await tester.tap(find.text('Lyrics for this song'));
    expect(pressed, ['choice']);
  });

  testWidgets('loading stays blank', (tester) async {
    await _pump(tester, const LyricsLoading());
    expect(find.byType(Text), findsNothing);
  });

  for (final (title, lyrics) in <(String, TrackLyrics)>[
    ('Searching for lyrics…', const LyricsSearching(1)),
    ('No lyrics on this device', const LyricsNone()),
    ('No lyrics', const LyricsNone(reason: LyricsNoneReason.notSearchable)),
    ('No lyrics', const LyricsUnavailable(UnplayableReason.unknownTrack)),
    ('Searched, no lyrics found', const LyricsNotFound(asked: 1, off: 1)),
    ('Lyrics sources are off', const LyricsNotFound(asked: 0, off: 1)),
    for (final (title, reason) in [
      ('Network error while searching', LookupFailReason.network),
      ('Lyrics sources didn’t answer', LookupFailReason.noAnswer),
      ('Lyrics sources need setup', LookupFailReason.needsConfig),
    ])
      (title, LyricsLookupFailed(reason: reason, asked: 1)),
    ('Lyrics sources are busy', LyricsLookupPaused(DateTime(2030, 1, 1, 21))),
    ('No online lyrics source yet', const LyricsNoSource()),
    ('Instrumental song', _instrumental),
    ('Lyrics are off for this song', const LyricsOff(null)),
  ]) {
    for (final desktop in [false, true]) {
      testWidgets('${lyrics.runtimeType} "$title": the words of Now Playing, '
          '${desktop ? 'desktop tab' : 'lyrics screen'}', (tester) async {
        await _pump(tester, lyrics, desktop: desktop);
        final row = NowPlayingLyricState.of(
          AppLocalizationsEn(),
          PlayingLyrics(entryId: 1, trackId: const TrackId(1), lyrics: lyrics),
        );
        expect(find.text(title), findsOneWidget);
        expect(row.text, startsWith(title));
      });
    }
  }

  for (final (name, lyrics) in <(String, TrackLyrics)>[
    ('searching', const LyricsSearching(3)),
    ('not found', const LyricsNotFound(asked: 2, off: 2)),
    (
      'failed',
      LyricsLookupFailed(
        reason: LookupFailReason.network,
        asked: 2,
        retryAt: DateTime(2030, 1, 1, 21, 5),
      ),
    ),
    ('paused', LyricsLookupPaused(DateTime(2030, 1, 1, 21, 5))),
    ('instrumental', _instrumental),
    ('no source', const LyricsNoSource()),
  ]) {
    testWidgets('$name: 200 % text on a short screen scrolls, no overflow', (
      tester,
    ) async {
      await LyricsUiHost().pump(
        tester,
        SizedBox(
          height: 200,
          child: LyricsStateView(
            lyrics: lyrics,
            desktop: false,
            onFindOnline: () {},
            onAddSource: () {},
          ),
        ),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
