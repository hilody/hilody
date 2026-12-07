import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations_en.dart';
import 'package:kanaru/l10n/gen/app_localizations_vi.dart';
import 'package:kanaru/src/media/domain/remote_sources.dart';
import 'package:kanaru/src/playback/ui/track_block.dart';

import '../../support/blocked_source_support.dart';

void main() {
  final vi = AppLocalizationsVi();
  final en = AppLocalizationsEn();
  final song = onlineSong();

  TrackSource source(TrackSourceState state, [String? name = 'Audius']) =>
      (state: state, name: name);

  group('trackBlockOf', () {
    test('a song that plays has no block', () {
      expect(
        trackBlockOf(vi, song, source(TrackSourceState.available)),
        isNull,
      );
    });

    test('a local song, or no answer yet, has none', () {
      final removed = source(TrackSourceState.removed);
      expect(trackBlockOf(vi, localSong(), removed), isNull);
      expect(trackBlockOf(vi, song, null), isNull);
    });

    test('removed: the plugin is gone, said the same for every plugin', () {
      final block = trackBlockOf(vi, song, source(TrackSourceState.removed))!;
      expect(block.line, 'Plugin đã gỡ · Audius');
      expect(block.broken, isTrue);
      expect(block.message, 'Plugin Audius đã gỡ.');
    });

    test('locked: needs Pro, with the existing Free sentence', () {
      final block = trackBlockOf(
        vi,
        song,
        source(TrackSourceState.locked, 'ZingMP3'),
      )!;
      expect(block.line, 'Cần Hilody Pro · ZingMP3');
      expect(block.broken, isFalse);
      expect(block.message, vi.onlineSourcesFreeLine);
    });

    test('English words the same states', () {
      final removed = trackBlockOf(en, song, source(TrackSourceState.removed))!;
      expect(removed.line, 'Plugin removed · Audius');
      expect(removed.message, 'Plugin Audius was removed.');
      final locked = trackBlockOf(en, song, source(TrackSourceState.locked))!;
      expect(locked.line, 'Needs Hilody Pro · Audius');
    });

    for (final name in [null, '']) {
      test('a plugin with no name still says the state (name: "$name")', () {
        final removed = trackBlockOf(
          vi,
          song,
          source(TrackSourceState.removed, name),
        )!;
        expect(removed.line, 'Plugin đã gỡ');
        expect(removed.message, 'Plugin đã gỡ.');
        final locked = trackBlockOf(
          vi,
          song,
          source(TrackSourceState.locked, name),
        )!;
        expect(locked.line, 'Cần Hilody Pro');
        expect(removed.line + locked.line, isNot(contains('·')));
      });
    }
  });

  group('sourceNoteOf', () {
    test('every online song names its source, also one that plays', () {
      expect(
        sourceNoteOf(vi, song, source(TrackSourceState.available)),
        'Nguồn: Audius',
      );
      expect(
        sourceNoteOf(vi, song, source(TrackSourceState.removed)),
        'Nguồn: Audius',
      );
    });

    test('no note for a local song or an unknown name', () {
      expect(
        sourceNoteOf(vi, localSong(), source(TrackSourceState.available)),
        isNull,
      );
      expect(
        sourceNoteOf(vi, song, source(TrackSourceState.available, null)),
        isNull,
      );
    });
  });

  test('blockedLine joins a time or a count with the state', () {
    final block = trackBlockOf(vi, song, source(TrackSourceState.removed))!;
    expect(blockedLine(block, '21:42'), '21:42 · Plugin đã gỡ · Audius');
    expect(blockedLine(block, null), 'Plugin đã gỡ · Audius');
    expect(blockedLine(block, ''), 'Plugin đã gỡ · Audius');
  });

  test('trackSourceOf reads only the song\'s own source', () {
    final sources = removedSources();
    expect(trackSourceOf(sources, localSong()), isNull);
    expect(trackSourceOf(sources, song), (
      state: TrackSourceState.removed,
      name: 'Audius',
    ));
    expect(trackSourceOf(sources, onlineSong(install: 'never-installed')), (
      state: TrackSourceState.removed,
      name: null,
    ));
  });
}
