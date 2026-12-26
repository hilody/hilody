import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:logging/logging.dart';

import '../../../database/app_database.dart';
import '../../../database/tables.dart';
import '../../domain/skins/skin_install_id.dart';
import '../../domain/skins/skin_install_rules.dart';
import '../../domain/skins/skin_limits.dart';
import '../../domain/skins/skin_manifest.dart';
import '../../domain/skins/skin_manifest_parser.dart';
import '../../domain/skins/skin_package.dart';
import '../../domain/skins/skin_parts.dart';
import '../store/plugin_store_rules.dart';

final _log = Logger('skin_store');

enum SkinInstallWrite { inserted, revived, alreadyLive }

enum SkinRemoval { removed, alreadyRemoved, missing }

/// Origin details recorded on a skin row when installing or reviving.
class SkinSource {
  const SkinSource.repo({required this.repoUrl}) : origin = SkinOrigin.repo;
  const SkinSource.file() : origin = SkinOrigin.file, repoUrl = null;

  final SkinOrigin origin;
  final String? repoUrl;

  bool get isComplete => switch (origin) {
    SkinOrigin.repo => repoUrl != null && repoUrl!.isNotEmpty,
    SkinOrigin.file => repoUrl == null,
  };
}

/// Package fields written on install, update or repair.
class SkinDraft {
  const SkinDraft({
    required this.id,
    required this.version,
    required this.parts,
    required this.manifestJson,
    required this.packageDir,
    required this.packageSha256,
    required this.size,
  });

  factory SkinDraft.fromPackage(
    SkinPackage package, {
    required String packageDir,
  }) => SkinDraft(
    id: package.manifest.id,
    version: package.manifest.version,
    parts: List.unmodifiable(package.manifest.parts.keys),
    manifestJson: package.manifestText.startsWith('\uFEFF')
        ? package.manifestText.substring(1)
        : package.manifestText,
    packageDir: packageDir,
    packageSha256: package.sha256,
    size: package.size,
  );

  final String id;
  final int version;
  final List<String> parts;
  final String manifestJson;
  final String packageDir;
  final String packageSha256;
  final int size;
}

/// Typed views over a Drift [SkinRow].
extension SkinRowView on SkinRow {
  bool get isLive => removedAt == null;

  SkinOrigin? get originKind => switch (origin) {
    SkinOriginValues.repo => SkinOrigin.repo,
    SkinOriginValues.file => SkinOrigin.file,
    _ => null,
  };

  List<String> get skinParts {
    try {
      final decoded = jsonDecode(parts);
      if (decoded is List) {
        return [
          for (final item in decoded)
            if (item is String && item.isNotEmpty) item,
        ];
      }
    } on FormatException {
      // Corrupt JSON reads as empty parts -> treated as broken.
    }
    return const [];
  }

  bool get hasSupportedPart => skinParts.any(isDrawableSkinPart);

  SkinHeldSource? get heldSource => switch (originKind) {
    SkinOrigin.repo when repoUrl != null => RepoSkinSource(
      repoUrl: repoUrl!,
      skinId: id,
    ),
    SkinOrigin.file => const FileSkinSource(''),
    _ => null,
  };

  SkinInstallSnapshot get installSnapshot => SkinInstallSnapshot(
    version: version,
    packageSha256: packageSha256,
    updatedAt: updatedAt,
  );

  SkinRowGeneration get rowGeneration => SkinRowGeneration.row(
    isLive: isLive,
    version: version,
    packageSha256: packageSha256,
    updatedAt: updatedAt,
    removedAt: removedAt,
  );
}

/// Captures the full generation of [row], or [SkinRowGeneration.absent] when
/// no row exists for the install id.
SkinRowGeneration skinRowGenerationOf(SkinRow? row) =>
    row?.rowGeneration ?? const SkinRowGeneration.absent();

/// Typed reads and writes of the `skins` table. A skin is live while
/// `removed_at` is null; removing keeps the row as a tombstone.
class SkinRows {
  SkinRows(this._db, {int Function()? clock})
    : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final AppDatabase _db;
  final int Function() _clock;

  // Cached parsed manifest per (install_id, updated_at).
  final _manifests = <String, ({int updatedAt, ParsedSkinManifest? parsed})>{};

  Future<T> transaction<T>(Future<T> Function() action) =>
      _db.transaction(action);

  SimpleSelectStatement<$SkinsTable, SkinRow> _liveQuery() =>
      _db.select(_db.skins)
        ..where((t) => t.removedAt.isNull())
        ..orderBy([
          (t) => OrderingTerm.asc(t.installedAt),
          (t) => OrderingTerm.asc(t.installId),
        ]);

  Future<List<SkinRow>> live() => _liveQuery().get();

  Stream<List<SkinRow>> watchLive() => _liveQuery().watch();

  Future<SkinRow?> byId(String installId) => (_db.select(
    _db.skins,
  )..where((t) => t.installId.equals(installId))).getSingleOrNull();

  Future<SkinRow?> liveById(String installId) async {
    final row = await byId(installId);
    return row != null && row.isLive ? row : null;
  }

  Future<SkinRow?> byRepo(String repoUrl, String skinId) =>
      (_db.select(_db.skins)
            ..where((t) => t.repoUrl.equals(repoUrl) & t.id.equals(skinId)))
          .getSingleOrNull();

  /// `<install_id>/<package_dir>` of every live skin with a folder on disk.
  Future<Set<String>> livePackageFolders() async => {
    for (final row in await live())
      if (row.packageDir != null) '${row.installId}/${row.packageDir}',
  };

  /// Inserts a new skin row or revives a tombstoned row as a fresh install.
  /// Leaves a live row untouched ([SkinInstallWrite.alreadyLive]).
  Future<(SkinInstallWrite, SkinRow)> installOrRevive(
    String installId,
    SkinDraft draft,
    SkinSource source,
  ) async {
    _check(installId, draft);
    if (!source.isComplete) {
      throw ArgumentError.value(source.origin.wire, 'source', 'incomplete');
    }
    return _db.transaction(() async {
      final now = _clock();
      final old = await byId(installId);
      if (old != null && old.isLive) {
        return (SkinInstallWrite.alreadyLive, old);
      }
      if (old == null) {
        await _db
            .into(_db.skins)
            .insert(
              SkinsCompanion.insert(
                installId: installId,
                id: draft.id,
                version: draft.version,
                parts: jsonEncode(draft.parts),
                manifestJson: draft.manifestJson,
                packageDir: Value(draft.packageDir),
                packageSha256: draft.packageSha256,
                size: draft.size,
                origin: source.origin.wire,
                repoUrl: Value(source.repoUrl),
                installedAt: now,
                updatedAt: now,
              ),
            );
      } else {
        await (_db.update(
          _db.skins,
        )..where((t) => t.installId.equals(installId))).write(
          _packageColumns(draft, _nextUpdatedAt(old, now)).copyWith(
            origin: Value(source.origin.wire),
            repoUrl: Value(source.repoUrl),
            installedAt: Value(now),
            removedAt: const Value(null),
          ),
        );
      }
      _manifests.remove(installId);
      return (
        old == null ? SkinInstallWrite.inserted : SkinInstallWrite.revived,
        (await byId(installId))!,
      );
    });
  }

  /// Points a live skin row at a new package folder (update or repair).
  /// Returns null when the skin is missing or tombstoned.
  Future<({SkinRow old, SkinRow now})?> switchPackage(
    String installId,
    SkinDraft draft,
  ) async {
    _check(installId, draft);
    return _db.transaction(() async {
      final old = await liveById(installId);
      if (old == null) return null;
      await (_db.update(_db.skins)..where((t) => t.installId.equals(installId)))
          .write(_packageColumns(draft, _nextUpdatedAt(old, _clock())));
      _manifests.remove(installId);
      return (old: old, now: (await byId(installId))!);
    });
  }

  /// Tombstones a live skin in one transaction: sets `removed_at` and clears
  /// `package_dir`. Returns what happened and the old folder name (if removed).
  Future<(SkinRemoval, String?)> remove(String installId) =>
      _db.transaction(() async {
        final old = await byId(installId);
        if (old == null) return (SkinRemoval.missing, null);
        if (!old.isLive) return (SkinRemoval.alreadyRemoved, null);
        final now = _clock();
        await (_db.update(
          _db.skins,
        )..where((t) => t.installId.equals(installId))).write(
          SkinsCompanion(
            removedAt: Value(now),
            packageDir: const Value(null),
            updatedAt: Value(_nextUpdatedAt(old, now)),
          ),
        );
        _manifests.remove(installId);
        return (SkinRemoval.removed, old.packageDir);
      });

  /// Parses `manifest_json` once per `(install_id, updated_at)`. Null when the
  /// stored manifest no longer parses (shown as broken). Parts the row did not
  /// save are left out: their files are not on disk.
  ParsedSkinManifest? parsedManifestOf(SkinRow row) {
    final cached = _manifests[row.installId];
    if (cached != null && cached.updatedAt == row.updatedAt) {
      return cached.parsed;
    }
    var parsed = parseSkinManifest(row.manifestJson)
        .fold<ParsedSkinManifest?>((m) => m, (_) => null);
    if (parsed == null) _log.warning('A stored skin.json does not parse');
    // An unreadable column keeps every part.
    final saved = row.skinParts;
    if (parsed != null && saved.isNotEmpty) {
      final manifest = parsed.manifest;
      parsed = ParsedSkinManifest(
        manifest: manifest.without({
          for (final part in manifest.parts.keys)
            if (!saved.contains(part)) part,
        }),
        warnings: parsed.warnings,
        outsideParts: parsed.outsideParts,
      );
    }
    _manifests[row.installId] = (updatedAt: row.updatedAt, parsed: parsed);
    return parsed;
  }

  SkinManifest? manifestOf(SkinRow row) => parsedManifestOf(row)?.manifest;

  int _nextUpdatedAt(SkinRow old, int now) =>
      now > old.updatedAt ? now : old.updatedAt + 1;

  SkinsCompanion _packageColumns(SkinDraft draft, int updatedAt) =>
      SkinsCompanion(
        id: Value(draft.id),
        version: Value(draft.version),
        parts: Value(jsonEncode(draft.parts)),
        manifestJson: Value(draft.manifestJson),
        packageDir: Value(draft.packageDir),
        packageSha256: Value(draft.packageSha256),
        size: Value(draft.size),
        updatedAt: Value(updatedAt),
      );

  void _check(String installId, SkinDraft draft) {
    if (!isSkinInstallIdShape(installId)) {
      throw ArgumentError.value(installId, 'installId', 'not a skin id');
    }
    if (!isPackageDirShape(draft.packageDir)) {
      throw ArgumentError.value(draft.packageDir, 'packageDir', 'bad folder');
    }
    if (!isSha256Shape(draft.packageSha256)) {
      throw ArgumentError.value(draft.packageSha256, 'packageSha256', 'bad');
    }
    if (draft.size < 0) {
      throw ArgumentError.value(draft.size, 'size', 'negative');
    }
    if (utf8.encode(draft.manifestJson).length > maxSkinManifestBytes) {
      throw ArgumentError.value(
        draft.manifestJson.length,
        'manifestJson',
        'over $maxSkinManifestBytes bytes',
      );
    }
  }
}
