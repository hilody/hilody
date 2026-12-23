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

SongFill fill(
  TagDraft d, {
  String name = 'Yesterday',
  List<String> artists = const ['The Beatles'],
  List<SongRelease> releases = const [help],
  SongRelease? picked,
  String? searched,
  String? searchedArtist,
}) {
  final query = SongQuery(
    title: searched ?? name,
    artist: searchedArtist ?? artists.join(', '),
  );
  final match = rankSongMatches(
    query: query,
    durationMs: 200000,
    albums: songAlbums(d),
    candidates: [
      SongCandidate(
        id: 'a',
        title: name,
        artists: artists,
        durationMs: 200000,
        releases: releases,
      ),
    ],
  ).single;
  return buildSongFill(d, match: match, query: query, release: picked);
}

/// `field: from → to`, a star for a ticked row.
List<String> lines(List<SongFillRow> rows) => [
  for (final r in rows)
    '${r.ticked ? '*' : ''}'
        '${r.cells.map((c) => '${c.field.name}: ${c.from}>${c.to ?? '∅'}').join(', ')}',
];

void main() {
  test('empty title and artist of a match are ticked', () {
    final f = fill(draft({}));
    expect(lines(f.rows), ['*title: >Yesterday', '*artist: >The Beatles']);
  });

  test('a field with text is offered unticked, an equal one only counted', () {
    final f = fill(draft({title: 'yesterday', artist: 'The Beatles'}));
    expect(lines(f.rows), ['title: yesterday>Yesterday']);
    expect(f.unchanged, 1);
  });

  test('no tick without a match', () {
    final f = fill(draft({}), searched: 'Help');
    expect(f.rows.map((r) => r.ticked), [false, false]);
  });

  test('the artists to compare include those of the song', () {
    final f = fill(draft({artist: 'Oasis'}), searchedArtist: 'The Beatles');
    expect(f.rows.map((r) => r.ticked), [false, false]);
  });

  test('"empty" also means never touched', () {
    final cleared = draft({}, saved: {title: 'Old'});
    expect(fill(cleared).rows.first.ticked, isFalse);
    final typed = draft({title: 'Draft'})..type(title, '');
    expect(typed.shown(title), '');
    expect(fill(typed).rows.first.ticked, isFalse);
    final blanked = draft({title: 'x'}, saved: {title: null})..undo(title);
    expect(fill(blanked).rows.first.ticked, isFalse);
  });

  test('a title that is the file name may be ticked over', () {
    TagDraft file({
      String kind = 'local',
      Map<TrackEditField, String?> saved = const {},
    }) => draft(
      {title: 'yesterday_01'},
      locator: '/m/yesterday_01.mp3',
      kind: kind,
      saved: saved,
    );
    expect(fill(file()).rows.first.ticked, isTrue);
    for (final kind in ['subsonic', 'jellyfin', 'plugin']) {
      expect(fill(file(kind: kind)).rows.first.ticked, isFalse, reason: kind);
    }
    expect(fill(file(saved: {title: 'x'})).rows.first.ticked, isFalse);
    final tag = draft({title: 'Other'}, locator: '/m/yesterday_01.mp3');
    expect(fill(tag).rows.first.ticked, isFalse);
  });

  test('a file name is not replaced across scripts', () {
    bool ticked(String from, String to) => fill(
      draft({title: from}, locator: '/m/$from.mp3'),
      name: to,
    ).rows.first.ticked;
    expect(ticked('花束を君に', 'Hanataba wo Kimi ni'), isFalse);
    expect(ticked('사랑', 'Sarang'), isFalse);
    expect(ticked('Привет', 'Privet'), isFalse);
    expect(ticked('ラーメン', '拉麺'), isTrue);
    expect(ticked('01 - yesterday', 'Yesterday'), isTrue);
    expect(ticked('사랑 love', 'love 사랑'), isTrue);
  });

  test('artist stays unticked when it decides the album', () {
    SongFillRow artistRow(Map<TrackEditField, String?> v) =>
        fill(draft(v)).rows.last;
    expect(artistRow({album: 'Help!'}).ticked, isFalse);
    expect(artistRow({album: 'Help!', albumArtist: 'X'}).ticked, isTrue);
    expect(artistRow({}).ticked, isTrue);
    final cleared = draft({album: 'Help!', albumArtist: 'X'})
      ..type(albumArtist, '');
    expect(fill(cleared).rows.last.ticked, isFalse);
  });

  test('several artists are joined and shown as they will split', () {
    final f = fill(draft({}), artists: ['K', 'DA'], releases: []);
    expect(f.rows.last.cells.single.to, 'K; DA');
    expect(f.rows.last.cells.single.splitInto, ['K', 'DA']);
    final slash = fill(draft({}), artists: ['K/DA'], releases: []);
    expect(slash.rows.last.cells.single.splitInto, ['K', 'DA']);
    expect(fill(draft({})).rows.last.cells.single.splitInto, isNull);
  });

  test('no release at the source', () {
    final f = fill(draft({}), releases: []);
    expect(f.albumMode, SongAlbumMode.none);
    expect(f.albumRows, isEmpty);
  });

  test('a song without an album chooses first, even from one release', () {
    for (final releases in [
      [help],
      [help, love],
    ]) {
      final f = fill(draft({}), releases: releases);
      expect(f.albumMode, SongAlbumMode.choose);
      expect(f.albumRows, isEmpty);
      expect(f.releases.length, releases.length);
    }
  });

  test('the only release of the own album: each field on its own', () {
    final f = fill(
      draft({album: 'Help!', date: '1965', trackNo: '2', trackTotal: '14'}),
      releases: [love, help],
    );
    expect(f.albumMode, SongAlbumMode.sameAlbum);
    expect(f.release, help);
    expect(lines(f.albumRows), [
      'albumArtist: >The Beatles',
      'trackNo: 2>13',
      'discNo: >1, discTotal: >1',
    ]);
    expect(f.unchanged, greaterThanOrEqualTo(3));
  });

  test('two releases of the own album, or another artist, ask', () {
    const remaster = SongRelease(album: 'Help!', date: '2009');
    final two = fill(draft({album: 'Help!'}), releases: [help, remaster]);
    expect(two.albumMode, SongAlbumMode.choose);
    final artists = fill(draft({album: 'Help!', albumArtist: 'Oasis'}));
    expect(artists.albumMode, SongAlbumMode.choose);
  });

  test('order of the releases: own name, plugin order, compilations', () {
    const x = SongRelease(album: 'X');
    const own = SongRelease(album: 'Mine', compilation: true);
    final f = fill(
      draft({album: 'Mine', albumArtist: 'Z'}),
      releases: [love, x, own],
    );
    expect(f.releases, [own, x, love]);
  });

  test('another album picked: one ticked group, old values cleared', () {
    final d = draft({
      album: 'My Mix',
      albumArtist: 'Me',
      date: '2000',
      trackNo: '5',
      trackTotal: '9',
      discNo: '2',
    });
    final f = fill(d, releases: [help, love], picked: love);
    expect(f.albumMode, SongAlbumMode.wholeGroup);
    expect(lines(f.albumRows), [
      '*album: My Mix>Love Songs',
      '*albumArtist: Me>∅',
      '*releaseDate: 2000>∅',
      '*trackNo: 5>∅, trackTotal: 9>∅',
      '*discNo: 2>∅',
    ]);
  });

  test('a first album keeps what the source does not know', () {
    final d = draft({date: '2000', trackNo: '5', discNo: '2'});
    final f = fill(d, releases: [love], picked: love);
    expect(lines(f.albumRows), ['*album: >Love Songs']);
  });

  test('an album removed in the draft still clears the old numbers', () {
    final d = draft({album: 'My Mix', trackNo: '5'})..type(album, '');
    final f = fill(d, releases: [love], picked: love);
    expect(lines(f.albumRows), ['*album: >Love Songs', '*trackNo: 5>∅']);
  });

  test('a wrong field never clears', () {
    const broken = SongRelease(
      album: 'Other',
      wrong: {albumArtist, date, trackNo, trackTotal, discNo, discTotal},
    );
    final d = draft({
      album: 'My Mix',
      albumArtist: 'Me',
      date: '2000',
      trackNo: '5',
      discNo: '1',
    });
    final f = fill(d, releases: [broken], picked: broken);
    expect(lines(f.albumRows), ['*album: My Mix>Other']);
  });

  test('a number without a total', () {
    SongFill on(String from, String total, {required String own, int no = 7}) {
      final r = SongRelease(album: 'A', trackNo: no);
      return fill(
        draft({album: own, trackNo: from, trackTotal: total}),
        releases: [r],
        picked: r,
      );
    }

    // Same album and it fits: the total stays.
    expect(lines(on('5', '9', own: 'A').albumRows), ['trackNo: 5>7']);
    expect(lines(on('5', '6', own: 'A').albumRows), [
      'trackNo: 5>7, trackTotal: 6>∅',
    ]);
    expect(
      lines(on('5', '9', own: 'B').albumRows).last,
      '*trackNo: 5>7, trackTotal: 9>∅',
    );
  });

  test('a number equal but for leading zeros is the same', () {
    final f = fill(draft({album: 'Help!', trackNo: '013', trackTotal: '14'}));
    expect(
      f.albumRows.expand((r) => r.cells).map((c) => c.field),
      isNot(contains(trackNo)),
    );
  });

  test('no album row is ever ticked by the app', () {
    for (final values in <Map<TrackEditField, String?>>[
      {},
      {album: 'Help!'},
      {album: 'Other'},
    ]) {
      final f = fill(draft(values));
      expect(f.albumRows.where((r) => r.ticked), isEmpty, reason: '$values');
    }
  });

  test('applying goes through typing; nothing else changes', () {
    final d = draft({album: 'My Mix', trackNo: '5', trackTotal: '9'});
    final f = fill(d, releases: [love], picked: love);
    applySongFill(d, f.albumRows);
    expect(d.shown(album), 'Love Songs');
    expect((d.shown(trackNo), d.shown(trackTotal)), ('', ''));
    expect(d.shown(title), '');
    expect(d.canSave, isTrue);
    final set = d.ops().single.set;
    expect(set, {album: 'Love Songs', trackNo: null, trackTotal: null});
  });

  test('a second lookup in the same draft', () {
    final d = draft({});
    applySongFill(d, fill(d, picked: help).albumRows);
    expect(d.shown(date), '1965');
    final second = fill(d, releases: [help, love], picked: love);
    expect(second.albumMode, SongAlbumMode.wholeGroup);
    applySongFill(d, second.albumRows);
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
        applySongFill(d, fill(d, releases: [r], picked: r).albumRows);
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
      expect(after(values, [help, mine]), after(values, []));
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
    final d = draft({})..type(date, '1999');
    final f = fill(d, releases: [love], picked: love);
    expect(lines(f.albumRows), ['*album: >Love Songs']);
  });

  test('the same album name by another artist is another album', () {
    final d = draft({album: 'Help!', albumArtist: 'Oasis', date: '2000'});
    const undated = SongRelease(album: 'Help!', albumArtists: ['The Beatles']);
    final f = fill(d, releases: [undated], picked: undated);
    expect(lines(f.albumRows), [
      '*albumArtist: Oasis>The Beatles',
      '*releaseDate: 2000>∅',
    ]);
  });

  test('a value given back is not counted as agreeing', () {
    final d = draft({title: 'Yesterday', artist: 'The Beatles', date: '2000'});
    applySongFill(d, fill(d, picked: help).albumRows);
    d.type(date, '2000');
    final f = fill(d, releases: [love], picked: love);
    expect(f.unchanged, 2);
  });

  test('only number fields compare as numbers', () {
    for (final (from, to) in [('007', '7'), ('0x10', '16')]) {
      final f = fill(draft({title: from}), name: to);
      expect(lines(f.rows).first, 'title: $from>$to');
    }
  });

  test('decomposed accents are the same text', () {
    final f = fill(draft({title: 'Vi\u0300 Anh'}), name: 'V\u00ec Anh');
    expect(f.rows.map((r) => r.cells.single.field), [artist]);
    expect(f.unchanged, 1);
  });

  test('an unusable album artist does not make another album', () {
    const r = SongRelease(album: 'Help!', wrong: {albumArtist});
    final d = draft({album: 'Help!', albumArtist: 'X', date: '2000'});
    expect(fill(d, releases: [r]).albumMode, SongAlbumMode.sameAlbum);
  });

  test('no album artist when opened: the artist stays unticked', () {
    final d = draft({album: 'Help!'})..type(albumArtist, 'X');
    expect(fill(d).rows.last.ticked, isFalse);
  });

  test('a "feat." in the opened title blocks the ticks', () {
    final d = draft({title: 'Yesterday ft X'})..type(title, '');
    expect(fill(d).rows.map((r) => r.ticked), [false, false]);
  });

  test('a store suffix does not make another album', () {
    for (final suffix in [' - Single', ' - EP', ' - single']) {
      final release = SongRelease(album: 'Help!$suffix', trackNo: 1);
      final f = fill(draft({album: 'Help!'}), releases: [release]);
      expect(f.albumMode, SongAlbumMode.sameAlbum, reason: suffix);
      final other = fill(draft({album: 'Help!$suffix'}), releases: [help]);
      expect(other.albumMode, SongAlbumMode.sameAlbum, reason: suffix);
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
    List<SongFillRow> rows(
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
      return songFillRows(d, match: match, query: query, release: release);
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
