import '../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../../../playback/domain/playback_notice.dart' show RemoteFailureCause;
import '../../../playback/data/stream_proxy/proxy_refusal.dart';
import '../../../playback/domain/remote_playback.dart';
import '../../../plugins/domain/logs/run_log_event.dart';
import '../run/streaming_run_client.dart';
import 'plugin_playthrough.dart';
import 'remote_failure_map.dart' show isScriptFailure;

/// How long a written (code, host) pair stays in a URL's window.
const failureTtl = Duration(minutes: 2);

/// Most lines written for one URL inside one window.
const failureLinesPerWindow = 3;

/// Most URLs kept; the oldest goes first.
const failureCap = 32;

/// Writes one failure line for [installId] to the plugin's own run log.
typedef FailureWrite = void Function(
  String installId,
  String kind,
  String message,
);

/// The run-log kind of [f], from the labels the log screen already has; null
/// for a failure that is not about the stream (removed, locked, config,
/// sign-in).
String? logKindOf(RemoteFailure f) {
  final code = f.code;
  return switch (f.kind) {
    RemoteFailureKind.offline => 'network',
    RemoteFailureKind.busy => 'timeout',
    RemoteFailureKind.rateLimited => 'rateLimited',
    RemoteFailureKind.track when code == codeTls => 'tls',
    RemoteFailureKind.track =>
      code == 'http-404' ||
              code == 'http-410' ||
              f.cause == RemoteFailureCause.gone
          ? 'unavailable'
          : code != null && code.startsWith('http-')
          ? 'server'
          : runLogKindInvalidResponse,
    _ => null,
  };
}

/// Writes the failures the proxy meets after `stream.js` succeeded (a refused
/// chunk, a cut body) to the plugin's run log: each (code, host) once per URL
/// per window, at most [failureLinesPerWindow] lines per window. Failures of
/// `stream.js` itself are skipped (the runner already logged them). The host
/// goes only into the plugin log line.
class ProxyFailureLog {
  ProxyFailureLog({required this.write, required this.clock});

  /// A log that writes to the plugin run log of [runs].
  factory ProxyFailureLog.forRuns(StreamingRunClient runs, OpenClock clock) =>
      ProxyFailureLog(
        clock: clock,
        write: (id, kind, message) =>
            runs.reportProxyFailure(id, kind: kind, message: message),
      );

  /// The `onCut` hook: notes a cut body with the host of the cut playthrough.
  void noteCut(Playthrough p, int offset, RemoteFailure failure) =>
      note(p.url, failure, host: p.target?.url.host ?? p.answer?.url.host);

  final FailureWrite write;
  final OpenClock clock;

  final _byUrl = <String, List<({String pair, DateTime at})>>{};

  /// Notes [f] of [url]; [host] is the bare upstream host when known.
  void note(String url, RemoteFailure f, {String? host}) {
    if (isScriptFailure(f)) return;
    final kind = logKindOf(f);
    // A busy or track failure without a code says nothing worth a line.
    final code =
        f.code ??
        switch (f.kind) {
          RemoteFailureKind.offline => 'offline',
          RemoteFailureKind.rateLimited => 'rate-limited',
          _ => null,
        };
    if (kind == null || code == null) return;
    final now = clock.now();
    final pair = '$code|${host ?? ''}';
    final window = _byUrl.remove(url) ?? [];
    window.removeWhere((e) => now.difference(e.at) >= failureTtl);
    // Re-inserted last: the map keeps the least recently noted URL first.
    _byUrl[url] = window;
    if (_byUrl.length > failureCap) _byUrl.remove(_byUrl.keys.first);
    if (window.length >= failureLinesPerWindow ||
        window.any((e) => e.pair == pair)) {
      return;
    }
    window.add((pair: pair, at: now));
    try {
      write(f.installId, kind, 'proxy $code${host == null ? '' : ' ($host)'}');
    } on Object {
      // A failing log never touches playback.
    }
  }
}
