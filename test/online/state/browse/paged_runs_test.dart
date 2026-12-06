import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/browse/paged_runs.dart';

import 'browse_fakes.dart' show FakeCall;
import 'browse_test_support.dart' show settle;

/// A [PagedRuns] over a list of ints with the page state in plain fields.
class _Rig {
  _Rig({this.ignoreCancel = false}) {
    runs = PagedRuns<int>(
      logName: 'test',
      call: (next, cancel) {
        final c = FakeCall<int>(
          'run',
          cancel,
          next: next,
          ignoreCancel: ignoreCancel,
        );
        calls.add(c);
        return c.future;
      },
      nextToken: () => token,
      canRunNext: () => loaded,
      apply: (kind, result) => applied.add((kind, result)),
      isMounted: () => mounted,
    );
  }

  final bool ignoreCancel;
  final calls = <FakeCall<int>>[];
  final applied = <(PagedLoad, OnlineResult<int>)>[];
  String? token = 't1';
  bool loaded = true;
  bool mounted = true;
  late final PagedRuns<int> runs;

  /// The value of the applied answers, in order.
  List<int?> get values => [
    for (final (_, r) in applied)
      switch (r) {
        OnlineOk(:final value) => value,
        _ => null,
      },
  ];
}

OnlineResult<int> _ok(int v) => OnlineOk(v);

OnlineResult<int> _failed(OnlineFailureKind kind) =>
    OnlineFailed(OnlineFailure(kind));

void main() {
  test('an answer is applied once, settled waiters complete', () async {
    final rig = _Rig();
    rig.runs.start(PagedLoad.first);
    var settled = false;
    unawaited(rig.runs.settled().then((_) => settled = true));
    await settle();
    expect(rig.calls.single.next, isNull);
    expect(settled, isFalse);
    rig.calls.single.answer(_ok(1));
    await settle();
    expect(rig.applied.single.$1, PagedLoad.first);
    expect(rig.values, [1]);
    expect(settled, isTrue);
  });

  test('a late answer of an older load is dropped', () async {
    final rig = _Rig(ignoreCancel: true);
    rig.runs.start(PagedLoad.first);
    await settle();
    rig.runs.start(PagedLoad.first);
    await settle();
    rig.calls[1].answer(_ok(2));
    await settle();
    rig.calls[0].answer(_ok(1));
    await settle();
    expect(rig.values, [2]);
  });

  test('a newer load cancels the run in flight', () async {
    final rig = _Rig();
    rig.runs.start(PagedLoad.first);
    await settle();
    rig.runs.start(PagedLoad.first);
    await settle();
    expect(rig.calls[0].cancel.isCancelled, isTrue);
    expect(rig.calls[1].cancel.isCancelled, isFalse);
  });

  test('dispose cancels the run, settles waiters, applies nothing', () async {
    final rig = _Rig(ignoreCancel: true);
    rig.runs.start(PagedLoad.first);
    await settle();
    var settled = false;
    unawaited(rig.runs.settled().then((_) => settled = true));
    rig.runs.dispose();
    await settle();
    expect(rig.calls.single.cancel.isCancelled, isTrue);
    expect(settled, isTrue);
    rig.calls.single.answer(_ok(1));
    await settle();
    expect(rig.applied, isEmpty);
    // A load after dispose runs nothing.
    rig.runs.start(PagedLoad.first);
    await settle();
    expect(rig.calls, hasLength(1));
  });

  test('an unmounted owner gets no answer', () async {
    final rig = _Rig();
    rig.runs.start(PagedLoad.first);
    await settle();
    rig.mounted = false;
    rig.calls.single.answer(_ok(1));
    await settle();
    expect(rig.applied, isEmpty);
  });

  test('paused: a load is owed, runs once on resume', () async {
    final rig = _Rig();
    rig.runs.pause();
    rig.runs.start(PagedLoad.first);
    await settle();
    expect(rig.calls, isEmpty);
    // settled() does not wait for a covered page.
    await rig.runs.settled().timeout(const Duration(seconds: 1));
    rig.runs.resume();
    await settle();
    expect(rig.calls, hasLength(1));
    rig.runs.resume();
    await settle();
    expect(rig.calls, hasLength(1));
  });

  test('the run in flight finishes while paused; the new load waits', () async {
    final rig = _Rig();
    rig.runs.start(PagedLoad.first);
    await settle();
    rig.runs.pause();
    rig.runs.start(PagedLoad.first);
    await settle();
    // The covered start cancelled the run in flight and dropped its answer.
    expect(rig.calls, hasLength(1));
    rig.runs.resume();
    await settle();
    expect(rig.calls, hasLength(2));
    rig.calls[1].answer(_ok(7));
    await settle();
    expect(rig.values, [7]);
  });

  test('pause alone lets the run in flight finish and apply', () async {
    final rig = _Rig();
    rig.runs.start(PagedLoad.first);
    await settle();
    var settled = false;
    unawaited(rig.runs.settled().then((_) => settled = true));
    rig.runs.pause();
    rig.calls.single.answer(_ok(5));
    await settle();
    expect(rig.values, [5]);
    expect(settled, isTrue);
    // Nothing new runs while paused; the load asked now waits for resume.
    rig.runs.start(PagedLoad.first);
    await settle();
    expect(rig.calls, hasLength(1));
    rig.runs.resume();
    await settle();
    expect(rig.calls, hasLength(2));
  });

  test('an owed next stays owed while the page is not loaded', () async {
    final rig = _Rig()..loaded = false;
    rig.runs.pause();
    rig.runs.start(PagedLoad.next);
    rig.runs.resume();
    await settle();
    expect(rig.calls, isEmpty);
    // Resuming again, still not loaded: still owed.
    rig.runs.pause();
    rig.runs.resume();
    await settle();
    expect(rig.calls, isEmpty);
    rig.loaded = true;
    rig.runs.resume();
    await settle();
    expect(rig.calls.single.next, 't1');
    rig.runs.resume();
    await settle();
    expect(rig.calls, hasLength(1), reason: 'owed load ran once');
  });

  test('the next token is read at launch, not when asked', () async {
    final rig = _Rig();
    rig.runs.pause();
    rig.token = 'old';
    rig.runs.start(PagedLoad.next);
    rig.token = 'fresh';
    rig.runs.resume();
    await settle();
    expect(rig.calls.single.next, 'fresh');
  });

  test('the first load never sends a token', () async {
    final rig = _Rig();
    rig.runs.start(PagedLoad.first);
    await settle();
    expect(rig.calls.single.next, isNull);
  });

  test('a refresh sends no token and is applied as a refresh', () async {
    final rig = _Rig();
    rig.runs.start(PagedLoad.refresh);
    await settle();
    expect(rig.calls.single.next, isNull);
    rig.calls.single.answer(_ok(1));
    await settle();
    expect(rig.applied.single.$1, PagedLoad.refresh);
  });

  test('a refresh asked while paused runs once on resume', () async {
    final rig = _Rig();
    rig.runs.pause();
    rig.runs.start(PagedLoad.refresh);
    await settle();
    expect(rig.calls, isEmpty);
    rig.runs.resume();
    await settle();
    expect(rig.calls, hasLength(1));
    rig.calls.single.answer(_ok(1));
    await settle();
    expect(rig.applied.single.$1, PagedLoad.refresh);
  });

  test('pluginChanged is retried once, silently', () async {
    final rig = _Rig();
    rig.runs.start(PagedLoad.first);
    await settle();
    rig.calls[0].answer(_failed(OnlineFailureKind.pluginChanged));
    await settle();
    expect(rig.calls, hasLength(2));
    expect(rig.applied, isEmpty);
    rig.calls[1].answer(_failed(OnlineFailureKind.pluginChanged));
    await settle();
    expect(rig.calls, hasLength(2));
    expect(rig.applied.single.$2, isA<OnlineFailed<int>>());
  });

  test('a new load gives the pluginChanged retry back', () async {
    final rig = _Rig();
    rig.runs.start(PagedLoad.first);
    await settle();
    rig.calls[0].answer(_failed(OnlineFailureKind.pluginChanged));
    await settle();
    rig.runs.start(PagedLoad.first);
    await settle();
    rig.calls[2].answer(_failed(OnlineFailureKind.pluginChanged));
    await settle();
    expect(rig.calls, hasLength(4));
  });

  test('a call that throws fails the load as internal and settles', () async {
    OnlineResult<int>? got;
    final runs = PagedRuns<int>(
      logName: 'test',
      call: (next, cancel) => throw StateError('boom'),
      nextToken: () => null,
      canRunNext: () => true,
      apply: (kind, result) => got = result,
      isMounted: () => true,
    );
    runs.start(PagedLoad.first);
    await runs.settled().timeout(const Duration(seconds: 2));
    expect(got, isA<OnlineFailed<int>>());
    expect((got as OnlineFailed<int>).failure.kind, OnlineFailureKind.internal);
  });
}
