import 'dart:async';

import 'package:drift/drift.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../database/tables.dart';
import '../../extension/domain/cloud_source_block.dart';
import '../../media/domain/track_id.dart';
import '../domain/playable.dart';
import '../domain/remote_origin.dart';
import '../domain/remote_playback.dart';
import 'stream_cache/stream_entry_file.dart';

const _chunk = 500;

/// Longest wait for one `urlFor` before that entry is left unplayable.
const _urlForTimeout = Duration(seconds: 2);

final _log = Logger('PlayableResolver');

/// Same rule as `media/domain/track_info.dart` (private there): a locator
/// ending in `#NN` is a track inside a CUE sheet.
final RegExp _cueSuffix = RegExp(r'#\d+$');

/// The columns the decision reads, joined from `tracks`, `sources` and
/// `source_mounts`.
class PlayableRow {
  const PlayableRow({
    this.trackId,
    required this.status,
    required this.locator,
    required this.durationMs,
    required this.sourceKind,
    required this.sourceDeleted,
    required this.sourceId,
    this.sourceUid,
    this.sourceRoot,
    this.sourceAccount,
    this.scanError,
    this.sourceName,
    required this.mountRoot,
    required this.mountEnabled,
    this.block,
    this.sizeBytes,
    this.revision,
  });

  final int? trackId;
  final String status;
  final String locator;
  final int? durationMs;
  final String sourceKind;
  final bool sourceDeleted;
  final int sourceId;
  final String? sourceUid;

  /// `sources.root`: the install id of a plugin source.
  final String? sourceRoot;
  final String? sourceAccount;
  final String? sourceName;
  final String? scanError;

  /// Null when the source has no mount (or a mount without a path).
  final String? mountRoot;
  final bool mountEnabled;

  /// Why this build cannot use the cloud source of the row now; null when it
  /// can, and for a file or a plugin song.
  final CloudSourceBlock? block;

  final int? sizeBytes;
  final String? revision;
}

/// The decision for one row ([row] null = no such track). Pure.
Playable decidePlayable(PlayableRow? row) {
  if (row == null) return const Unplayable(UnplayableReason.unknownTrack);
  final cloud = SourceKind.isCloud(row.sourceKind);
  if (row.sourceDeleted) {
    return Unplayable(
      cloud ? UnplayableReason.remote : UnplayableReason.removedSource,
    );
  }
  // No origin: a blocked song does not play from a local copy, unless the
  // licence has only lapsed (`LocalCopyResolver`).
  if (row.block case final block?) {
    return Unplayable(switch (block) {
      CloudSourceBlock.notRegistered => UnplayableReason.sourceNotRegistered,
      CloudSourceBlock.locked => UnplayableReason.sourceLocked,
    }, sourceName: row.sourceName);
  }
  if (cloud && row.scanError == 'cloud_gone') {
    final uid = row.sourceUid;
    return Unplayable(
      UnplayableReason.missing,
      origin: uid != null && uid.isNotEmpty
          ? CloudOrigin(uid, kind: row.sourceKind)
          : null,
      sourceName: row.sourceName,
    );
  }
  switch (row.status) {
    case TrackStatus.missing:
      return const Unplayable(UnplayableReason.missing);
    case TrackStatus.hidden:
      return const Unplayable(UnplayableReason.hidden);
    case TrackStatus.remote:
      return const Unplayable(UnplayableReason.remote);
  }
  if (_cueSuffix.hasMatch(row.locator)) {
    return const Unplayable(UnplayableReason.cue);
  }
  if (row.sourceKind != SourceKind.local) {
    return const Unplayable(UnplayableReason.remote);
  }
  final root = row.mountRoot;
  if (root == null || !row.mountEnabled) {
    return const Unplayable(UnplayableReason.noMount);
  }
  // The locator is kept byte for byte (no Unicode normalisation): the file
  // system stores the name the scanner read.
  return LocalFile(
    p.joinAll([root, ...row.locator.split('/')]),
    row.durationMs,
  );
}

/// Live plugin rows and live cloud tracks (scanned or remote) ask their own port.
RemoteTrackRef? remoteRefOf(PlayableRow row) {
  if (row.sourceDeleted || row.block != null) return null;
  final uid = row.sourceUid;
  if (cloudRowStreams(row.status, row.scanError) &&
      SourceKind.isCloud(row.sourceKind) &&
      !_cueSuffix.hasMatch(row.locator) &&
      uid != null &&
      uid.isNotEmpty) {
    return RemoteTrackRef(
      sourceId: row.sourceId,
      origin: CloudOrigin(uid, kind: row.sourceKind),
      account: row.sourceAccount,
      locator: row.locator,
      durationMs: row.durationMs,
      trackId: row.trackId,
      sizeBytes: row.sizeBytes,
      revision: row.revision,
    );
  }
  final root = row.sourceRoot;
  if (row.status != TrackStatus.remote ||
      row.sourceKind != SourceKind.plugin ||
      root == null) {
    return null;
  }
  return RemoteTrackRef(
    sourceId: row.sourceId,
    origin: PluginOrigin(root),
    account: row.sourceAccount,
    locator: row.locator,
    durationMs: row.durationMs,
  );
}

/// Resolves tracks from the library database: local files to paths, plugin
/// rows through the remote port.
class LocalPlayableResolver implements PlayableResolver {
  /// Without [blockOf] every cloud source counts as usable.
  LocalPlayableResolver(
    this._db, {
    this._remote = const NoRemotePlayback(),
    this._blockOf,
  });

  final DatabaseConnectionUser _db;
  final RemotePlayback _remote;
  final CloudSourceCheck? _blockOf;

  /// The port may only hand out a stream of this ref's own origin, or say why
  /// it cannot; anything else (a local file, another origin) fails closed.
  static bool _acceptable(Playable got, RemoteTrackRef ref) => switch (got) {
    RemoteStream(:final origin, :final uri) =>
      origin == ref.origin && _isLoopbackStream(uri),
    Unplayable(:final reason) =>
      reason == UnplayableReason.remote ||
          reason == UnplayableReason.sourceRemoved ||
          reason == UnplayableReason.proLocked,
    LocalFile() => false,
  };

  /// The only URL shape the seam plays: the local proxy, `http://127.0.0.1:<port>/…`.
  /// Anything else (a `file:` URI, another host) would play unpinned or reach
  /// the network around the plugin's host allowlist.
  static bool _isLoopbackStream(Uri uri) =>
      uri.scheme == 'http' &&
      uri.host == '127.0.0.1' &&
      uri.hasPort &&
      uri.userInfo.isEmpty &&
      uri.path.length > 1;

  /// One isolated call: a throw or a hang leaves only this entry unplayable.
  Future<Playable> _urlFor(RemoteTrackRef ref) async {
    try {
      final got = await _remote.urlFor(ref).timeout(_urlForTimeout);
      if (_acceptable(got, ref)) return got;
      _log.warning('urlFor gave an unusable answer: ${got.runtimeType}');
    } on TimeoutException {
      // A slow port is not a bug of its own: the entry just stays unplayable.
      _log.fine('urlFor timed out');
    } on Object catch (e) {
      _log.warning('urlFor failed: ${e.runtimeType}');
    }
    return const Unplayable(UnplayableReason.remote);
  }

  @override
  Future<Map<TrackId, Playable>> resolve(List<TrackId> ids) async {
    final wanted = {for (final id in ids) id.value};
    final rows = <int, PlayableRow>{};
    final list = wanted.toList();
    for (var i = 0; i < list.length; i += _chunk) {
      final part = list.sublist(
        i,
        i + _chunk > list.length ? list.length : i + _chunk,
      );
      final result = await _db
          .customSelect(
            'SELECT t.id, t.status, t.locator, t.duration_ms, t.scan_error, s.kind, '
            't.size_bytes, t.revision, '
            's.deleted_at, s.uid AS source_uid, s.id AS source_id, s.root AS source_root, '
            's.account AS source_account, s.name AS source_name, m.root, m.enabled '
            'FROM tracks t JOIN sources s ON s.id = t.source_id '
            'LEFT JOIN source_mounts m ON m.source_id = t.source_id '
            'WHERE t.id IN (${List.filled(part.length, '?').join(', ')})',
            variables: [for (final id in part) Variable.withInt(id)],
          )
          .get();
      for (final r in result) {
        final trackId = r.read<int>('id');
        final kind = r.read<String>('kind');
        rows[trackId] = PlayableRow(
          trackId: trackId,
          status: r.read<String>('status'),
          locator: r.read<String>('locator'),
          durationMs: r.readNullable<int>('duration_ms'),
          sourceKind: kind,
          block: SourceKind.isCloud(kind) ? _blockOf?.call(kind) : null,
          sourceDeleted: r.readNullable<int>('deleted_at') != null,
          sourceId: r.read<int>('source_id'),
          sourceUid: r.read<String>('source_uid'),
          sourceRoot: r.readNullable<String>('source_root'),
          sourceAccount: r.readNullable<String>('source_account'),
          scanError: r.readNullable<String>('scan_error'),
          sourceName: r.readNullable<String>('source_name'),
          mountRoot: r.readNullable<String>('root'),
          mountEnabled: (r.readNullable<int>('enabled') ?? 0) != 0,
          sizeBytes: r.readNullable<int>('size_bytes'),
          revision: r.readNullable<String>('revision'),
        );
      }
    }
    final remote = <int, Future<Playable>>{};
    for (final id in wanted) {
      final row = rows[id];
      final ref = row == null ? null : remoteRefOf(row);
      if (ref != null) remote[id] = _urlFor(ref);
    }
    final answered = {for (final e in remote.entries) e.key: await e.value};
    return {
      for (final id in wanted)
        TrackId(id): answered[id] ?? decidePlayable(rows[id]),
    };
  }
}
