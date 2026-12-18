import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/result.dart';
import '../../../playback/domain/seek_bar_style.dart';
import '../../../playback/domain/seek_style_choice.dart';
import '../../../playback/domain/seek_style_draw.dart';
import '../../../playback/domain/seek_style_resolver.dart';
import '../../../playback/domain/seek_style_tuning.dart';
import '../../../playback/domain/skin_seek_style.dart';
import '../../../playback/state/installed_skin_seek_styles_provider.dart';
import '../../../playback/state/seek_bar_style_provider.dart';
import '../../../playback/state/seek_skin_providers.dart' as playback_skin;
import '../../../plugins/domain/install/prepare_result.dart';
import '../../../plugins/domain/package/skin_warning.dart';
import '../../../plugins/domain/skins/skin_install_result.dart';
import '../../../plugins/domain/skins/skin_manifest.dart';
import '../../../plugins/domain/skins/skin_package.dart';
import '../../../plugins/domain/skins/skin_store_models.dart';
import '../../../plugins/state/skins/skin_ops.dart';
import '../../../plugins/state/skins/skin_views_provider.dart';
import '../../plugins/common/plugin_labels.dart';
import '../../settings/ui/appearance/seek_bar_preview_clock.dart';
import '../flows/skin_remove_flow.dart';
import '../flows/skin_update_flow.dart';
import '../problems/skin_problem_dialog.dart';
import '../skin_paths.dart';
import 'skin_preview_stage.dart';
import 'skin_preview_target.dart';
import 'skin_warnings_sheet.dart';

/// Padding that expands a `KIconSize.md` `KIconButton` to [KLayout.minTarget].
const EdgeInsets _mobileHeaderActionPadding = EdgeInsets.all(
  (KLayout.minTarget - KIconSize.md) / 2,
);

/// Default horizontal-only padding kept on desktop header actions.
const EdgeInsets _desktopHeaderActionPadding = EdgeInsets.symmetric(
  horizontal: KSpace.x2,
);

/// Xem thử: live preview of one seek bar skin (installed, catalog entry, or
/// local `.zip` file) on a sample Now Playing frame driven by
/// [SeekPreviewClock]. Never touches the real player.
class SkinPreviewPage extends ConsumerStatefulWidget {
  const SkinPreviewPage({super.key, required this.target});

  final SkinPreviewTarget target;

  @override
  ConsumerState<SkinPreviewPage> createState() => _SkinPreviewPageState();
}

class _SkinPreviewPageState extends ConsumerState<SkinPreviewPage>
    with TickerProviderStateMixin {
  late final SeekPreviewClock _clock = SeekPreviewClock(vsync: this);
  late final SkinOps _ops = ref.read(skinOpsProvider);

  bool _darkInitialized = false;
  bool _previewDark = false;
  bool _hasWaveform = true;
  bool _fullscreen = false;
  int _trackIndex = 0;

  /// Set after installing a catalog or file skin so the screen stays open in
  /// the installed / in-use state.
  String? _installedIdAfterInstall;

  SkinPrepareOperation? _prepareOp;
  HeldSkinPackage? _held;
  SkinPackage? _previewPackage;
  String? _previewInstallId;
  String? _consumedToken;
  bool _preparing = false;
  bool _downloadFailed = false;
  bool _busyAction = false;

  playback_skin.HeldSkinPackage? _decodedHeldKey;
  Object? _decodedSource;
  double _decodedHeldDpr = 1;

  bool get _needsPrepare {
    if (_installedIdAfterInstall != null) return false;
    return switch (widget.target) {
      InstalledSkinPreviewTarget() => false,
      CatalogSkinPreviewTarget(:final item) => item.installed == null,
      FileSkinPreviewTarget() => true,
    };
  }

  String? get _installedId {
    if (_installedIdAfterInstall != null) return _installedIdAfterInstall;
    return switch (widget.target) {
      InstalledSkinPreviewTarget(:final installId) => installId,
      CatalogSkinPreviewTarget(:final item) =>
        item.installed != null ? item.installId : null,
      FileSkinPreviewTarget() => null,
    };
  }

  @override
  void initState() {
    super.initState();
    if (_needsPrepare) {
      _startPrepare();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _clock.motionAllowed = !MediaQuery.disableAnimationsOf(context);
    if (!_darkInitialized) {
      _darkInitialized = true;
      _previewDark = Theme.of(context).brightness == Brightness.dark;
    }
  }

  @override
  void dispose() {
    _prepareOp?.cancel.cancel();
    final held = _held;
    if (held != null && held.token != _consumedToken) {
      _ops.discard(held.token);
    }
    _clock.dispose();
    super.dispose();
  }

  void _startPrepare({
    SkinPrepareOperation? overrideOp,
    bool installWhenReady = false,
  }) {
    _prepareOp?.cancel.cancel();
    final previous = _held;
    if (previous != null && previous.token != _consumedToken) {
      _ops.discard(previous.token);
    }
    _held = null;
    _previewPackage = null;
    _previewInstallId = null;
    _decodedHeldKey = null;
    _decodedSource = null;

    final SkinPrepareOperation? op;
    if (overrideOp != null) {
      op = overrideOp;
    } else {
      op = switch (widget.target) {
        CatalogSkinPreviewTarget(:final item) when item.sourceRepoId != null =>
          _ops.prepareRepo(item.sourceRepoId!, item.id),
        FileSkinPreviewTarget(:final document) => _ops.prepareFile(document),
        _ => null,
      };
    }
    if (op == null) {
      setState(() {
        _preparing = false;
        _downloadFailed = true;
      });
      return;
    }
    _prepareOp = op;
    setState(() {
      _preparing = true;
      _downloadFailed = false;
    });
    unawaited(_awaitPrepare(op, installWhenReady: installWhenReady));
  }

  Future<void> _awaitPrepare(
    SkinPrepareOperation op, {
    bool installWhenReady = false,
  }) async {
    final result = await op.result;
    if (!mounted || !identical(_prepareOp, op)) return;
    switch (result) {
      case Err(:final error):
        if (error is PrepareCancelled) return;
        final l10n = AppLocalizations.of(context);
        final (subject, isFile) = _targetSubject();
        final problem = skinProblemOfPrepareFailure(
          l10n,
          error,
          subject: subject,
          isFile: isFile,
        );
        if (problem != null) {
          setState(() => _preparing = false);
          await _showProblemAndExit(problem);
          return;
        }
        setState(() {
          _preparing = false;
          _downloadFailed = true;
        });
      case Ok(:final value):
        final l10n = AppLocalizations.of(context);
        final repoLabel = switch (widget.target) {
          CatalogSkinPreviewTarget(:final item) => item.sourceRepoName,
          _ => null,
        };
        final problem = skinProblemOfHeld(l10n, value, repoLabel: repoLabel);
        if (problem != null) {
          setState(() => _preparing = false);
          final retry = await showSkinProblemDialog(context, problem);
          if (!mounted) return;
          if (retry && problem.held != null) {
            _ops.discard(value.token);
            _startPrepare(overrideOp: _ops.prepareAfterRefresh(value));
            return;
          }
          _ops.discard(value.token);
          _pop();
          return;
        }
        setState(() {
          _held = value;
          _previewPackage = value.package;
          _previewInstallId = value.installId;
          _preparing = false;
          _downloadFailed = false;
        });
        if (installWhenReady) {
          unawaited(_installAndUse());
        }
    }
  }

  Future<void> _showProblemAndExit(SkinProblem problem) async {
    await showSkinProblemDialog(context, problem);
    if (mounted) _pop();
  }

  (String subject, bool isFile) _targetSubject() => switch (widget.target) {
    FileSkinPreviewTarget(:final document) => (document.name, true),
    CatalogSkinPreviewTarget(:final item) => (item.name, false),
    InstalledSkinPreviewTarget(:final installId) => (installId, false),
  };

  void _pop() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(SkinPaths.store);
    }
  }

  void _handleBack() {
    if (_fullscreen) {
      setState(() => _fullscreen = false);
      return;
    }
    _pop();
  }

  void _useInstalled(String installId, String name) {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final previous = container.read(seekStyleChoiceProvider);
    final next = SkinSeekStyle(installId);
    final notifier = container.read(seekStyleChoiceProvider.notifier);
    unawaited(notifier.set(next));
    showAppSnackBarOn(
      messenger,
      l10n.skinsSeekBarUsing(name),
      actionLabel: l10n.settingsSeekBarColourUndo,
      onAction: () {
        if (container.read(seekStyleChoiceProvider) == next) {
          unawaited(notifier.set(previous));
        }
      },
    );
  }

  Future<void> _installAndUse() async {
    if (_busyAction || _preparing) return;
    final held = _held;
    if (held == null) {
      _startPrepare(installWhenReady: true);
      return;
    }
    setState(() => _busyAction = true);
    _consumedToken = held.token;
    final result = await _ops.install(held.token);
    if (!mounted) return;
    setState(() => _busyAction = false);
    switch (result) {
      case SkinInstalled(:final installId):
        final name = held.package.manifest.name;
        setState(() => _installedIdAfterInstall = installId);
        _useInstalled(installId, name);
      case SkinInstallRefused():
        // The installer spends the token on refusal too; clear `_held` so a
        // second tap prepares a fresh package instead of hitting tokenExpired.
        setState(() {
          _held = null;
          _decodedHeldKey = null;
          _decodedSource = null;
        });
        final l10n = AppLocalizations.of(context);
        final (subject, isFile) = _targetSubject();
        final repoLabel = switch (widget.target) {
          CatalogSkinPreviewTarget(:final item) => item.sourceRepoName,
          _ => null,
        };
        await showSkinProblemDialog(
          context,
          skinProblemOfRefused(
            l10n,
            result,
            subject: subject,
            isFile: isFile,
            repoLabel: repoLabel,
          ),
        );
      case SkinInstallPrepareFailed():
        setState(() {
          _held = null;
          _decodedHeldKey = null;
          _decodedSource = null;
          _downloadFailed = true;
        });
    }
  }

  Future<void> _updateInstalled(String installId, String name) async {
    if (_busyAction) return;
    setState(() => _busyAction = true);
    await updateSkinInPlace(context, _ops, installId: installId, name: name);
    if (mounted) setState(() => _busyAction = false);
  }

  Future<void> _removeInstalled(String installId, String name) async {
    final removed = await removeSkinFlow(
      context,
      _ops,
      installId: installId,
      name: name,
    );
    if (removed && mounted) _pop();
  }

  playback_skin.HeldSkinPackage _packageDecodeKeyFor(
    SkinPackage package,
    Object sourceKey,
    double dpr,
  ) {
    final norm = playback_skin.normalizeSkinDpr(dpr);
    if (_decodedHeldKey != null &&
        _decodedSource == sourceKey &&
        _decodedHeldDpr == norm) {
      return _decodedHeldKey!;
    }
    _decodedSource = sourceKey;
    _decodedHeldDpr = norm;
    return _decodedHeldKey = playback_skin.HeldSkinPackage(
      spec: package.manifest.seekbar,
      assets: package.assets,
      dpr: norm,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final data = _resolveData(context);

    final body = _fullscreen
        ? _buildStageArea(context, l10n, data, desktop: desktop)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: desktop
                      ? KLayout.gutterDesktop
                      : KLayout.gutterMobile,
                ),
                child: PageHeader(
                  title: l10n.skinsPreviewTitle,
                  onBack: _handleBack,
                  backTooltip: l10n.tooltipBack,
                  actions: [
                    if (data.isInstalled && data.installId != null)
                      KIconButton(
                        icon: KIcons.delete,
                        tooltip: l10n.skinsSeekBarRemove,
                        padding: desktop
                            ? _desktopHeaderActionPadding
                            : _mobileHeaderActionPadding,
                        onPressed: _busyAction
                            ? null
                            : () => unawaited(
                                _removeInstalled(data.installId!, data.name),
                              ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: KPreviewSplitLayout(
                  stage: _buildStageArea(context, l10n, data, desktop: desktop),
                  panel: _buildPanel(context, l10n, data, desktop: desktop),
                ),
              ),
            ],
          );

    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _fullscreen) {
          setState(() => _fullscreen = false);
        }
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _handleBack,
        },
        child: Focus(
          autofocus: true,
          canRequestFocus: true,
          child: Material(
            color: Theme.of(context).colorScheme.surface,
            child: SafeArea(bottom: false, child: body),
          ),
        ),
      ),
    );
  }

  Widget _buildStageArea(
    BuildContext context,
    AppLocalizations l10n,
    _PreviewViewData data, {
    required bool desktop,
  }) {
    final stageTheme = buildHilodyTheme(
      brightness: _previewDark ? Brightness.dark : Brightness.light,
    );
    return Theme(
      data: stageTheme,
      child: Builder(
        builder: (context) {
          final scheme = Theme.of(context).colorScheme;
          final text = Theme.of(context).textTheme;
          if (_preparing) {
            final label = switch (widget.target) {
              FileSkinPreviewTarget() => l10n.skinsPreviewLoadingFile,
              CatalogSkinPreviewTarget(:final item) when item.size != null =>
                l10n.skinsPreviewLoading(formatPackageSize(item.size!)),
              _ => l10n.skinsPreviewLoadingFile,
            };
            return ColoredBox(
              color: scheme.surface,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: KSpace.x4,
                  children: [
                    const CircularProgressIndicator(),
                    Text(
                      label,
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          if (_downloadFailed || data.draw == null) {
            return ColoredBox(
              color: scheme.surface,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(KSpace.x6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: KSpace.x3,
                    children: [
                      Icon(
                        data.isInstalled
                            ? KIcons.errorCircle
                            : KIcons.offlineNetwork,
                        size: KIconSize.xl,
                        color: scheme.onSurfaceVariant,
                      ),
                      Text(
                        data.isInstalled
                            ? l10n.skinsSeekBarUnreadableTitle
                            : l10n.skinsPreviewLoadFailed,
                        style: text.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                      if (!data.isInstalled)
                        FilledButton.tonal(
                          onPressed: () => _startPrepare(),
                          child: Text(l10n.pluginsRetry),
                        ),
                    ],
                  ),
                ),
              ),
            );
          }
          return SkinPreviewStage(
            clock: _clock,
            draw: data.draw!,
            decoded: data.decoded,
            trackIndex: _trackIndex,
            onPrevTrack: () => setState(
              () => _trackIndex =
                  (_trackIndex - 1 + samplePreviewTracks.length) %
                  samplePreviewTracks.length,
            ),
            onNextTrack: () => setState(
              () =>
                  _trackIndex = (_trackIndex + 1) % samplePreviewTracks.length,
            ),
            hasWaveform: _hasWaveform,
            fullscreen: _fullscreen,
            onToggleFullscreen: () =>
                setState(() => _fullscreen = !_fullscreen),
          );
        },
      ),
    );
  }

  Widget _buildPanel(
    BuildContext context,
    AppLocalizations l10n,
    _PreviewViewData data, {
    required bool desktop,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final waiting = _preparing || _downloadFailed;
    final waveBased =
        data.draw != null && waveSeekBarStyles.contains(data.draw!.base);

    final metaParts = <String>[
      if (data.fileName != null)
        l10n.skinsPreviewFromFile(data.fileName!)
      else ...[
        if (data.author.isNotEmpty) data.author,
        if (data.version != null) l10n.skinsPreviewMetaVersion(data.version!),
      ],
      if (data.size != null) formatPackageSize(data.size!),
      if (data.externalRepoName != null)
        l10n.skinsFromRepo(data.externalRepoName!),
    ];

    final content = SingleChildScrollView(
      padding: desktop
          ? const EdgeInsets.fromLTRB(KSpace.x6, 0, KSpace.x6, KSpace.x6)
          : EdgeInsets.fromLTRB(
              KSpace.x6,
              KSpace.x4,
              KSpace.x6,
              KSpace.x6 + bottomInset,
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.x3,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: KSpace.x1,
            children: [
              Text(
                data.name,
                style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (metaParts.isNotEmpty)
                Text(
                  metaParts.join(' · '),
                  style: text.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          if (data.description.isNotEmpty)
            Text(data.description, style: text.bodyMedium),
          if (data.warnings.isNotEmpty)
            SkinWarningsRow(warnings: data.warnings),
          if (!waiting && data.draw != null) ...[
            _controlsRow(l10n: l10n, desktop: desktop, waveBased: waveBased),
          ],
          _actionButtons(l10n, data, waiting: waiting),
        ],
      ),
    );

    if (desktop) return content;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.vertical(top: KRadius.xl.topLeft),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }

  Widget _controlsRow({
    required AppLocalizations l10n,
    required bool desktop,
    required bool waveBased,
  }) {
    final themeSeg = KSegmented<bool>(
      semanticLabel: l10n.skinsPreviewThemeLabel,
      value: _previewDark,
      onChanged: (dark) => setState(() => _previewDark = dark),
      segments: [
        KSegment(value: false, label: l10n.skinsPreviewThemeLight),
        KSegment(value: true, label: l10n.skinsPreviewThemeDark),
      ],
    );
    if (!waveBased) return themeSeg;
    final waveSeg = KSegmented<bool>(
      semanticLabel: l10n.skinsPreviewWaveLabel,
      value: _hasWaveform,
      onChanged: (v) => setState(() => _hasWaveform = v),
      segments: [
        KSegment(value: true, label: l10n.skinsPreviewWaveYes),
        KSegment(value: false, label: l10n.skinsPreviewWaveNo),
      ],
    );
    if (desktop || isLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.x2,
        children: [themeSeg, waveSeg],
      );
    }
    return Row(
      spacing: KSpace.x2,
      children: [
        Expanded(flex: 4, child: themeSeg),
        Expanded(flex: 5, child: waveSeg),
      ],
    );
  }

  Widget _actionButtons(
    AppLocalizations l10n,
    _PreviewViewData data, {
    required bool waiting,
  }) {
    if (_busyAction) {
      return FilledButton(
        onPressed: null,
        child: Text(
          data.hasUpdate
              ? l10n.skinsPreviewUpdating
              : l10n.skinsPreviewInstalling,
        ),
      );
    }
    if (!data.isInstalled) {
      final canInstall = !waiting && (_held != null || _previewPackage != null);
      return FilledButton(
        onPressed: canInstall ? () => unawaited(_installAndUse()) : null,
        child: Text(l10n.skinsPreviewInstallAndUse),
      );
    }
    final installId = data.installId!;
    if (data.hasUpdate) {
      return Wrap(
        spacing: KSpace.x2,
        runSpacing: KSpace.x2,
        children: [
          FilledButton(
            onPressed: () => unawaited(_updateInstalled(installId, data.name)),
            child: Text(
              l10n.skinsPreviewUpdateTo(
                data.updateVersion ?? (data.version ?? 1) + 1,
              ),
            ),
          ),
          if (data.inUse)
            FilledButton.tonal(
              onPressed: null,
              child: Text(l10n.skinsPreviewInUse),
            )
          else
            FilledButton.tonal(
              onPressed: data.draw == null
                  ? null
                  : () => _useInstalled(installId, data.name),
              child: Text(l10n.skinsPreviewUse),
            ),
        ],
      );
    }
    if (data.inUse) {
      return FilledButton(onPressed: null, child: Text(l10n.skinsPreviewInUse));
    }
    return FilledButton(
      onPressed: data.draw == null
          ? null
          : () => _useInstalled(installId, data.name),
      child: Text(l10n.skinsPreviewUse),
    );
  }

  _PreviewViewData _resolveData(BuildContext context) {
    final choice = ref.watch(seekStyleChoiceProvider);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final installedId = _installedId;

    if (installedId != null) {
      final storeItems = ref.watch(skinStoreItemsProvider).value ?? const [];
      final storeItem = storeItems
          .where((i) => i.installId == installedId)
          .firstOrNull;
      final installedList = ref.watch(installedSkinsProvider).value ?? const [];
      final installedView =
          storeItem?.installed ??
          installedList.where((v) => v.installId == installedId).firstOrNull;
      final runtimeStyle = ref.watch(
        installedSkinSeekStylesProvider.select(
          (s) => s.value?.byId[installedId],
        ),
      );

      final heldPackage = _held?.package ?? _previewPackage;
      final manifest = installedView?.manifest ?? heldPackage?.manifest;
      final style =
          runtimeStyle ??
          (installedView != null && installedView.isDrawable && manifest != null
              ? InstalledSkinSeekStyle(
                  installId: installedView.installId,
                  name: installedView.name,
                  version: installedView.version,
                  sha256: '',
                  revision: installedView.updatedAt,
                  author: installedView.author,
                  description: installedView.description,
                  spec: manifest.seekbar,
                  readAsset: installedView.packageDir == null
                      ? null
                      : (name) => _ops.readInstalledAsset(
                          installedView.installId,
                          installedView.packageDir!,
                          name,
                        ),
                )
              : heldPackage != null && manifest != null
              ? InstalledSkinSeekStyle(
                  installId: installedId,
                  name: manifest.name,
                  version: manifest.version,
                  sha256: heldPackage.sha256,
                  revision: 0,
                  author: manifest.author,
                  description: manifest.description,
                  spec: manifest.seekbar,
                )
              : null);

      final draw = style != null && style.isReadable
          ? seekStyleDrawOf(DrawnSkin(style), SeekStyleTuning.empty)
          : null;
      final decoded = style != null && style.isReadable
          ? (runtimeStyle != null || installedView != null
                ? ref.watch(
                    playback_skin.seekSkinStyleProvider(
                      playback_skin.seekSkinStyleKey(style, dpr),
                    ),
                  )
                : heldPackage != null
                ? ref.watch(
                    playback_skin.packageSkinProvider(
                      _packageDecodeKeyFor(
                        heldPackage,
                        _held?.token ?? heldPackage,
                        dpr,
                      ),
                    ),
                  )
                : null)
          : null;

      final repoUrl = storeItem?.sourceRepoUrl ?? installedView?.repoUrl;
      final externalRepo =
          storeItem?.sourceRepoName != null && !isHilodySkinRepo(repoUrl)
          ? storeItem!.sourceRepoName
          : null;

      final hasUpdate =
          storeItem?.state == SkinStoreItemState.updateAvailable ||
          (runtimeStyle?.hasUpdate ?? false);

      return _PreviewViewData(
        installId: installedId,
        isInstalled: true,
        inUse: choice == SkinSeekStyle(installedId),
        hasUpdate: hasUpdate,
        updateVersion: hasUpdate ? storeItem?.version : null,
        name:
            storeItem?.name ??
            installedView?.name ??
            runtimeStyle?.name ??
            manifest?.name ??
            installedId,
        author:
            storeItem?.author ??
            installedView?.author ??
            runtimeStyle?.author ??
            manifest?.author ??
            '',
        description:
            storeItem?.description ??
            installedView?.description ??
            runtimeStyle?.description ??
            manifest?.description ??
            '',
        version:
            installedView?.version ??
            storeItem?.installedVersion ??
            runtimeStyle?.version ??
            manifest?.version,
        size: installedView?.size ?? storeItem?.size ?? heldPackage?.size,
        externalRepoName: externalRepo,
        warnings:
            installedView?.warnings ??
            heldPackage?.warnings ??
            SkinWarnings.empty,
        draw: draw,
        decoded: decoded,
      );
    }

    // Uninstalled catalog skin or local .zip file.
    final held = _held;
    final previewPackage = held?.package ?? _previewPackage;
    final previewInstallId = held?.installId ?? _previewInstallId;
    final SkinManifest? manifest = previewPackage?.manifest;
    SeekStyleDraw? draw;
    AsyncValue<playback_skin.DecodedSkin>? decoded;
    if (previewPackage != null && manifest != null) {
      final tempStyle = InstalledSkinSeekStyle(
        installId: previewInstallId ?? '',
        name: manifest.name,
        version: manifest.version,
        sha256: previewPackage.sha256,
        revision: 0,
        author: manifest.author,
        description: manifest.description,
        spec: manifest.seekbar,
      );
      draw = seekStyleDrawOf(DrawnSkin(tempStyle), SeekStyleTuning.empty);
      decoded = ref.watch(
        playback_skin.packageSkinProvider(
          _packageDecodeKeyFor(
            previewPackage,
            held?.token ?? previewPackage,
            dpr,
          ),
        ),
      );
    }

    switch (widget.target) {
      case FileSkinPreviewTarget(:final document):
        return _PreviewViewData(
          installId: previewInstallId,
          isInstalled: false,
          inUse: false,
          hasUpdate: false,
          name: manifest?.name ?? document.name,
          author: manifest?.author ?? '',
          description: manifest?.description ?? '',
          version: manifest?.version,
          size: previewPackage?.size,
          fileName: document.name,
          warnings: previewPackage?.warnings ?? SkinWarnings.empty,
          draw: draw,
          decoded: decoded,
        );
      case CatalogSkinPreviewTarget(:final item):
        final externalRepo =
            item.sourceRepoName != null && !isHilodySkinRepo(item.sourceRepoUrl)
            ? item.sourceRepoName
            : null;
        return _PreviewViewData(
          installId: previewInstallId ?? item.installId,
          isInstalled: false,
          inUse: false,
          hasUpdate: false,
          name: manifest?.name ?? item.name,
          author: manifest?.author ?? item.author,
          description: manifest?.description ?? item.description,
          version: manifest?.version ?? item.version,
          size: previewPackage?.size ?? item.size,
          externalRepoName: externalRepo,
          warnings: previewPackage?.warnings ?? SkinWarnings.empty,
          draw: draw,
          decoded: decoded,
        );
      case InstalledSkinPreviewTarget(:final installId):
        return _PreviewViewData(
          installId: installId,
          isInstalled: true,
          inUse: false,
          hasUpdate: false,
          name: installId,
          author: '',
          description: '',
          warnings: SkinWarnings.empty,
        );
    }
  }
}

class _PreviewViewData {
  const _PreviewViewData({
    required this.installId,
    required this.isInstalled,
    required this.inUse,
    required this.hasUpdate,
    required this.name,
    required this.author,
    required this.description,
    required this.warnings,
    this.updateVersion,
    this.version,
    this.size,
    this.externalRepoName,
    this.fileName,
    this.draw,
    this.decoded,
  });

  final String? installId;
  final bool isInstalled;
  final bool inUse;
  final bool hasUpdate;
  final int? updateVersion;
  final String name;
  final String author;
  final String description;
  final int? version;
  final int? size;
  final String? externalRepoName;
  final String? fileName;
  final SkinWarnings warnings;
  final SeekStyleDraw? draw;
  final AsyncValue<playback_skin.DecodedSkin>? decoded;
}
