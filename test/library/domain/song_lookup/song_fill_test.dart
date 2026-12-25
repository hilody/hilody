import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/song_lookup/song_candidate.dart';
import 'package:hilody/src/library/domain/song_lookup/song_fill.dart';
import 'package:hilody/src/library/domain/song_lookup/song_match.dart';
import 'package:hilody/src/library/domain/tags/tag_editor.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';

const title = TrackEditField.title;
const artist = TrackEditField.artist;
const album = TrackEditField.album;
const albumArtist = TrackEditField.albumArtist;
const date = TrackEditField.releaseDate;
const trackNo = TrackEditField.trackNo;
const trackTotal = TrackEditField.trackTotal;
const discNo = TrackEditField.discNo;
const discTotal = TrackEditField.discTotal;

TagDraft draft(
  Map<TrackEditField, String?> values, {
  Map<TrackEditField, String?> saved = const {},
  String locator = '/m/01.mp3',
  String kind = 'local',
}) => TagDraft([
  EditorSong(
    info: const TrackInfo(
      id: TrackId(1),
      title: '',
      status: TrackAvailability.present,
      relPath: '01.mp3',
    ),
    type: EditorSourceType.file,
    sourceKind: kind,
    sourceName: 's',
    relPath: '01.mp3',
    locator: locator,
    hasFileName: kind == 'local',
    values: values,
    saved: saved,
  ),
]);

const help = SongRelease(
  album: 'Help!',
  albumArtists: ['The Beatles'],
  date: '1965',
  trackNo: 13,
  trackTotal: 14,
  discNo: 1,
  discTotal: 1,
);
const love = SongRelease(album: 'Love Songs', compilation: true);

/// `field: from>to` for what a tap on the result would write.
List<String> fill(
  TagDraft d, {
  String name = 'Yesterday',
  List<String> artists = const ['The Beatles'],
  SongRelease? release = help,
}) {
  final match = rankSongMatches(
    query: SongQuery(title: name, artist: artists.join(', ')),
    candidates: [
      SongCandidate(
        id: 'a',
        title: name,
        artists: artists,
        releases: [?release],
      ),
    ],
  ).single;
  return [
    for (final c in songFillCells(d, match: match, release: release))
      '${c.field.name}: ${d.shown(c.field) ?? ''}>${c.to ?? '∅'}',
  ];
}

/// The fill of [release], applied.
void put(TagDraft d, SongRelease release) {
  final match = rankSongMatches(
    query: const SongQuery(title: 'Yesterday', artist: 'The Beatles'),
    candidates: [
      SongCandidate(
        id: 'a',
        title: 'Yesterday',
        artists: const ['The Beatles'],
        releases: [release],
      ),
    ],
  ).single;
  fillSong(d, songFillCells(d, match: match, release: release));
}

void main() {
  test('a title with text stays, also when cleared or typed before', () {
    bool titled(TagDraft d) => fill(d).any((l) => l.startsWith('title:'));
    expect(titled(draft({})), isTrue);
    expect(titled(draft({title: 'yesterday'})), isFalse);
    expect(titled(draft({}, saved: {title: 'Old'})), isFalse);
    expect(titled(draft({title: 'Draft'})..type(title, '')), isFalse);
    final blanked = draft({title: 'x'}, saved: {title: null})..undo(title);
    expect(titled(blanked), isFalse);
  });

  test('a title that is the file name is filled over', () {
    TagDraft file({
      String kind = 'local',
      Map<TrackEditField, String?> saved = const {},
    }) => draft(
      {title: 'yesterday_01'},
      locator: '/m/yesterday_01.mp3',
      kind: kind,
      saved: saved,
    );
    bool titled(TagDraft d) => fill(d).any((l) => l.startsWith('title:'));
    expect(titled(file()), isTrue);
    for (final kind in ['subsonic', 'jellyfin', 'plugin']) {
      expect(titled(file(kind: kind)), isFalse, reason: kind);
    }
    expect(titled(file(saved: {title: 'x'})), isFalse);
    final tag = draft({title: 'Other'}, locator: '/m/yesterday_01.mp3');
    expect(titled(tag), isFalse);
  });

  test('a file name is not replaced across scripts', () {
    bool titled(String from, String to) => fill(
      draft({title: from}, locator: '/m/$from.mp3'),
      name: to,
    ).any((l) => l.startsWith('title:'));
    expect(titled('花束を君に', 'Hanataba wo Kimi ni'), isFalse);
    expect(titled('사랑', 'Sarang'), isFalse);
    expect(titled('Привет', 'Privet'), isFalse);
    expect(titled('ラーメン', '拉麺'), isTrue);
    expect(titled('01 - yesterday', 'Yesterday'), isTrue);
    expect(titled('사랑 love', 'love 사랑'), isTrue);
  });

  test('several artists are joined', () {
    final lines = fill(draft({}), artists: ['K', 'DA'], release: null);
    expect(lines.last, 'artist: >K; DA');
  });

  test('a first album keeps what the source does not know', () {
    final d = draft({
      title: 'T',
      artist: 'A',
      date: '2000',
      trackNo: '5',
      discNo: '2',
    });
    expect(fill(d, release: love), ['album: >Love Songs']);
  });

  test('an album removed in the draft still clears the old numbers', () {
    final d = draft({title: 'T', artist: 'A', album: 'My Mix', trackNo: '5'})
      ..type(album, '');
    expect(fill(d, release: love), ['album: >Love Songs', 'trackNo: 5>∅']);
  });

  test('a wrong field never clears', () {
    const broken = SongRelease(
      album: 'Other',
      wrong: {albumArtist, date, trackNo, trackTotal, discNo, discTotal},
    );
    final d = draft({
      title: 'T',
      artist: 'A',
      album: 'My Mix',
      albumArtist: 'Me',
      date: '2000',
      trackNo: '5',
      discNo: '1',
    });
    expect(fill(d, release: broken), ['album: My Mix>Other']);
  });

  test('a number without a total', () {
    List<String> on(String total, {required String own}) => fill(
      draft({
        title: 'T',
        artist: 'A',
        album: own,
        trackNo: '5',
        trackTotal: total,
      }),
      release: const SongRelease(album: 'A', trackNo: 7),
    ).where((l) => l.startsWith('track')).toList();

    // Same album and it fits: the total stays.
    expect(on('9', own: 'A'), ['trackNo: 5>7']);
    expect(on('6', own: 'A'), ['trackNo: 5>7', 'trackTotal: 6>∅']);
    expect(on('9', own: 'B'), ['trackNo: 5>7', 'trackTotal: 9>∅']);
  });

  test('a number equal but for leading zeros is the same', () {
    final lines = fill(
      draft({album: 'Help!', trackNo: '013', trackTotal: '14'}),
    );
    expect(lines.where((l) => l.startsWith('trackNo')), isEmpty);
  });

  test('applying goes through typing; nothing else changes', () {
    final d = draft({
      title: 'T',
      artist: 'A',
      album: 'My Mix',
      trackNo: '5',
      trackTotal: '9',
    });
    put(d, love);
    expect(d.shown(album), 'Love Songs');
    expect((d.shown(trackNo), d.shown(trackTotal)), ('', ''));
    expect(d.canSave, isTrue);
    final set = d.ops().single.set;
    expect(set, {album: 'Love Songs', trackNo: null, trackTotal: null});
  });

  test('a second lookup in the same draft', () {
    final d = draft({});
    put(d, help);
    expect(d.shown(date), '1965');
    put(d, love);
    expect(d.shown(album), 'Love Songs');
    expect(d.changed(date), isFalse);
    expect(d.changed(trackNo), isFalse);
  });

  group('what the source lacks goes back to the opened values', () {
    const bare = SongRelease(album: 'Love Songs');
    const mine = SongRelease(album: 'Mine');

    /// The values after filling each of [picks] in turn.
    List<String?> after(
      Map<TrackEditField, String?> values,
      List<SongRelease> picks,
    ) {
      final d = draft(values);
      for (final r in picks) {
        put(d, r);
      }
      return [for (final f in TrackEditField.values) d.shown(f)];
    }

    test('a song without an album', () {
      final values = {date: '2000', trackNo: '5'};
      final direct = after(values, [bare]);
      expect(after(values, [help, bare]), direct);
      expect(after(values, [bare, help, bare]), direct);
    });

    test('the album it opened with', () {
      final values = {album: 'Mine', date: '2000', trackNo: '5'};
      expect(after(values, [help, mine]), after(values, [mine]));
    });

    test('an unusable field, on a song without an album', () {
      const broken = SongRelease(
        album: 'Love Songs',
        wrong: {date, trackNo, trackTotal},
      );
      final values = {date: '2000'};
      expect(after(values, [help, broken]), after(values, [broken]));
    });

    test('an unusable field, on the album it opened with', () {
      const broken = SongRelease(
        album: 'Mine',
        wrong: {albumArtist, date, trackNo, trackTotal, discNo, discTotal},
      );
      final values = {album: 'Mine', date: '2000'};
      expect(after(values, [help, broken]), after(values, [broken]));
    });

    test('a number without a total, on the album it opened with', () {
      const numbered = SongRelease(album: 'Mine', trackNo: 7);
      final values = {album: 'Mine', trackNo: '5', trackTotal: '9'};
      expect(after(values, [help, numbered]), after(values, [numbered]));
    });
  });

  test('a song without any album keeps a typed value', () {
    final d = draft({title: 'T', artist: 'A'})..type(date, '1999');
    expect(fill(d, release: love), ['album: >Love Songs']);
  });

  test('the same album name by another artist is another album', () {
    final d = draft({
      title: 'T',
      artist: 'A',
      album: 'Help!',
      albumArtist: 'Oasis',
      date: '2000',
    });
    const undated = SongRelease(album: 'Help!', albumArtists: ['The Beatles']);
    expect(fill(d, release: undated), [
      'albumArtist: Oasis>The Beatles',
      'releaseDate: 2000>∅',
    ]);
  });

  test('only number fields compare as numbers', () {
    for (final (from, to) in [('007', '7')]) {
      final d = draft({title: from}, locator: '/m/$from.mp3');
      expect(fill(d, name: to).first, 'title: $from>$to');
    }
  });

  test('decomposed accents are the same text', () {
    final d = draft({title: 'Vi\u0300 Anh'}, locator: '/m/Vi\u0300 Anh.mp3');
    final lines = fill(d, name: 'V\u00ec Anh');
    expect(lines.where((l) => l.startsWith('title')), isEmpty);
  });

  test('an unusable album artist or a store suffix is the same album', () {
    for (final release in const [
      SongRelease(album: 'Help!', wrong: {albumArtist}),
      SongRelease(album: 'Help! - Single'),
      SongRelease(album: 'Help! - EP'),
      SongRelease(album: 'Help! - single'),
    ]) {
      final d = draft({album: 'Help!', albumArtist: 'X', date: '2000'});
      expect(
        fill(d, release: release).where((l) => l.startsWith('releaseDate')),
        isEmpty,
        reason: release.album,
      );
    }
  });

  test('a store suffix does not lower a match', () {
    final match = rankSongMatches(
      query: const SongQuery(title: 'Yesterday', artist: 'The Beatles'),
      durationMs: 200000,
      albums: ['Help!'],
      candidates: const [
        SongCandidate(
          id: 'a',
          title: 'Yesterday',
          artists: ['The Beatles'],
          durationMs: 200000,
          releases: [SongRelease(album: 'Help! - EP')],
        ),
      ],
    ).single;
    expect(match.level, SongMatchLevel.match);
  });

  group('one tap', () {
    List<SongFillCell> rows(
      TagDraft d, {
      String name = 'Yesterday',
      SongRelease? release = help,
    }) {
      final query = SongQuery(title: name, artist: 'The Beatles');
      final match = rankSongMatches(
        query: query,
        candidates: [
          SongCandidate(
            id: 'a',
            title: name,
            artists: const ['The Beatles'],
            releases: [?release],
          ),
        ],
      ).single;
      return songFillCells(d, match: match, release: release);
    }

    Map<TrackEditField, String?> filled(TagDraft d) => {
      for (final f in TrackEditField.values)
        if (d.changed(f)) f: d.shown(f),
    };

    const whole = {
      album: 'Help!',
      albumArtist: 'The Beatles',
      date: '1965',
      trackNo: '13',
      trackTotal: '14',
      discNo: '1',
      discTotal: '1',
    };

    test('an empty song gets everything, match or not', () {
      final d = draft({});
      fillSong(d, rows(d));
      expect(filled(d), {title: 'Yesterday', artist: 'The Beatles', ...whole});
    });

    test('text stays; a file name goes, unless in another script', () {
      final d = draft({title: 'Mine', artist: 'Me'});
      fillSong(d, rows(d));
      expect(filled(d), whole);

      final file = draft({title: 'y_01'}, locator: '/m/y_01.mp3');
      fillSong(file, rows(file));
      expect(file.shown(title), 'Yesterday');

      final kana = draft({title: '花束を君に'}, locator: '/m/花束を君に.mp3');
      fillSong(kana, rows(kana, name: 'Hanataba wo Kimi ni'));
      expect(kana.shown(title), '花束を君に');
    });

    test('a missing artist is filled although it may move the album', () {
      final d = draft({album: 'Help!'});
      fillSong(d, rows(d));
      expect(d.shown(artist), 'The Beatles');
    });

    test('the same album takes the whole set of one source', () {
      final d = draft({album: 'Help!', trackNo: '2', date: '1990'});
      fillSong(d, rows(d));
      expect([d.shown(trackNo), d.shown(date)], ['13', '1965']);
      // A second release of that album knows no date and no numbers.
      const bare = SongRelease(album: 'Help!', albumArtists: ['The Beatles']);
      fillSong(d, rows(d, release: bare));
      expect([d.shown(trackNo), d.shown(date)], ['2', '1990']);
    });

    test('another album clears what the source does not know', () {
      final d = draft({album: 'Old', trackNo: '2', date: '1990'});
      fillSong(d, rows(d, release: const SongRelease(album: 'Help!')));
      expect(filled(d), {
        title: 'Yesterday',
        artist: 'The Beatles',
        album: 'Help!',
        trackNo: '',
        date: '',
      });
    });

    test('no release, no album field', () {
      final d = draft({album: 'Old', date: '1990'});
      fillSong(d, rows(d, release: null));
      expect(d.changed(album) || d.changed(date), isFalse);
    });

    test('undo gives back what was typed or taken back before', () {
      final d =
          draft({album: 'Old', date: '1990', discNo: '3'}, saved: {discNo: '4'})
            ..type(album, 'Typed')
            ..undo(discNo);
      final undo = fillSong(d, rows(d)).undo;
      expect([d.shown(album), d.shown(discNo)], ['Help!', '1']);
      undo();
      expect(filled(d), {album: 'Typed', discNo: '4'});
      expect(d.isReverted(discNo), isTrue);
    });

    test('undo keeps a field edited after the fill', () {
      final d = draft({});
      final undo = fillSong(d, rows(d)).undo;
      d.type(album, 'Later');
      undo();
      expect(filled(d), {album: 'Later'});
    });

    test('two fills in a row, each undone in turn', () {
      final d = draft({});
      final first = fillSong(d, rows(d)).undo;
      final second = fillSong(
        d,
        rows(
          d,
          release: const SongRelease(album: 'Other', date: '2000'),
        ),
      ).undo;
      expect([d.shown(album), d.shown(trackNo)], ['Other', '']);
      second();
      expect([d.shown(album), d.shown(trackNo)], ['Help!', '13']);
      first();
      expect(d.changedCount, 0);
    });

    const named = SongRelease(album: 'Help!');
    const full = {
      album: 'Help!',
      albumArtist: 'The Beatles',
      date: '1965',
      trackNo: '13',
      trackTotal: '14',
      discNo: '1',
      discTotal: '1',
    };

    test('a source without album artists does not make another album', () {
      final d = draft(full);
      expect(fillSong(d, rows(d, release: named)).cleared, isEmpty);
      for (final MapEntry(:key, :value) in full.entries) {
        expect(d.shown(key), value, reason: key.name);
      }
    });

    test('typed on the same album stays', () {
      final d = draft({album: 'Help!'})
        ..type(date, '1965')
        ..type(trackNo, '13');
      fillSong(d, rows(d, release: named));
      expect([d.shown(date), d.shown(trackNo)], ['1965', '13']);
    });

    test('typed on a song without an album stays, unusable or not', () {
      for (final release in const [
        named,
        SongRelease(album: 'Help!', wrong: {date}),
      ]) {
        final d = draft({})
          ..type(album, 'Help!')
          ..type(date, '1965');
        fillSong(d, rows(d, release: release));
        expect(d.shown(date), '1965');
      }
    });

    test('typed stays on another album; untouched goes and is told', () {
      final d = draft({album: 'Old', date: '1990', discNo: '2'})
        ..type(album, 'Help!')
        ..type(date, '1965')
        ..type(trackNo, '13')
        ..type(trackTotal, '9');
      final done = fillSong(d, rows(d, release: named));
      expect(
        [d.shown(date), d.shown(trackNo), d.shown(trackTotal)],
        ['1965', '13', '9'],
      );
      expect(done.cleared, {discNo});
    });

    test('a typed total stays beside a filled number', () {
      final d = draft({album: 'Help!'})..type(trackTotal, '9');
      fillSong(
        d,
        rows(d, release: const SongRelease(album: 'Help!', trackNo: 13)),
      );
      expect([d.shown(trackNo), d.shown(trackTotal)], ['13', '9']);
    });

    test('a ↶ stays', () {
      final d = draft({album: 'Help!', date: '1999'}, saved: {date: '1965'})
        ..undo(date);
      fillSong(d, rows(d, release: named));
      expect([d.isReverted(date), d.shown(date)], [true, '1965']);
    });

    test("a second fill does not keep the first one's total", () {
      final d = draft({album: 'Help!', trackTotal: '10'});
      fillSong(d, rows(d));
      fillSong(
        d,
        rows(d, release: const SongRelease(album: 'Help!', trackNo: 3)),
      );
      expect([d.shown(trackNo), d.shown(trackTotal)], ['3', '10']);
    });

    test('a number above the total from before the fills clears it', () {
      final d = draft({album: 'Help!', trackTotal: '10'});
      fillSong(d, rows(d));
      fillSong(
        d,
        rows(d, release: const SongRelease(album: 'Help!', trackNo: 12)),
      );
      expect([d.shown(trackNo), d.shown(trackTotal)], ['12', '']);
    });

    test('a result without a release takes the earlier album back', () {
      final d = draft({});
      fillSong(d, rows(d));
      final done = fillSong(d, rows(d, release: null));
      expect(filled(d), {title: 'Yesterday', artist: 'The Beatles'});
      expect(done.cleared, full.keys.toSet());
      done.undo();
      expect(d.shown(album), 'Help!');
    });

    test('a file name comes back when the next title is another script', () {
      final d = draft({title: 'y_01'}, locator: '/m/y_01.mp3');
      fillSong(d, rows(d));
      fillSong(d, rows(d, name: '花束を君に'));
      expect(d.shown(title), 'y_01');
    });

    test("typing or ↶ over a filled field makes it the user's", () {
      final d = draft({date: '1990'}, saved: {discNo: '4'});
      fillSong(d, rows(d));
      d
        ..type(date, '1970')
        ..undo(discNo);
      expect([d.isFilled(date), d.isFilled(discNo)], [false, false]);
      fillSong(d, rows(d, release: named));
      expect(d.shown(date), '1970');
    });

    test('undo brings the marks back with the values', () {
      final d = draft({});
      fillSong(d, rows(d));
      fillSong(d, rows(d, release: named)).undo();
      expect(d.isFilled(date), isTrue);
    });

    test('an older fill cannot be taken back over a newer one', () {
      final d = draft({album: 'Old', date: '1990'});
      final first = fillSong(d, rows(d)).undo;
      fillSong(d, rows(d, release: const SongRelease(album: 'Other')));
      final now = filled(d);
      first();
      expect(filled(d), now);
    });
  });
}
