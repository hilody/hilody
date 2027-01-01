import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/run/install_run_queue.dart';
import 'package:hilody/src/online/data/run/online_browse_client.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/home_answer.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import 'support/late_runner.dart';

const id = 'inst';
final scripts = DeclaredScripts(id, {'music.home': 'home.js'});

final pageJson = RunOk(
  jsonEncode({
    'items': [
      {'id': '1', 'title': 'Song'},
    ],
  }),
);
final streamJson = RunOk(
  jsonEncode({
    'url': 'https://cdn.example.com/a.mp3',
    'mimeType': 'audio/mpeg',
  }),
);
const cutByToken = RunCancelled(RunCancelReason.caller);

void main() {
  late LateRunner runner;
  late OnlineBrowseClient browse;
  late StreamingRunClient streams;

  setUp(() {
    runner = LateRunner();
    final queue = InstallRunQueue();
    browse = OnlineBrowseClient(
      runner,
      queue,
      () async => const {},
      run: <R>(f) async => f(),
    );
    streams = StreamingRunClient(runner, queue: queue);
  });

  group('a browse run cut as it finishes', () {
    test(
      'it ended with its own result: kept, run once, written once',
      () async {
        final home = browse.home(scripts, cancel: RunCancel(), aiOptions: null);
        await pumpEventQueue();
        final stream = streams.stream(id, 'x');
        // The cut fired; the run still ends with its result on this tick.
        expect(runner.tokens[0]!.isCancelled, isTrue);
        runner.finish(0, pageJson);
        await pumpEventQueue();
        runner.finish(1, streamJson);
        expect(await home, isA<OnlineOk<HomeRead>>());
        expect(await stream, isA<OnlineOk>());
        expect(runner.callsOf('music.home'), 1);
        expect(
          runner.storageWrites.where((s) => s == 'music.home'),
          hasLength(1),
        );
      },
    );

    test(
      'it ended cancelled by the cut: run again once after the stream',
      () async {
        final home = browse.home(scripts, cancel: RunCancel(), aiOptions: null);
        await pumpEventQueue();
        final stream = streams.stream(id, 'x');
        runner.finish(0, cutByToken);
        await pumpEventQueue();
        expect(runner.calls.map((c) => c.script), [
          'music.home',
          'music.stream',
        ]);
        runner.finish(1, streamJson);
        await pumpEventQueue();
        expect(runner.calls.map((c) => c.script), [
          'music.home',
          'music.stream',
          'music.home',
        ]);
        runner.finish(2, pageJson);
        expect(await home, isA<OnlineOk<HomeRead>>());
        expect(await stream, isA<OnlineOk>());
        expect(
          runner.storageWrites.where((s) => s == 'music.home'),
          hasLength(1),
        );
      },
    );

    test(
      'the caller cancelling and the cut together: abandoned, run once',
      () async {
        final cancel = RunCancel();
        final home = browse.home(scripts, cancel: cancel, aiOptions: null);
        await pumpEventQueue();
        cancel.cancel();
        final stream = streams.stream(id, 'x');
        runner.finish(0, cutByToken);
        await pumpEventQueue();
        runner.finish(1, streamJson);
        expect(await home, isA<OnlineAbandoned<HomeRead>>());
        await stream;
        expect(runner.callsOf('music.home'), 1);
      },
    );
  });

  group('a search cut as it finishes', () {
    test(
      'it ended with its own result: kept, run once, written once',
      () async {
        final search = streams.search(id, 'q', aiOptions: null);
        await pumpEventQueue();
        final stream = streams.stream(id, 'x');
        runner.finish(0, pageJson);
        await pumpEventQueue();
        runner.finish(1, streamJson);
        expect(await search, isA<OnlineOk<PageRead>>());
        await stream;
        expect(runner.callsOf('music.search'), 1);
        expect(
          runner.storageWrites.where((s) => s == 'music.search'),
          hasLength(1),
        );
      },
    );

    test(
      'it ended cancelled by the cut: run again once after the stream',
      () async {
        final search = streams.search(id, 'q', aiOptions: null);
        await pumpEventQueue();
        final stream = streams.stream(id, 'x');
        runner.finish(0, cutByToken);
        await pumpEventQueue();
        runner.finish(1, streamJson);
        await pumpEventQueue();
        expect(runner.calls.map((c) => c.script), [
          'music.search',
          'music.stream',
          'music.search',
        ]);
        runner.finish(2, pageJson);
        expect(await search, isA<OnlineOk<PageRead>>());
        await stream;
      },
    );
  });
}
