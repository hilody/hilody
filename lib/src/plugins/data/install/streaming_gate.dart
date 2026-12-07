import '../../domain/install/free_rule.dart' as rule;
import '../../domain/package/plugin_kind.dart';
import '../store/plugin_files.dart';
import '../store/plugin_row_types.dart';
import '../store/plugin_rows.dart';
import 'plugin_activity.dart';
import 'sweep_and_restore.dart';

/// The Free one-music-source rule applied to the installed plugins.
/// [unlocked] answers whether the Pro feature `plugins.multi-streaming` is
/// granted; it is called at every check.
class StreamingGate {
  StreamingGate({
    required this._rows,
    required this._files,
    required this._unlocked,
    this._preferred = _noPreference,
    this._activity,
  });

  static String? _noPreference() => null;

  final PluginRows _rows;
  final PluginFiles _files;
  final bool Function() _unlocked;

  /// The streaming plugin used last (see `streamingSlotHolder`); read at every
  /// check.
  final String? Function() _preferred;

  /// Told what each check found on disk, so the screens' missing folders
  /// follow what the player's gate saw (see
  /// [PluginActivity.adoptFolderState]). The answer of a check never depends
  /// on it.
  final PluginActivity? _activity;

  /// The streaming plugins that do not hold the slot (none with Pro).
  Future<Set<String>> lockedIds() async {
    if (_unlocked()) return const {};
    final (live, missing) = await _streamingState();
    return rule.lockedStreamingIds(
      unlocked: false,
      liveStreamingIds: live,
      missingIds: missing,
      preferred: _preferred(),
    );
  }

  /// Whether the streaming plugin [installId] may be written: with Pro, or
  /// when it is the slot holder (`streamingSlotHolder`) or no streaming
  /// plugin exists. Applied to every write of a streaming package: install,
  /// update, repair, restore. For the screens too (install button, store row).
  Future<bool> streamingInstallAllowed(String installId) async {
    if (_unlocked()) return true;
    final (live, missing) = await _streamingState();
    return rule.streamingInstallAllowed(
      unlocked: false,
      installId: installId,
      liveStreamingIds: live,
      missingIds: missing,
      preferred: _preferred(),
    );
  }

  /// The live streaming plugins, oldest first, and the ones whose package
  /// folder is missing.
  Future<(List<String>, Set<String>)> _streamingState() async {
    final stamp = _activity?.stamp;
    final live = <String>[];
    final missing = <String>{};
    final seen = <String, RestoreAction?>{};
    for (final row in await _rows.live()) {
      if (row.pluginKind != PluginKind.streaming) continue;
      live.add(row.installId);
      final there = await _files.exists(row);
      if (!there) missing.add(row.installId);
      seen[row.installId] = there ? null : restoreActionOf(row);
    }
    if (stamp != null) _activity?.adoptFolderState(stamp, seen);
    return (live, missing);
  }
}
