import '../../foundation/async/cancel_token.dart';

/// The bytes of a remote track, for work that is not playback. Uses the
/// lowest network priority.
abstract interface class TrackBytes {
  /// The tracks of [trackIds] whose bytes this build can open. The answer can
  /// change when the `sources` table changes or a licence changes; callers ask
  /// again then.
  Future<Set<int>> supported(List<int> trackIds);

  /// Opens the bytes of [trackId] from byte [start]. It may wait for a free
  /// slot or for the host's backoff to end; [cancel] ends the wait. The body
  /// may stall forever once returned, so the caller keeps its own timeout for
  /// it; `open` itself does not hang on a silent server.
  Future<TrackBytesResult> open(
    int trackId, {
    required int start,
    required CancelToken cancel,
  });
}

sealed class TrackBytesResult {
  const TrackBytesResult();
}

final class TrackBody extends TrackBytesResult {
  const TrackBody({
    required this.bytes,
    required this.offset,
    required this.close,
    this.totalBytes,
    this.validator,
    this.format,
  });

  /// Single subscription. Cancelling it closes the connection.
  final Stream<List<int>> bytes;

  /// First byte of [bytes]: the requested start, or 0 when the source sent
  /// the file from the beginning instead.
  final int offset;

  /// Size of the whole file: from the answer, else the size the library
  /// knows; null when neither is known.
  final int? totalBytes;

  /// An ETag when the source gave one.
  final String? validator;

  /// The detected audio format; only set when [offset] is 0.
  final String? format;

  /// Gives the connection up without reading [bytes].
  final void Function() close;
}

final class TrackBytesRefused extends TrackBytesResult {
  const TrackBytesRefused(
    this.kind, {
    this.retryAfter,
    this.keepForbidden = false,
  });

  final TrackBytesFailure kind;

  /// Only with [TrackBytesFailure.denied]: the source's own rule forbids
  /// keeping this song. It says nothing about the server or the account.
  final bool keepForbidden;

  /// Only with [TrackBytesFailure.busy].
  final Duration? retryAfter;
}

enum TrackBytesFailure {
  /// A plugin track, or a source this build cannot use.
  unsupported,

  /// The device has no network.
  offline,

  /// No connection, a timeout, or an answer that cannot be used: temporary.
  unreachable,

  /// The server answered 429 or 503.
  busy,

  /// The account must sign in again.
  needsLogin,

  /// This one file may not be read, or its source does not let it be kept.
  denied,

  /// The track is no longer on the server.
  gone,

  /// The requested start is at or past the end of the file.
  pastEnd,

  /// The first bytes are not an accepted audio format, or the body is
  /// compressed.
  notAudio,

  /// The source was asked but did not hand over this one file.
  notDelivered,
}

/// Default: no remote track can be opened.
class NoTrackBytes implements TrackBytes {
  const NoTrackBytes();

  @override
  Future<Set<int>> supported(List<int> trackIds) async => const {};

  @override
  Future<TrackBytesResult> open(
    int trackId, {
    required int start,
    required CancelToken cancel,
  }) async => const TrackBytesRefused(TrackBytesFailure.unsupported);
}
