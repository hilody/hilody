import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/widgets.dart' show Offset, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/state/online_playback_providers.dart';
import 'package:hilody/src/playback/data/media_kit_engine.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/state/audio_engine_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:media_kit/media_kit.dart' hide Playable;
import 'package:material_ui/material_ui.dart' show Navigator;

import '../test/database/support/test_db.dart';
import '../test/playback/support/remote_loopback.dart';
import 'support/harness.dart';

/// The remote playback seam through the real app engine (libmpv), with a fake
/// port that hands out URLs of an in-test loopback server (not the online
/// proxy: the test overrides `onlineRemotePlaybackProvider`) and plugin rows seeded into the real database.
///
/// Steps: local-only queue (next / previous / pause / seek); local -> remote ->
/// local; port offline (one "no network" notice, paused on the entry, Retry
/// plays it); plugin removed (skip notice, the local entry plays); format
/// `hls` refused by the load hook (the server sees no request, the queue moves
/// on). The hook's raw read-back strings, the refusal outcome and the server's
/// request counts are printed as `[seam] ...` lines for the report (on the
/// phone: `adb logcat -s flutter`).
///
/// Run (Linux, through the main checkout's build lock):
/// `tool/integration_test.sh linux remote_playback_seam_test.dart`.
/// On the phone the run uninstalls the app: reinstall the release APK after.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('remote streams through the engine seam', (tester) async {
    // The desktop window on Linux; the phone keeps its own screen (mobile shell).
    if (Platform.isLinux) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.reset);
    }

    final server = await LoopbackServer.start(await _readFixture());
    addTearDown(server.close);
    final token = newProxyToken();
    String red(String s) => s.replaceAll(token, '<token>');
    void note(String s) => debugPrint('[seam] ${red(s)}');

    final port = _SeamPort(server, token);
    final hooks = <Map<String, String>>[];

    final app = await startHilody(
      tester,
      overrides: [
        onlineRemotePlaybackProvider.overrideWithValue(port),
        audioEngineFactoryProvider.overrideWithValue(() {
          final player = Player(
            configuration: const PlayerConfiguration(
              logLevel: MPVLogLevel.warn,
            ),
          );
          final native = player.platform as NativePlayer;
          // The engine registers its own hook first; ours must come after it
          // to read what that hook left in mpv.
          final engine = MediaKitEngine(player: player, remote: port);
          // Runs after the engine's own hook: what the hook left in mpv.
          native.onLoadHooks.add(() async {
            final r = <String, String>{};
            for (final p in _hookProps) {
              try {
                r[p] = await native.getProperty(p);
              } on Object catch (e) {
                r[p] = '<${e.runtimeType}>';
              }
            }
            hooks.add(r);
            note('hook read-back: ${jsonEncode(r)}');
          });
          // No sound in the desktop session; the phone plays for real.
          if (Platform.isLinux) {
            unawaited(
              engine
                  .set('ao', 'null')
                  .then<void>(
                    (_) {},
                    onError: (Object e) => note('could not set ao=null: $e'),
                  ),
            );
          }
          return engine;
        }),
      ],
    );
    final container = app.container;
    final commands = container.read(playbackCommandsProvider);
    final controller = container.read(playerControllerProvider);
    final db = container.read(appDatabaseProvider);
    final ids = await app.trackIdsByTitle();
    TrackId local(String title) => TrackId(ids[title]!);

    // ---- seed: a plugin source with three remote rows ----
    // Fresh timestamps: the track GC deletes a remote row a day after its
    // `updated_at`, so the helper's default (1970) would lose them at once.
    final seededAt = DateTime.now().millisecondsSinceEpoch;
    final plugin = await addSource(
      db,
      kind: SourceKind.plugin,
      name: 'Zing',
      root: _install,
      now: seededAt,
    );
    final remoteIds = <String, TrackId>{};
    for (final (title, locator) in _remoteRows) {
      final id = await addTrack(
        db,
        plugin,
        locator: locator,
        title: title,
        status: TrackStatus.remote,
        now: seededAt,
      );
      await db.customStatement(
        'UPDATE tracks SET duration_ms = 3000 WHERE id = $id',
      );
      remoteIds[title] = TrackId(id);
    }
    TrackId remote(String title) => remoteIds[title]!;
    String urlOf(String title) =>
        server.urlOf(token, _remoteRows.firstWhere((r) => r.$1 == title).$2);

    // ---- helpers ----
    final seen = <TrackId>[];
    final notices = <PlaybackNotice>[];
    final subs = [
      controller.nowPlaying.listen((n) {
        final t = n.trackId;
        if (t != null && (seen.isEmpty || seen.last != t)) seen.add(t);
      }),
      controller.notices.listen(notices.add),
    ];
    addTearDown(() async {
      for (final s in subs) {
        await s.cancel();
      }
    });
    AppLocalizations l10n() =>
        AppLocalizations.of(tester.element(find.byType(Navigator).first));

    NowPlayingView now() {
      final n = container.read(nowPlayingProvider).value;
      return NowPlayingView(n?.trackId, n?.playing ?? false);
    }

    String diag() =>
        'now=${now()}, seen=$seen, notices=${notices.map((n) => n.runtimeType).toList()}, '
        'hits=${[for (final r in _remoteRows) '${r.$2}:${server.hitsOf(urlOf(r.$1))}']}';

    Future<void> until(
      bool Function() cond,
      String what, {
      Duration timeout = const Duration(seconds: 30),
    }) => app.pumpUntil(
      () => cond(),
      what: '$what [${diag()}]',
      timeout: timeout,
    );

    // `playing` is the controller's intent: also wait for the position of that
    // very entry to advance, so a stalled engine cannot pass.
    PlaybackPosition? lastPos;
    subs.add(controller.position.listen((p) => lastPos = p));
    Future<void> playsNow(TrackId id, String what) => until(
      () =>
          now().id == id &&
          now().playing &&
          lastPos?.entryId ==
              container.read(nowPlayingProvider).value?.entryId &&
          (lastPos?.position ?? Duration.zero) >=
              const Duration(milliseconds: 300),
      '$what to be playing and advancing',
    );

    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 500));
      try {
        if (Platform.isLinux) {
          // No screenshot plugin on Linux: the app's own root layer only.
          final view = tester.binding.renderViews.first;
          final layer = view.debugLayer! as OffsetLayer;
          final image = await layer.toImage(Offset.zero & view.size);
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          final dir = Directory('/tmp/hilody-it/shots')
            ..createSync(recursive: true);
          File('${dir.path}/linux-remoteseam-$name.png')
              .writeAsBytesSync(bytes.buffer.asUint8List());
        } else {
          await binding.takeScreenshot('remoteseam-$name');
        }
        note('screenshot: remoteseam-$name');
      } on Object catch (e) {
        // A screenshot is for the eye only: never fail the test for it.
        note('screenshot $name failed: $e');
      }
    }

    const songs = PlayContext(PlayContextKind.songs);

    // ---- 1. local playback unchanged ----
    final sylt = local('IT Sylt Tag');
    final uslt = local('IT Uslt Tag');
    final flac = local('IT Flac Lrc Tag');
    await commands.playTracks([sylt, uslt, flac], context: songs);
    await playsNow(sylt, 'the first local song');
    await controller.next();
    await playsNow(uslt, 'next');
    await controller.previous();
    await playsNow(sylt, 'previous');
    await controller.pause();
    await until(() => !now().playing, 'pause');
    await controller.playPause();
    await until(() => now().playing, 'resume');
    await controller.seek(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(now().id, sylt, reason: 'a seek keeps the song');
    expect(hooks.where((h) => h['path']!.startsWith('http')), isEmpty);
    for (final h in hooks) {
      // An unset per-file option reads back empty on mpv 0.41; mpv 0.35
      // (the phone) may spell it `none` or `[none]`. Only the pinned remote
      // entry is checked strictly (`mp3`, step 2).
      expect(
        h['file-local-options/demuxer-lavf-format'],
        isIn(const ['', 'none', '[none]']),
        reason: red('$h'),
      );
    }
    note(
      'step 1: local-only run done; ${hooks.length} local loads pinned nothing',
    );
    await shot('01-local-only');

    // ---- 2. local -> remote -> local, by itself ----
    final shape = remote('Shape of You');
    seen.clear();
    await commands.playTracks([sylt, shape, uslt], context: songs);
    await until(
      () => seen.contains(uslt) && seen.indexOf(uslt) > seen.indexOf(shape),
      'local -> remote -> local to play through',
      timeout: const Duration(seconds: 60),
    );
    expect(seen.take(3), [sylt, shape, uslt]);
    expect(server.hitsOf(urlOf('Shape of You')), greaterThan(0));
    final pinned = hooks.firstWhere((h) => h['path'] == urlOf('Shape of You'));
    expect(pinned['file-local-options/demuxer-lavf-format'], 'mp3');
    note('step 2: remote pinned, read-back ${jsonEncode(pinned)}');
    await shot('02-mixed-queue');
    await controller.pause();

    // ---- 3. offline: one notice, paused on the entry; Retry plays it ----
    final blinding = remote('Blinding Lights');
    final levitating = remote('Levitating');
    await commands.playTracks([uslt, blinding, levitating], context: songs);
    await playsNow(uslt, 'the local song before the remote ones');
    notices.clear();
    port.mode = _Mode.offline;
    await controller.next();
    await until(
      () => find.text(l10n().playbackNoticePausedOffline).evaluate().isNotEmpty,
      'the offline snack bar',
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text(l10n().playbackNoticePausedOffline), findsOneWidget);
    expect(notices.whereType<PausedOffline>(), hasLength(1));
    expect(now().id, blinding, reason: 'stays on the entry');
    expect(now().playing, isFalse);
    expect(server.hitsOf(urlOf('Blinding Lights')), 0);
    note('step 3: offline notice shown once, paused on the entry');
    await shot('03-offline-paused');

    port.mode = _Mode.normal;
    await tester.tap(find.text(l10n().playbackNoticeRetry));
    await playsNow(blinding, 'the entry after Retry');
    // The play flag is the intent: mpv's request follows a moment later.
    await until(
      () => server.hitsOf(urlOf('Blinding Lights')) > 0,
      'the server to see the retried stream',
    );
    note('step 3: Retry played the entry');
    await controller.pause();

    // ---- 4. plugin removed: skip notice, the local entry plays ----
    port.mode = _Mode.removed;
    notices.clear();
    await commands.playTracks([sylt, levitating, flac], context: songs);
    await until(
      () => find
          .text(l10n().playbackNoticeSkippedRemoved('Levitating'))
          .evaluate()
          .isNotEmpty,
      'the plugin-removed snack bar',
      timeout: const Duration(seconds: 60),
    );
    await playsNow(flac, 'the local song after the removed one');
    expect(server.hitsOf(urlOf('Levitating')), 0);
    note('step 4: removed plugin skipped, local entry plays');
    await shot('04-plugin-removed');
    await controller.pause();

    // ---- 5. refused format: no request reaches the server ----
    port.mode = _Mode.normal;
    port.formatOf['levitating'] = 'hls';
    seen.clear();
    await commands.playTracks([sylt, levitating, flac], context: songs);
    await until(
      () => seen.contains(flac),
      'the queue to move past the refused entry',
      timeout: const Duration(seconds: 60),
    );
    await playsNow(flac, 'the local song after the refused one');
    final refused = hooks.where((h) => h['path'] == urlOf('Levitating'));
    note(
      'step 5: refusal outcome: server requests for the refused URL = '
      '${server.hitsOf(urlOf('Levitating'))}; hook read-back '
      '${refused.map(jsonEncode).toList()}; notices '
      '${notices.map((n) => n.runtimeType).toList()}',
    );
    expect(server.hitsOf(urlOf('Levitating')), 0);
    expect(refused, isNotEmpty);
    expect(
      refused.first['stream-open-filename'],
      'hilody-refused://',
      reason: 'the hook refused through stream-open-filename',
    );
    await shot('05-refused-format');
    await controller.pause();
  }, timeout: const Timeout(Duration(minutes: 8)));
}

/// What the test reads of a playing entry.
class NowPlayingView {
  const NowPlayingView(this.id, this.playing);
  final TrackId? id;
  final bool playing;

  @override
  String toString() => 'NowPlaying($id, playing: $playing)';
}

const _install = 'inst-1';

/// Popular English songs: (title, locator).
const _remoteRows = [
  ('Shape of You', 'shape-of-you'),
  ('Blinding Lights', 'blinding-lights'),
  ('Levitating', 'levitating'),
];

const _hookProps = [
  'path',
  'file-local-options/demuxer-lavf-format',
  'file-local-options/demuxer-lavf-o',
  'file-local-options/start',
  'stream-open-filename',
];

/// `none.mp3` (3 s): from the repo on the host, from the folder the runner
/// pushes the music fixtures to on the phone.
Future<Uint8List> _readFixture() async {
  for (final path in const [
    'integration_test/fixtures/music/none.mp3',
    '/sdcard/Music/hilody-it/none.mp3',
  ]) {
    final f = File(path);
    if (f.existsSync()) return f.readAsBytes();
  }
  throw TestFailure('fixture none.mp3 not found on the host or the phone');
}

enum _Mode { normal, offline, removed }

/// A fake [RemotePlayback]: every locator of install `inst-1` is a loopback URL
/// of [server]; the mode switches it offline or removes the plugin.
class _SeamPort implements RemotePlayback {
  _SeamPort(this.server, this.token);

  final LoopbackServer server;
  final String token;
  _Mode mode = _Mode.normal;

  /// Per-locator demuxer format; default `mp3`.
  final formatOf = <String, String>{};

  final _failures = <String, RemoteFailure>{};

  static const _offline = RemoteFailure(
    RemoteFailureKind.offline,
    installId: _install,
    sourceName: 'Zing',
  );
  static const _removed = RemoteFailure(
    RemoteFailureKind.sourceRemoved,
    installId: _install,
    sourceName: 'Zing',
  );

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async {
    if (mode == _Mode.removed) {
      return const Unplayable(UnplayableReason.sourceRemoved);
    }
    return RemoteStream(
      Uri.parse(server.urlOf(token, ref.locator)),
      ref.durationMs,
      installId: ref.installId,
      sourceName: 'Zing',
    );
  }

  @override
  Future<RemoteOpenOptions?> openOptionsFor(
    Uri uri, {
    required Future<void> abandoned,
  }) async {
    final key = uri.toString();
    switch (mode) {
      case _Mode.offline:
        _failures[key] = _offline;
        return null;
      case _Mode.removed:
        _failures[key] = _removed;
        return null;
      case _Mode.normal:
        _failures.remove(key);
        final locator = uri.pathSegments.last;
        return RemoteOpenOptions(formatOf[locator] ?? 'mp3');
    }
  }

  @override
  Future<RemoteFailure?> failureOf(Uri uri) async => _failures[uri.toString()];

  @override
  RemoteFailure? startLost(Uri uri) => null;

  @override
  void prepare(Uri uri) {}

  @override
  bool dropCached(Uri uri) => false;
}
