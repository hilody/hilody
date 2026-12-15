import '../../../database/database.dart';
import '../../domain/scan/album_grouping.dart';
import 'album_resolve_pass.dart';
import 'scan_yield.dart';

/// Runs post-scan library passes over stored columns (never reads tags from
/// disk). Currently runs [albumResolvePass].
///
/// When [baseTitleKeys] is null, runs over the whole library (e.g. after a
/// grouping setting changes). When non-null, runs only on the affected album
/// base-title groups.
Future<AlbumResolveResult> runLibraryPasses(
  AppDatabase db, {
  AlbumGrouping grouping = AlbumGrouping.defaults,
  Set<String>? baseTitleKeys,
  ScanYield? yielder,
}) => albumResolvePass(
  db,
  grouping: grouping,
  baseTitleKeys: baseTitleKeys,
  yielder: yielder,
);
