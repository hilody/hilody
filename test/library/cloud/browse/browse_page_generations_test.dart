import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_page_generations.dart';

void main() {
  late Set<String> cached;
  late BrowsePageGenerations<String> pages;
  setUp(() {
    cached = {};
    pages = BrowsePageGenerations(hasCachedPage: cached.contains);
  });

  test('a first page gets a new generation and a later page joins it', () {
    pages.begin('a');
    final first = pages.start('a', firstPage: true);
    pages.begin('a');
    expect(pages.start('a', firstPage: false), first);
    pages.begin('a');
    final second = pages.start('a', firstPage: true);
    expect(second, isNot(first));
    expect(pages['a'], second);
  });

  test('the end of an older first page leaves the newer one pending', () {
    pages.begin('a');
    final older = pages.start('a', firstPage: true);
    pages.begin('a');
    final newer = pages.start('a', firstPage: true);
    pages.end('a', firstPageGeneration: older);
    expect(pages.isFirstPagePending('a'), isTrue);
    pages.end('a', firstPageGeneration: newer);
    expect(pages.isFirstPagePending('a'), isFalse);
  });

  test(
    'a list is forgotten after its last request unless a page is cached',
    () {
      pages.begin('a');
      pages.begin('a');
      pages.start('a', firstPage: true);
      pages.end('a');
      expect(pages.length, 1);
      pages.end('a');
      expect(pages.length, 0);

      cached.add('b');
      pages.begin('b');
      final kept = pages.start('b', firstPage: true);
      pages.end('b', firstPageGeneration: kept);
      expect(pages['b'], kept);
    },
  );
}
