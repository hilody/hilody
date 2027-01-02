import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../foundation/async/isolate_runner.dart';
import '../../database/tables.dart';
import '../domain/facts/package_changes.dart';
import '../domain/facts/package_facts.dart';
import '../domain/install/held_package.dart';
import 'plugin_store_providers.dart';

final _log = Logger('plugin_facts');

/// Reads packages off the UI isolate; tests run it inline.
final pluginFactsRunnerProvider = Provider<IsolateRunner>(
  (ref) => runInIsolate,
);

/// The facts of one package as the screens show them.
class PackageFactsView {
  const PackageFactsView({
    required this.facts,
    required this.sha256,
    this.changes,
    this.package,
    this.installed,
  });

  final PackageFacts facts;

  /// Hash of the package zip; null for a plugin whose row stored none.
  final String? sha256;

  /// Against the installed package; null when there is none or it cannot be
  /// read.
  final PackageChanges? changes;

  /// The texts [facts] were read from.
  final PackageTexts? package;

  /// The texts of the installed package [changes] compares with.
  final PackageTexts? installed;
}

/// The facts of a package the user is about to install, compared with the
/// installed one on an update. Null when they cannot be read.
final heldFactsProvider = FutureProvider.autoDispose
    .family<PackageFactsView?, HeldPackage>((ref, held) async {
      final run = ref.watch(pluginFactsRunnerProvider);
      final package = held.package;
      PackageTexts? installed;
      if (held.review is UpdateReview) {
        try {
          final row = await ref
              .read(pluginRowsProvider)
              .liveById(held.installId);
          // The screen was closed: nobody waits for the answer.
          if (!ref.mounted) return null;
          if (row != null) installed = await _installedTexts(ref, row);
        } on Object catch (error) {
          _log.warning('Reading the old package failed: ${error.runtimeType}');
        }
      }
      if (!ref.mounted) return null;
      return _view(
        run,
        (manifestText: package.manifestText, scripts: package.scripts),
        package.sha256,
        installed: installed,
      );
    });

/// The facts of an installed plugin, read again after each update. Null when
/// it is not installed or its package cannot be read.
final installedFactsProvider = FutureProvider.autoDispose
    .family<PackageFactsView?, PluginRow>((ref, row) async {
      try {
        final run = ref.watch(pluginFactsRunnerProvider);
        final texts = await _installedTexts(ref, row);
        return await _view(run, texts, row.packageSha256);
      } on Object catch (error) {
        _log.warning('Reading a package failed: ${error.runtimeType}');
        return null;
      }
    });

Future<PackageTexts> _installedTexts(Ref ref, PluginRow row) async {
  final stored = await ref.read(pluginFilesProvider).readPackage(row);
  return (manifestText: stored.manifestText, scripts: stored.scripts);
}

Future<PackageFactsView?> _view(
  IsolateRunner run,
  PackageTexts package,
  String? sha256, {
  PackageTexts? installed,
}) async {
  try {
    final (facts, changes) = await _read(run, package, installed);
    return PackageFactsView(
      facts: facts,
      sha256: sha256,
      changes: changes,
      package: package,
      installed: installed,
    );
  } on Object catch (error) {
    _log.warning('Reading the facts failed: ${error.runtimeType}');
    return null;
  }
}

// On its own, so the isolate gets the texts and nothing else.
Future<(PackageFacts, PackageChanges?)> _read(
  IsolateRunner run,
  PackageTexts package,
  PackageTexts? installed,
) => run(() {
  final facts = _factsOf(package);
  return (
    facts,
    installed == null
        ? null
        : packageChanges(
            installed: installed,
            installedFacts: _factsOf(installed),
            candidate: package,
            candidateFacts: facts,
          ),
  );
});

PackageFacts _factsOf(PackageTexts texts) =>
    packageFacts(manifestText: texts.manifestText, scripts: texts.scripts);
