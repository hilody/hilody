import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/detail/online_detail_controller.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';

import 'detail_support.dart';

/// A page that watches the detail provider, like the real one, over a
/// navigator so a pushed route can cover it.
class _Page extends ConsumerWidget {
  const _Page(this.rig);

  final DetailRig rig;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(onlineDetailProvider(rig.key));
    return const SizedBox();
  }
}

Future<GlobalKey<NavigatorState>> _pump(WidgetTester tester, DetailRig rig) {
  final nav = GlobalKey<NavigatorState>();
  return tester
      .pumpWidget(
        UncontrolledProviderScope(
          container: rig.container,
          child: MaterialApp(navigatorKey: nav, home: _Page(rig)),
        ),
      )
      .then((_) => nav);
}

void _cover(GlobalKey<NavigatorState> nav) => nav.currentState!.push(
  MaterialPageRoute<void>(builder: (_) => const Scaffold()),
);

void main() {
  testWidgets('covered by a pushed route: loadMore waits, pop runs it', (
    tester,
  ) async {
    final rig = DetailRig();
    final nav = await _pump(tester, rig);
    rig.client.details.single.answer(detailOk(tracks: ['a'], next: 'p2'));
    await tester.pump();
    expect(rig.loaded.rows, hasLength(1));

    _cover(nav);
    await tester.pumpAndSettle();
    rig.controller.loadMore();
    await tester.pump();
    // Asked, but the page is covered: nothing runs, the footer shows loading.
    expect(rig.client.details, hasLength(1));
    expect(rig.loaded.paging, isA<PagingLoading>());

    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(rig.client.details, hasLength(2));
    expect(rig.client.details[1].next, 'p2');
    rig.client.details[1].answer(detailOk(tracks: ['b'], head: false));
    await tester.pump();
    expect(rig.loaded.rows.map((c) => c.id), ['a', 'b']);
    expect(rig.loaded.paging, isA<PagingIdle>());
  });

  testWidgets('the run in flight finishes while the page is covered', (
    tester,
  ) async {
    final rig = DetailRig();
    final nav = await _pump(tester, rig);
    _cover(nav);
    await tester.pumpAndSettle();
    expect(rig.client.details, hasLength(1));
    expect(rig.client.details.single.cancel.isCancelled, isFalse);
    rig.client.details.single.answer(detailOk(tracks: ['a']));
    await tester.pump();
    expect(rig.loaded.rows, hasLength(1));
    expect(rig.client.details, hasLength(1));
  });

  testWidgets('a retry asked while covered runs once the page is seen', (
    tester,
  ) async {
    final rig = DetailRig();
    final nav = await _pump(tester, rig);
    rig.client.details.single.answer(detailOk(tracks: ['a'], next: 'p2'));
    await tester.pump();
    rig.controller.loadMore();
    await tester.pump();
    rig.client.details[1].answer(
      const OnlineFailed(OnlineFailure(OnlineFailureKind.network)),
    );
    await tester.pump();
    _cover(nav);
    await tester.pumpAndSettle();
    var done = false;
    rig.controller.retry().then((_) => done = true);
    await tester.pump();
    expect(rig.client.details, hasLength(2));
    // A waiting retry does not hold its caller.
    expect(done, isTrue);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(rig.client.details, hasLength(3));
  });

  testWidgets('leaving the page cancels the run in flight', (tester) async {
    final rig = DetailRig();
    final nav = await _pump(tester, rig);
    final call = rig.client.details.single;
    nav.currentState!.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const Scaffold()),
    );
    await tester.pumpAndSettle();
    expect(call.cancel.isCancelled, isTrue);
  });
}
