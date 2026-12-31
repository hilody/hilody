import 'dart:math' as math;

/// Every size, time and count the proxy works with. One const object so a
/// test can pass small values and production keeps the defaults.
class ProxyLimits {
  const ProxyLimits({
    this.chunkBytes = 8 * 1024 * 1024,
    this.readBytes = 64 * 1024,
    this.markerScan = 64 * 1024,
    this.maxTagBytes = 16 * 1024 * 1024,
    this.minChunkProgress = 256 * 1024,
    this.openDeadline = const Duration(seconds: 41),
    this.resolveDeadline = const Duration(seconds: 26),
    this.readyWait = const Duration(milliseconds: 1500),
    this.chunkHeadDeadline = const Duration(seconds: 15),
    this.stall = const Duration(seconds: 15),
    this.maxRedirects = 3,
    this.gateReuse = const Duration(seconds: 1),
    this.gateTimeout = const Duration(seconds: 2),
    this.headKeep = const Duration(seconds: 60),
    this.failureTtl = const Duration(minutes: 2),
    this.failureCap = 256,
    this.serverIdle = const Duration(seconds: 10),
    this.maxConnections = 32,
    this.maxBodies = 6,
    this.maxBodiesPerUrl = 2,
    this.maxPlaylistBytes = 4 * 1024 * 1024,
    this.maxInitBytes = 256 * 1024,
    this.maxSegmentBytes = 4 * 1024 * 1024,
    this.demandBudget = const Duration(seconds: 40),
    this.segmentsKept = 3,
    this.segmentStoreBytes = 24 * 1024 * 1024,
    this.segmentFetches = 3,
    this.maxMoofs = 64,
    this.tfdtMinTolerance = const Duration(seconds: 1),
    this.expiryMargin = const Duration(minutes: 2),
    this.refreshCap = 3,
    this.refreshReserve = const Duration(seconds: 8),
    this.reconnectDelay = const Duration(milliseconds: 500),
    this.reconnectDelayCap = const Duration(seconds: 4),
    this.wakeTries = 3,
    this.wakeMinWait = const Duration(seconds: 1),
    this.prepareKeep = const Duration(minutes: 2),
    this.startLostAfter = const Duration(seconds: 3),
    this.storedFedBytes = 1024 * 1024,
    this.preparedPerInstall = 1,
    this.streamRunsPerInstall = 2,
  });

  /// A stream that got no byte from upstream and could not reach the network
  /// for this long is reported lost to the player.
  final Duration startLostAfter;

  /// A body that sent more than this from the stream cache counts the song as
  /// started, so a later gap does not send the player back to its start.
  final int storedFedBytes;

  // Sizes.
  final int chunkBytes;
  final int readBytes;
  final int markerScan;

  /// The longest ID3 tag sniffed through; large covers reach ~15 MiB. The head
  /// stays in memory until a body has sent it.
  final int maxTagBytes;
  final int minChunkProgress;

  // Open.
  final Duration openDeadline;
  final Duration resolveDeadline;
  final Duration readyWait;

  // Chunks.
  final Duration chunkHeadDeadline;
  final Duration stall;
  final int maxRedirects;

  // Lock gate.
  final Duration gateReuse;
  final Duration gateTimeout;

  // Head.
  final Duration headKeep;

  // Failure memory.
  final Duration failureTtl;
  final int failureCap;

  // Server.
  final Duration serverIdle;

  /// Requests in flight at once; more get 503. Idle sockets do not count.
  final int maxConnections;
  final int maxBodies;
  final int maxBodiesPerUrl;

  // HLS.
  final int maxPlaylistBytes;
  final int maxInitBytes;
  final int maxSegmentBytes;

  /// How long one body may go without a byte (retry, refresh and refetch
  /// included) before it is cut. Stays under
  /// mpv's `network-timeout` (45 s).
  final Duration demandBudget;

  /// Validated segments kept per playthrough, and their total bytes.
  final int segmentsKept;
  final int segmentStoreBytes;

  /// Segment fetches in flight at once.
  final int segmentFetches;

  /// `moof` boxes one segment may hold.
  final int maxMoofs;

  /// Floor of the `tfdt` tolerance; the check scales it with the segment
  /// (`max(floor, 1 %, EXTINF / 2)`).
  final Duration tfdtMinTolerance;

  // Refresh.
  /// An answer that expires within this is treated as unknown, and one that
  /// is about to is refreshed in the background.
  final Duration expiryMargin;

  /// Reactive refreshes (after a 403 / 410) one playthrough may spend.
  final int refreshCap;

  /// Time a refresh needs at least; less left is `noTime`.
  final Duration refreshReserve;

  /// First wait before a body reconnects; it doubles up to
  /// [reconnectDelayCap].
  final Duration reconnectDelay;
  final Duration reconnectDelayCap;

  /// Extra tries a "network is back" event may buy in one incident, and the
  /// shortest wait it may cut short (the first waits of 0.5 s and 1 s stay).
  final int wakeTries;
  final Duration wakeMinWait;

  // Prepare.
  /// How long a prepared stream the engine never opened is kept.
  final Duration prepareKeep;

  /// Prepared playthroughs one install keeps.
  final int preparedPerInstall;

  /// Playthroughs of one install that may still be opening (resolving).
  final int streamRunsPerInstall;

  /// The wait before reconnect number [attempt] (1, 2, ...): [reconnectDelay]
  /// doubled each time, up to [reconnectDelayCap].
  Duration reconnectWait(int attempt) {
    final scaled = reconnectDelay * (1 << math.min(attempt - 1, 10));
    return scaled > reconnectDelayCap ? reconnectDelayCap : scaled;
  }

  /// Upstream requests one playthrough may make: four per chunk (head,
  /// redirects, one retry) plus a fixed allowance.
  int requestBudget(int total) =>
      4 * ((total + chunkBytes - 1) ~/ chunkBytes) + 8;

  /// Upstream requests one HLS body may make: four per slot of its span plus
  /// a fixed allowance (per body, like [requestBudget]).
  int hlsBodyBudget(int slots) => 4 * slots + 16;
}
