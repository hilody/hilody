import 'package:logging/logging.dart';

import '../../../database/tables.dart';
import '../../domain/install/held_package.dart';
import '../../domain/install/install_result.dart';
import '../../domain/install/install_rules.dart';
import '../run/run_gate.dart';
import '../store/plugin_row_types.dart';
import '../store/plugin_rows.dart';
import 'held_packages.dart';
import 'held_source_mapping.dart';
import 'package_writer.dart';
import 'plugin_activity.dart';
import 'streaming_gate.dart';
import 'write_queue.dart';

final _log = Logger('plugin_install');

/// How an install is allowed to go; the plain screen path uses the defaults.
class InstallOptions {
  const InstallOptions({
    this.updateOnly = false,
    this.allowRepair = false,
    this.expectId,
  });

  /// Update, repair and restore: only a plugin that is installed is written,
  /// so one removed while its package downloaded stays removed.
  final bool updateOnly;

  /// The same version and zip hash may be written again.
  final bool allowRepair;

  /// The package must be for this install id (a repair picks one plugin).
  final String? expectId;
}

/// Installs and updates the held package: every rule is checked inside the
/// queue job, against the row as it is then, so what the user reviewed and
/// what gets written cannot drift apart.
class PluginInstaller {
  PluginInstaller({
    required this._queue,
    required this._rows,
    required this._held,
    required this._writer,
    required this._gate,
    required this._activity,
    required this._runGate,
  });

  final PluginWriteQueue _queue;
  final PluginRows _rows;
  final HeldPackages _held;
  final PackageWriter _writer;
  final StreamingGate _gate;
  final PluginActivity _activity;
  final RunGate _runGate;

  /// Installs the package held under [token]. A token is taken once: a second
  /// call for it is refused. Never throws.
  Future<InstallResult> install(
    String token, {
    InstallOptions options = const InstallOptions(),
  }) async {
    final peeked = _held.peek(token);
    if (peeked == null) {
      return const InstallRefused(InstallFailure.tokenExpired);
    }
    if (options.expectId != null && peeked.installId != options.expectId) {
      return const InstallRefused(InstallFailure.wrongPlugin);
    }
    if (options.updateOnly && peeked.review is InstallReview) {
      return const InstallRefused(InstallFailure.pluginGone);
    }
    final held = _held.take(token);
    if (held == null) return const InstallRefused(InstallFailure.tokenExpired);
    // No shared key: two packages for one plugin run one after the other, and
    // the second is judged against the row the first left.
    return _activity.track(
      held.installId,
      // The lease is outside the queue job: a slow run never holds the queue,
      // and runs of this plugin wait (or are cancelled) while the package
      // switches.
      () => _runGate.exclusive(
        held.installId,
        () => _queue.run<InstallResult>(
          () => _install(held, options),
          onError: (error, _) {
            _log.warning('Install failed: ${error.runtimeType}');
            return const InstallRefused(InstallFailure.unexpected);
          },
        ),
      ),
    );
  }

  Future<InstallResult> _install(HeldPackage held, InstallOptions o) async {
    if (held.review is ProblemsReview) {
      return InstallRefused(failureOfProblems(held.review as ProblemsReview));
    }
    final row = await _rows.byId(held.installId);
    final live = row != null && row.isLive ? row : null;
    final current = live == null ? null : snapshotOfRow(live);
    final seen = held.snapshot;
    if (seen == null ? current != null : !seen.sameAs(current)) {
      return const InstallRefused(InstallFailure.reviewStale);
    }
    final decision = decideInstall(
      source: held.source,
      package: held.package,
      installed: live == null ? null : _installedOf(live),
      allowRepair: o.allowRepair,
    );
    final mode = decision.mode;
    if (mode == null) return InstallRefused(decision.failure!);
    // Dropping `stream` would leave the saved songs of a playing source dead.
    // A row whose manifest cannot be read can still be replaced.
    if (live != null &&
        (_rows.manifestOf(live)?.scripts.containsKey('stream') ?? false) &&
        !held.package.manifest.playsMusic) {
      return const InstallRefused(InstallFailure.kindChange);
    }
    // An update that adds `stream` passes the gate like a new install.
    if (held.package.manifest.playsMusic &&
        !await _gate.streamingInstallAllowed(held.installId)) {
      return const InstallRefused(InstallFailure.proRequired);
    }
    final result = await _writer.write(
      installId: held.installId,
      package: held.package,
      source: pluginSourceOf(held.source),
      mode: mode,
    );
    if (result is Installed) _activity.clearFor(held.installId);
    return result;
  }

  InstalledPlugin _installedOf(PluginRow row) => InstalledPlugin(
    version: row.version,
    kind: row.pluginKind,
    packageSha256: row.packageSha256,
    source: heldSourceOf(row.source),
  );
}
