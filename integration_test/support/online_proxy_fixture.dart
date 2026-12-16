import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/online/data/playback/remote_playback_impl.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/online/data/proxy/proxy_paths.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/online/state/online_playback_providers.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/plugins/data/net/plugin_http.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../test/lyrics/support/fake_plugin_runner.dart';
import '../../test/online/proxy/support/fixture_upstream.dart';
import '../../test/online/proxy/support/proxy_cert.dart';
import '../../test/online/proxy/support/sniff_bytes.dart';
import '../../test/online/proxy/support/world_rows.dart';
import '../../test/online/tracks/tracks_test_support.dart';
import '../../test/plugins/data/store_test_support.dart'
    show draftOf, packageOf;
import '../../test/plugins/net/net_test_support.dart';

/// The address `stream.example.test` resolves to (the main fixture).
const streamIp = fakePublicIp;

/// The address `cdn.example.test` resolves to (the crafted-body fixture).
const cdnIp = '93.184.216.35';

/// The main stream: 24 MiB, far more than the sockets and mpv's cache hold,
/// so a seek to its middle needs a new request. 128 kbps frames of 417 bytes
/// last 26.122 ms each.
const mainBodyBytes = 24 * 1024 * 1024;

/// How long the main stream plays.
final mainBodyLength = Duration(
  microseconds: (mainBodyBytes / 417 * 26122.4).round(),
);

/// A recorded `openOptionsFor` call.
class OpenRecord {
  OpenRecord(this.locator, this.startedAt);

  final String locator;
  final Stopwatch startedAt;
  late Uri uri;
  bool abandoned = false;
  int? abandonedAtMs;
  RemoteOpenOptions? options;
  int? answeredAtMs;
  int? headBytes;
  int? id3Bytes;

  /// `Xing`, `Info` or `VBRI` when the first MPEG frame carries it.
  String? vbrHeader;

  /// The flags word of the Xing / Info header (bit 0 frames, 1 bytes, 2 TOC,
  /// 3 quality), when the first frame carries one.
  int? vbrFlags;
  bool answered = false;
}

/// The real [OnlineRemotePlayback] behind a recorder: what the engine asked
/// and when its `abandoned` future completed. Nothing else is changed.
class SpyPlayback implements RemotePlayback {
  SpyPlayback(this.impl);

  final OnlineRemotePlayback impl;
  final opens = <OpenRecord>[];

  /// The records of [locator], oldest first.
  Iterable<OpenRecord> of(String locator) =>
      opens.where((o) => o.locator == locator);

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) => impl.urlFor(ref);

  @override
  Future<RemoteOpenOptions?> openOptionsFor(
    Uri uri, {
    required Future<void> abandoned,
  }) async {
    final record = OpenRecord(uri.pathSegments.last, Stopwatch()..start())
      ..uri = uri;
    opens.add(record);
    unawaited(
      abandoned.then((_) {
        record.abandoned = true;
        record.abandonedAtMs = record.startedAt.elapsedMilliseconds;
      }),
    );
    final options = await impl.openOptionsFor(uri, abandoned: abandoned);
    record
      ..answered = true
      ..options = options
      ..answeredAtMs = record.startedAt.elapsedMilliseconds;
    final key = canonicalProxyUrl('$uri');
    final head = key == null ? null : impl.playthroughs.lookup(key)?.head;
    if (head != null) {
      record.headBytes = head.length;
      record.id3Bytes = id3SizeOf(head);
      record.vbrHeader = vbrHeaderOf(head);
      record.vbrFlags = vbrFlagsOf(head);
    }
    return options;
  }

  @override
  Future<RemoteFailure?> failureOf(Uri uri) => impl.failureOf(uri);

  @override
  RemoteFailure? startLost(Uri uri) => impl.startLost(uri);

  @override
  void prepare(Uri uri) => impl.prepare(uri);
}

/// Builds the real playback port behind a [SpyPlayback] when the app asks
/// for it, and keeps the spy for the test.
class SpyHolder {
  SpyPlayback? spy;

  late final Override override = onlineRemotePlaybackProvider.overrideWith((
    ref,
  ) {
    final impl = OnlineRemotePlayback(
      rows: ref.read(pluginRowsProvider),
      runs: ref.read(streamingRunClientProvider),
      http: ref.read(pluginHttpClientProvider),
      lockedIds: ref.read(onlineStreamingLocksProvider),
      limits: ref.read(onlineProxyLimitsProvider),
    );
    ref.onDispose(() => unawaited(impl.close()));
    return spy = SpyPlayback(impl);
  });
}

/// The whole size of the ID3v2 tag at the start of [head], or null.
int? id3SizeOf(Uint8List head) {
  if (head.length < 10 ||
      head[0] != 0x49 ||
      head[1] != 0x44 ||
      head[2] != 0x33) {
    return null;
  }
  final body =
      (head[6] & 0x7F) << 21 |
      (head[7] & 0x7F) << 14 |
      (head[8] & 0x7F) << 7 |
      (head[9] & 0x7F);
  return 10 + body;
}

/// `Xing`, `Info` or `VBRI` when the first MPEG frame after the ID3 tag
/// carries that header (they sit within the first 60 bytes of the frame), else
/// null.
String? vbrHeaderOf(Uint8List head) {
  var at = id3SizeOf(head) ?? 0;
  while (at + 2 < head.length &&
      !(head[at] == 0xFF && (head[at + 1] & 0xE0) == 0xE0)) {
    at++;
  }
  if (at + 4 >= head.length) return null;
  final end = at + 60 > head.length ? head.length : at + 60;
  final frame = String.fromCharCodes(head.sublist(at, end));
  for (final tag in const ['Xing', 'Info', 'VBRI']) {
    if (frame.contains(tag)) return tag;
  }
  return null;
}

/// A plain `http` loopback server that only counts requests: the crafted
/// playlist points at it, and mpv must never reach it.
class TripwireServer {
  TripwireServer._(this._server);

  final HttpServer _server;
  var requests = 0;

  static Future<TripwireServer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final t = TripwireServer._(server);
    server.listen((r) {
      t.requests++;
      r.response.statusCode = 404;
      r.response.close().then<void>((_) {}, onError: (Object _) {});
    });
    return t;
  }

  int get port => _server.port;

  Future<void> close() => _server.close(force: true);
}

/// The hermetic world of the online playback test: two https fixtures behind
/// a pinned plugin client, a fake plugin runner, and the app overrides that
/// plug them in.
class OnlineWorld {
  OnlineWorld._(this.main, this.crafted, this.tripwire);

  /// Serves the 24 MiB mp3 for every path (host `stream.example.test`).
  final FixtureUpstream main;

  /// Serves the dribbled ID3 + playlist body (host `cdn.example.test`).
  final FixtureUpstream crafted;
  final TripwireServer tripwire;
  final runner = FakePluginRunner();
  late final PluginHttpClient client;

  /// While true every upstream dial fails like a device without a network
  /// (`network unreachable`): the proxy sees `offline`, never a status. The
  /// fake plugin runs and the loopback hop to mpv do not use this dialer.
  bool networkDown = false;
  final spyHolder = SpyHolder();
  SpyPlayback get spy => spyHolder.spy!;

  /// What the fake lock rule answers: ids of installs that are locked.
  final locked = <String>{};
  var lockCalls = 0;

  static Future<OnlineWorld> start() async {
    final tripwire = await TripwireServer.start();
    final main = await FixtureUpstream.start(
      mp3Stream(mainBodyBytes, infoToc: true),
    );
    // ID3 tag, then a playlist that points at the tripwire, dribbled 4 bytes
    // at a time so a first-read sniff would see only the tag.
    final crafted = await FixtureUpstream.start(
      concat([
        id3Tag(64),
        m3uText(),
        text('http://127.0.0.1:${tripwire.port}/never.mp3\n'),
        zeros(256),
      ]),
    );
    crafted.piece = 4;
    crafted.pauseBetweenPieces = const Duration(milliseconds: 4);
    final w = OnlineWorld._(main, crafted, tripwire);
    final resolver = FakeResolver({
      'stream.example.test': [streamIp],
      'cdn.example.test': [cdnIp],
    });
    final dialer = RecordingDialer(
      (address, _) => address.address == cdnIp ? crafted.port : main.port,
    );
    w.client = PluginHttpClient(
      resolver: resolver.call,
      dialer: (address, port) async {
        if (w.networkDown) {
          throw const SocketException('network unreachable');
        }
        return dialer.call(address, port);
      },
      context: proxyTrustContext(),
    );
    return w;
  }

  /// The overrides the test passes to `startHilody`.
  List<Override> overrides({required ProxyLimits limits}) => [
    // The fixture hosts are `.test` names a manifest may not declare: the
    // rows report them as the declared ones, like the unit tests do.
    pluginRowsProvider.overrideWith(
      (ref) => WorldRows(
        ref.watch(appDatabaseProvider),
        clock: ref.watch(pluginClockProvider),
      ),
    ),
    pluginHttpClientProvider.overrideWithValue(client),
    streamingRunClientProvider.overrideWithValue(
      StreamingRunClient(runner, run: <R>(f) async => f()),
    ),
    onlineProxyLimitsProvider.overrideWithValue(limits),
    onlineStreamingLocksProvider.overrideWithValue(() async {
      lockCalls++;
      return {...locked};
    }),
    spyHolder.override,
  ];

  /// Installs a streaming plugin (a real row and package folder, consent for
  /// the fixture hosts) whose `stream.js` answers `https://<host>/<id>.mp3`.
  Future<String> installStreamingPlugin(
    ProviderContainer c,
    String slug,
  ) async {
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
      final host = item == 'e' ? 'cdn.example.test' : 'stream.example.test';
      return RunOk(
        jsonEncode({
          'url': 'https://$host/$item.mp3',
          'mimeType': 'audio/mpeg',
        }),
      );
    });
    return id;
  }

  /// Requests the main fixture saw for `/<id>.mp3`.
  int mainHits(String id) =>
      main.requests.where((r) => r.path == '/$id.mp3').length;

  Future<void> close() async {
    if (main.holdHead?.isCompleted == false) main.holdHead!.complete();
    await main.close();
    await crafted.close();
    await tripwire.close();
  }
}

/// The flags word of the `Xing` / `Info` header in [head] (bit 0 frames, bit 1
/// bytes, bit 2 TOC, bit 3 quality), or null when there is none. The tag sits
/// at a fixed offset behind the 4-byte frame header and the side info.
int? vbrFlagsOf(Uint8List head) {
  var at = id3SizeOf(head) ?? 0;
  while (at + 4 < head.length &&
      !(head[at] == 0xFF && (head[at + 1] & 0xE0) == 0xE0)) {
    at++;
  }
  if (at + 4 >= head.length) return null;
  final mpeg1 = (head[at + 1] >> 3) & 3 == 3;
  final mono = (head[at + 3] >> 6) & 3 == 3;
  final tagAt = at + 4 + (mpeg1 ? (mono ? 17 : 32) : (mono ? 9 : 17));
  if (tagAt + 8 > head.length) return null;
  final tag = String.fromCharCodes(head.sublist(tagAt, tagAt + 4));
  if (tag != 'Xing' && tag != 'Info') return null;
  return head[tagAt + 4] << 24 |
      head[tagAt + 5] << 16 |
      head[tagAt + 6] << 8 |
      head[tagAt + 7];
}
