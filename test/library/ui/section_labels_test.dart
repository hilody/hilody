import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations_en.dart';
import 'package:kanaru/l10n/gen/app_localizations_vi.dart';
import 'package:kanaru/src/library/domain/browse/list_sections.dart';
import 'package:kanaru/src/library/ui/browse/section_labels.dart';

void main() {
  final vi = AppLocalizationsVi();
  final en = AppLocalizationsEn();

  // Every key a list can hold, with its Vietnamese and English label.
  final cases = <(SectionKey, String, String)>[
    (SectionKey.letter('D'), 'D', 'D'),
    (SectionKey.other, '#', '#'),
    (SectionKey.missing, '?', '?'),
    (SectionKey.year(1999), '1999', '1999'),
    (SectionKey.month(2026, 12), '12/2026', '12/2026'),
    (SectionKey.month(2026, 3), '03/2026', '03/2026'),
    (SectionKey.duration(DurationBand.under3), '< 3 phút', '< 3 min'),
    (SectionKey.duration(DurationBand.from3), '3–4 phút', '3–4 min'),
    (SectionKey.duration(DurationBand.from4), '4–5 phút', '4–5 min'),
    (SectionKey.duration(DurationBand.from5), '≥ 5 phút', '≥ 5 min'),
    (SectionKey.plays(PlayBand.from100), '100+ lượt', '100+ plays'),
    (SectionKey.plays(PlayBand.from50), '50–99 lượt', '50–99 plays'),
    (SectionKey.plays(PlayBand.from10), '10–49 lượt', '10–49 plays'),
    (SectionKey.plays(PlayBand.from1), '1–9 lượt', '1–9 plays'),
    (SectionKey.plays(PlayBand.none), 'Chưa nghe', 'Never played'),
    (SectionKey.count(CountBand.songs100), '100+', '100+'),
    (SectionKey.count(CountBand.songs50), '50–99', '50–99'),
    (SectionKey.count(CountBand.songs10), '10–49', '10–49'),
    (SectionKey.count(CountBand.songs2), '2–9', '2–9'),
    (SectionKey.count(CountBand.songs1), '1', '1'),
    (SectionKey.count(CountBand.albums10), '10+', '10+'),
    (SectionKey.count(CountBand.albums5), '5–9', '5–9'),
    (SectionKey.count(CountBand.albums2), '2–4', '2–4'),
    (SectionKey.count(CountBand.albums1), '1', '1'),
    (SectionKey.count(CountBand.albums0), 'Không có album', 'No album'),
    (SectionKey.disc(2), 'Đĩa 2', 'Disc 2'),
  ];

  test('every key has its label in Vietnamese and English', () {
    for (final (key, viLabel, enLabel) in cases) {
      expect(sectionLabel(key, vi), viLabel, reason: '$key vi');
      expect(sectionLabel(key, en), enLabel, reason: '$key en');
    }
  });

  test('the cases cover every band of every enum', () {
    final keys = {for (final c in cases) c.$1};
    for (final b in DurationBand.values) {
      expect(keys, contains(SectionKey.duration(b)));
    }
    for (final b in PlayBand.values) {
      expect(keys, contains(SectionKey.plays(b)));
    }
    for (final b in CountBand.values) {
      expect(keys, contains(SectionKey.count(b)));
    }
  });

  group('toFastScrollSections', () {
    test('one target: runs become groups, letters make an alphabet list', () {
      final s = toFastScrollSections([
        ListSections.fromBuckets([
          (key: SectionKey.other, count: 2),
          (key: SectionKey.letter('A'), count: 3),
          (key: SectionKey.missing, count: 1),
        ]),
      ], vi);
      expect([for (final x in s.sections) x.label], ['#', 'A', '?']);
      expect([for (final x in s.sections) x.firstIndex], [0, 2, 5]);
      expect(s.total, 6);
      expect(s.alphabet, isTrue);
    });

    test('bands are not an alphabet', () {
      final s = toFastScrollSections([
        ListSections.fromBuckets([
          (key: SectionKey.year(2001), count: 1),
          (key: SectionKey.missing, count: 1),
        ]),
      ], vi);
      expect(s.alphabet, isFalse);
    });

    test('two targets: second starts after the first, equal labels merge', () {
      final s = toFastScrollSections([
        ListSections.fromBuckets([
          (key: SectionKey.letter('A'), count: 2),
          (key: SectionKey.letter('B'), count: 1),
        ]),
        ListSections.fromBuckets([
          (key: SectionKey.letter('B'), count: 4),
          (key: SectionKey.letter('C'), count: 1),
        ]),
      ], vi);
      expect(
        [for (final x in s.sections) (x.label, x.firstIndex, x.count)],
        [('A', 0, 2), ('B', 2, 5), ('C', 7, 1)],
      );
      expect(s.total, 8);
    });

    test('a label that comes back later keeps its own cell', () {
      final s = toFastScrollSections([
        ListSections.fromBuckets([
          (key: SectionKey.letter('A'), count: 1),
          (key: SectionKey.letter('B'), count: 1),
        ]),
        ListSections.fromBuckets([(key: SectionKey.letter('A'), count: 2)]),
      ], vi);
      expect([for (final x in s.sections) x.label], ['A', 'B', 'A']);
      expect(s.sections.last.firstIndex, 2);
    });

    test('no runs gives an empty, non-alphabet result', () {
      final s = toFastScrollSections([ListSections.none], vi);
      expect(s.isEmpty, isTrue);
      expect(s.alphabet, isFalse);
    });
  });
}
