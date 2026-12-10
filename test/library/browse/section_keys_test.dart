import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/text/text_fold.dart';
import 'package:kanaru/src/library/domain/browse/list_sections.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/section_keys.dart';

/// A [LocalMonth] for a zone [offset] from UTC.
LocalMonth zone(Duration offset) => (ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).add(offset);
  return (year: d.year, month: d.month);
};

void main() {
  group('letterSectionOf', () {
    test('letters of the folded sort form, upper-cased', () {
      expect(letterSectionOf('apple'), SectionKey.letter('A'));
      expect(letterSectionOf('z'), SectionKey.letter('Z'));
    });

    test('folded Vietnamese lands on its base letter, Đ on D', () {
      final expected = {
        'Đen Vâu': 'D',
        'Ăn': 'A',
        'Âm': 'A',
        'Êm': 'E',
        'Ôi': 'O',
        'Ơi': 'O',
        'Ưu': 'U',
      };
      expected.forEach((name, letter) {
        expect(
          letterSectionOf(foldDiacritics(name)),
          SectionKey.letter(letter),
          reason: name,
        );
      });
    });

    test('digits, symbols, CJK, kana, emoji and empty are #', () {
      for (final s in ['1999', '(intro)', ' x', '夜に', 'あ', '😀', '']) {
        expect(letterSectionOf(s), SectionKey.other, reason: s);
      }
    });
  });

  group('keyOfBucket', () {
    test('NULL is ? for every criterion', () {
      for (final c in [
        SortCriterion.title,
        SortCriterion.artist,
        SortCriterion.album,
        SortCriterion.year,
        SortCriterion.dateAdded,
        SortCriterion.playCount,
        SortCriterion.duration,
        SortCriterion.trackNumber,
      ]) {
        expect(keyOfBucket(c, null), SectionKey.missing, reason: '$c');
      }
    });

    test('text: first character, # for an empty or non-latin one', () {
      expect(keyOfBucket(SortCriterion.title, 'b'), SectionKey.letter('B'));
      expect(keyOfBucket(SortCriterion.artist, '5'), SectionKey.other);
      expect(keyOfBucket(SortCriterion.album, ''), SectionKey.other);
    });

    test('year, disc', () {
      expect(keyOfBucket(SortCriterion.year, 1999), SectionKey.year(1999));
      expect(keyOfBucket(SortCriterion.trackNumber, 2), SectionKey.disc(2));
    });

    test('duration bands by whole minutes', () {
      DurationBand band(int minutes) => (keyOfBucket(
        SortCriterion.duration,
        minutes,
      ) as DurationSection).band;
      expect(band(0), DurationBand.under3);
      expect(band(2), DurationBand.under3);
      expect(band(3), DurationBand.from3);
      expect(band(4), DurationBand.from4);
      expect(band(5), DurationBand.from5);
      expect(band(90), DurationBand.from5);
    });

    test('play bands', () {
      PlayBand band(int n) =>
          (keyOfBucket(SortCriterion.playCount, n) as PlaysSection).band;
      expect(band(0), PlayBand.none);
      expect(band(1), PlayBand.from1);
      expect(band(9), PlayBand.from1);
      expect(band(10), PlayBand.from10);
      expect(band(49), PlayBand.from10);
      expect(band(50), PlayBand.from50);
      expect(band(99), PlayBand.from50);
      expect(band(100), PlayBand.from100);
    });

    test('a criterion without keys is refused', () {
      expect(
        () => keyOfBucket(SortCriterion.playlistOrder, 1),
        throwsArgumentError,
      );
    });
  });

  group('count bands', () {
    CountBand songs(int n) => (songCountSectionOf(n) as CountSection).band;
    CountBand albums(int n) => (albumCountSectionOf(n) as CountSection).band;

    test('songs: 100+, 50-99, 10-49, 2-9, 1', () {
      expect(songs(1), CountBand.songs1);
      expect(songs(2), CountBand.songs2);
      expect(songs(9), CountBand.songs2);
      expect(songs(10), CountBand.songs10);
      expect(songs(49), CountBand.songs10);
      expect(songs(50), CountBand.songs50);
      expect(songs(99), CountBand.songs50);
      expect(songs(100), CountBand.songs100);
    });

    test('albums: 10+, 5-9, 2-4, 1, 0', () {
      expect(albums(0), CountBand.albums0);
      expect(albums(1), CountBand.albums1);
      expect(albums(2), CountBand.albums2);
      expect(albums(4), CountBand.albums2);
      expect(albums(5), CountBand.albums5);
      expect(albums(9), CountBand.albums5);
      expect(albums(10), CountBand.albums10);
    });
  });

  group('month of an added_at block', () {
    int block(DateTime utc) => utc.millisecondsSinceEpoch ~/ addedAtBlockMs;

    SectionKey key(DateTime utc, LocalMonth zoneOf) =>
        keyOfBucket(SortCriterion.dateAdded, block(utc), localMonthOf: zoneOf);

    test('UTC+7: 17:00 UTC on the 31st is already next month', () {
      final z = zone(const Duration(hours: 7));
      expect(
        key(DateTime.utc(2026, 1, 31, 16, 45), z),
        SectionKey.month(2026, 1),
      );
      expect(key(DateTime.utc(2026, 1, 31, 17), z), SectionKey.month(2026, 2));
    });

    test('UTC+5:30 and UTC+5:45: the block starting at midnight local', () {
      final india = zone(const Duration(hours: 5, minutes: 30));
      expect(
        key(DateTime.utc(2026, 3, 31, 18, 15), india),
        SectionKey.month(2026, 3),
      );
      expect(
        key(DateTime.utc(2026, 3, 31, 18, 30), india),
        SectionKey.month(2026, 4),
      );
      final nepal = zone(const Duration(hours: 5, minutes: 45));
      expect(
        key(DateTime.utc(2026, 3, 31, 18, 15), nepal),
        SectionKey.month(2026, 4),
      );
      expect(
        key(DateTime.utc(2026, 3, 31, 18, 0), nepal),
        SectionKey.month(2026, 3),
      );
    });

    test('a block never straddles two months in a 15-minute zone', () {
      for (final offset in [
        const Duration(hours: 7),
        const Duration(hours: 5, minutes: 30),
        const Duration(hours: 5, minutes: 45),
        const Duration(hours: -3, minutes: -30),
      ]) {
        final z = zone(offset);
        // Every block around a month boundary starts and ends in one month.
        for (var m = -200; m <= 200; m++) {
          final start = DateTime.utc(2026, 5, 1).add(Duration(minutes: 15 * m));
          final b = block(start);
          final first = z(b * addedAtBlockMs);
          final last = z(b * addedAtBlockMs + addedAtBlockMs - 1);
          expect(last, first, reason: '$offset block $b');
        }
      }
    });

    test('DST boundary: the zone function decides, the block does not', () {
      // US east: UTC-4 until 06:00 UTC on 2026-11-01, then UTC-5.
      final change = DateTime.utc(2026, 11, 1, 6).millisecondsSinceEpoch;
      ({int year, int month}) us(int ms) {
        final off = ms < change ? -4 : -5;
        final d = DateTime.fromMillisecondsSinceEpoch(
          ms,
          isUtc: true,
        ).add(Duration(hours: off));
        return (year: d.year, month: d.month);
      }

      expect(
        key(DateTime.utc(2026, 11, 1, 3, 45), us),
        SectionKey.month(2026, 10),
      );
      for (final at in [
        DateTime.utc(2026, 11, 1, 4),
        DateTime.utc(2026, 11, 1, 5, 45),
        DateTime.utc(2026, 11, 1, 6),
        DateTime.utc(2026, 11, 1, 6, 15),
      ]) {
        expect(key(at, us), SectionKey.month(2026, 11), reason: '$at');
      }
    });
  });

  test('item helpers: null is ?', () {
    expect(yearSectionOf(null), SectionKey.missing);
    expect(monthSectionOf(null), SectionKey.missing);
    expect(durationSectionOf(null), SectionKey.missing);
    expect(discSectionOf(null), SectionKey.missing);
    expect(durationSectionOf(179999), SectionKey.duration(DurationBand.under3));
    expect(durationSectionOf(180000), SectionKey.duration(DurationBand.from3));
  });
}
