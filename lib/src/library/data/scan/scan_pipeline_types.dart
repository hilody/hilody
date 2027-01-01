import '../../../database/database.dart';
import '../../../platform/domain/media_permissions.dart';
import '../../../storage/data/local_folder_source.dart';
import '../../domain/scan/album_grouping.dart';
import '../../domain/scan/read_rules.dart';
import '../../domain/scan/scan_rules.dart';
import '../../domain/scan_status.dart';
import 'library_counts.dart';
import 'native_cover_maker.dart';
import 'native_tag_reader.dart';
import 'scan_yield.dart';
import 'tag_pass_types.dart';

/// Everything a scan needs from the outside. Built when a scan starts, so the
/// platform and native ports are touched only then.
class ScanPipelineDeps {
  ScanPipelineDeps({
    required this.db,
    required this.source,
    required this.permissions,
    required this.reader,
    required this.maker,
    required this.cacheDir,
    required this.rules,
    required this.now,
    ScanYield? yielder,
    this.tagTimeout = const Duration(seconds: 90),
    this.coverTimeout = const Duration(seconds: 60),
    LibraryReadRules? readRules,
    this.readRulesApplied = const {},
    this.onReadRulesApplied,
    this.applyDuplicateHiding,
    AlbumGrouping? albumGrouping,
    this.runLibraryPasses,
  }) : yielder = yielder ?? ScanYield(),
       readRules = readRules ?? LibraryReadRules.defaults,
       albumGrouping = albumGrouping ?? AlbumGrouping.defaults;

  final AppDatabase db;
  final LocalFolderSource source;
  final MediaPermissions permissions;
  final TagReader reader;
  final CoverMaker maker;

  /// Absolute path of the app cache folder.
  final String cacheDir;

  /// The scan rules, read once when the pass starts.
  final ScanRules rules;

  /// How tags become rows, read once when the pass starts.
  final LibraryReadRules readRules;

  /// Fingerprint of the read rules each music folder was last read with,
  /// by source uid, read once when the pass starts. A folder with no entry
  /// counts as read with the default rules, so a first run or an upgrade
  /// never re-reads.
  final Map<String, String> readRulesApplied;

  /// Called after a folder's tag pass finished, with its source uid and the
  /// fingerprint of the rules this pass used (not of the settings now).
  /// Never called for an unreachable, stopped or failed folder.
  final Future<void> Function(String sourceUid, String fingerprint)?
  onReadRulesApplied;

  /// Recomputes duplicate hiding from the current setting. Called once at the
  /// end of every pass that touched folders, completed or stopped, before the
  /// library counts. A failure is logged and does not fail the pass.
  final Future<void> Function()? applyDuplicateHiding;

  /// Album grouping rules read once when the pass starts.
  final AlbumGrouping albumGrouping;

  /// Runs post-scan library passes (album resolution) for the given affected
  /// `album_base_title_key`s. When null, [runScanPass] calls
  /// `runLibraryPasses` directly with [albumGrouping].
  final Future<void> Function(Set<String> baseTitleKeys)? runLibraryPasses;

  /// Milliseconds since the epoch.
  final int Function() now;
  final ScanYield yielder;
  final Duration tagTimeout;
  final Duration coverTimeout;
}

/// What lives across scans of one app session: short files already seen,
/// covers that failed, covers with no colours, and native calls still stuck.
class ScanSession {
  /// Key of the cover pass in [stuck] (a music folder uses its root path).
  static const String coversKey = 'covers';

  final ShortFileMemo shortMemo = ShortFileMemo();
  final Set<int> coverSkip = {};

  /// The pass that runs reads again every file whose row records an error.
  bool retryUnreadable = false;
  final Set<String> noColors = {};

  /// Roots (and [coversKey]) whose last native call has not returned yet.
  final Set<String> stuck = {};
}

/// The controller's view of a running pass.
class ScanHooks {
  const ScanHooks({required this.onStatus, required this.shouldStop});

  final void Function(ScanRunning status) onStatus;
  final bool Function() shouldStop;
}

/// A native call that timed out; [future] completes when it returns.
typedef NativePending = ({String key, Future<void> future});

/// How one pass ended.
class ScanOutcome {
  /// A `ScanFailed.kind`, or null when the pass worked.
  String? failureKind;

  /// New visible tracks of this pass.
  int added = 0;

  /// Folders this pass could not enter: music folder roots (an empty one with
  /// rows kept counts) and folders below them.
  final List<String> unreachable = [];

  /// Files kept as they were after a passing read error, whose row says
  /// nothing about it.
  int skipped = 0;

  /// The caller asked to stop before the end.
  bool stopped = false;

  /// Present only when the pass ended without failure or stop.
  LibraryCounts? counts;

  /// Timed-out native calls to wait for (then scan once more).
  final List<NativePending> pending = [];

  bool get completed => failureKind == null && !stopped;
}
