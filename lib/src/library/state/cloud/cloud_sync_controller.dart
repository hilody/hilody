import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../database/remote_library_folders.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/async/serial_chain.dart';
import '../../../storage/domain/cloud/remote_scan_provider.dart';
import '../../../storage/domain/cloud/scan_scope.dart';
import '../../../storage/domain/cloud/source_error.dart';
import '../../../storage/domain/cloud/storage_provider.dart';
import '../../data/cloud/cloud_account_repository.dart';
import '../../data/cloud/cloud_accounts_query.dart';
import '../../data/cloud/cloud_address.dart';
import '../../data/cloud/cloud_credentials.dart';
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
  bool pendingFull = false;
  int epoch = 0;
  int retryAttempt = 0;
  DateTime? retryAt;
  CloudSyncStatus status = const CloudSyncStatus(SyncPhase.idle);

  bool get busy => running != null || queuedStarts > 0;
}

class CloudSyncController implements AccountSync {
  CloudSyncController(
    this.db,
    this.factory,
    this.enrich, {
    required this.network,
    required this.interval,
    required this.maintenance,
    DateTime Function()? now,
  }) : accounts = CloudAccountsQuery(db),
       _now = now ?? DateTime.now;
  final AppDatabase db;
  final CloudAccountsQuery accounts;
  final CloudFactory factory;
  final EnrichRunner Function(StorageProvider provider) enrich;
  final CloudNetwork Function() network;
  final Duration Function() interval;
  final Future<void> Function() maintenance;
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

  Future<void> _reconcile(String uid, _Session s) async {
    if (_disposed) return;
    final account = await accounts.find(uid);
    if (_disposed) return;
    if (account == null || account.source.deletedAt != null) {
      s.epoch++;
      _sessions.remove(uid);
      _changes.add(uid);
    } else if (account.source.kind == SourceKind.webdav) {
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
    return s.queue.run(() async {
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
  }

  Future<CloudAccount> _webdav(String uid) async {
    final row = await accounts.live(uid);
    if (row.source.kind != SourceKind.webdav) {
      throw StateError('Account has no scan runner');
    }
    return row;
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

  Future<void> trigger(String uid) => _start(uid);
  Future<void> fullRescan(String uid, {bool allowMetered = false}) =>
      _start(uid, full: true, allowMetered: allowMetered);
  Future<void> pauseEnrich(String uid) async {
    await _webdav(uid);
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
          "count(*) FILTER (WHERE t.tags_version<? "
          "OR (t.status='present' AND t.cover_scan_version<?) "
          "OR (t.status='remote' AND t.in_library=1 AND t.cover_key IS NOT NULL AND t.cover_scan_version<?)) AS pending "
          "FROM tracks t WHERE t.source_id=? AND (t.status='present' OR (t.status='remote' AND t.in_library=1))",
          variables: [
            Variable(cloudTagsVersion),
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
    Set<String>? keys,
  }) {
    final s = _session(uid);
    final epoch = s.epoch;
    bool stopped() => _disposed || s.blocked || epoch != s.epoch;
    s.queuedStarts++;
    return s.queue.run(() async {
      final cancel = CancelToken();
      try {
        if (stopped()) return;
        final CloudAccount account;
        if (background) {
          final found = await accounts.find(uid);
          if (found == null ||
              found.source.deletedAt != null ||
              found.source.kind != SourceKind.webdav) {
            return;
          }
          account = found;
        } else {
          account = await _webdav(uid);
        }
        if (stopped()) return;
        if (s.retryAt?.isAfter(_now()) == true) {
          if (full) s.pendingFull = true;
          return;
        }
        s.running = cancel;
        final src = account.source;
        final roots = LibraryFolders(
          (await liveRemoteLibraryFolders(db, src.id)).map((r) => r.folderKey),
        );
        if (stopped()) return;
        if (roots.keys.isEmpty && (await _counts(src.id)).pending == 0) {
          _set(uid, const CloudSyncStatus(SyncPhase.noLibraryFolders));
          return;
        }
        var net = network();
        if (!net.allowed(allowMetered: allowMetered)) {
          final pending = (await _counts(src.id)).pending;
          if (stopped()) return;
          // Wi-Fi may have arrived before this session was marked waiting.
          net = network();
          if (!net.allowed(allowMetered: allowMetered)) {
            if (full) s.pendingFull = true;
            _set(
              uid,
              CloudSyncStatus(SyncPhase.waitingUnmetered, pending: pending),
            );
            return;
          }
        }
        final provider = factory(
          src.kind,
          cloudAddressOf(src, account.mount),
          src.account!,
          storedAuth: cloudAuth(src.configJson),
        );
        final runner = enrich(provider);
        if (!enrichOnly && roots.keys.isNotEmpty) {
          _set(uid, const CloudSyncStatus(SyncPhase.checking));
          final due = needsFullScan(
            readCursor(account.mount.scanCursor, roots),
            roots.keys,
            _now(),
            interval(),
          );
          await ListingRunner(
            db,
            provider as RemoteScanProvider,
            readRules: runner.readRules,
            runLibraryPasses: runner.runLibraryPasses,
          ).run(
            uid,
            cancel,
            full: full || due || s.pendingFull,
            keys: s.pendingFull ? null : keys,
            progress: (listed, written) {
              if (stopped() || cancel.isCancelled) return;
              _set(
                uid,
                CloudSyncStatus(
                  SyncPhase.listing,
                  listed: listed,
                  written: written,
                ),
              );
            },
          );
          if (!stopped()) s.pendingFull = false;
        }
        if (stopped()) return;
        final before = await _counts(src.id);
        if (stopped()) return;
        if (s.paused) {
          _set(
            uid,
            CloudSyncStatus(SyncPhase.enrichPaused, pending: before.pending),
          );
          return;
        }
        if (before.pending > 0) {
          void progress(int done) {
            if (stopped() || s.paused || cancel.isCancelled) return;
            _set(
              uid,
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
          _set(
            uid,
            CloudSyncStatus(
              SyncPhase.idle,
              count: counts.count,
              pending: counts.pending,
              lastSyncAt: latest.mount.lastScanAt,
            ),
          );
        }
      } on SourceError catch (error) {
        if (!stopped() && !(s.paused && cancel.isCancelled)) {
          reportError(uid, error);
        }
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
        if (identical(s.running, cancel)) s.running = null;
        s.queuedStarts--;
      }
    });
  }

  void resumeWaiting() {
    if (_disposed) return;
    for (final entry in _sessions.entries) {
      final session = entry.value;
      if (!session.busy && session.status.phase == SyncPhase.waitingUnmetered) {
        unawaited(_start(entry.key, background: true));
      }
    }
  }

  Future<void> scheduled() {
    if (_disposed) return Future.value();
    return _schedule.run(() async {
      if (_disposed) return;
      _scheduling = true;
      try {
        final List<CloudAccountView> rows;
        try {
          rows = await accounts.watch().first;
        } catch (error) {
          if (!_disposed) {
            _log.warning(
              'cloud sync account watch failed (${error.runtimeType})',
            );
          }
          return;
        }
        for (final row in rows) {
          if (_disposed) return;
          if (row.kind == SourceKind.webdav && !_session(row.uid).busy) {
            unawaited(_start(row.uid, background: true));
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
