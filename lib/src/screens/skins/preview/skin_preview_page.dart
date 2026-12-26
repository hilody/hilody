import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/leave_page.dart';
import '../../../platform/state/document_picker_provider.dart';
import '../../../plugins/domain/skins/skin_install_result.dart';
import '../../../plugins/state/skins/skin_ops.dart';
import '../../settings/ui/appearance/seek_bar_preview_clock.dart';
import '../problems/skin_problem_dialog.dart';
import '../skin_paths.dart';
import '../state/skin_install_and_use_provider.dart';
import '../state/skin_preview_view_provider.dart';
import 'skin_preview_actions.dart';
import 'skin_preview_export_flow.dart';
import 'skin_preview_panel.dart';
import 'skin_preview_session.dart';
import 'skin_preview_stage.dart';
import 'skin_preview_stage_area.dart';
import 'skin_preview_target.dart';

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
  late final SkinPreviewSession _session = SkinPreviewSession(
    target: widget.target,
    ops: _ops,
    onPrepareDialog: _handlePrepareDialog,
  );

  bool _darkInitialized = false;
  bool _previewDark = false;
  bool _hasWaveform = true;
  bool _translated = false;
  bool _fullscreen = false;
  bool _exporting = false;
  int _trackIndex = 0;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSession);
    if (_session.needsPrepare) _session.startPrepare();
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
    _session
      ..removeListener(_onSession)
      ..dispose();
    _clock.dispose();
    super.dispose();
  }

  void _onSession() {
    if (mounted) setState(() {});
  }

  Future<void> _handlePrepareDialog(SkinPrepareDialogEvent event) async {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    switch (event) {
      case SkinPrepareFailureEvent(:final error):
        final (subject, isFile) = previewTargetSubject(widget.target);
        final problem = skinProblemOfPrepareFailure(
          l10n,
          error,
          subject: subject,
          isFile: isFile,
        );
        if (problem != null) {
          await showSkinProblemDialog(context, problem);
          if (mounted) _popWhenShown();
        } else {
          _session.markDownloadFailed();
        }
      case SkinPrepareHeldProblemEvent(:final held):
        final repoLabel = switch (widget.target) {
          CatalogSkinPreviewTarget(:final item) => item.sourceRepoName,
          _ => null,
        };
        final problem = skinProblemOfHeld(l10n, held, repoLabel: repoLabel);
        var retry = false;
        try {
          if (problem == null) return;
          retry = await showSkinProblemDialog(context, problem);
        } finally {
          // Also when the page is gone by the time the dialog closes.
          _session.discardHeld(held.token);
        }
        if (!mounted) return;
        if (retry && problem.held != null) {
          _session.startPrepare(overrideOp: _session.prepareAfterRefresh(held));
        } else {
          _popWhenShown();
        }
    }
  }

  /// The user asked to leave, so this page is on top.
  void _pop() {
    _session.cancelPrepare();
    leavePage(context, fallback: SkinPaths.store);
  }

  /// Leaving after a wait, when the user may be elsewhere.
  void _popWhenShown() {
    _session.cancelPrepare();
    leavePageWhenShown(context, fallback: SkinPaths.store);
  }

  void _handleBack() {
    if (_fullscreen) {
      setState(() => _fullscreen = false);
      return;
    }
    _pop();
  }

  Future<void> _installAndUse(List<String> parts, {required bool set}) async {
    final outcome = await _session.installHeld(
      installAndUse: (token) => ref
          .read(skinInstallAndUseProvider)
          .installAndUse(token, parts: parts, set: set),
      onReadyInstall: () => _installAndUse(parts, set: set),
    );
    if (outcome == null || !mounted) return;
    final (installOutcome, name) = outcome;
    switch (installOutcome.result) {
      case SkinInstalled():
        if (installOutcome.used case final used?) {
          showUsedSkinSnackBar(context, name: name!, used: used);
        }
      case final SkinInstallRefused refused:
        await showRefusedSkinInstallDialog(
          context,
          refused,
          target: widget.target,
        );
      case SkinInstallPrepareFailed():
        break;
    }
  }

  Future<void> _removeInstalled(String installId, String name) async {
    final removed = await removeSkinFromPreview(
      context,
      _ops,
      installId: installId,
      name: name,
    );
    if (removed && mounted) _popWhenShown();
  }

  Future<void> _exportPreview(SkinPreviewViewData data) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await exportSkinPreviewZip(
        context,
        data: data,
        previewPackage: _session.previewPackage,
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final data = ref.watch(
      skinPreviewViewProvider(
        SkinPreviewInput(
          target: widget.target,
          dpr: dpr,
          installedIdAfterInstall: _session.installedIdAfterInstall,
          previewPackage: _session.previewPackage,
          previewInstallId: _session.previewInstallId,
          packageDecodeKey: _session.decodeKeyFor(dpr),
        ),
      ),
    );
    // Before the stage is built, so before anything listens to the clock.
    if (data.partPreview case final part?) _clock.play(part.length);
    final showExport = ref.watch(documentPickerSupportedProvider);
    final decodedReady =
        data.decoded != null &&
        !data.decoded!.isLoading &&
        data.decoded!.hasValue;
    final canExport =
        !data.broken &&
        !_session.preparing &&
        !_session.downloadFailed &&
        !_session.busyAction &&
        !_exporting &&
        // Every part of a set, or none: never a zip short of its seek bar.
        (data.draw == null
            ? data.partPreview != null && !data.set.contains('seekbar')
            : decodedReady);
    final stage = SkinPreviewStageArea(
      target: widget.target,
      data: data,
      clock: _clock,
      previewDark: _previewDark,
      preparing: _session.preparing,
      downloadFailed: _session.downloadFailed,
      progress: _session.progress,
      onCancelPrepare: _pop,
      trackIndex: _trackIndex,
      hasWaveform: _hasWaveform,
      translated: _translated,
      fullscreen: _fullscreen,
      onRetryPrepare: _session.startPrepare,
      onPrevTrack: () => setState(
        () => _trackIndex =
            (_trackIndex - 1 + samplePreviewTracks.length) %
            samplePreviewTracks.length,
      ),
      onNextTrack: () => setState(
        () => _trackIndex = (_trackIndex + 1) % samplePreviewTracks.length,
      ),
      onToggleFullscreen: () => setState(() => _fullscreen = !_fullscreen),
    );
    final body = _fullscreen
        ? stage
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: KLayout.gutterOf(context),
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
                        onPressed: _session.busyAction || _exporting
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
                  stage: stage,
                  minStageHeight: data.partPreview == null
                      ? KPreviewSplitLayout.defaultMinStageHeight
                      : skinPartStageMinHeight,
                  panel: SkinPreviewPanel(
                    data: data,
                    desktop: desktop,
                    waiting: _session.preparing || _session.downloadFailed,
                    busyAction: _session.busyAction,
                    canInstall: _session.canInstall,
                    previewDark: _previewDark,
                    hasWaveform: _hasWaveform,
                    translated: _translated,
                    onTranslatedChanged: (v) => setState(() => _translated = v),
                    onPreviewDarkChanged: (v) =>
                        setState(() => _previewDark = v),
                    onHasWaveformChanged: (v) =>
                        setState(() => _hasWaveform = v),
                    onInstallAndUse: (parts) => unawaited(
                      _installAndUse(parts, set: data.set.isNotEmpty),
                    ),
                    onUseInstalled: (id, name, parts) => useSkinFromPreview(
                      context,
                      installId: id,
                      name: name,
                      parts: parts,
                      set: data.set.isNotEmpty,
                    ),
                    onUpdateInstalled: (id, name) => unawaited(
                      _session.runBusy(
                        () => updateSkinFromPreview(
                          context,
                          _ops,
                          installId: id,
                          name: name,
                        ),
                      ),
                    ),
                    showExport: showExport,
                    canExport: canExport,
                    onExportPreview: () => unawaited(_exportPreview(data)),
                  ),
                ),
              ),
            ],
          );

    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        // The system back gesture does not go through [_pop].
        if (didPop) _session.cancelPrepare();
        if (!didPop && _fullscreen) setState(() => _fullscreen = false);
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
}
