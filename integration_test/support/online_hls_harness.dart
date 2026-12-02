import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/extension/domain/license.dart';
import 'package:kanaru/src/extension/state/extension_providers.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart'
    show multiStreamingFeature;
import 'package:kanaru/src/database/tables.dart';
import 'package:kanaru/src/online/data/run/streaming_run_client.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/online_playback_providers.dart';
import 'package:kanaru/src/playback/data/media_kit_engine.dart';
import 'package:kanaru/src/playback/state/audio_engine_provider.dart';
import 'package:kanaru/src/playback/state/playback_data_providers.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';
import 'package:kanaru/src/plugins/domain/install/install_id.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';
import 'package:kanaru/src/plugins/state/plugin_run_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart' hide Playable;

import '../../test/lyrics/support/fake_plugin_runner.dart';
import '../../test/online/proxy/support/proxy_net.dart';
import '../../test/online/proxy/support/world_rows.dart';
import '../../test/online/tracks/tracks_test_support.dart';
import '../../test/plugins/data/store_test_support.dart'
    show draftOf, packageOf;
import 'harness.dart';
import 'online_hls_fixture.dart';
import 'online_proxy_fixture.dart';

export 'online_playback_live.dart' show liveRun;

/// A proxy `GET` the engine sent: the range it asked and when.
typedef ProxyGet = ({int start, int end, int total, int atUs});

/// The real app on the real engine for the HLS test, with what it needs to
/// be observed: every log line, the proxy GETs, the `hls timing` lines, the
/// cuts, and the engine's own properties. With an [origin] the plugin
/// runner, the pinned client and the lock rule are fakes; without it the
/// app is untouched (the live group).
class HlsHarness {
  HlsHarness._(this.origin);

  final HlsOrigin? origin;
  final runner = FakePluginRunner();
  final spyHolder = SpyHolder();
  final locked = <String>{};
  final logs = <String>[];
  final proxyGets = <ProxyGet>[];
  final timings = <String>[];
  final cuts = <String>[];
  final hooks = <Map<String, String>>[];
  NativePlayer? native;
  late RunningApp app;
  String token = '';

  SpyPlayback get spy => spyHolder.spy!;
  ProviderContainer get c => app.container;

  /// One report line for the device run.
  void note(String s) => debugPrint(
    '[online-hls-it] ${token.isEmpty ? s : s.replaceAll(token, '<token>')}',
  );

  static const _hookProps = [
    'path',
    'file-local-options/demuxer-lavf-format',
    'file-local-options/demuxer-lavf-o',
    'stream-open-filename',
  ];
  static final _getLine = RegExp(r'^GET \S+ (?:200|206) (\d+)-(\d+)/(\d+)$');

  static Future<HlsHarness> start(
    WidgetTester tester, {
    HlsOrigin? origin,
  }) async {
    final h = HlsHarness._(origin);
    final previous = Logger.root.level;
    addTearDown(() => Logger.root.level = previous);
    Logger.root.level = Level.ALL;
    final sub = Logger.root.onRecord.listen(h._record);
    addTearDown(sub.cancel);
    final net = origin == null ? null : proxyTestClient(() => origin.port);
    h.app = await startKanaru(
      tester,
      overrides: [
        if (net != null) ...[
          pluginRowsProvider.overrideWith(
            (ref) => WorldRows(
              ref.watch(appDatabaseProvider),
              clock: ref.watch(pluginClockProvider),
            ),
          ),
          pluginHttpClientProvider.overrideWithValue(net.client),
          streamingRunClientProvider.overrideWithValue(
            StreamingRunClient(h.runner, run: <R>(f) async => f()),
          ),
          onlineStreamingLocksProvider.overrideWithValue(
            () async => {...h.locked},
          ),
        ],
        // The live group may meet a phone that already has another streaming
        // plugin: Free allows one. Grant the Pro feature for the test only.
        if (origin == null)
          proFeatureStatusProvider(multiStreamingFeature)
              .overrideWithValue(LicenseStatus.granted),
        h.spyHolder.override,
        audioEngineFactoryProvider.overrideWith((ref) {
          final remote = ref.read(remotePlaybackProvider);
          return () {
            final player = Player(
              configuration: const PlayerConfiguration(
                logLevel: MPVLogLevel.warn,
              ),
            );
            final native = h.native = player.platform as NativePlayer;
            final engine = MediaKitEngine(player: player, remote: remote);
            native.onLoadHooks.add(() async {
              final r = <String, String>{};
              for (final p in _hookProps) {
                try {
                  r[p] = await native.getProperty(p);
                } on Object catch (e) {
                  r[p] = '<${e.runtimeType}>';
                }
              }
              h.hooks.add(r);
            });
            // No sound in the desktop session.
            unawaited(
              engine.set('ao', 'null').then<void>((_) {}, onError: (_) {}),
            );
            return engine;
          };
        }),
      ],
    );
    Logger.root.level = Level.ALL;
    h.token = h.spy.impl.token.value;
    return h;
  }

  void _record(LogRecord r) {
    logs.add('${r.loggerName}: ${r.message} ${r.error ?? ''}');
    if (r.loggerName != 'online.proxy') return;
    final m = _getLine.firstMatch(r.message);
    if (m != null) {
      proxyGets.add((
        start: int.parse(m.group(1)!),
        end: int.parse(m.group(2)!),
        total: int.parse(m.group(3)!),
        atUs: hlsClock.elapsedMicroseconds,
      ));
    }
    // Read-ahead slots log at FINE: only the open and the seeks are tabled.
    if (r.message.startsWith('hls timing') && r.level >= Level.INFO) {
      timings.add(r.message);
    }
    if (r.message.startsWith('cut ')) cuts.add(r.message);
  }

  /// Installs a streaming plugin row `IT <slug>` whose `stream` answers each
  /// item with its HLS playlist on the fake origin.
  Future<String> installFakePlugin(String slug) async {
    final rows = c.read(pluginRowsProvider);
    final db = c.read(appDatabaseProvider);
    final json = streamingWith(name: 'IT $slug', hosts: ['example.com']);
    final scripts = (json['script']! as Map<String, Object?>).values;
    final package = packageOf(json, {
      for (final file in scripts)
        'src/$file': 'function execute(i) { return i; }',
    });
    final url = repoSource.repoUrl!;
    final id = repoInstallId(url, slug);
    final folder = await c.read(pluginFilesProvider).write(id, package);
    await rows.installOrRevive(
      id,
      draftOf(package, folder),
      PluginSource.repo(url, slug),
    );
    await (db.update(db.plugins)..where((t) => t.installId.equals(id))).write(
      PluginsCompanion(consentedHostsJson: Value(jsonEncode(worldHosts))),
    );
    runner.on(id, 'stream', (request, _) {
      final item = (request.input! as Map)['id']! as String;
      return RunOk(
        jsonEncode({
          'url': 'https://stream.example.test/$item/media.m3u8',
          'mimeType': 'application/vnd.apple.mpegurl',
        }),
      );
    });
    return id;
  }
}
