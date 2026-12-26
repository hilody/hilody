import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../foundation/result.dart';
import '../../platform/domain/document_picker.dart';
import '../data/install/held_packages.dart';
import '../data/install/plugin_actions.dart';
import '../data/install/plugin_activity.dart';
import '../data/install/remover.dart';
import '../data/store/plugin_row_types.dart' show PluginOrigin, PluginRowView;
import '../domain/install/held_package.dart';
import '../domain/install/install_result.dart';
import '../domain/install/prepare_result.dart';
import '../../foundation/async/cancel_token.dart';
import '../domain/package/plugin_kind.dart';
import 'plugin_actions_provider.dart';
import 'plugin_services_provider.dart';
import 'plugin_store_providers.dart';
import 'store_items_provider.dart';
import 'updates_provider.dart';

// The screens read these data-layer result types through this file, so they
// never import `plugins/data` themselves.
export '../data/install/plugin_activity.dart'
    show UpdateAllState, UpdateOutcome;
export '../data/install/remover.dart' show RemoveResult;

final _log = Logger('plugin_install_ops');

/// What the remove dialog says about a plugin.
class RemovePreview {
  const RemovePreview({
    required this.installId,
    required this.name,
    required this.author,
    required this.version,
    required this.kind,
    this.fromRepository = false,
  });

  final String installId;
  final String name;

  /// Empty when the plugin names no author.
  final String author;
  final int version;

  /// Null for a kind this app does not know.
  final PluginKind? kind;

  /// Installed from a repository: installing it again gives the same id, so
  /// the songs of a music source play again. False for a file or a link.
  final bool fromRepository;
}

/// How an in-place update ended; [version] is the new version after a write.
class UpdateRun {
  const UpdateRun(this.result, {this.version});

  final InstallResult result;
  final int? version;
}

/// What the install, update and remove screens do to packages and plugins.
/// Screens read this interface only; tests replace it. No method throws.
abstract interface class InstallOps {
  /// Prepares the repository entry that is not installed yet (id of the row).
  PrepareOperation prepareInstall(String installId);

  /// Prepares the newer version of an installed repository plugin.
  PrepareOperation prepareUpdate(String installId);
  PrepareOperation prepareFile(PickedDocument doc);
  PrepareOperation prepareLink(String link);

  /// Refreshes the repository of a package that did not match its catalog
  /// entry, then prepares the entry again.
  PrepareOperation prepareAfterRefresh(HeldPackage held);

  /// Drops the held package under [token] (every exit of the screen).
  void discard(String token);

  /// Whether the Free music-source limit stops [held] from being written.
  Future<bool> streamingBlocked(HeldPackage held);

  /// Writes the package held under [token].
  Future<InstallResult> install(String token);

  /// Updates [installId] in place; a package that adds hosts is not written.
  Future<UpdateRun> update(String installId);

  /// Updates every plugin without new hosts, one after the other; [onStart]
  /// and [onDone] follow each one.
  Future<UpdateAllState> updateAll({
    void Function(String installId)? onStart,
    void Function(String installId, InstallResult result)? onDone,
  });

  /// Brings the package folder of [installId] back from its own origin (a
  /// repository or link). The same version is written again only when its
  /// hash equals the stored one; a newer one is an update, which waits for
  /// the user when it adds hosts. A package held for review is dropped here:
  /// the update screen prepares it again.
  Future<InstallResult> repair(String installId);

  /// Read fresh when the remove dialog opens; null when not installed.
  Future<RemovePreview?> removePreview(String installId);
  Future<RemoveResult> remove(String installId);
}

class _ServiceInstallOps implements InstallOps {
  _ServiceInstallOps(this._ref);

  final Ref _ref;

  PluginActions get _actions => _ref.read(pluginActionsProvider);
  HeldPackages get _held => _ref.read(pluginServicesProvider).held;

  @override
  PrepareOperation prepareInstall(String installId) {
    final items = _ref.read(storeItemsProvider).value ?? const <StoreItem>[];
    final item = items.where((i) => i.installId == installId).firstOrNull;
    if (item == null) return _failed(const EntryGone());
    return _held.prepareFromRepo(item.repo.id, item.entry.slug);
  }

  @override
  PrepareOperation prepareUpdate(String installId) {
    // A link plugin has no catalog entry: its link is the update.
    final row = _ref
        .read(installedPluginsProvider)
        .value
        ?.where((r) => r.installId == installId)
        .firstOrNull;
    if (row != null && row.originKind == PluginOrigin.link) {
      return _only(installId, _held.prepareFromLink(row.originLabel ?? ''));
    }
    final updates = _ref.read(updatesProvider).value;
    final all = [...?updates?.silent, ...?updates?.needsReview];
    final found = all.where((u) => u.row.installId == installId).firstOrNull;
    if (found == null) return _failed(const EntryGone());
    return _held.prepareFromRepo(found.repo.id, found.entry.slug);
  }

  @override
  PrepareOperation prepareFile(PickedDocument doc) =>
      _held.prepareFromFile(doc);

  @override
  PrepareOperation prepareLink(String link) => _held.prepareFromLink(link);

  @override
  PrepareOperation prepareAfterRefresh(HeldPackage held) =>
      _held.refreshAndRetry(held);

  @override
  void discard(String token) => _held.discard(token);

  @override
  Future<bool> streamingBlocked(HeldPackage held) async {
    if (held.package.manifest.kind != PluginKind.streaming) return false;
    if (held.review is! InstallReview) return false;
    return !await _actions.gate.streamingInstallAllowed(held.installId);
  }

  @override
  Future<InstallResult> install(String token) =>
      _actions.installer.install(token);

  @override
  Future<UpdateRun> update(String installId) async {
    final result = await _actions.updater.update(
      installId,
      keepForReview: false,
    );
    if (result is! Installed) return UpdateRun(result);
    try {
      final row = await _ref.read(pluginRowsProvider).liveById(installId);
      return UpdateRun(result, version: row?.version);
    } on Object catch (error) {
      // The new version is written; only its number is unknown.
      _log.warning('Reading the updated version failed: ${error.runtimeType}');
      return UpdateRun(result);
    }
  }

  @override
  Future<UpdateAllState> updateAll({
    void Function(String installId)? onStart,
    void Function(String installId, InstallResult result)? onDone,
  }) => _actions.updateAll.run(onStart: onStart, onDone: onDone);

  @override
  Future<InstallResult> repair(String installId) async {
    final result = await _actions.repairer.repair(installId);
    if (result is InstallNeedsReview) _held.discard(result.held.token);
    return result;
  }

  @override
  Future<RemovePreview?> removePreview(String installId) async {
    final summary = await _actions.remover.removeSummary(installId);
    if (summary == null) return null;
    final row = await _ref.read(pluginRowsProvider).liveById(installId);
    if (row == null) return null;
    return RemovePreview(
      installId: installId,
      name: row.name,
      author: row.author ?? '',
      version: row.version,
      kind: summary.kind,
      fromRepository: row.origin == PluginOrigin.repo.wire,
    );
  }

  @override
  Future<RemoveResult> remove(String installId) =>
      _actions.remover.remove(installId);

  /// [op], refused when the package is not [installId] any more.
  PrepareOperation _only(String installId, PrepareOperation op) {
    final token = CancelToken()..listen(op.cancel);
    return PrepareOperation(
      token,
      op.progress,
      op.result.then((result) {
        if (result case Ok(:final value) when value.installId != installId) {
          _held.discard(value.token);
          return const Err(EntryGone());
        }
        return result;
      }),
    );
  }

  PrepareOperation _failed(PrepareFailure failure) => PrepareOperation(
    CancelToken(),
    const Stream.empty(),
    Future.value(Err(failure)),
  );
}

final installOpsProvider = Provider<InstallOps>(_ServiceInstallOps.new);
