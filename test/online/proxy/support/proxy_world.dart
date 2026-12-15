import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/database/tables.dart';
import 'package:kanaru/src/playback/data/stream_proxy/failure_memory.dart';
import 'package:kanaru/src/online/data/proxy/install_watcher.dart';
import 'package:kanaru/src/online/data/proxy/lock_gate.dart';
import 'package:kanaru/src/playback/data/stream_proxy/network_wake.dart';
import 'package:kanaru/src/online/data/proxy/playthroughs.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:kanaru/src/online/data/proxy/proxy_paths.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_token.dart';
import 'package:kanaru/src/online/data/run/streaming_run_client.dart';
import 'package:kanaru/src/platform/domain/network_cost.dart';
import 'package:kanaru/src/playback/data/remote_open_coordinator.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';
import 'package:kanaru/src/plugins/data/store/plugin_rows.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../../../database/support/test_db.dart';
import '../../../lyrics/support/fake_plugin_runner.dart';
import '../../../playback/support/manual_open_clock.dart';
import '../../../plugins/data/store_test_support.dart'
    show draftOf, packageOf, testInstallId;
import '../../../support/async_settle.dart';
import '../../tracks/tracks_test_support.dart';
import 'fixture_upstream.dart';
import 'proxy_net.dart';
import 'sniff_bytes.dart';
import 'world_rows.dart';

const worldLimits = ProxyLimits(
  chunkBytes: 4096,
  readBytes: 1024,
  markerScan: 1024,
  maxTagBytes: 2048,
  minChunkProgress: 100,
  gateReuse: Duration.zero,
);

const streamUrl = 'https://stream.example.test/a.mp3';

/// Everything the playthrough tests need, wired like production but for the
/// network (a fixture upstream) and the clock.
class ProxyWorld {
  ProxyWorld._(this.limits, this.clock, NetworkCost? cost)
    : wake = cost == null ? null : NetworkWake(cost);

  final ProxyLimits limits;
  final OpenClock clock;

  /// The wake over the test's network source; null = no source.
  final NetworkWake? wake;
  late AppDatabase db;
  late PluginRows rows;
  late String installId;
  late FixtureUpstream fixture;
  late SocketTracker dialer;
  late FakePluginRunner runner;
  late FailureMemory memory;
  late LockGate gate;
  late InstallWatcher watcher;
  late Playthroughs playthroughs;
  final token = ProxyToken();
  var _tick = 1000;
  late ({int sources, int tracks, int playlists}) _counts;

  /// What the fake `lockedIds` answers.
  Set<String> locked = {};
  Object? lockError;
  int lockCalls = 0;
  final dropped = <String>[];

  /// Every call of the cut hook: the URL, the offset and the failure.
  final cuts = <({String url, int offset, RemoteFailure failure})>[];

  /// Runs inside every `lockedIds` call (1-based call number) before it
  /// answers.
  Future<void> Function(int call)? onGate;

  ManualOpenClock get manual => clock as ManualOpenClock;

  static Future<ProxyWorld> start({
    Uint8List? body,
    ProxyLimits limits = worldLimits,
    OpenClock? clock,
    NetworkCost? cost,
  }) async {
    final w = ProxyWorld._(limits, clock ?? ManualOpenClock(), cost);
    await w._init(body ?? mp3Stream(10000));
    return w;
  }

  Future<void> _init(Uint8List body) async {
    db = openTestDb();
    rows = WorldRows(db, clock: () => ++_tick);
    final row = await _install(null);
    installId = row.installId;
    _counts = await counts(db);
    fixture = await FixtureUpstream.start(body);
    final net = proxyTestClient(() => fixture.port);
    dialer = net.dialer;
    runner = FakePluginRunner();
    scriptStream();
    memory = FailureMemory(clock: clock, limits: limits);
    gate = LockGate(
      () async {
        lockCalls++;
        await onGate?.call(lockCalls);
        final error = lockError;
        if (error != null) throw error;
        return locked;
      },
      clock: clock,
      limits: limits,
    );
    watcher = InstallWatcher(
      rows,
      onDrop: (id) {
        dropped.add(id);
        playthroughs.dropInstall(id);
      },
    );
    playthroughs = Playthroughs(
      token: token,
      installs: watcher,
      gate: gate,
      runs: StreamingRunClient(runner, run: <R>(f) async => f()),
      http: net.client,
      memory: memory,
      clock: clock,
      limits: limits,
      wake: wake,
      onCut: (p, offset, failure) =>
          cuts.add((url: p.url, offset: offset, failure: failure)),
    );
    await watcher.ready;
  }

  Future<PluginRow> _install(String? id, {PluginSource source = repoSource}) =>
      rows.transaction(() async {
        final row = await installStreaming(
          rows,
          installId: id,
          source: source,
          manifest: streamingWith(hosts: ['example.com']),
        );
        await (db.update(
          db.plugins,
        )..where((t) => t.installId.equals(row.installId))).write(
          PluginsCompanion(consentedHostsJson: Value(jsonEncode(worldHosts))),
        );
        return (await rows.byId(row.installId))!;
      });

  /// `stream.js` answers [url] with [mime].
  void scriptStream({String url = streamUrl, String mime = 'audio/mpeg'}) =>
      runner.answer(
        installId,
        'stream',
        RunOk(jsonEncode({'url': url, 'mimeType': mime})),
      );

  /// A second streaming install that answers the same stream; returns its
  /// id. The database check at [close] counts it as set up, not written.
  Future<String> installAnother() async {
    final row = await _install(
      testInstallId(2),
      source: const PluginSource.repo(
        'https://repo.example.com/plugins.json',
        'second',
      ),
    );
    _counts = await counts(db);
    runner.answer(
      row.installId,
      'stream',
      RunOk(jsonEncode({'url': streamUrl, 'mimeType': 'audio/mpeg'})),
    );
    await until(() => watcher.view(row.installId) != null);
    return row.installId;
  }

  /// An update of the plugin (same install, same generation, new package).
  /// The consent is written back in the same transaction: the fixture hosts
  /// are not the manifest's, so an update would otherwise reset it.
  Future<void> updatePlugin() => rows.transaction(() async {
    final json = streamingWith(hosts: ['example.com']);
    final package = packageOf(json, {
      for (final f in (json['script']! as Map).values)
        'src/$f': 'function execute(i) { return i; }',
    });
    await rows.switchPackage(installId, draftOf(package, 'v3-2000'));
    await _consent(installId);
  });

  Future<void> _consent(String id) =>
      (db.update(db.plugins)..where((t) => t.installId.equals(id))).write(
        PluginsCompanion(consentedHostsJson: Value(jsonEncode(worldHosts))),
      );

  int get gen => watcher.view(installId)!.installedAt;

  Uri url({String item = 'song-1', int? gen, String? install}) => Uri.parse(
    buildProxyUrl(1, token.value, install ?? installId, gen ?? this.gen, item),
  );

  String key(Uri u) => canonicalProxyUrl('$u')!;

  RemoteFailure? failureOf(Uri u) => memory.of(key(u));

  /// What the player's one-second question gets for [u].
  RemoteFailure? startLost(Uri u) => playthroughs.startLost(key(u));

  Future<RemoteOpenOptions?> open(Uri u, [Completer<void>? abandon]) =>
      playthroughs.open(u, (abandon ?? Completer<void>()).future);

  Future<void> remove() async {
    await rows.remove(installId);
    await until(() => watcher.view(installId) == null);
  }

  /// Removes the install and installs it again (a new generation).
  Future<void> reinstall() async {
    final old = gen;
    await rows.remove(installId);
    await _install(installId);
    await until(() {
      final v = watcher.view(installId);
      return v != null && v.installedAt != old;
    });
  }

  Future<void> close() async {
    playthroughs.close();
    wake?.close();
    gate.close();
    await watcher.close();
    if (fixture.holdHead?.isCompleted == false) fixture.holdHead!.complete();
    await fixture.close();
    expect(
      await counts(db),
      _counts,
      reason: 'the proxy wrote to the database',
    );
    await db.close();
  }
}
