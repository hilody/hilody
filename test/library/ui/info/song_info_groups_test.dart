import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/domain/info/release_date.dart';
import 'package:hilody/src/library/domain/info/song_details.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart'
    show ReplayGainKind;
import 'package:hilody/src/library/ui/info/song_info_formats.dart';
import 'package:hilody/src/library/ui/info/song_info_other_rows.dart'
    show formatReplayGainDb;
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/ui/info/song_info_groups.dart';
import 'package:hilody/src/library/ui/info/song_info_notice.dart';
import 'package:hilody/src/library/ui/info/song_info_spec.dart';

import 'song_info_fixtures.dart';

final _now = DateTime(2026, 11, 23);
final _en = lookupAppLocalizations(const Locale('en'));
final _vi = lookupAppLocalizations(const Locale('vi'));

List<InfoGroupSpec> _groups(
  SongDetails d, {
  AppLocalizations? l10n,
  bool showEmpty = false,
  bool canReveal = true,
  bool desktop = true,
  String? cloudSource,
}) => buildSongInfoGroups(
  l10n ?? _en,
  d,
  _now,
  showEmpty: showEmpty,
  canReveal: canReveal,
  desktop: desktop,
  cloudSource: cloudSource,
);

Map<InfoRowId, InfoRowSpec> _rows(List<InfoGroupSpec> groups) => {
  for (final g in groups)
    for (final r in g.rows) r.id: r,
};

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('vi');
  });

  for (final dav in [true, false]) {
    test(
      'cloud file group uses a copyable source and ${dav ? 'relative path' : 'server song ID'}',
      () {
        final song = SongDetails(
          id: fullDetails().id,
          title: 'Song',
          status: dav ? SongFileStatus.present : SongFileStatus.remote,
          addedAt: 1,
          folder: dav ? fullDetails().folder : null,
          cloudKind: dav ? 'webdav' : 'subsonic',
          cloudSongId: dav ? null : 'abc',
          sourceName: 'Home',
          path: dav ? 'a/song.mp3' : null,
        );
        final rows = _rows(
          _groups(song, cloudSource: dav ? 'WebDAV' : 'Subsonic'),
        );
        expect(
          rows[InfoRowId.plugin]?.copyText,
          dav ? 'Home · WebDAV' : 'Home · Subsonic',
        );
        expect(rows.containsKey(InfoRowId.musicFolder), false);
        if (dav) {
          expect(rows[InfoRowId.path]?.value, 'a/song.mp3');
          expect(rows[InfoRowId.path]?.canReveal, false);
        } else {
          expect(rows[InfoRowId.locator]?.copyText, 'abc');
          expect(rows.containsKey(InfoRowId.path), false);
        }
      },
    );
  }
  for (final hasPath in [true, false]) {
    test('a third cloud source with ${hasPath ? 'a path' : 'an id'}', () {
      final rows = _rows(
        _groups(
          SongDetails(
            id: fullDetails().id,
            title: 'Song',
            status: hasPath ? SongFileStatus.present : SongFileStatus.remote,
            addedAt: 1,
            folder: hasPath ? fullDetails().folder : null,
            cloudKind: 'fake',
            cloudSongId: hasPath ? null : 'abc',
            sourceName: 'Home',
            path: hasPath ? 'a/song.mp3' : null,
          ),
          cloudSource: 'Fake',
        ),
      );
      expect(rows[InfoRowId.plugin]?.copyText, 'Home · Fake');
      expect(rows.containsKey(InfoRowId.path), hasPath);
      expect(rows.containsKey(InfoRowId.locator), !hasPath);
    });
  }
  group('a full song', () {
    late List<InfoGroupSpec> groups;
    late Map<InfoRowId, InfoRowSpec> rows;
    setUp(() {
      groups = _groups(fullDetails());
      rows = _rows(groups);
    });

    test('four groups in order; Lyrics is the next PR\'s slot', () {
      expect(groups.map((g) => g.id), ['tags', 'audio', 'file', 'you']);
    });

    test('tag rows carry their value or their links', () {
      expect(rows[InfoRowId.title]!.value, 'Ngày chưa giông bão');
      expect(rows[InfoRowId.artists]!.links.map((l) => l.text), [
        'Bùi Lan Hương',
        'Phan Mạnh Quỳnh',
      ]);
      expect(
        rows[InfoRowId.artists]!.links.first.location,
        startsWith('/library/artists/'),
      );
      expect(
        rows[InfoRowId.album]!.links.single.location,
        startsWith('/library/albums/'),
      );
      // The album artist shows even when it is also a track artist.
      expect(rows[InfoRowId.albumArtist]!.links.single.text, 'Bùi Lan Hương');
      expect(
        rows[InfoRowId.genre]!.links.single.location,
        LibraryLocations.genre('ballad'),
      );
      expect(rows[InfoRowId.composer]!.value, 'Phan Mạnh Quỳnh');
      expect(rows[InfoRowId.trackNo]!.value, '1/12');
      expect(rows[InfoRowId.disc]!.value, '1/2');
      expect(rows[InfoRowId.comment]!.value, 'Nhạc phim Người bất tử');
      expect(rows[InfoRowId.description]!.value, 'Bài hát chủ đề phim');
    });

    test('language links to its page and says it was detected', () {
      final row = rows[InfoRowId.language]!;
      expect(row.links.single.location, LibraryLocations.language('vi'));
      expect(row.badge, 'detected');
    });

    test('audio rows', () {
      expect(rows[InfoRowId.duration]!.value, '5:10');
      // Length rounds down: 239.6 s reads 3:59, not 4:00.
      expect(
        _rows(
          _groups(fullDetails(durationMs: 239600)),
        )[InfoRowId.duration]!.value,
        '3:59',
      );
      expect(rows[InfoRowId.format]!.value, 'FLAC');
      expect(rows[InfoRowId.bitrate]!.value, '2304 kbps (average)');
      expect(rows[InfoRowId.sampleRate]!.value, '96 kHz');
      expect(rows[InfoRowId.bitDepth]!.value, '24-bit');
      expect(rows[InfoRowId.channels]!.value, 'Stereo');
      expect(rows[InfoRowId.replayGain]!.soon, isFalse);
      expect(
        rows[InfoRowId.replayGain]!.copyText,
        'Track \u22127.2 dB · Album \u22126.8 dB',
      );
      expect(
        rows[InfoRowId.replayGain]!.value,
        'Track\u00A0\u22127.2\u00A0dB\u00A0· Album\u00A0\u22126.8\u00A0dB',
      );
    });

    test('file rows', () {
      final path = rows[InfoRowId.path]!;
      expect(path.kind, InfoRowKind.path);
      expect(path.value, '/home/u/Music/Blue/01 - Song.flac');
      expect(path.canReveal, isTrue);
      expect(rows[InfoRowId.musicFolder]!.value, '/home/u/Music');
      expect(rows[InfoRowId.size]!.value, '87.2 MB');
      expect(rows[InfoRowId.modified]!.value, contains('2025'));
      expect(rows[InfoRowId.added]!.value, contains('2026'));
    });

    test('yours rows: favorite button, rating soon, counts', () {
      expect(rows[InfoRowId.favorite]!.kind, InfoRowKind.favorite);
      expect(rows[InfoRowId.rating]!.soon, isTrue);
      expect(rows[InfoRowId.plays]!.value, '19 times');
      expect(rows[InfoRowId.skips]!.value, '2 times');
      expect(rows[InfoRowId.firstPlayed]!.value, isNot('Never played'));
    });

    test('nothing is empty', () {
      expect(rows.values.where((r) => r.empty), isEmpty);
    });
  });

  group('empty fields', () {
    final d = bareDetails();

    test('hidden by default, shown with the eye', () {
      final hidden = _rows(_groups(d));
      final shown = _rows(_groups(d, showEmpty: true));
      expect(hidden.containsKey(InfoRowId.composer), isFalse);
      expect(shown[InfoRowId.composer]!.empty, isTrue);
      expect(hidden.containsKey(InfoRowId.title), isTrue);
    });

    test('the count leaves out soon rows, Description and Codec', () {
      final shown = _rows(_groups(d, showEmpty: true));
      expect(shown.containsKey(InfoRowId.description), isFalse);
      expect(shown.containsKey(InfoRowId.codec), isFalse);
      final empties = shown.values
          .where((r) => r.empty)
          .map((r) => r.id)
          .toSet();
      expect(empties, contains(InfoRowId.replayGain));
      expect(empties, isNot(contains(InfoRowId.rating)));
      expect(songInfoEmptyCount(_en, d, _now, desktop: true), empties.length);
      // artists, album, album artist, genre, composer, released, track, disc,
      // language, comment, duration, bitrate, rate, depth, channels,
      // replayGain, size, modified, last played, music folder
      expect(empties, containsAll([InfoRowId.artists, InfoRowId.lastPlayed]));
    });

    test('Description appears only when the tag has one', () {
      expect(
        _rows(_groups(fullDetails())).containsKey(InfoRowId.description),
        isTrue,
      );
      expect(
        _rows(_groups(d, showEmpty: true)).containsKey(InfoRowId.description),
        isFalse,
      );
    });

    test('a song never played says so, not "Unknown"', () {
      final row = _rows(_groups(d))[InfoRowId.firstPlayed]!;
      expect(row.value, 'Never played');
      expect(row.empty, isFalse);
      expect(row.muted, isTrue);
      expect(_rows(_groups(d))[InfoRowId.plays]!.value, '0 times');
    });
  });

  group('codec', () {
    bool differs(String? codec, String? format) =>
        _rows(_groups(fullDetails(codec: codec, format: format)))
            .containsKey(InfoRowId.codec);

    test('is shown only when it says more than the format', () {
      // Same family, any case.
      expect(differs('FLAC', 'FLAC'), isFalse);
      expect(differs('flac', 'FLAC'), isFalse);
      expect(differs('MPEG-1 Layer 3', 'MP3'), isFalse);
      expect(differs('MP3', 'MP3'), isFalse);
      expect(differs('MP4', 'M4A'), isFalse);
      expect(differs('Vorbis', 'OGG'), isFalse);
      expect(differs('WavPack', 'WV'), isFalse);
      expect(differs('AIFF', 'AIF'), isFalse);
      // Different.
      expect(differs('AAC-LC', 'M4A'), isTrue);
      expect(differs('Opus', 'OGG'), isTrue);
      expect(differs('ALAC', 'M4A'), isTrue);
      // No codec: nothing to add. No format: the codec is all we know.
      expect(differs(null, 'FLAC'), isFalse);
      expect(differs('  ', 'FLAC'), isFalse);
      expect(differs('FLAC', null), isTrue);
    });
  });

  group('release date', () {
    String? released(SongDetails d, {AppLocalizations? l10n}) =>
        _rows(_groups(d, l10n: l10n))[InfoRowId.released]?.value;

    test('the full date and how long ago', () {
      expect(released(fullDetails()), '2018-03 · 8 years ago');
      expect(
        _rows(_groups(fullDetails()))[InfoRowId.released]!.copyText,
        '2018-03',
      );
    });

    test('plural: one year, this year, the Vietnamese form', () {
      final one = fullDetails(
        releaseDate: const ReleaseDate(year: 2025),
        year: 2025,
      );
      expect(released(one), '2025 · 1 year ago');
      final now = fullDetails(
        releaseDate: const ReleaseDate(year: 2026, month: 5, day: 9),
        year: 2026,
      );
      expect(released(now), '2026-05-09 · this year');
      expect(released(fullDetails(), l10n: _vi), '2018-03 · 8 năm trước');
    });

    test(
      'a date whose year differs from the year tag falls back to the year',
      () {
        final d = fullDetails(
          releaseDate: const ReleaseDate(year: 2017, month: 3),
          year: 2018,
        );
        expect(released(d), '2018 · 8 years ago');
      },
    );

    test('no date: the year alone; neither: an empty row; a future year has no age', () {
      expect(released(fullDetails(releaseDate: null)), '2018 · 8 years ago');
      final none = fullDetails(releaseDate: null, year: null);
      expect(_rows(_groups(none)).containsKey(InfoRowId.released), isFalse);
      expect(
        _rows(_groups(none, showEmpty: true))[InfoRowId.released]!.empty,
        isTrue,
      );
      expect(released(fullDetails(releaseDate: null, year: 2030)), '2030');
    });
  });

  group('file', () {
    test('a remote song has no path, music folder, size or modified rows', () {
      final d = fullDetails(
        status: SongFileStatus.remote,
        path: null,
        format: null,
      );
      final rows = _rows(_groups(d));
      for (final id in [
        InfoRowId.path,
        InfoRowId.musicFolder,
        InfoRowId.size,
        InfoRowId.modified,
      ]) {
        expect(rows.containsKey(id), isFalse, reason: '$id');
      }
      expect(rows.containsKey(InfoRowId.added), isTrue);
      expect(songInfoNoticeKind(d), isNull);
    });

    test('a missing file strikes the path out', () {
      final d = fullDetails(status: SongFileStatus.missing, missingSince: 1);
      final path = _rows(_groups(d))[InfoRowId.path]!;
      expect(path.missing, isTrue);
      expect(path.value, isNotNull);
    });

    test('"Show in file manager" only where the platform has one', () {
      final d = fullDetails();
      expect(
        _rows(_groups(d, canReveal: false))[InfoRowId.path]!.canReveal,
        isFalse,
      );
    });

    test('no mounted root: the path row is empty', () {
      final row = _rows(
        _groups(fullDetails(path: null), showEmpty: true),
      )[InfoRowId.path]!;
      expect(row.empty, isTrue);
      expect(row.canReveal, isFalse);
    });

    test(
      'the music folder is the source name on a phone, its root on desktop',
      () {
        expect(
          _rows(
            _groups(fullDetails(), desktop: false),
          )[InfoRowId.musicFolder]!.value,
          'Music',
        );
      },
    );
  });

  group('notice', () {
    test('priority: missing file, tag error, few tags, none', () {
      expect(
        songInfoNoticeKind(
          fullDetails(status: SongFileStatus.missing, scanError: 'x'),
        ),
        SongInfoNoticeKind.fileMissing,
      );
      expect(
        songInfoNoticeKind(fullDetails(scanError: 'bad frame')),
        SongInfoNoticeKind.scanError,
      );
      expect(songInfoNoticeKind(bareDetails()), SongInfoNoticeKind.fewTags);
      expect(songInfoNoticeKind(fullDetails()), isNull);
    });

    test('few tags needs the title to be the file name', () {
      expect(songInfoNoticeKind(bareDetails(title: 'A real title')), isNull);
      expect(songInfoNoticeKind(bareDetails(path: null)), isNull);
      expect(
        songInfoNoticeKind(bareDetails(scanError: ' ')),
        SongInfoNoticeKind.fewTags,
      );
    });
  });

  group('formats', () {
    test('sizes use binary units and the locale', () {
      expect(formatBytes(512), '512 B');
      expect(formatBytes(2048), '2.0 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
      expect(formatBytes(3 * 1024 * 1024 * 1024), '3.0 GB');
      expect(formatBytes(3584 * 1024, 'vi'), '3,5 MB');
      expect(formatBytes(3584 * 1024, 'en'), '3.5 MB');
    });

    test('kHz: no decimal for a round rate', () {
      expect(formatKhz(48000, 'en'), '48');
      expect(formatKhz(44100, 'en'), '44.1');
      expect(formatKhz(44100, 'vi'), '44,1');
    });

    test('channels', () {
      expect(channelsText(_en, 1), 'Mono');
      expect(channelsText(_en, 2), 'Stereo');
      expect(channelsText(_en, 6), '6 channels');
      expect(channelsText(_vi, 6), '6 kênh');
    });

    test('release date prints what the tag gave', () {
      expect(formatReleaseDate(const ReleaseDate(year: 2018)), '2018');
      expect(
        formatReleaseDate(const ReleaseDate(year: 2018, month: 3)),
        '2018-03',
      );
      expect(
        formatReleaseDate(const ReleaseDate(year: 2018, month: 3, day: 9)),
        '2018-03-09',
      );
    });
  });

  test('Vietnamese labels follow the mockup', () {
    final groups = _groups(fullDetails(), l10n: _vi);
    expect(groups.map((g) => g.title), ['Thẻ', 'Âm thanh', 'Tệp', 'Của bạn']);
    final rows = _rows(groups);
    expect(rows[InfoRowId.artists]!.label, 'Nghệ sĩ');
    expect(rows[InfoRowId.plays]!.value, '19 lần');
    expect(rows[InfoRowId.bitrate]!.value, '2304 kbps (trung bình)');
    expect(
      rows[InfoRowId.replayGain]!.copyText,
      'Bài \u22127,2 dB · Album \u22126,8 dB',
    );
  });

  group('ReplayGain row', () {
    test('formats dB with U+2212 minus, plus for positive, and 0 for -0', () {
      expect(formatReplayGainDb(-7.21, 'vi'), '\u22127,2');
      expect(formatReplayGainDb(-7.21, 'en'), '\u22127.2');
      expect(formatReplayGainDb(-7.25, 'vi'), '\u22127,3');
      expect(formatReplayGainDb(-7.25, 'en'), '\u22127.3');
      expect(formatReplayGainDb(-0.05, 'vi'), '\u22120,1');
      expect(formatReplayGainDb(-0.05, 'en'), '\u22120.1');
      expect(formatReplayGainDb(0.05, 'vi'), '+0,1');
      expect(formatReplayGainDb(0.05, 'en'), '+0.1');
      expect(formatReplayGainDb(1.52, 'vi'), '+1,5');
      expect(formatReplayGainDb(1.52, 'en'), '+1.5');
      expect(formatReplayGainDb(0.0, 'vi'), '0,0');
      expect(formatReplayGainDb(-0.04, 'vi'), '0,0');
      expect(formatReplayGainDb(-0.004, 'en'), '0.0');
    });

    test('renders track only, album only, R128, mixed, and zero/positive', () {
      final trackOnly = fullDetails(
        rgTrackGain: -7.21,
        rgTrackKind: ReplayGainKind.rg,
        rgTrackPeak: null,
        rgAlbumGain: null,
        rgAlbumKind: null,
        rgAlbumPeak: null,
      );
      expect(
        _rows(_groups(trackOnly, l10n: _vi))[InfoRowId.replayGain]!.copyText,
        'Bài \u22127,2 dB',
      );
      expect(
        _rows(_groups(trackOnly, l10n: _en))[InfoRowId.replayGain]!.copyText,
        'Track \u22127.2 dB',
      );

      final albumOnly = fullDetails(
        rgTrackGain: null,
        rgTrackKind: null,
        rgTrackPeak: null,
        rgAlbumGain: -6.83,
        rgAlbumKind: ReplayGainKind.rg,
        rgAlbumPeak: null,
      );
      final albumOnlyVi = _rows(
        _groups(albumOnly, l10n: _vi),
      )[InfoRowId.replayGain]!;
      expect(albumOnlyVi.value, 'Album\u00A0\u22126,8\u00A0dB');
      expect(albumOnlyVi.copyText, 'Album \u22126,8 dB');
      final albumOnlyEn = _rows(
        _groups(albumOnly, l10n: _en),
      )[InfoRowId.replayGain]!;
      expect(albumOnlyEn.value, 'Album\u00A0\u22126.8\u00A0dB');
      expect(albumOnlyEn.copyText, 'Album \u22126.8 dB');

      final r128Both = fullDetails(
        rgTrackGain: -10.0,
        rgTrackKind: ReplayGainKind.r128,
        rgTrackPeak: null,
        rgAlbumGain: -9.38,
        rgAlbumKind: ReplayGainKind.r128,
        rgAlbumPeak: null,
      );
      expect(
        _rows(_groups(r128Both, l10n: _vi))[InfoRowId.replayGain]!.copyText,
        'Bài \u221210,0 dB (R128) · Album \u22129,4 dB (R128)',
      );
      expect(
        _rows(_groups(r128Both, l10n: _en))[InfoRowId.replayGain]!.copyText,
        'Track \u221210.0 dB (R128) · Album \u22129.4 dB (R128)',
      );

      final mixed = fullDetails(
        rgTrackGain: -7.21,
        rgTrackKind: ReplayGainKind.rg,
        rgAlbumGain: -9.38,
        rgAlbumKind: ReplayGainKind.r128,
      );
      expect(
        _rows(_groups(mixed, l10n: _vi))[InfoRowId.replayGain]!.copyText,
        'Bài \u22127,2 dB · Album \u22129,4 dB (R128)',
      );

      final zeroAndPos = fullDetails(
        rgTrackGain: -0.04,
        rgTrackKind: ReplayGainKind.rg,
        rgAlbumGain: 1.52,
        rgAlbumKind: ReplayGainKind.rg,
      );
      expect(
        _rows(_groups(zeroAndPos, l10n: _vi))[InfoRowId.replayGain]!.copyText,
        'Bài 0,0 dB · Album +1,5 dB',
      );
    });

    test('peak-only counts as empty and online songs never have the row', () {
      final peakOnly = fullDetails(
        rgTrackGain: null,
        rgTrackKind: null,
        rgTrackPeak: 0.98,
        rgAlbumGain: null,
        rgAlbumKind: null,
        rgAlbumPeak: 0.99,
      );
      expect(
        _rows(_groups(peakOnly)).containsKey(InfoRowId.replayGain),
        isFalse,
      );
      final shown = _rows(_groups(peakOnly, showEmpty: true));
      expect(shown[InfoRowId.replayGain]!.empty, isTrue);
      expect(shown[InfoRowId.replayGain]!.value, isNull);

      final online = onlineDetails(
        rgTrackGain: -7.21,
        rgTrackKind: ReplayGainKind.rg,
      );
      expect(
        _rows(_groups(online, showEmpty: true))
            .containsKey(InfoRowId.replayGain),
        isFalse,
      );
    });
  });
}
