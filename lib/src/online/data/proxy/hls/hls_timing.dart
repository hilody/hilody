import 'package:logging/logging.dart';

final _log = Logger('online.proxy');

/// One INFO line per step of an HLS open or seek: `hls timing STEP MS ms`
/// plus an optional note. Numbers and counts only: never a URL, host, query,
/// token or header, so a live run can be tabulated from the log.
void logHlsTiming(
  String step,
  int ms, {
  String? note,
  Level level = Level.INFO,
}) {
  _log.log(level, 'hls timing $step $ms ms${note == null ? '' : ' $note'}');
}

/// How a body started, judged against the body before it on the playthrough.
enum HlsStartKind {
  /// The first body: the open.
  opening,

  /// The same slot or the next one: read-ahead (mpv makes one GET per slot).
  next,

  /// Any other slot: a seek.
  seek,
}

/// Whether the origin playlist text of a derived URL survives as the URL the
/// app requests. Only a yes / no per kind is ever logged.
void logHlsRawEqual({bool? media, bool? init, bool? segment}) {
  String flag(bool? v) => v?.toString() ?? 'n/a';
  _log.info(
    'hls uri raw-equal media=${flag(media)} init=${flag(init)} '
    'seg=${flag(segment)}',
  );
}

/// Whether the playlist [raw] text equals the string of the [built] request
/// URL. A relative [raw] cannot equal an absolute URL, so it counts as equal
/// when Dart's `Uri` leaves it unchanged (no re-encoding of characters or
/// escapes). Dot segments (`./`, `../`) are not checked: resolving them
/// against the base is not compared here.
bool hlsRawEqual(String raw, Uri built) {
  final parsed = Uri.tryParse(raw);
  if (parsed == null) return false;
  return parsed.hasScheme ? raw == built.toString() : parsed.toString() == raw;
}

/// The clock of one body: starts when the proxy GET is served, reports when
/// the first slot's segment is ready and when its first byte went out.
///
/// The first body of a playthrough reports the open (`segment k ready`,
/// `first byte`); every later body is a seek or a re-read (`seek slot k
/// ready`, `seek slot k byte`).
class HlsBodyTiming {
  HlsBodyTiming() : _clock = Stopwatch()..start();

  final Stopwatch _clock;
  HlsStartKind _kind = HlsStartKind.opening;
  int _slot = 0;

  Level get _level => _kind == HlsStartKind.next ? Level.FINE : Level.INFO;

  /// Call once the first slot's segment arrived; [cached] when the store
  /// already had it. A continuation logs at FINE, so read-ahead does not
  /// bury the seeks.
  void ready(int slot, {required HlsStartKind kind, required bool cached}) {
    _kind = kind;
    _slot = slot;
    final step = switch (kind) {
      HlsStartKind.opening => 'segment $slot ready',
      HlsStartKind.next => 'next slot $slot ready',
      HlsStartKind.seek => 'seek slot $slot ready',
    };
    logHlsTiming(
      step,
      _clock.elapsedMilliseconds,
      note: cached ? '(cached)' : null,
      level: _level,
    );
  }

  /// Call when the first piece of the first slot went to the client.
  void firstByte() {
    final step = switch (_kind) {
      HlsStartKind.opening => 'first byte',
      HlsStartKind.next => 'next slot $_slot byte',
      HlsStartKind.seek => 'seek slot $_slot byte',
    };
    logHlsTiming(step, _clock.elapsedMilliseconds, level: _level);
  }
}
