import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/browse/tab_state.dart';

import 'browse_test_support.dart';

/// A page whose first tab is loaded with ids `a`, `b`.
Future<BrowseRig> _loaded({List<String> tabs = const ['A', 'B']}) async {
  final rig = BrowseRig();
  await rig.openTabs(tabs);
  rig.client.pages[0].answer(pageOk(flatPage(['a', 'b'], next: 'n1')));
  await settle();
  return rig;
}

List<String> _ids(BrowseRig rig, int tab) => [
  for (final c in (rig.loaded(tab).content as TabFlat).cards) c.id,
];

/// Whether [f] has completed by the time the queue is empty.
Future<bool> _done(Future<void> f) async {
  var done = false;
  unawaited(f.then((_) => done = true));
  await settle();
  return done;
}

void main() {
  test(
    'refresh keeps the rows, then replaces them and resets paging',
    () async {
      final rig = await _loaded();
      final f = rig.controller.refresh();
      await settle();
      expect(rig.loaded(0).refreshing, isTrue);
      expect(_ids(rig, 0), ['a', 'b']);
      expect(rig.client.pages, hasLength(2));
      rig.client.pages[1].answer(pageOk(flatPage(['c'])));
      expect(await _done(f), isTrue);
      expect(rig.loaded(0).refreshing, isFalse);
      expect(_ids(rig, 0), ['c']);
      expect(rig.loaded(0).next, isNull);
    },
  );

  test('refresh that fails keeps the rows and says why', () async {
    final rig = await _loaded();
    final f = rig.controller.refresh();
    await settle();
    rig.client.pages[1].answer(failed(OnlineFailureKind.server));
    expect(await _done(f), isTrue);
    expect(_ids(rig, 0), ['a', 'b']);
    expect(rig.loaded(0).refreshing, isFalse);
    expect(rig.loaded(0).refreshFailure?.kind, OnlineFailureKind.server);
    // The next refresh starts clean.
    unawaited(rig.controller.refresh());
    await settle();
    expect(rig.loaded(0).refreshFailure, isNull);
  });

  test('a refresh asked twice runs once and both futures complete', () async {
    final rig = await _loaded();
    final a = rig.controller.refresh();
    final b = rig.controller.refresh();
    await settle();
    expect(rig.client.pages, hasLength(2));
    rig.client.pages[1].answer(pageOk(flatPage(['c'])));
    expect(await _done(a), isTrue);
    expect(await _done(b), isTrue);
  });

  test(
    'refresh dropped while it waits completes when the tab is left',
    () async {
      final rig = BrowseRig();
      await rig.openTabs(['A', 'B']);
      rig.client.pages[0].answer(pageOk(lazyPage(2)));
      await settle();
      rig.controller.requestLazy(0, 0);
      await settle();
      final f = rig.controller.refresh();
      await settle();
      expect(await _done(f), isFalse);
      rig.controller.select(1);
      expect(await _done(f), isTrue);
      expect(rig.loaded(0).refreshing, isFalse);
    },
  );

  test(
    'refresh answered "abandoned" completes and stops the spinner',
    () async {
      final rig = await _loaded();
      final f = rig.controller.refresh();
      await settle();
      rig.client.pages[1].answer(const OnlineAbandoned());
      expect(await _done(f), isTrue);
      expect(rig.loaded(0).refreshing, isFalse);
      expect(_ids(rig, 0), ['a', 'b']);
    },
  );

  test('refresh in flight when the page is disposed completes', () async {
    final rig = await _loaded();
    final f = rig.controller.refresh();
    await settle();
    rig.close();
    expect(await _done(f), isTrue);
  });

  test(
    'a refresh of a tab that was left still finishes in the background',
    () async {
      final rig = await _loaded();
      final f = rig.controller.refresh();
      await settle();
      // The load is replaced by a newer one of the same tab: the old answer is
      // stale and its waiter is released.
      rig.controller.select(1);
      await settle();
      rig.client.pages[1].answer(pageOk(flatPage(['late'])));
      expect(await _done(f), isTrue);
      expect(_ids(rig, 0), ['late']);
    },
  );

  test('a single page reloads home and replaces its content', () async {
    final rig = BrowseRig()..open();
    await settle();
    rig.client.homes[0].answer(homePage(flatPage(['a'])));
    await settle();
    final f = rig.controller.refresh();
    await settle();
    expect(rig.loaded(0).refreshing, isTrue);
    expect(rig.client.homes, hasLength(2));
    rig.client.homes[1].answer(homePage(flatPage(['z'])));
    expect(await _done(f), isTrue);
    expect(_ids(rig, 0), ['z']);
  });

  test('refresh of a tab that failed is a retry', () async {
    final rig = BrowseRig();
    await rig.openTabs(['A']);
    rig.client.pages[0].answer(failed(OnlineFailureKind.server));
    await settle();
    expect(await _done(rig.controller.refresh()), isTrue);
    expect(rig.client.pages, hasLength(2));
  });

  test(
    'a refresh does not let a lazy answer of the old content land',
    () async {
      final rig = BrowseRig();
      await rig.openTabs(['A']);
      rig.client.pages[0].answer(pageOk(lazyPage(2)));
      await settle();
      rig.controller.requestLazy(0, 0);
      await settle();
      final f = rig.controller.refresh();
      await settle();
      rig.client.lazies[0].answer(pageOk(flatPage(['old'])));
      await settle();
      expect(rig.loaded(0).lazy, isEmpty);
      rig.client.pages[1].answer(pageOk(lazyPage(2)));
      expect(await _done(f), isTrue);
    },
  );

  test('a 429 reload is not asked again before its wait ends', () async {
    final rig = await _loaded();
    final f = rig.controller.refresh();
    await settle();
    rig.client.pages[1].answer(
      failed(
        OnlineFailureKind.rateLimited,
        retryAfter: const Duration(minutes: 1),
      ),
    );
    await f;
    expect(rig.loaded(0).refreshRetryAt, isNotNull);
    expect(rig.loaded(0).refreshSpan, isNotNull);
    rig.controller.retry();
    unawaited(rig.controller.refresh());
    await settle();
    expect(rig.client.pages, hasLength(2));
  });

  test('a next page asked during a reload follows the new list', () async {
    final rig = await _loaded();
    unawaited(rig.controller.refresh());
    rig.controller.loadMore();
    await settle();
    rig.client.pages[1].answer(pageOk(flatPage(['c'], next: 'n2')));
    await settle();
    expect(rig.client.pages, hasLength(3));
    expect(rig.client.pages[2].next, 'n2');
  });

  test('a lazy section asked during a reload is not run on it', () async {
    for (final ok in [true, false]) {
      final rig = BrowseRig();
      await rig.openTabs(['A']);
      rig.client.pages[0].answer(pageOk(lazyPage(2)));
      await settle();
      final f = rig.controller.refresh();
      rig.controller.requestLazy(0, 0);
      await settle();
      rig.client.pages[1].answer(
        ok ? pageOk(lazyPage(2)) : failed(OnlineFailureKind.server),
      );
      await f;
      await settle();
      // New sections are asked for by the screen; the old ones that stayed
      // are loaded now.
      expect(rig.client.lazies, hasLength(ok ? 0 : 1), reason: 'ok: $ok');
      expect(rig.loaded(0).lazy, hasLength(ok ? 0 : 1), reason: 'ok: $ok');
    }
  });
}
