import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/queue_state.dart';
import 'package:hilody/src/playback/domain/spectrum.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/queue_view_provider.dart';
import 'package:hilody/src/playback/state/spectrum_providers.dart';

QueueView _view(int current) => QueueView(
  items: [
    for (var i = 1; i <= 8; i++)
      QueueItem(entryId: i, trackId: TrackId(i), sortKey: 'k$i'),
  ],
  current: current,
);

class _Job {
  _Job(this.path);
  final String path;
  final result = Completer<Spectrum>();
  bool cancelled = false;
}

class _Resolver implements PlayableResolver {
  _Resolver(this.dir);
  final Directory dir;

  /// Track ids answered with a stream instead of a file.
  final remote = <int>{};

  int durationMs = 1000;

  /// Holds back the answer about track 1.
  Completer<void>? gate;

  @override
  Future<Map<TrackId, Playable>> resolve(List<TrackId> ids) async {
    if (ids.single.value == 1) await gate?.future;
    return {
      for (final id in ids)
        id: remote.contains(id.value)
            ? RemoteStream(
                Uri.parse('http://127.0.0.1:1/t/x'),
                null,
                installId: 'i',
                sourceName: 's',
              )
            : LocalFile('${dir.path}/${id.value}.flac', durationMs),
    };
  }
}

void main() {
  late Directory dir;
  late _Resolver resolver;
  late StreamController<QueueView> queue;
  late ProviderContainer container;
  late List<_Job> jobs;

  Spectrum spectrum(int n) => Spectrum(Uint8List(spectrumBandCount), n);

  /// File stats are real I/O, which `pumpEventQueue` alone does not wait for.
  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      // reuse-ok: test-real-sleep: setup: lets real file stats finish; half the tests expect that nothing starts, so there is no signal to wait on
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await pumpEventQueue();
    }
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('spectrum');
    for (var i = 1; i <= 8; i++) {
      File('${dir.path}/$i.flac').writeAsStringSync('audio $i');
    }
    resolver = _Resolver(dir);
    queue = StreamController<QueueView>.broadcast();
    jobs = [];
    container = ProviderContainer(
      overrides: [
        queueViewProvider.overrideWith((ref) async* {
          yield _view(0);
          yield* queue.stream;
        }),
        playableResolverProvider.overrideWithValue(resolver),
        spectrumStarterProvider.overrideWithValue((path) {
          final job = _Job(path);
          jobs.add(job);
          return (
            result: job.result.future,
            cancel: () => job.cancelled = true,
          );
        }),
      ],
    );
    addTearDown(() => dir.deleteSync(recursive: true));
    // Closed without waiting: a paused listener would hold the future.
    addTearDown(() => unawaited(queue.close()));
    addTearDown(container.dispose);
  });

  ProviderSubscription<Spectrum?> watch() =>
      container.listen(spectrumProvider, (_, _) {});

  Future<void> play(int current) async {
    queue.add(_view(current));
    await settle();
  }

  test('nothing is computed while nobody watches', () async {
    await settle();
    expect(jobs, isEmpty);
  });

  test('watching computes the playing track', () async {
    final sub = watch();
    await settle();
    expect(jobs.single.path, '${dir.path}/1.flac');
    expect(sub.read(), isNull);
    jobs.single.result.complete(spectrum(11));
    await settle();
    expect(sub.read()!.durationMs, 11);
  });

  test('the last watcher going away cancels the job', () async {
    final sub = watch();
    await settle();
    sub.close();
    await settle();
    expect(jobs.single.cancelled, isTrue);
  });

  test('a quick track change never answers with the old track', () async {
    final sub = watch();
    await settle();
    jobs[0].result.complete(spectrum(11));
    await settle();
    await play(1);
    // The old bars are gone while the new ones are computed.
    expect(sub.read(), isNull);
    await play(2);
    expect(jobs[1].cancelled, isTrue);
    // The dropped job answers late: it is not the playing track.
    jobs[1].result.complete(spectrum(22));
    await settle();
    expect(sub.read(), isNull);
    jobs[2].result.complete(spectrum(33));
    await settle();
    expect(sub.read()!.durationMs, 33);
  });

  test('the last two tracks stay in memory', () async {
    final sub = watch();
    await settle();
    jobs.last.result.complete(spectrum(11));
    await settle();
    await play(1);
    jobs.last.result.complete(spectrum(22));
    await settle();
    await play(0);
    expect(sub.read()!.durationMs, 11);
    expect(jobs, hasLength(2));
    await play(2);
    jobs.last.result.complete(spectrum(33));
    await settle();
    // Track 2 was used least recently, so it is computed again.
    await play(1);
    expect(jobs, hasLength(4));
  });

  test('a changed file is computed again', () async {
    final sub = watch();
    await settle();
    jobs.last.result.complete(spectrum(11));
    await settle();
    sub.close();
    await settle();
    File('${dir.path}/1.flac').writeAsStringSync('another, longer audio');
    watch();
    await settle();
    expect(jobs, hasLength(2));
  });

  test('a stuck job holds back every later one', () async {
    final sub = watch();
    await settle();
    for (var i = 1; i < 8; i++) {
      await play(i);
    }
    expect(jobs, hasLength(1));
    expect(jobs.single.cancelled, isTrue);
    // It ends at last: only the track playing now is computed.
    jobs.single.result.completeError(Exception('cancelled'));
    await settle();
    expect(jobs, hasLength(2));
    expect(jobs.last.path, '${dir.path}/8.flac');
    jobs.last.result.complete(spectrum(88));
    await settle();
    expect(sub.read()!.durationMs, 88);
  });

  test('a track skipped while it is looked up starts no job', () async {
    final gate = resolver.gate = Completer<void>();
    watch();
    await settle();
    await play(1);
    jobs.single.result.complete(spectrum(22));
    await settle();
    gate.complete();
    await settle();
    expect(jobs.single.path, '${dir.path}/2.flac');
  });

  test('a failed job gives no bars and no error', () async {
    final sub = watch();
    await settle();
    jobs.single.result.completeError(Exception('decoder'));
    await settle();
    expect(sub.read(), isNull);
    // Not retried on its own.
    // reuse-ok: test-real-sleep: negative-past-interval: Riverpod's own retry of a failed provider comes after 200 ms
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(jobs, hasLength(1));
  });

  test('a track over an hour is not decoded', () async {
    resolver.durationMs = 60 * 60 * 1000 + 1;
    final sub = watch();
    await settle();
    expect(sub.read(), isNull);
    expect(jobs, isEmpty);
  });

  test('a remote stream has no spectrum', () async {
    resolver.remote.add(1);
    final sub = watch();
    await settle();
    expect(sub.read(), isNull);
    expect(jobs, isEmpty);
  });
}
