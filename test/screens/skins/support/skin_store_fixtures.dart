import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart' show Locale, Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart' show buildInstalledSkinSeekStyles;
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody/src/plugins/data/skins/skin_files.dart';
import 'package:hilody/src/plugins/domain/catalog/suggested_repo.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/prepare_result.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/package/skin_warning.dart';
import 'package:hilody/src/plugins/domain/skins/catalog_skin_entry.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_result.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_rules.dart';
import 'package:hilody/src/plugins/domain/skins/seekbar_skin_part.dart';
import 'package:hilody/src/plugins/domain/skins/skin_manifest.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package.dart';
import 'package:hilody/src/plugins/domain/skins/skin_store_models.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/skins/skin_ops.dart';
import 'package:hilody/src/plugins/state/skins/skin_services_provider.dart';
import 'package:hilody/src/plugins/state/skins/skin_store_providers.dart';
import 'package:hilody/src/plugins/state/skins/skin_views_provider.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/plugins/state/suggested_repos_provider.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_target.dart';
import 'package:hilody/src/screens/skins/skin_paths.dart';
import 'package:material_ui/material_ui.dart' show ThemeData;

import '../../../support/memory_settings_store.dart';
import '../../plugins/support/plugin_fixtures.dart';
import '../../settings/support/settings_host.dart';
import '../../../support/suggested_repos.dart';

String skinInstallIdOf(int n) => 'skin-${n.toRadixString(16).padLeft(32, '0')}';

Future<Uint8List> solidPreviewPng({
  int width = 200,
  int height = 80,
  ui.Color color = const ui.Color(0xFF9B5DE5),
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFFF6F2FF),
  );
  canvas.drawRRect(
    ui.RRect.fromRectAndRadius(
      ui.Rect.fromLTWH(16, height * 0.42, width - 32, height * 0.16),
      const ui.Radius.circular(8),
    ),
    ui.Paint()..color = color,
  );
  final image = await recorder.endRecording().toImage(width, height);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

SkinManifest sampleSkinManifest({
  String id = 'neon',
  String name = 'Neon',
  int version = 1,
  String author = 'hilody',
  String description = 'Glowing bars across the seek track.',
  SeekbarTrack track = const WaveTrack(kind: WaveKind.bars),
}) => SkinManifest(
  schema: 1,
  id: id,
  version: version,
  name: name,
  author: author,
  license: 'CC0-1.0',
  description: description,
  parts: {
    'seekbar': SkinManifestPart(
      SeekbarSkinPart(),
      SeekbarSpec(track: track),
      preview: const SkinPreviewPaths(
        light: 'seekbar-light.png',
        dark: 'seekbar-dark.png',
      ),
    ),
  },
);

SkinPackage sampleSkinPackage({
  String id = 'neon',
  String name = 'Neon',
  int version = 1,
  String author = 'hilody',
  String description = 'Glowing bars across the seek track.',
  SeekbarTrack track = const WaveTrack(kind: WaveKind.bars),
  SkinWarnings warnings = SkinWarnings.empty,
  int size = 12288,
}) => SkinPackage(
  manifestBytes: Uint8List(0),
  manifestText: '{}',
  manifest: sampleSkinManifest(
    id: id,
    name: name,
    version: version,
    author: author,
    description: description,
    track: track,
  ),
  assets: const {},
  previews: {'seekbar': SkinPreviewImages.empty},
  warnings: warnings,
  sha256: 'a' * 64,
  size: size,
);

HeldSkinPackage sampleHeldSkin({
  String token = 'tok-1',
  String? installId,
  SkinPackage? package,
  SkinHeldSource? source,
  List<SkinHeldProblem> problems = const [],
}) {
  final pkg = package ?? sampleSkinPackage();
  return HeldSkinPackage(
    token: token,
    package: pkg,
    installId: installId ?? skinInstallIdOf(1),
    source:
        source ??
        RepoSkinSource(
          repoId: 1,
          repoUrl: hilodySkinsRepoUrl,
          skinId: pkg.manifest.id,
        ),
    rowGeneration: const SkinRowGeneration.absent(),
    problems: problems,
  );
}

InstalledSkinView installedSkinViewOf(
  int n, {
  String id = 'neon',
  String name = 'Neon',
  String author = 'hilody',
  String description = 'Glowing bars across the seek track.',
  int version = 1,
  int size = 12288,
  SkinOrigin origin = SkinOrigin.repo,
  String? repoUrl = hilodySkinsRepoUrl,
  String? packageDir = 'v1-1000',
  SeekbarTrack track = const WaveTrack(kind: WaveKind.bars),
  SkinWarnings warnings = SkinWarnings.empty,
  SkinUnreadableReason? unreadableReason,
}) => InstalledSkinView(
  installId: skinInstallIdOf(n),
  id: id,
  version: version,
  parts: const ['seekbar'],
  name: name,
  author: author,
  description: description,
  license: 'CC0-1.0',
  size: size,
  origin: origin,
  repoUrl: repoUrl,
  packageDir: packageDir,
  installedAt: 1,
  updatedAt: 1,
  manifest: unreadableReason == SkinUnreadableReason.broken
      ? null
      : sampleSkinManifest(
          id: id,
          name: name,
          version: version,
          author: author,
          description: description,
          track: track,
        ),
  warnings: warnings,
  unreadableReason: unreadableReason,
);

SkinStoreItem skinStoreItemOf(
  int n, {
  required String id,
  required String name,
  required SkinStoreItemState state,
  String author = 'hilody',
  String description = 'Glowing bars across the seek track.',
  int version = 1,
  int? installedVersion,
  int size = 12288,
  int? sourceRepoId = 1,
  String? sourceRepoName = 'Hilody',
  String? sourceRepoUrl = hilodySkinsRepoUrl,
  SeekbarTrack track = const WaveTrack(kind: WaveKind.bars),
  SkinWarnings warnings = SkinWarnings.empty,
  CatalogSkinPreview? preview,
  bool includePreviewUrl = true,
}) {
  final isInstalled =
      state == SkinStoreItemState.installed ||
      state == SkinStoreItemState.updateAvailable;
  final installed = isInstalled
      ? installedSkinViewOf(
          n,
          id: id,
          name: name,
          author: author,
          description: description,
          version:
              installedVersion ??
              (state == SkinStoreItemState.updateAvailable
                  ? version - 1
                  : version),
          size: size,
          repoUrl: sourceRepoUrl,
          track: track,
          warnings: warnings,
        )
      : null;
  final effectivePreview =
      preview ??
      (includePreviewUrl
          ? CatalogSkinPreview(
              light: Uri.parse('https://skins.example/$id-light.png'),
              dark: Uri.parse('https://skins.example/$id-dark.png'),
            )
          : null);
  return SkinStoreItem(
    installId: skinInstallIdOf(n),
    id: id,
    name: name,
    author: author,
    description: description,
    version: version,
    installedVersion: installed?.version,
    parts: const ['seekbar'],
    state: state,
    size: size,
    sourceRepoId: sourceRepoId,
    sourceRepoName: sourceRepoName,
    sourceRepoUrl: sourceRepoUrl,
    origin: installed?.origin,
    installed: installed,
    preview: effectivePreview,
  );
}

class FakeSkinOps implements SkinOps {
  int opens = 0;

  /// Set to drive the progress of the next prepare calls and to see whether
  /// they were cancelled.
  Stream<PrepareProgress> progress = const Stream.empty();
  final cancels = <CancelToken>[];

  CancelToken _token() {
    cancels.add(CancelToken());
    return cancels.last;
  }

  final preparedRepos = <(int repoId, String skinId)>[];
  final preparedFiles = <PickedDocument>[];
  final preparedAfterRefresh = <HeldSkinPackage>[];
  final discardedTokens = <String>[];
  final installedTokens = <String>[];
  final updatedIds = <String>[];
  int updateAllCalls = 0;
  void Function(String installId)? onItemStart;
  void Function(String installId, SkinInstallResult result)? onItemDone;
  final removedIds = <String>[];

  Future<Result<HeldSkinPackage, PrepareFailure>> Function(
    int repoId,
    String skinId,
  )?
  onPrepareRepo;

  Future<Result<HeldSkinPackage, PrepareFailure>> Function(PickedDocument doc)?
  onPrepareFile;

  Future<Result<HeldSkinPackage, PrepareFailure>> Function(
    HeldSkinPackage held,
  )?
  onPrepareAfterRefresh;

  Future<SkinInstallResult> Function(String token)? onInstall;
  Future<SkinInstallResult> Function(String installId)? onUpdate;
  Future<SkinUpdateAllState> Function()? onUpdateAll;
  Future<RemoveResult> Function(String installId)? onRemove;

  @override
  Future<void> onOpen() async => opens++;

  @override
  SkinPrepareOperation prepareRepo(int repoId, String skinId) {
    preparedRepos.add((repoId, skinId));
    final future = onPrepareRepo != null
        ? onPrepareRepo!(repoId, skinId)
        : Future.value(Ok<HeldSkinPackage, PrepareFailure>(sampleHeldSkin()));
    return SkinPrepareOperation(_token(), progress, future);
  }

  @override
  SkinPrepareOperation prepareFile(PickedDocument doc) {
    preparedFiles.add(doc);
    final future = onPrepareFile != null
        ? onPrepareFile!(doc)
        : Future.value(
            Ok<HeldSkinPackage, PrepareFailure>(
              sampleHeldSkin(source: FileSkinSource(doc.name)),
            ),
          );
    return SkinPrepareOperation(_token(), progress, future);
  }

  @override
  SkinPrepareOperation prepareAfterRefresh(HeldSkinPackage held) {
    preparedAfterRefresh.add(held);
    final future = onPrepareAfterRefresh != null
        ? onPrepareAfterRefresh!(held)
        : Future.value(Ok<HeldSkinPackage, PrepareFailure>(sampleHeldSkin()));
    return SkinPrepareOperation(_token(), progress, future);
  }

  @override
  void discard(String token) => discardedTokens.add(token);

  @override
  Future<SkinInstallResult> install(String token) async {
    installedTokens.add(token);
    if (onInstall != null) return onInstall!(token);
    return SkinInstalled(skinInstallIdOf(1), InstallOutcome.installed);
  }

  @override
  Future<SkinInstallResult> update(String installId) async {
    updatedIds.add(installId);
    if (onUpdate != null) return onUpdate!(installId);
    return SkinInstalled(installId, InstallOutcome.updated);
  }

  @override
  Future<SkinUpdateAllState> updateAll({
    void Function(String installId)? onStart,
    void Function(String installId, SkinInstallResult result)? onDone,
  }) async {
    updateAllCalls++;
    onItemStart = onStart;
    onItemDone = onDone;
    if (onUpdateAll != null) return onUpdateAll!();
    return const SkinUpdateAllState();
  }

  @override
  Future<RemoveResult> remove(String installId) async {
    removedIds.add(installId);
    if (onRemove != null) return onRemove!(installId);
    return RemoveResult.removed;
  }
}

class _FixtureInstalledSkinSeekStyles extends InstalledSkinSeekStylesNotifier {
  _FixtureInstalledSkinSeekStyles(this._styles);

  final InstalledSkinSeekStyles _styles;

  @override
  AsyncValue<InstalledSkinSeekStyles> build() => AsyncData(_styles);
}

class _NoOpSkinFiles extends SkinFiles {
  _NoOpSkinFiles() : super(Directory.systemTemp);

  @override
  Future<Uint8List?> readAssetAt(
    String installId,
    String packageDir,
    String name, {
    Duration timeout = defaultSkinFileReadTimeout,
  }) => Future.value();

  @override
  Future<Uint8List?> readPreviewAt(
    String installId,
    String packageDir,
    String relPath, {
    Duration timeout = defaultSkinFileReadTimeout,
  }) => Future.value();
}

final _noOpSkinFiles = _NoOpSkinFiles();

class SkinStoreFixture {
  SkinStoreFixture({
    this.items = const [],
    this.repos = const [],
    this.loading = false,
    this.error,
    this.previewBytes,
    this.onCatalogPreviewKey,
    this.activity = const SkinActivitySnapshot(),
    this.overrideRuntimeSkins = true,
    FakeSkinOps? skinOps,
    FakeStoreOps? storeOps,
    this.picker,
    this.suggestions = const [],
  }) : skinOps = skinOps ?? FakeSkinOps(),
       storeOps = storeOps ?? FakeStoreOps();

  final List<SkinStoreItem> items;
  final List<RepoView> repos;
  final bool loading;
  final Object? error;
  final Map<String, Uint8List?>? previewBytes;
  final void Function(({int repoId, Uri url, String? sha256, int? size}))?
  onCatalogPreviewKey;
  final SkinActivitySnapshot activity;
  final bool overrideRuntimeSkins;
  final FakeSkinOps skinOps;
  final FakeStoreOps storeOps;
  final DocumentPicker? picker;

  /// The suggested repositories; a fake, so no page starts the download.
  final List<SuggestedRepo> suggestions;

  List<Override> overrides() {
    final installed = [
      for (final item in items)
        if (item.installed != null) item.installed!,
    ];
    final updateIds = {
      for (final item in items)
        if (item.state == SkinStoreItemState.updateAvailable) item.installId,
    };
    final runtimeStyles = buildInstalledSkinSeekStyles(
      installed,
      updateIds: updateIds,
      files: _noOpSkinFiles,
    );
    final itemsAsync = loading
        ? const AsyncLoading<List<SkinStoreItem>>()
        : error != null
        ? AsyncError<List<SkinStoreItem>>(error!, StackTrace.empty)
        : AsyncData(items);
    final reposAsync = loading
        ? const AsyncLoading<List<RepoView>>()
        : AsyncData(repos);
    return [
      skinOpsProvider.overrideWithValue(skinOps),
      storeOpsProvider.overrideWithValue(storeOps),
      repoViewsProvider.overrideWithValue(reposAsync),
      installedPluginsProvider.overrideWith((ref) => Stream.value(const [])),
      suggestedReposProvider.overrideWith((ref) => Stream.value(suggestions)),
      skinStoreItemsProvider.overrideWithValue(itemsAsync),
      installedSkinsProvider.overrideWithValue(AsyncData(installed)),
      if (overrideRuntimeSkins)
        installedSkinSeekStylesProvider.overrideWith(
          () => _FixtureInstalledSkinSeekStyles(runtimeStyles),
        ),
      skinActivityProvider.overrideWith((_) => Stream.value(activity)),
      skinInstalledPreviewProvider.overrideWith((ref, key) async {
        final map = previewBytes;
        if (map == null) return null;
        return map[key.installId];
      }),
      skinCatalogPreviewProvider.overrideWith((ref, key) async {
        onCatalogPreviewKey?.call(key);
        final map = previewBytes;
        if (map == null) return null;
        return map[key.url.toString()];
      }),
      if (picker != null) documentPickerProvider.overrideWithValue(picker!),
    ];
  }
}

Future<SettingsHarness> pumpSkinStore(
  WidgetTester tester,
  SkinStoreFixture fixture, {
  Size size = const Size(412, 915),
  double textScale = 1,
  Locale locale = const Locale('en'),
  ThemeData? theme,
  bool reduceMotion = false,
  MemorySettingsStore? store,
  List<Override> extraOverrides = const [],
}) => pumpSettings(
  tester,
  location: SkinPaths.store,
  size: size,
  textScale: textScale,
  locale: locale,
  theme: theme,
  reduceMotion: reduceMotion,
  scaffold: true,
  store: store,
  overrides: [...fixture.overrides(), ...extraOverrides],
);

Future<SettingsHarness> pumpSkinPreview(
  WidgetTester tester,
  SkinStoreFixture fixture, {
  required SkinPreviewTarget target,
  Size size = const Size(412, 915),
  double textScale = 1,
  Locale locale = const Locale('en'),
  ThemeData? theme,
  bool reduceMotion = false,
  MemorySettingsStore? store,
  List<Override> extraOverrides = const [],
}) async {
  final harness = await pumpSettings(
    tester,
    location: SkinPaths.store,
    size: size,
    textScale: textScale,
    locale: locale,
    theme: theme,
    reduceMotion: reduceMotion,
    scaffold: true,
    store: store,
    overrides: [...fixture.overrides(), ...extraOverrides],
  );
  unawaited(harness.router.push(SkinPaths.preview, extra: target));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  return harness;
}
