import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../database/tables.dart';
import '../../foundation/result.dart';
import '../../platform/state/document_picker_provider.dart';
import '../../plugins/data/install/package_sources.dart';
import '../../plugins/domain/install/prepare_result.dart';
import '../../plugins/domain/net/fetch_failure.dart';
import '../../plugins/domain/net/net_policy.dart';
import '../../plugins/domain/skills/catalog_skill_entry.dart';
import '../../plugins/state/plugin_services_provider.dart';
import '../../plugins/state/plugin_store_providers.dart';
import '../domain/skills/store_skill.dart';
import 'store_skill_providers.dart';

final _log = Logger('ai.skills');

sealed class StoreSkillResult {
  const StoreSkillResult();
}

/// [version] is now installed.
class StoreSkillDone extends StoreSkillResult {
  const StoreSkillDone(this.version);

  final int version;
}

/// Nothing was written: the user has to see [pack] first.
class StoreSkillNeedsReview extends StoreSkillResult {
  const StoreSkillNeedsReview({
    required this.pack,
    required this.fromVersion,
    required this.changes,
  });

  final StoreSkillPack pack;
  final int fromVersion;
  final StoreSkillChanges changes;
}

class StoreSkillFailed extends StoreSkillResult {
  const StoreSkillFailed(this.problem);

  final StoreSkillProblem problem;
}

typedef _Listed = (PluginRepoRow, CatalogSkillEntry);

/// Installs, updates and removes repository skills. The state is the install
/// ids being written.
class StoreSkillOps extends Notifier<Set<String>> {
  final _running = <String, int>{};
  final _updates = <String, Future<StoreSkillResult>>{};
  final _installs = <String, Future<StoreSkillResult>>{};

  @override
  Set<String> build() => const {};

  /// Downloads and checks the file of a listed skill, for the user to read.
  Future<Result<StoreSkillPack, StoreSkillProblem>> load(
    String installId,
  ) async {
    try {
      var listed = await _find(installId);
      if (listed == null) return const Err(StoreSkillProblem.gone);
      final first = await _download(listed);
      if (first case Err(:final error)
          when error == StoreSkillProblem.changed ||
              error == StoreSkillProblem.notFound) {
        // The stored catalog may be hours old and the path fixed: the file may
        // have changed or moved since.
        final refreshed = await ref
            .read(pluginServicesProvider)
            .refresher
            .refresh(listed.$1.id);
        if (refreshed == null) return const Err(StoreSkillProblem.gone);
        if (refreshed.error != null) return first;
        listed = await _find(installId);
        if (listed == null) return const Err(StoreSkillProblem.gone);
        return await _download(listed);
      }
      return first;
    } on Object catch (error) {
      _log.warning('Reading a repository skill failed: ${error.runtimeType}');
      return const Err(StoreSkillProblem.storage);
    }
  }

  /// Stores [pack] as read; an installed skill is left as it is.
  Future<StoreSkillResult> install(StoreSkillPack pack) {
    final installId = storeSkillInstallId(pack.repoUrl, pack.entry.id);
    return _shared(_installs, installId, () async {
      final rows = ref.read(storeSkillRowsProvider);
      if (await rows.insert(pack)) return StoreSkillDone(pack.entry.version);
      final installed = await rows.byId(installId);
      return installed == null
          ? const StoreSkillFailed(StoreSkillProblem.storage)
          : StoreSkillDone(installed.version);
    });
  }

  Future<StoreSkillResult> update(String installId) =>
      _shared(_updates, installId, () => _update(installId));

  /// Stores exactly what the user saw.
  Future<StoreSkillResult> applyReviewed(StoreSkillNeedsReview review) => _busy(
    storeSkillInstallId(review.pack.repoUrl, review.pack.entry.id),
    () => _write(review.pack, review.fromVersion),
  );

  /// Updates every skill with a newer version, one at a time. Throws when the
  /// list cannot be read: that is not "nothing to update".
  Future<List<(String installId, StoreSkillResult)>> updateAll() async {
    final ids = <String>[];
    for (final installed in await ref.read(storeSkillRowsProvider).all()) {
      final listed = await _find(installed.skill.id);
      if (listed != null && listed.$2.version > installed.version) {
        ids.add(installed.skill.id);
      }
    }
    return [for (final id in ids) (id, await update(id))];
  }

  Future<bool> remove(String installId) =>
      _flag(() => ref.read(storeSkillRowsProvider).delete(installId));

  Future<bool> setShowInSlash(String installId, {required bool show}) => _flag(
    () => ref.read(storeSkillRowsProvider).setShowInSlash(installId, show),
  );

  Future<StoreSkillResult> _update(String installId) async {
    final rows = ref.read(storeSkillRowsProvider);
    var installed = await rows.byId(installId);
    final listed = await _find(installId);
    if (installed == null || listed == null) {
      return const StoreSkillFailed(StoreSkillProblem.gone);
    }
    if (listed.$2.version <= installed.version) {
      return const StoreSkillFailed(StoreSkillProblem.alreadyNewest);
    }
    final StoreSkillPack pack;
    switch (await load(installId)) {
      case Ok(:final value):
        pack = value;
      case Err(:final error):
        return StoreSkillFailed(error);
    }
    // Both may have changed while the file was on its way.
    installed = await rows.byId(installId);
    if (installed == null) {
      return const StoreSkillFailed(StoreSkillProblem.gone);
    }
    if (pack.entry.version <= installed.version) {
      return const StoreSkillFailed(StoreSkillProblem.alreadyNewest);
    }
    final changes = skillChanges(installed.skill, pack);
    if (skillNeedsReview(
      changes,
      installed.skill,
      pack,
      changesData: ref.read(skillToolChangesDataProvider),
    )) {
      return StoreSkillNeedsReview(
        pack: pack,
        fromVersion: installed.version,
        changes: changes,
      );
    }
    return _write(pack, installed.version);
  }

  Future<StoreSkillResult> _write(StoreSkillPack pack, int fromVersion) async =>
      await ref
          .read(storeSkillRowsProvider)
          .update(pack, fromVersion: fromVersion)
      ? StoreSkillDone(pack.entry.version)
      : const StoreSkillFailed(StoreSkillProblem.gone);

  Future<_Listed?> _find(String installId) async {
    final catalogs = ref.read(pluginServicesProvider).catalogs;
    for (final repo in await ref.read(pluginRepoRowsProvider).all()) {
      for (final entry
          in catalogs.catalogOf(repo)?.skills ?? const <CatalogSkillEntry>[]) {
        if (storeSkillInstallId(repo.url, entry.id) == installId) {
          return (repo, entry);
        }
      }
    }
    return null;
  }

  Future<Result<StoreSkillPack, StoreSkillProblem>> _download(
    _Listed listed,
  ) async {
    final (repo, entry) = listed;
    final sources = PackageSources(
      fetcher: ref.read(pluginFetcherProvider),
      guard: ref.read(pluginServicesProvider).guard,
      picker: ref.read(documentPickerProvider),
    );
    return switch (await sources.fromRepo(
      repo,
      entry.path,
      entry.size,
      policy: NetPolicy.skill,
    )) {
      Ok(:final value) => readStoreSkill(value, entry, repo.url),
      Err(:final error) => Err(_problem(error)),
    };
  }

  static StoreSkillProblem _problem(PrepareFailure failure) =>
      switch (failure) {
        PrepareCancelled() => StoreSkillProblem.network,
        DownloadFailed(:final failure) => switch (failure.kind) {
          // reuse-ok: run-fault: a file download, not a plugin run
          FetchFailureKind.network ||
          // reuse-ok: run-fault: a file download, not a plugin run
          FetchFailureKind.timeout ||
          // reuse-ok: run-fault: a file download, not a plugin run
          FetchFailureKind.cancelled => StoreSkillProblem.network,
          // reuse-ok: run-fault: a file download, not a plugin run
          FetchFailureKind.tooLarge => StoreSkillProblem.changed,
          // reuse-ok: run-fault: a file download, not a plugin run
          FetchFailureKind.blockedAddress ||
          // reuse-ok: run-fault: a file download, not a plugin run
          FetchFailureKind.invalidUrl => StoreSkillProblem.refused,
          // reuse-ok: run-fault: a file download, not a plugin run
          FetchFailureKind.badStatus => switch (failure.status ?? 0) {
            429 || >= 500 => StoreSkillProblem.network,
            404 || 410 => StoreSkillProblem.notFound,
            _ => StoreSkillProblem.refused,
          },
        },
        _ => StoreSkillProblem.storage,
      };

  /// A second call of the same kind for the same skill gets the running one.
  Future<StoreSkillResult> _shared(
    Map<String, Future<StoreSkillResult>> runs,
    String installId,
    Future<StoreSkillResult> Function() job,
  ) => runs[installId] ??= _busy(installId, job).whenComplete(() {
    runs.remove(installId);
  });

  /// Runs [job] with [installId] in the state. Never throws.
  Future<StoreSkillResult> _busy(
    String installId,
    Future<StoreSkillResult> Function() job,
  ) async {
    _count(installId, 1);
    try {
      return await job();
    } on Object catch (error) {
      _log.warning('Writing a repository skill failed: ${error.runtimeType}');
      return const StoreSkillFailed(StoreSkillProblem.storage);
    } finally {
      _count(installId, -1);
    }
  }

  void _count(String installId, int by) {
    final left = (_running[installId] ?? 0) + by;
    if (left == 0) {
      _running.remove(installId);
    } else {
      _running[installId] = left;
    }
    if (ref.mounted) state = Set.unmodifiable(_running.keys);
  }

  Future<bool> _flag(Future<bool> Function() write) async {
    try {
      return await write();
    } on Object catch (error) {
      _log.warning('Writing a repository skill failed: ${error.runtimeType}');
      return false;
    }
  }
}

final storeSkillOpsProvider = NotifierProvider<StoreSkillOps, Set<String>>(
  StoreSkillOps.new,
);

/// The file of a listed skill that is not installed, for its page.
final storeSkillPackProvider = FutureProvider.autoDispose
    .family<Result<StoreSkillPack, StoreSkillProblem>, String>(
      (ref, installId) =>
          ref.read(storeSkillOpsProvider.notifier).load(installId),
      retry: (_, _) => null,
    );
