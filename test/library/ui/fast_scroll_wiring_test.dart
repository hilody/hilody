import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations_en.dart';
import 'package:kanaru/l10n/gen/app_localizations_vi.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/ui/browse/fast_scroll_wiring.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';

void main() {
  final names = ['1999', 'Adele', 'Đà Lạt', 'Dua Lipa', 'Muse'];
  String key(String n) => sortForm(n);

  test('audio shortcut keys are ignored by the type-ahead', () {
    expect(typeAheadIgnored, {'m', 'M', '[', ']'});
  });

  group('firstIndexWithPrefix', () {
    test('folds case and accents', () {
      expect(firstIndexWithPrefix(names, 'da', key), 2);
      expect(firstIndexWithPrefix(names, 'DU', key), 3);
      expect(firstIndexWithPrefix(names, 'mu', key), 4);
    });

    test('digit prefix finds the # block, no match and blank give -1', () {
      expect(firstIndexWithPrefix(names, '1', key), 0);
      expect(firstIndexWithPrefix(names, 'zz', key), -1);
      expect(firstIndexWithPrefix(names, '', key), -1);
      expect(firstIndexWithPrefix(<String>[], 'a', key), -1);
    });

    test('returns the first of several matches', () {
      expect(firstIndexWithPrefix(names, 'd', key), 2);
    });
  });

  test(
    'collectionTypeAhead reads the list each call and adds the offset',
    () async {
      var list = names;
      final find = collectionTypeAhead<String>(() => list, key, offset: 10);
      expect(await find('mu'), 14);
      expect(await find('zz'), isNull);
      list = ['Zed', 'Muse'];
      expect(await find('mu'), 11);
    },
  );

  test('tip and sheet texts in both languages', () {
    final vi = AppLocalizationsVi();
    final en = AppLocalizationsEn();
    expect(typeAheadTip(vi, 'tên')('sh', true), 'Nhảy tới tên: sh');
    expect(
      typeAheadTip(vi, 'tên')('sh', false),
      'Không có tên bắt đầu bằng sh',
    );
    expect(typeAheadTip(en, 'title')('sh', true), 'Jump to title: sh');
    expect(typeAheadWhat(vi, SortCriterion.year, songs: true), 'tên bài');
    expect(typeAheadWhat(vi, SortCriterion.artist, songs: true), 'nghệ sĩ');
    expect(typeAheadWhat(vi, SortCriterion.trackCount, songs: false), 'tên');
    final t = fastScrollSheetTexts(
      vi,
      sort: SortCriterion.title,
      total: 1204,
      unit: vi.libraryUnitSongs,
      countLabel: vi.librarySongCount,
    );
    expect(t.title, 'Nhảy tới');
    expect(t.subtitle, 'Sắp theo tên · 1.204 bài');
    expect(t.countLabel(3), '3 bài');
  });
}
