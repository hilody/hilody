import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../database/remote_library_folders.dart';
import '../../../extension/domain/cloud_source_block.dart';
import '../../../foundation/async/serial_chain.dart';
import '../../data/cloud/cloud_account_repository.dart';
import '../../data/cloud/cloud_connections.dart';
import '../../data/cloud/cloud_accounts_query.dart';
import '../../data/cloud/enrich_runner.dart';
import '../../data/cloud/listing_runner.dart';
import '../../domain/cloud/cloud_versions.dart';
import '../../domain/cloud/network_rules.dart';
import '../../domain/cloud/paged_listing.dart';
import '../../domain/cloud/sync_schedule.dart';

final _log = Logger('cloud.sync');

enum SyncPhase {
  idle,
  checking,
  listing,
  enriching,
  enrichPaused,
  waitingUnmetered,
  failed,
  needsLogin,
  rateLimited,
  noLibraryFolders,
}

class CloudSyncStatus {
  const CloudSyncStatus(
    this.phase, {
    this.error,
    this.count,
    this.pending,
    this.lastSyncAt,
    this.done = 0,
    this.listed = 0,
    this.written = 0,
  });
  final SyncPhase phase;
  final SourceError? error;
  final int? count, pending, lastSyncAt;
  final int done, listed, written;
}

class _Session {
  final queue = SerialChain();
  final retry = EnrichRetry();
  CancelToken? running;
  int queuedStarts = 0;
  bool blocked = false, paused = false;

  /// Folders asked for a full scan and not yet walked to the end.
  final owed = <String>{};

  /// The unfinished "scan everything", a new object for each request.
  Object? pendingFull;
  int epoch = 0;
  int retryAttempt = 0;
  DateTime? retryAt;
  CloudSyncStatus status = const CloudSyncStatus(SyncPhase.idle);

  bool get busy => running != null || queuedStarts > 0;
}

class CloudSyncController implements AccountSync {
  CloudSyncController(
    this.db,
    this.connections,
    this.enrich, {
    required this.network,
    required this.interval,
    required this.maintenance,
    this.coverThumbnails,
    DateTime Function()? now,
  }) : accounts = CloudAccountsQuery(db),
       _now = now ?? DateTime.now;
  final AppDatabase db;
  final CloudAccountsQuery accounts;

  /// Read on every start: rebuilding the services keeps this controller.
  final CloudConnections Function() connections;
  final EnrichRunner Function(StorageProvider provider) enrich;
  final CloudNetwork Function() network;
  final Duration Function() interval;
  final Future<void> Function() maintenance;

  /// After a pass: the pictures of a source for the songs whose file has none.
  final Future<void> Function(
    int sourceId,
    StorageProvider provider,
    CancelToken cancel,
  )?
  coverThumbnails;
  final DateTime Function() _now;
  final _sessions = <String, _Session>{};
  final _changes = StreamController<String>.broadcast();
  final _schedule = SerialChain();
  Timer? _timer;
  bool _scheduling = false;
  bool _disposed = false;

  _Session _session(String uid) => _sessions.putIfAbsent(uid, _Session.new);
  CloudSyncStatus status(String uid) =>
      _sessions[uid]?.status ?? const CloudSyncStatus(SyncPhase.idle);
  Stream<CloudSyncStatus> watch(String uid) async* {
    yield status(uid);
    await for (final changed in _changes.stream) {
      if (changed == uid) yield status(uid);
    }
  }

  void _set(String uid, CloudSyncStatus value) {
    if (_disposed) return;
    final s = _session(uid);
    if (s.blocked && value.phase != SyncPhase.needsLogin) return;
    s.status = value;
    _changes.add(uid);
  }

  void reportAuthFailed(String uid) {
    final s = _session(uid);
    s.blocked = true;
    s.epoch++;
    s.running?.cancel();
    _set(uid, const CloudSyncStatus(SyncPhase.needsLogin));
  }

  @override
  void clearAuthFailed(String uid) {
    final s = _session(uid);
    s.blocked = false;
    s.retryAt = null;
    if (s.status.phase == SyncPhase.needsLogin ||
        s.status.phase == SyncPhase.failed ||
        s.status.phase == SyncPhase.rateLimited) {
      _set(uid, const CloudSyncStatus(SyncPhase.idle));
    }
  }

  /// Bind the connection check to the current edit and latest attempt.
  bool Function() beginRetry(String uid) {
    final s = _session(uid);
    final epoch = s.epoch;
    final attempt = ++s.retryAttempt;
    return () =>
        !_disposed &&
        _sessions[uid] == s &&
        epoch == s.epoch &&
        attempt == s.retryAttempt;
  }

  void reportReachable(String uid) {
    final current = status(uid);
    if (current.phase == SyncPhase.failed &&
        current.error?.kind != SourceErrorKind.offline) {
      _set(uid, const CloudSyncStatus(SyncPhase.idle));
    }
  }

  void reportError(String uid, SourceError error) {
    switch (error.kind) {
      case SourceErrorKind.authFailed:
        reportAuthFailed(uid);
      case SourceErrorKind.rateLimited:
        _session(uid).retryAt = _now().add(
          error.retryAfter ?? const Duration(minutes: 1),
        );
        _set(uid, CloudSyncStatus(SyncPhase.rateLimited, error: error));
      case SourceErrorKind.cancelled:
        _set(uid, const CloudSyncStatus(SyncPhase.idle));
      default:
        _set(uid, CloudSyncStatus(SyncPhase.failed, error: error));
    }
  }

  bool _scans(String kind) =>
      connections().sourceOf(kind)?.traits.scansIntoLibrary ?? false;

  void _requireScans(CloudAccount account) {
    if (!_scans(account.source.kind)) {
      throw StateError('Account has no scan runner');
    }
  }

  Future<void> _reconcile(String uid, _Session s) async {
    if (_disposed) return;
    final account = await accounts.find(uid);
    if (_disposed) return;
    if (account == null || account.source.deletedAt != null) {
      s.epoch++;
      _sessions.remove(uid);
      _changes.add(uid);
    } else if (_scans(account.source.kind)) {
      final folders = await liveRemoteLibraryFolders(db, account.source.id);
      if (_disposed) return;
      final counts = await _counts(account.source.id);
      if (_disposed) return;
      if (folders.isEmpty && counts.pending == 0) {
        _set(uid, const CloudSyncStatus(SyncPhase.noLibraryFolders));
      } else if (s.status.phase == SyncPhase.waitingUnmetered) {
        _set(
          uid,
          CloudSyncStatus(SyncPhase.waitingUnmetered, pending: counts.pending),
        );
      } else if (s.paused && counts.pending > 0) {
        _set(
          uid,
          CloudSyncStatus(
            SyncPhase.enrichPaused,
            count: counts.count,
            pending: counts.pending,
            lastSyncAt: account.mount.lastScanAt,
          ),
        );
      } else {
        _set(
          uid,
          CloudSyncStatus(
            SyncPhase.idle,
            count: counts.count,
            pending: counts.pending,
            lastSyncAt: account.mount.lastScanAt,
          ),
        );
      }
    }
  }

  bool _isBusy(SyncPhase phase) =>
      phase == SyncPhase.checking ||
      phase == SyncPhase.listing ||
      phase == SyncPhase.enriching;

  @override
  Future<T> exclusive<T>(String uid, Future<T> Function() change) {
    final s = _session(uid);
    s.epoch++;
    s.running?.cancel();
    final edit = s.queue.run(() async {
      try {
        final result = await change();
        await _reconcile(uid, s);
        return result;
      } catch (_) {
        if (_isBusy(s.status.phase)) {
          try {
            await _reconcile(uid, s);
          } catch (reconcileError) {
            _log.warning(
              'cloud sync reconcile failed (${reconcileError.runtimeType})',
            );
          }
        }
        rethrow;
      }
    });
    unawaited(_resumeOwed(uid, s, edit));
    return edit;
  }

  /// [edit] may have cut a pass short without asking for a new one.
  Future<void> _resumeOwed(String uid, _Session s, Future<void> edit) async {
    try {
      await edit;
    } catch (_) {
      // The caller of the edit gets its error.
    }
    // Lets that caller ask first: its pass takes everything owed along.
    await Future<void>.value();
    if (_disposed || _sessions[uid] != s || s.busy) return;
    // Wi-Fi wakes a waiting account by itself.
    if (s.status.phase == SyncPhase.waitingUnmetered) return;
    if (s.owed.isEmpty && s.pendingFull == null) return;
    unawaited(_start(uid, background: true));
  }

  @override
  void requestFull(String uid, {Set<String>? keys}) {
    unawaited(_start(uid, full: true, keys: keys, background: true));
  }

  /// Queues background enrichment for [uid] inside the account queue without
  /// clearing a user pause or bypassing login, backoff, or metered rules.
  void requestEnrich(String uid) {
    if (_disposed) return;
    final s = _session(uid);
    if (s.blocked || s.paused || s.queuedStarts > 1) return;
    unawaited(_start(uid, background: true, enrichOnly: true));
  }

  Future<void> trigger(String uid, {Set<String>? keys}) =>
      _start(uid, keys: keys);
  Future<void> fullRescan(String uid, {bool allowMetered = false}) =>
      _start(uid, full: true, allowMetered: allowMetered, restart: true);
  Future<void> pauseEnrich(String uid) async {
    final account = await accounts.live(uid);
    if (_disposed) return;
    _requireScans(account);
    final s = _session(uid);
    s.paused = true;
    final current = s.status;
    if (current.phase == SyncPhase.enriching) {
      s.running?.cancel();
      _set(
        uid,
        CloudSyncStatus(
          SyncPhase.enrichPaused,
          pending: current.pending,
          done: current.done,
        ),
      );
      await s.queue.whenIdle();
    }
  }

  Future<void> resumeEnrich(String uid) {
    _session(uid).paused = false;
    return _start(uid, enrichOnly: true);
  }

  Future<({int count, int pending})> _counts(int id) async {
    final row = await db
        .customSelect(
          "SELECT count(*) FILTER (WHERE ${visibleTrackWhere('t')}) AS n, "
          "count(*) FILTER (WHERE $cloudTagsStaleSql "
          "OR (t.status='present' AND t.cover_scan_version<?) "
          "OR (t.status='remote' AND t.in_library=1 AND t.cover_key IS NOT NULL AND t.cover_scan_version<?)) AS pending "
          "FROM tracks t WHERE t.source_id=? AND (t.status='present' OR (t.status='remote' AND t.in_library=1))",
          variables: [
            Variable(cloudCoverVersion),
            Variable(cloudCoverVersion),
            Variable(id),
          ],
        )
        .getSingle();
    return (count: row.read<int>('n'), pending: row.read<int>('pending'));
  }

  Future<void> _start(
    String uid, {
    bool full = false,
    bool allowMetered = false,
    bool background = false,
    bool enrichOnly = false,
    bool restart = false,
    Set<String>? keys,
  }) {
    final s = _session(uid);
    final epoch = s.epoch;
    bool stopped() => _disposed || s.blocked || epoch != s.epoch;
    // A pass in the background leaves a failed account marked until the server
    // answers. One the user asked for shows its progress.
    void publish(CloudSyncStatus value) {
      if (background && s.status.phase == SyncPhase.failed) return;
      _set(uid, value);
    }

    void answered() {
      if (!stopped() && s.status.phase == SyncPhase.failed) {
        _set(uid, const CloudSyncStatus(SyncPhase.idle));
      }
    }

    // Noted now: an edit of the account may drop this pass before it runs.
    if (full) {
      if (keys == null) {
        s.pendingFull = Object();
      } else {
        s.owed.addAll(keys);
      }
    }
    s.queuedStarts++;
    return s.queue.run(() async {
      final cancel = CancelToken();
      Future<void> Function()? giveBack;
      try {
        if (stopped()) return;
        final account = background
            ? await accounts.find(uid)
            : await accounts.live(uid);
        if (stopped() || account == null || account.source.deletedAt != null) {
          return;
        }
        final kind = account.source.kind;
        if (background) {
          // Unknown and locked sources keep their songs and their status.
          if (!_scans(kind) || connections().blockOf(kind) != null) return;
        } else {
          _requireScans(account);
          connections().usable(kind);
        }
        // Once per press, and before anything can put the pass off.
        if (restart) await restartListing(db, account.source.id);
        if (s.retryAt?.isAfter(_now()) == true) return;
        s.running = cancel;
        final src = account.source;
        // For a pass that lists nothing: one folder is asked, so that a server
        // that is back is not left marked. A connect can answer from memory.
        Future<void> askAfterFailure(String folder) async {
          if (!background || s.status.phase != SyncPhase.failed) return;
          final opener = connections();
          final provider = opener.openAccount(src);
          try {
            final result = await (provider as RemoteScanProvider).probe(
              folder,
              cancel: cancel,
            );
            if (result is Ok) answered();
          } finally {
            unawaited(opener.giveBack(provider));
          }
        }

        final roots = LibraryFolders(
          (await liveRemoteLibraryFolders(db, src.id)).map((r) => r.folderKey),
        );
        if (stopped()) return;
        s.owed.retainAll(roots.keys);
        if (roots.keys.isEmpty && (await _counts(src.id)).pending == 0) {
          await askAfterFailure('');
          if (stopped()) return;
          publish(const CloudSyncStatus(SyncPhase.noLibraryFolders));
          // Songs saved one by one have no folder and still want pictures.
          final pictures = coverThumbnails;
          if (pictures == null ||
              stopped() ||
              !network().allowed(allowMetered: allowMetered)) {
            return;
          }
          final opener = connections();
          final provider = opener.openAccount(src);
          giveBack = () => opener.giveBack(provider);
          await pictures(src.id, provider, cancel);
          return;
        }
        var net = network();
        if (!net.allowed(allowMetered: allowMetered)) {
          final pending = (await _counts(src.id)).pending;
          if (stopped()) return;
          // Wi-Fi may have arrived before this session was marked waiting.
          net = network();
          if (!net.allowed(allowMetered: allowMetered)) {
            await askAfterFailure(roots.keys.firstOrNull ?? '');
            if (stopped()) return;
            publish(
              CloudSyncStatus(SyncPhase.waitingUnmetered, pending: pending),
            );
            return;
          }
        }
        final opener = connections();
        final provider = opener.openAccount(src);
        giveBack = () => opener.giveBack(provider);
        final runner = enrich(provider);
        if (!enrichOnly && roots.keys.isNotEmpty) {
          publish(const CloudSyncStatus(SyncPhase.checking));
          final due = needsFullScan(
            readCursor(account.mount.scanCursor, roots),
            roots.keys,
            _now(),
            interval(),
          );
          // What earlier passes left unfinished is walked along with [keys].
          final everything = s.pendingFull;
          final owed = {...s.owed};
          await ListingRunner(
            db,
            provider as RemoteScanProvider,
            readRules: runner.readRules,
            runLibraryPasses: runner.runLibraryPasses,
          ).run(
            uid,
            cancel,
            full: full || due || everything != null || owed.isNotEmpty,
            keys: everything != null
                ? null
                : owed.isNotEmpty
                ? {...owed, ...?keys}
                : keys,
            progress: (listed, written) {
              if (stopped() || cancel.isCancelled) return;
              answered();
              publish(
                CloudSyncStatus(
                  SyncPhase.listing,
                  listed: listed,
                  written: written,
                ),
              );
            },
          );
          if (!stopped()) {
            answered();
            if (identical(s.pendingFull, everything)) s.pendingFull = null;
            s.owed.removeAll(everything != null ? roots.keys : owed);
          }
        }
        if (stopped()) return;
        final before = await _counts(src.id);
        if (stopped()) return;
        if (s.paused) {
          publish(
            CloudSyncStatus(SyncPhase.enrichPaused, pending: before.pending),
          );
          return;
        }
        if (before.pending > 0) {
          void progress(int done) {
            if (stopped() || s.paused || cancel.isCancelled) return;
            if (done > 0) answered();
            publish(
              CloudSyncStatus(
                SyncPhase.enriching,
                done: done,
                pending: before.pending - done,
              ),
            );
          }

          progress(0);
          await runner.run(
            uid,
            cancel,
            workers: net.workers,
            retry: s.retry,
            progress: progress,
          );
        }
        if (stopped() || cancel.isCancelled) return;
        await maintenance();
        if (stopped()) return;
        final counts = await _counts(src.id);
        final latest = await accounts.find(uid);
        if (latest == null || latest.source.deletedAt != null) return;
        if (!stopped()) {
          publish(
            CloudSyncStatus(
              SyncPhase.idle,
              count: counts.count,
              pending: counts.pending,
              lastSyncAt: latest.mount.lastScanAt,
            ),
          );
          // After the status: songs are complete without their pictures.
          await coverThumbnails?.call(src.id, provider, cancel);
        }
      } on SourceError catch (error) {
        if (!stopped() && !(s.paused && cancel.isCancelled)) {
          reportError(uid, error);
        }
      } on CloudSourceBlocked {
        // A locked source is not a server failure: the status stays.
        if (!background) rethrow;
      } catch (error) {
        // Background scans have no awaiting caller. Publish a safe error
        // without leaking addresses or raw server messages.
        if (background) {
          _log.warning('cloud sync background failed (${error.runtimeType})');
        }
        if (!stopped() && !(s.paused && cancel.isCancelled)) {
          reportError(uid, const SourceError(SourceErrorKind.protocol));
        }
        if (!background) rethrow;
      } finally {
        unawaited(giveBack?.call());
        if (identical(s.running, cancel)) s.running = null;
        s.queuedStarts--;
      }
    });
  }

  void resumeWaiting() {
    if (_disposed) return;
    for (final entry in _sessions.entries) {
      final session = entry.value;
      if (session.busy) continue;
      if (session.status.phase == SyncPhase.waitingUnmetered) {
        unawaited(_start(entry.key, background: true));
      } else if (session.status.error?.kind == SourceErrorKind.offline &&
          session.status.phase == SyncPhase.failed) {
        // A source with no scan has no pass that would clear this.
        _set(entry.key, const CloudSyncStatus(SyncPhase.idle));
      }
    }
  }

  Future<void> scheduled() {
    if (_disposed) return Future.value();
    return _schedule.run(() async {
      if (_disposed) return;
      _scheduling = true;
      try {
        final List<String> uids;
        try {
          uids = [
            for (final row in await accounts.watch().first)
              if (!_disposed && _scans(row.kind)) row.uid,
          ];
        } catch (error) {
          if (!_disposed) {
            _log.warning(
              'cloud sync account watch failed (${error.runtimeType})',
            );
          }
          return;
        }
        for (final uid in uids) {
          if (_disposed) return;
          if (!_session(uid).busy) {
            unawaited(_start(uid, background: true));
          }
        }
      } finally {
        _scheduling = false;
      }
    });
  }

  @visibleForTesting
  Future<void> whenIdle([String? uid]) async {
    if (uid != null) {
      await _sessions[uid]?.queue.whenIdle();
      return;
    }
    await _schedule.whenIdle();
    for (final s in _sessions.values.toList()) {
      await s.queue.whenIdle();
    }
  }

  void startSchedule({Duration every = const Duration(minutes: 5)}) {
    _timer?.cancel();
    _timer = Timer.periodic(every, (_) {
      if (!_scheduling && !_disposed) unawaited(scheduled());
    });
    unawaited(scheduled());
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    for (final s in _sessions.values) {
      s.running?.cancel();
    }
    unawaited(_changes.close());
  }
}
