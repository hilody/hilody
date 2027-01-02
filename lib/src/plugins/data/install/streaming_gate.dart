import '../../domain/install/free_rule.dart' as rule;
import '../../domain/package/plugin_kind.dart';
import '../../domain/package/plugin_manifest.dart';
import '../store/plugin_files.dart';
import '../store/plugin_row_types.dart';
import '../store/plugin_rows.dart';
import 'plugin_activity.dart';
import 'sweep_and_restore.dart';

/// The Free limits applied to the installed plugins: the music-source rule
/// (`freeStreamingLimit` sources) and the count per kind ([rule.FreeSlot]).
/// [unlocked] answers whether the Pro feature
/// `plugins.multi-streaming` is granted; it is called at every check.
class StreamingGate {
  StreamingGate({
    required this._rows,
    required this._files,
    required this._unlocked,
    this._recent = _noRecent,
    this._activity,
    this._limits = rule.freePluginLimits,
  });

  static List<String> _noRecent() => const [];

  final PluginRows _rows;
  final PluginFiles _files;
  final bool Function() _unlocked;

  /// The numbers of the slots other than music.
  final Map<rule.FreeSlot, int> _limits;

  /// The streaming plugins used last, newest first (see
  /// `streamingSlotHolders`); read at every check.
  final List<String> Function() _recent;

  /// Told what each check found on disk, so the screens' missing folders
  /// follow what the player's gate saw (see
  /// [PluginActivity.adoptFolderState]). The answer of a check never depends
  /// on it.
  final PluginActivity? _activity;

  /// The streaming plugins that hold no slot (none with Pro).
  Future<Set<String>> lockedIds() async {
    if (_unlocked()) return const {};
    final (live, missing) = await _streamingState();
    return rule.lockedStreamingIds(
      unlocked: false,
      liveStreamingIds: live,
      missingIds: missing,
      recent: _recent(),
    );
  }

  /// Whether the package [manifest] may be written as [installId]: a music
  /// source by [streamingInstallAllowed], the other kinds by the number of
  /// installed plugins of their slot.
  Future<bool> installAllowed(String installId, PluginManifest manifest) async {
    final slot = rule.freeSlotOf(
      manifest.kind,
      playsMusic: manifest.playsMusic,
    );
    if (slot == null) return true;
    if (slot == rule.FreeSlot.music) return streamingInstallAllowed(installId);
    var installed = false;
    var count = 0;
    for (final row in await _rows.live()) {
      if (row.installId == installId) installed = true;
      final held = rule.freeSlotOf(
        row.pluginKind,
        playsMusic: row.takesMusicSlot,
      );
      if (held == slot) count++;
    }
    // The license is asked last, only when the slot is full: a license that
    // cannot be read never stops an update or a kind without a number.
    return rule.kindInstallAllowed(
          unlocked: false,
          installed: installed,
          installedCount: count,
          limit: _limits[slot],
        ) ||
        _unlocked();
  }

  /// Whether the streaming plugin [installId] may be written: with Pro, or
  /// when it is a slot holder (`streamingSlotHolders`) or a slot is free.
  /// Applied to every write of a streaming package: install, update, repair,
  /// restore. For the screens too (install button, store row).
  Future<bool> streamingInstallAllowed(String installId) async {
    if (_unlocked()) return true;
    final (live, missing) = await _streamingState();
    return rule.streamingInstallAllowed(
      unlocked: false,
      installId: installId,
      liveStreamingIds: live,
      missingIds: missing,
      recent: _recent(),
    );
  }

  /// The live playing sources, oldest first, and the streaming plugins whose
  /// package folder is missing.
  Future<(List<String>, Set<String>)> _streamingState() async {
    final stamp = _activity?.stamp;
    final live = <String>[];
    final missing = <String>{};
    final seen = <String, RestoreAction?>{};
    for (final row in await _rows.live()) {
      if (row.pluginKind != PluginKind.streaming) continue;
      // A view-only source takes no slot, but its folder is still reported.
      if (row.takesMusicSlot) live.add(row.installId);
      final there = await _files.exists(row);
      if (!there) missing.add(row.installId);
      seen[row.installId] = there ? null : restoreActionOf(row);
    }
    if (stamp != null) _activity?.adoptFolderState(stamp, seen);
    return (live, missing);
  }
}
