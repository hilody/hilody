import 'package:logging/logging.dart';

import '../../../database/tables.dart';
import '../../domain/install/install_result.dart';
import '../../domain/skins/skin_install_result.dart';
import '../../domain/skins/skin_install_rules.dart';
import '../install/write_queue.dart';
import 'skin_activity.dart';
import 'skin_held_packages.dart';
import 'skin_rows.dart';
import 'skin_writer.dart';

final _log = Logger('skin_install');

/// Options governing a [SkinInstaller.install] call.
class SkinInstallOptions {
  const SkinInstallOptions({
    this.silentOnly = false,
    this.allowRepair = false,
    this.expectId,
  });

  /// True for update, update-all, repair, and restore: refuses if the skin is
  /// no longer installed (removal during download never turns into a fresh
  /// install; audit 10-04).
  final bool silentOnly;

  /// True for repair / restore: allows rewriting the same version when the zip
  /// SHA-256 matches the installed row.
  final bool allowRepair;

  /// When set, the held package must target this exact install id.
  final String? expectId;
}

/// Installs, updates, or repairs a held skin package on the serial write queue.
///
/// Skins never count toward the Free streaming limit (D4).
///
/// Concurrency guarantees (addressing audit 10-04 and 10-14):
/// - A second concurrent call with the same [token] while the first is queued
///   or running shares the first call's future; once completed, the token is
///   spent and later calls return [InstallFailure.tokenExpired].
/// - Distinct tokens for the same skin run sequentially on the write queue and
///   each is judged against the row the previous job left.
/// - Every pre-queue refusal discards the token so unconsumed entries never
///   linger in the 2-slot token store.
class SkinInstaller {
  SkinInstaller({
    required this._queue,
    required this._rows,
    required this._held,
    required this._writer,
    required this._activity,
  });

  final PluginWriteQueue _queue;
  final SkinRows _rows;
  final SkinHeldPackages _held;
  final SkinWriter _writer;
  final SkinActivity _activity;

  final _inFlightByToken = <String, Future<SkinInstallResult>>{};

  /// Installs the skin held under [token]. Never throws.
  Future<SkinInstallResult> install(
    String token, {
    SkinInstallOptions options = const SkinInstallOptions(),
  }) {
    final running = _inFlightByToken[token];
    if (running != null) return running;

    final peeked = _held.peek(token);
    if (peeked == null) {
      return Future.value(
        const SkinInstallRefused(InstallFailure.tokenExpired),
      );
    }
    if (options.expectId != null && peeked.installId != options.expectId) {
      _held.discard(token);
      return Future.value(const SkinInstallRefused(InstallFailure.wrongPlugin));
    }
    if (options.silentOnly && peeked.snapshot == null) {
      // Removed during download: never turn an update/repair into a fresh
      // install, and always discard the unconsumed token (audit 10-04).
      _held.discard(token);
      return Future.value(const SkinInstallRefused(InstallFailure.pluginGone));
    }
    final held = _held.take(token);
    if (held == null) {
      return Future.value(
        const SkinInstallRefused(InstallFailure.tokenExpired),
      );
    }

    final future = _activity
        .track(
          held.installId,
          () => _queue.run<SkinInstallResult>(
            () => _install(held, options),
            key: 'skin-install:${held.token}',
            onError: (error, _) {
              _log.warning('Skin install failed: ${error.runtimeType}');
              return const SkinInstallRefused(InstallFailure.unexpected);
            },
          ),
        )
        .whenComplete(() {
          _inFlightByToken.remove(token);
        });
    _inFlightByToken[token] = future;
    return future;
  }

  Future<SkinInstallResult> _install(
    HeldSkinPackage held,
    SkinInstallOptions options,
  ) => _writer.withLock(() async {
    if (held.hasProblems) {
      return refusalOfSkinProblems(held.problems);
    }
    final row = await _rows.byId(held.installId);
    final live = row != null && row.isLive ? row : null;
    if (options.silentOnly && live == null) {
      return const SkinInstallRefused(InstallFailure.pluginGone);
    }
    final current = live?.installSnapshot;
    final seen = held.snapshot;
    if (seen == null ? current != null : !seen.sameAs(current)) {
      return const SkinInstallRefused(InstallFailure.reviewStale);
    }
    final decision = decideSkinInstall(
      source: held.source,
      package: held.package,
      installed: live == null ? null : _installedOf(live),
      allowRepair: options.allowRepair,
    );
    final mode = decision.mode;
    if (mode == null) return SkinInstallRefused(decision.failure!);

    final result = await _writer.write(
      installId: held.installId,
      package: held.package,
      source: _sourceOf(held.source),
      mode: mode,
    );
    if (result is SkinInstalled) _activity.clearFor(held.installId);
    return result;
  });

  InstalledSkinInfo _installedOf(SkinRow row) => InstalledSkinInfo(
    version: row.version,
    packageSha256: row.packageSha256,
    source: row.heldSource,
    parts: row.skinParts,
  );

  SkinSource _sourceOf(SkinHeldSource source) => switch (source) {
    RepoSkinSource(:final repoUrl) => SkinSource.repo(repoUrl: repoUrl),
    FileSkinSource() => const SkinSource.file(),
  };
}
