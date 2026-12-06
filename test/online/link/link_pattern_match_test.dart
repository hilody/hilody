import 'dart:async';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/link/link_pattern_match.dart';
import 'package:logging/logging.dart';

const _link = 'https://music.example.com/watch?v=secret-id';
const _pattern = r'^https://music\.example\.com/watch\?v=[a-z-]+$';

/// The default spawner, noting when its isolate exits.
({LinkSpawner spawner, Future<void> exited}) _watched({
  Duration delay = Duration.zero,
}) {
  final exited = Completer<void>();
  Future<Isolate> spawner(
    SendPort send,
    String pattern,
    String input,
    SendPort onExit,
    SendPort onError,
  ) async {
    // reuse-ok: test-real-sleep: slow-spawn: simulates a slow isolate spawn so a cancel lands mid-spawn
    await Future<void>.delayed(delay);
    final isolate = await spawnLinkIsolate(
      send,
      pattern,
      input,
      onExit,
      onError,
    );
    final port = RawReceivePort((_) {
      if (!exited.isCompleted) exited.complete();
    });
    isolate.addOnExitListener(port.sendPort);
    exited.future.whenComplete(port.close);
    return isolate;
  }

  return (spawner: spawner, exited: exited.future);
}

void main() {
  test('matches and does not match', () async {
    expect(await matchLinkPattern(_pattern, _link), isTrue);
    expect(await matchLinkPattern(r'^https://other\.com/', _link), isFalse);
  });

  test('a match-everything pattern matches', () async {
    expect(await matchLinkPattern('.*', _link), isTrue);
  });

  test('an invalid pattern is no match', () async {
    expect(await matchLinkPattern('(unclosed', _link), isFalse);
  });

  test(
    'a ReDoS pattern is cut within the bound and the isolate exits',
    () async {
      final watched = _watched();
      final sw = Stopwatch()..start();
      final result = await matchLinkPattern(
        r'^(a+)+$',
        '${'a' * 40}!',
        spawner: watched.spawner,
      );
      sw.stop();
      expect(result, isFalse);
      // Bound 100 ms counted from ready, plus spawn and scheduling slack.
      expect(sw.elapsedMilliseconds, lessThan(1500));
      await watched.exited.timeout(const Duration(seconds: 3));
    },
  );

  test(
    'a cap that fires before the spawn completes kills the late isolate',
    () async {
      final watched = _watched(delay: const Duration(milliseconds: 400));
      final result = await matchLinkPattern(
        r'^(a+)+$',
        '${'a' * 40}!',
        spawnCap: const Duration(milliseconds: 50),
        spawner: watched.spawner,
      );
      expect(result, isFalse);
      // The matcher already answered; the isolate appears and is killed.
      await watched.exited.timeout(const Duration(seconds: 3));
    },
  );

  test('cancel before the spawn completes kills the late isolate', () async {
    final watched = _watched(delay: const Duration(milliseconds: 300));
    final handle = LinkMatchHandle();
    final future = matchLinkPattern(
      r'^(a+)+$',
      '${'a' * 40}!',
      handle: handle,
      spawner: watched.spawner,
    );
    handle.cancel();
    expect(await future, isFalse);
    await watched.exited.timeout(const Duration(seconds: 3));
  });

  test('a handle cancelled earlier never starts a match that counts', () async {
    final handle = LinkMatchHandle()..cancel();
    var spawned = false;
    final result = await matchLinkPattern(
      '.*',
      _link,
      handle: handle,
      spawner: (a, b, c, d, e) {
        spawned = true;
        return spawnLinkIsolate(a, b, c, d, e);
      },
    );
    expect(result, isFalse);
    expect(spawned, isFalse);
  });

  test('a spawner that throws is no match', () async {
    final result = await matchLinkPattern(
      '.*',
      _link,
      spawner: (_, _, _, _, _) => throw StateError('no isolate'),
    );
    expect(result, isFalse);
  });

  test('logs never hold the link or the pattern', () async {
    final records = <LogRecord>[];
    final old = Logger.root.level;
    Logger.root.level = Level.ALL;
    final sub = Logger.root.onRecord.listen(records.add);
    addTearDown(() {
      sub.cancel();
      Logger.root.level = old;
    });
    await matchLinkPattern(_pattern, _link);
    await matchLinkPattern('(unclosed', _link);
    await matchLinkPattern(r'^(a+)+$', '${'a' * 40}!');
    final text = records
        .map((r) => '${r.loggerName} ${r.message} ${r.error} ${r.stackTrace}')
        .join('\n');
    expect(records, isNotEmpty);
    expect(text, isNot(contains('secret-id')));
    expect(text, isNot(contains('example.com')));
    expect(text, isNot(contains('unclosed')));
    expect(text, isNot(contains('aaaa')));
  });
}
