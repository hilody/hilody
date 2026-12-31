import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../../support/async_settle.dart';

/// A fresh proxy-like token: 32 random bytes, base64url without padding.
String newProxyToken() {
  final rnd = Random.secure();
  return base64Url
      .encode(List<int>.generate(32, (_) => rnd.nextInt(256)))
      .replaceAll('=', '');
}

/// An in-test HTTP server on `127.0.0.1:0` standing in for the proxy: serves
/// one body as `audio/mpeg` with `Content-Length` and Range, counts requests
/// per path, and can hold the first byte of a path for a while.
class LoopbackServer {
  LoopbackServer._(this._server, this.body);

  static Future<LoopbackServer> start(Uint8List body) async {
    late LoopbackServer self;
    final server = await shelf_io.serve(
      (r) => self._handle(r),
      InternetAddress.loopbackIPv4,
      0,
    );
    self = LoopbackServer._(server, body);
    return self;
  }

  final HttpServer _server;

  /// What every path serves.
  final Uint8List body;

  /// Requests per path (`/token/source-plugin/inst-1/id`).
  final hits = <String, int>{};

  /// Range headers seen, per path.
  final ranges = <String, List<String>>{};

  /// Held before the first byte of the first request of a path.
  final holdFirstByte = <String, Duration>{};

  int get port => _server.port;

  /// The URL of [id] under [token], as a plugin source would hand it out.
  String urlOf(String token, String id) =>
      'http://127.0.0.1:$port/$token/source-plugin/inst-1/$id';

  int hitsOf(String url) => hits[Uri.parse(url).path] ?? 0;

  Future<Response> _handle(Request r) async {
    final path = r.requestedUri.path;
    final n = hits[path] = (hits[path] ?? 0) + 1;
    final range = r.headers['range'];
    if (range != null) (ranges[path] ??= []).add(range);
    final hold = holdFirstByte[path];
    // reuse-ok: test-real-sleep: simulated-latency: the server holds the first byte of a path for the time the test set
    if (hold != null && n == 1) await Future<void>.delayed(hold);

    final total = body.length;
    var from = 0;
    var to = total - 1;
    final m = range == null
        ? null
        : RegExp(r'bytes=(\d*)-(\d*)').firstMatch(range);
    if (m != null) {
      if (m[1]!.isNotEmpty) from = int.parse(m[1]!);
      if (m[2]!.isNotEmpty) to = min(int.parse(m[2]!), total - 1);
      if (from >= total) {
        return Response(416, headers: {'content-range': 'bytes */$total'});
      }
    }
    final partial = m != null;
    return Response(
      partial ? 206 : 200,
      body: Uint8List.sublistView(body, from, to + 1),
      headers: {
        'content-type': 'audio/mpeg',
        'accept-ranges': 'bytes',
        if (partial) 'content-range': 'bytes $from-$to/$total',
      },
    );
  }

  Future<void> close() => _server.close(force: true);
}

/// Test-only [RemotePlayback]: per-URL answers of `openOptionsFor`, an
/// optional gate that holds every open, and a record of each call and of
/// whether its `abandoned` signal completed.
class SmokeRemotePort implements RemotePlayback {
  /// Canonical URL -> demuxer format; a missing URL (or null) is refused.
  final formats = <String, String?>{};

  /// While set, `openOptionsFor` waits for it (or for `abandoned`).
  Completer<void>? gate;

  final calls = <String>[];
  final abandoned = <String, bool>{};

  void allow(String url, [String format = 'mp3']) => formats[url] = format;

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async =>
      const Unplayable(UnplayableReason.remote);

  @override
  Future<RemoteOpenOptions?> openOptionsFor(
    Uri uri, {
    required Future<void> abandoned,
  }) async {
    final key = uri.toString();
    calls.add(key);
    this.abandoned[key] = false;
    var gone = false;
    unawaited(
      abandoned.then((_) {
        gone = true;
        this.abandoned[key] = true;
      }),
    );
    final g = gate;
    if (g != null) {
      await Future.any<void>([g.future, abandoned]);
      if (gone) return null;
    }
    final format = formats[key];
    return format == null ? null : RemoteOpenOptions(format);
  }

  @override
  Future<RemoteFailure?> failureOf(Uri uri) async => null;

  @override
  RemoteFailure? startLost(Uri uri) => null;

  @override
  void prepare(Uri uri) {}

  @override
  bool dropCached(Uri uri) => false;
}

/// Collects an engine's events and waits for one by predicate (polling, so no
/// event is missed between the action and the wait).
class EngineRecorder {
  EngineRecorder(Stream<EngineEvent> events) {
    events.listen(all.add);
  }

  final all = <EngineEvent>[];

  Future<T> waitFor<T extends EngineEvent>(
    bool Function(T e) test, {
    Duration timeout = const Duration(seconds: 15),
    String what = '',
  }) async {
    T? found;
    bool seen() {
      for (final e in all) {
        if (e is T && test(e)) {
          found = e;
          return true;
        }
      }
      return false;
    }

    try {
      await until(seen, timeout: timeout, what: 'no $T $what');
    } on StateError {
      throw StateError('no ${T.toString()} $what within $timeout: $all');
    }
    return found!;
  }

  List<T> of<T extends EngineEvent>() => all.whereType<T>().toList();
}
