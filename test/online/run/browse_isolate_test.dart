import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/isolate_runner.dart';
import 'package:hilody/src/online/data/run/install_run_queue.dart';
import 'package:hilody/src/online/data/run/online_browse_client.dart';
import 'package:hilody/src/online/data/run/run_reads.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/home_answer.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../lyrics/support/fake_plugin_runner.dart';

const id = 'inst';
final scripts = DeclaredScripts(id, {'music.home': 'home.js', 'tab': 'tab.js'});

/// Output text over the isolate threshold: [value] plus a field the readers
/// ignore.
String big(Object value) {
  final text = jsonEncode(value);
  final padded = value is Map
      ? jsonEncode({...value, 'pad': 'x' * (onlineIsolateThreshold + 1)})
      : jsonEncode([
          ...(value as List),
          {'pad': 'x' * (onlineIsolateThreshold + 1)},
        ]);
  expect(text.length, lessThan(onlineIsolateThreshold));
  expect(padded.length, greaterThan(onlineIsolateThreshold));
  return padded;
}

const card = {'id': '1', 'title': 'Song'};
final page = {
  'items': [card],
};
final detail = {
  'title': 'Album',
  'items': [card],
};

void main() {
  late int isolateCalls;

  // The real isolate, counted.
  Future<R> counted<R>(FutureOr<R> Function() f) {
    isolateCalls++;
    return runInIsolate(f);
  }

  setUp(() => isolateCalls = 0);

  group('every reader reads big output off the isolate', () {
    test('search', () async {
      final read = await readSearchIn(counted, big(page), null);
      expect(read.page.sections.single.cards, hasLength(1));
      expect(isolateCalls, 1);
    });

    test('stream', () async {
      final read = await readStreamIn(
        counted,
        big({'url': 'https://cdn.example.com/a.mp3', 'mimeType': 'audio/mpeg'}),
      );
      expect(read, isNotNull);
      expect(isolateCalls, 1);
    });

    test('home page and home tabs', () async {
      final home = await readHomeIn(counted, big(page), scripts);
      expect(home.answer, isA<HomePage>());
      final tabs = await readHomeIn(
        counted,
        big([
          {'title': 'Hot', 'script': 'tab'},
        ]),
        scripts,
      );
      expect(tabs.answer, isA<HomeTabs>());
      expect(isolateCalls, 2);
    });

    test('page and lazy answer', () async {
      final read = await readPageIn(counted, big(page), scripts, false, 'n');
      expect(read.page.sections.single.cards, hasLength(1));
      final lazy = await readPageIn(counted, big(page), scripts, true, null);
      expect(lazy.page.sections.single.cards, hasLength(1));
      expect(isolateCalls, 2);
    });

    test('genre list', () async {
      final read = await readGenreListIn(
        counted,
        big([
          {'title': 'Pop', 'input': 'pop'},
        ]),
        scripts,
      );
      expect(read.list.groups.single.genres, hasLength(1));
      expect(isolateCalls, 1);
    });

    test('detail', () async {
      final read = await readDetailIn(counted, big(detail), scripts, null);
      expect(read.detail.header!.title, 'Album');
      expect(read.detail.tracks, hasLength(1));
      expect(isolateCalls, 1);
    });

    test('resolve', () async {
      final read = await readResolveIn(counted, big(card));
      expect(read.id, '1');
      expect(isolateCalls, 1);
    });

    test('small output stays inline', () async {
      await readResolveIn(counted, jsonEncode(card));
      expect(isolateCalls, 0);
    });
  });

  test('the client reads big output with the real isolate', () async {
    final runner = FakePluginRunner()
      ..answer(id, 'music.home', RunOk(big(page)));
    final client = OnlineBrowseClient(
      runner,
      InstallRunQueue(),
      () async => const {},
      run: counted,
    );
    final result = await client.home(
      scripts,
      cancel: RunCancel(),
      aiOptions: null,
    );
    expect(result, isA<OnlineOk<HomeRead>>());
    expect(isolateCalls, 1);
  });
}
