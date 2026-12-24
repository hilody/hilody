import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/data/app_paths_factory.dart';
import 'package:hilody/src/playback/data/local_copy_resolver.dart';
import 'package:hilody/src/playback/data/media_kit_engine.dart';
import 'package:hilody/src/playback/data/playable_resolver.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/playable.dart';

import '../test/database/support/test_db.dart';
import '../test/playback/support/fake_local_copies.dart';
import 'support/harness.dart';

/// Local copies of cloud tracks on the real engine (libmpv), through the real
/// `LocalCopyResolver` with a fake keeper. The copies are fixture files under a
/// folder of the app's data directory whose name has spaces and accents.
///
/// Steps: 1 a copy opens, is pinned and seeks; 2 the resolver refuses a page of
/// HTML and an mp3, both recorded as flac, and tells the keeper; 3 a gapless next that is a copy; 4 a
/// next whose file is deleted after the hand-over. Every `SELFCHECK:` line is
/// for the report.
///
/// Silent: engine volume 0, and no audio output on Linux. Set the phone's
/// media volume to 0 before a phone run anyway.
///
/// The test adds one cloud source with its tracks to the app's database and
/// removes them, and its folder, when it ends.
///
/// Run: `it-prepare.sh <ref> linux|android local_copies_selfcheck_test.dart`,
/// then `it-run.sh <artifact>`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('local copies play on the real engine', _run);
}

void _note(String line) => debugPrint('SELFCHECK: $line');

Future<void> _run(WidgetTester tester) async {
  final app = await startHilody(tester);
  final db = app.container.read(appDatabaseProvider);
  final ids = await app.trackIdsByTitle();
  final library = LocalPlayableResolver(db);
  Future<String> fixture(String title) async {
    final id = TrackId(ids[title]!);
    Playable? got;
    // A device that ran this before still lists the removed file until the
    // scan has seen it again.
    await app.pumpUntil(
      () async => (got = (await library.resolve([id]))[id]) is LocalFile,
      what: '"$title" to be playable (now $got)',
      timeout: const Duration(seconds: 120),
    );
    return (got! as LocalFile).path;
  }

  final flac = await fixture('IT Flac Lrc Tag');
  final mp3 = await fixture('IT Sylt Tag');
  // The next of steps 3 and 4: the fixture mp3s carry two ID3v2 tags, which
  // the resolver's sniff refuses.
  final ogg = await fixture('IT Ogg Plain Tag');

  final paths = await createAppPaths();
  final data = Directory('${paths.dataDir.path}/thử bản chép');
  final offline = Directory('${data.path}/$localCopiesDirName')
    ..createSync(recursive: true);
  addTearDown(() => data.deleteSync(recursive: true));

  // A fixed uid, so a run that died leaves nothing behind for the next one.
  const uid = 'selfcheck-local-copies';
  Future<void> dropSource() async {
    await db.customStatement(
      'DELETE FROM tracks WHERE source_id IN '
      "(SELECT id FROM sources WHERE uid = '$uid')",
    );
    await db.customStatement("DELETE FROM sources WHERE uid = '$uid'");
  }

  await dropSource();

  final now = DateTime.now().millisecondsSinceEpoch;
  final source = await addSource(
    db,
    uid: uid,
    kind: SourceKind.subsonic,
    name: 'Self-check copies',
    now: now,
  );
  addTearDown(dropSource);

  final copies = FakeLocalCopies();
  final resolver = LocalCopyResolver(
    library,
    db,
    copies: copies,
    dataDir: data.path,
  );
  var rows = 0;

  /// A cloud track whose copy is [from]'s bytes, recorded as [format].
  Future<int> keep(File from, String format) async {
    final id = await addTrack(
      db,
      source,
      locator: 'selfcheck-${rows++}',
      status: TrackStatus.remote,
      now: now,
    );
    from.copySync('${offline.path}/$id.$format');
    copies.ready = {
      ...copies.ready,
      id: LocalCopyFile(fileName: '$id.$format', format: format),
    };
    return id;
  }

  /// [keep], as the resolver answers for it.
  Future<LocalCopy> copyOf(File from, String format) async {
    final id = await keep(from, format);
    final got = (await resolver.resolve([TrackId(id)]))[TrackId(id)];
    expect(got, isA<LocalCopy>(), reason: 'the resolver refused copy $id');
    return got! as LocalCopy;
  }

  final engine = MediaKitEngine();
  addTearDown(engine.dispose);
  final events = <EngineEvent>[];
  var position = Duration.zero;
  final subs = [
    engine.events.listen(events.add),
    engine.position.listen((p) => position = p),
  ];
  addTearDown(() async {
    for (final sub in subs) {
      await sub.cancel();
    }
  });

  Future<void> within(String what, Future<void> command) => command.timeout(
    const Duration(seconds: 20),
    onTimeout: () => throw TestFailure('$what did not finish in 20 s'),
  );
  Future<void> until(bool Function() done, String what) => app.pumpUntil(
    done,
    what: '$what (position $position, events $events)',
    timeout: const Duration(seconds: 20),
  );
  T? event<T extends EngineEvent>(bool Function(T) test) =>
      events.whereType<T>().where(test).firstOrNull;

  if (Platform.isLinux) await engine.set('ao', 'null');
  await within('volume 0', engine.setVolume(0));

  var loads = 0;
  EngineMedia media(LocalCopy copy) {
    loads++;
    return EngineMedia(
      EngineToken(entryId: loads, generation: loads, handoff: loads),
      copy.path,
      format: copy.format,
    );
  }

  Future<void> load(EngineMedia current, {EngineMedia? next}) async {
    events.clear();
    position = Duration.zero;
    await within('load', engine.load(current, next: next, play: true));
  }

  Future<Duration> opened(EngineMedia m) async {
    await until(
      () => event<EngineLoaded>((e) => e.token == m.token) != null,
      'the copy to open',
    );
    return event<EngineLoaded>((e) => e.token == m.token)!.duration;
  }

  Future<String> pinned() => engine.get('demuxer-lavf-format');

  // ---- 1. open, pinned, seek ----
  final first = media(await copyOf(File(flac), 'flac'));
  expect(first.path, contains('thử bản chép'));
  await load(first);
  final length = await opened(first);
  expect(await pinned(), 'flac');
  final target = length ~/ 2;
  await within('pause', engine.pause());
  await within('seek', engine.seek(target));
  await until(
    () => (position - target).abs() < const Duration(seconds: 1),
    'the position to come to the seek target',
  );
  await within('play', engine.play());
  await until(
    () => position > target + const Duration(milliseconds: 200),
    'the position to run after the seek',
  );
  _note(
    '1 ok: copy opened from "${first.path}", pinned flac, length $length, '
    'runs after a seek to $target',
  );

  // ---- 2. bytes that are not the recorded format ----
  final page = File('${data.path}/page.html')
    ..writeAsStringSync('<html><body>Sign in to the network</body></html>');
  for (final (what, from) in [('HTML', page), ('mp3', File(mp3))]) {
    final id = await keep(from, 'flac');
    final got = (await resolver.resolve([TrackId(id)]))[TrackId(id)];
    expect(got, isNot(isA<LocalCopy>()), reason: '$what recorded as flac');
    expect(copies.broken, contains(id));
    _note('2 ok: $what recorded as flac was refused and reported');
  }

  // ---- 3. gapless next ----
  final current = media(await copyOf(File(flac), 'flac'));
  final next = media(await copyOf(File(ogg), 'ogg'));
  await load(current, next: next);
  final currentLength = await opened(current);
  await within(
    'seek near the end',
    engine.seek(currentLength - const Duration(milliseconds: 500)),
  );
  await until(
    () => event<EngineAdvanced>((e) => e.token == next.token) != null,
    'the gapless advance to the next copy',
  );
  await opened(next);
  expect(await pinned(), 'ogg');
  _note('3 ok: advanced to the next copy, pinned ogg');

  // ---- 4. next deleted after the hand-over ----
  final held = media(await copyOf(File(flac), 'flac'));
  final lost = media(await copyOf(File(ogg), 'ogg'));
  await load(held, next: lost);
  final heldLength = await opened(held);
  File(lost.path).deleteSync();
  await within(
    'seek near the end',
    engine.seek(heldLength - const Duration(milliseconds: 500)),
  );
  await until(
    () => event<EngineFailed>((e) => e.token == lost.token) != null,
    'the deleted next to fail',
  );
  _note('4 ok: the deleted next failed with its own token');

  await within('stop', engine.stop());
}
