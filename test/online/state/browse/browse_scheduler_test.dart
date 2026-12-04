import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/state/browse/browse_scheduler.dart';
import 'package:kanaru/src/plugins/data/run/run_cancel.dart';

import 'browse_test_support.dart';

/// A task that records its start and ends when the test says so.
class _Job {
  _Job(
    this.tab,
    this.lane, {
    this.section,
    required this.log,
    required this.name,
  });

  final int tab;
  final BrowseLane lane;
  final int? section;
  final List<String> log;
  final String name;
  final end = Completer<void>();
  RunCancel? cancel;

  BrowseTask get task => BrowseTask(
    tab: tab,
    lane: lane,
    section: section,
    run: (c) {
      cancel = c;
      log.add(name);
      return end.future;
    },
  );
}

void main() {
  late List<String> log;
  late BrowseScheduler s;

  setUp(() {
    log = [];
    s = BrowseScheduler();
    addTearDown(s.dispose);
  });

  _Job job(String name, int tab, BrowseLane lane, {int? section}) =>
      _Job(tab, lane, section: section, log: log, name: name);

  test('submits one run at a time', () async {
    final a = job('a', 0, BrowseLane.first);
    final b = job('b', 0, BrowseLane.next);
    s.request(a.task);
    s.request(b.task);
    await settle();
    expect(log, ['a']);
    a.end.complete();
    await settle();
    expect(log, ['a', 'b']);
  });

  test('first load goes before the next page before lazy sections', () async {
    final run = job('run', 0, BrowseLane.first);
    s.request(run.task);
    final l1 = job('lazy1', 0, BrowseLane.lazy, section: 1);
    final l2 = job('lazy2', 0, BrowseLane.lazy, section: 2);
    final nx = job('next', 0, BrowseLane.next);
    final fr = job('refresh', 0, BrowseLane.first);
    for (final j in [l1, l2, nx, fr]) {
      s.request(j.task);
    }
    for (var i = 0; i < 5; i++) {
      for (final j in [run, fr, nx, l1, l2]) {
        if (!j.end.isCompleted && log.contains(j.name)) j.end.complete();
      }
      await settle();
    }
    expect(log, ['run', 'refresh', 'next', 'lazy1', 'lazy2']);
  });

  test('a task like a waiting one is ignored', () async {
    s.request(job('run', 0, BrowseLane.first).task);
    expect(s.request(job('l', 0, BrowseLane.lazy, section: 1).task), isTrue);
    expect(
      s.request(job('l again', 0, BrowseLane.lazy, section: 1).task),
      isFalse,
    );
    expect(s.waitingCount, 1);
  });

  test('dropTab removes waiting tasks of the tab and keeps the run', () async {
    final run = job('run', 1, BrowseLane.first);
    s.request(run.task);
    s.request(job('n1', 1, BrowseLane.next).task);
    s.request(job('n2', 2, BrowseLane.next).task);
    final dropped = s.dropTab(1);
    expect(dropped.map((t) => t.lane), [BrowseLane.next]);
    expect(run.cancel!.isCancelled, isFalse);
    run.end.complete();
    await settle();
    expect(log, ['run', 'n2']);
  });

  test('dropLazy removes one waiting section only', () async {
    s.request(job('run', 0, BrowseLane.first).task);
    s.request(job('l1', 0, BrowseLane.lazy, section: 1).task);
    s.request(job('l2', 0, BrowseLane.lazy, section: 2).task);
    expect(s.dropLazy(0, 1), isTrue);
    expect(s.dropLazy(0, 1), isFalse);
    expect(s.waitingCount, 1);
  });

  test('pause stops new submissions; resume continues, in order', () async {
    final run = job('run', 0, BrowseLane.first);
    s.request(run.task);
    s.request(job('l1', 0, BrowseLane.lazy, section: 1).task);
    s.pause();
    run.end.complete();
    await settle();
    expect(log, ['run']);
    s.request(job('l2', 0, BrowseLane.lazy, section: 2).task);
    await settle();
    expect(log, ['run']);
    s.resume();
    await settle();
    expect(log, ['run', 'l1']);
  });

  test('a parked task is dropped like a waiting one', () async {
    s.request(job('run', 0, BrowseLane.first).task);
    s.request(job('l1', 0, BrowseLane.lazy, section: 1).task);
    s.pause();
    expect(s.dropLazy(0, 1), isTrue);
    expect(s.waitingCount, 0);
  });

  test('dispose cancels the run in flight and forgets the rest', () async {
    final run = job('run', 0, BrowseLane.first);
    s.request(run.task);
    s.request(job('n', 0, BrowseLane.next).task);
    s.dispose();
    expect(run.cancel!.isCancelled, isTrue);
    expect(s.waitingCount, 0);
    expect(s.request(job('late', 0, BrowseLane.first).task), isFalse);
  });

  test('a task that throws does not stop the queue', () async {
    s.request(
      BrowseTask(
        tab: 0,
        lane: BrowseLane.first,
        run: (_) async => throw StateError('x'),
      ),
    );
    s.request(job('next', 0, BrowseLane.next).task);
    await settle();
    expect(log, ['next']);
  });
}
