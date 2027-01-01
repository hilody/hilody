import 'package:logging/logging.dart';

import '../repos/catalog_cache.dart';
import '../../domain/install/install_result.dart';
import '../../domain/package/plugin_kind.dart';
import '../store/plugin_row_types.dart';
import '../store/plugin_repo_rows.dart';
import '../store/plugin_rows.dart';
import 'plugin_activity.dart';
import 'streaming_gate.dart';
import 'update_candidates.dart';
import 'updater.dart';

final _log = Logger('plugin_update');

/// Updates every eligible plugin, one after the other. A failure is recorded
/// and the run goes on. Progress is in [PluginActivity] (`updateAll`).
class PluginUpdateAll {
  PluginUpdateAll({
    required this._rows,
    required this._repoRows,
    required this._catalogs,
    required this._updater,
    required this._activity,
    required this._gate,
  });

  final PluginRows _rows;
  final PluginRepoRows _repoRows;
  final CatalogCache _catalogs;
  final PluginUpdater _updater;
  final PluginActivity _activity;
  final StreamingGate _gate;

  Future<UpdateAllState>? _run;

  /// Runs the update, or joins the run that is going. [onStart] and [onDone]
  /// follow each plugin of the run this call starts. Never throws.
  Future<UpdateAllState> run({
    void Function(String installId)? onStart,
    void Function(String installId, InstallResult result)? onDone,
  }) => _run ??= _runAll(onStart, onDone).whenComplete(() {
    _run = null;
  });

  /// An AI plugin whose new version no longer says so: the user updates that
  /// one by hand.
  bool _dropsAiMark(PluginUpdate update) {
    final kind = update.row.pluginKind;
    return (kind == PluginKind.aiTranslate || kind == PluginKind.aiChat) &&
        !update.entry.usesAi;
  }

  Future<UpdateAllState> _runAll(
    void Function(String installId)? onStart,
    void Function(String installId, InstallResult result)? onDone,
  ) async {
    var state = const UpdateAllState(running: true);
    var stopped = false;
    try {
      final updates = findUpdates(
        live: await _rows.live(),
        repos: await _repoRows.all(),
        catalogs: _catalogs,
        lockedIds: await _gate.lockedIds(),
      )..removeWhere((u) => u.kindRefused || _dropsAiMark(u));
      state = UpdateAllState(running: true, total: updates.length);
      _activity.setUpdateAll(state);
      for (final update in updates) {
        final id = update.row.installId;
        onStart?.call(id);
        final result = await _updater.update(id);
        onDone?.call(id, result);
        state = UpdateAllState(
          running: true,
          done: state.done + 1,
          total: state.total,
          outcomes: [
            ...state.outcomes,
            UpdateOutcome(id, update.row.name, result),
          ],
        );
        _activity.setUpdateAll(state);
      }
    } on Object catch (error) {
      stopped = true;
      _log.warning('Update all stopped: ${error.runtimeType}');
    }
    state = UpdateAllState(
      done: state.done,
      total: state.total,
      outcomes: state.outcomes,
      stopped: stopped,
    );
    _activity.setUpdateAll(state);
    return state;
  }
}
