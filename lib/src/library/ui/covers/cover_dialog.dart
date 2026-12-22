import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../state/covers/cover_dialog_controller.dart';
import '../../state/covers/cover_dialog_options.dart';
import '../../state/covers/cover_draft.dart';
import '../../state/covers/cover_texts.dart';
import '../../state/custom_cover_providers.dart';
import 'cover_dialog_footer.dart';
import 'cover_dialog_head.dart';
import 'cover_hint_line.dart';
import 'cover_option_rows.dart';
import 'cover_preview_frame.dart';
import 'cover_small_image_card.dart';

/// The "Ảnh bìa" dialog (04d) for an album, artist or playlist.
///
/// Save mode ([formMode] false): Lưu writes the cover through a save job that
/// outlives this route and reports on [messenger]. Form mode: Chọn pops a
/// [CoverDraft] and writes nothing. [messenger] and [texts] are taken from the
/// root before the route opens, so they stay valid after it closes.
class CoverDialog extends ConsumerStatefulWidget {
  const CoverDialog({
    super.key,
    required this.kind,
    required this.itemKey,
    required this.messenger,
    required this.texts,
    this.formMode = false,
    this.draft,
  });

  final CustomCoverKind kind;
  final String itemKey;
  final ScaffoldMessengerState messenger;
  final CoverTexts texts;
  final bool formMode;
  final CoverDraft? draft;

  @override
  ConsumerState<CoverDialog> createState() => _CoverDialogState();
}

class _CoverDialogState extends ConsumerState<CoverDialog> {
  /// The messenger inside the dialog: errors raised while it is open show
  /// there, above the modal (the root messenger draws under it).
  final _inner = GlobalKey<ScaffoldMessengerState>();

  /// The album suggestions show all rows instead of the first few.
  bool _suggestionsExpanded = false;

  /// Scrolls the body back to the preview after an image is read.
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Brings the preview frame into view: animated, or at once when the
  /// platform asks for no animations.
  void _scrollToPreview() {
    if (!_scroll.hasClients || _scroll.offset == 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(0, duration: KMotion.normal, curve: KMotion.emphasized);
    }
  }

  CoverDialogArgs get _args =>
      (kind: widget.kind, itemKey: widget.itemKey, draft: widget.draft);

  CoverDialogController get _ctl =>
      ref.read(coverDialogControllerProvider(_args).notifier);

  Future<void> _confirm() async {
    final navigator = Navigator.of(context);
    // This dialog's own route: when the user closed the dialog while the work
    // ran, `navigator.pop` would pop the page under it (the menu, the Edit
    // playlist dialog) instead.
    final route = ModalRoute.of(context);
    bool stillOpen() => mounted && (route?.isCurrent ?? false);
    final ctl = _ctl;
    if (widget.formMode) {
      final draft = await ctl.toDraft();
      if (draft == null) return;
      if (stillOpen()) {
        navigator.pop(draft);
      } else {
        // Closed meanwhile: nobody will hold the draft's temp files.
        await draft.discard();
      }
      return;
    }
    final saved = await ctl.save(
      messenger: widget.messenger,
      openMessenger: () => _inner.currentState,
      texts: widget.texts,
    );
    if (saved && stillOpen()) navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final provider = coverDialogControllerProvider(_args);
    final s = ref.watch(provider);
    ref.listen(provider.select((s) => s.error), (_, error) {
      if (error == null) return;
      showAppSnackBarOn(
        _inner.currentState ?? widget.messenger,
        widget.texts.errorFor(error.cause),
      );
      _ctl.clearError();
    });
    // A picked (or dropped) image became ready: show its preview.
    ref.listen(provider.select((s) => s.picked?.preview), (before, after) {
      if (after != null && !identical(before, after)) _scrollToPreview();
    });
    final ctl = _ctl;
    // The list could not be read: a picked image would have nowhere to go.
    final failed = s.options.hasError && !s.options.hasValue;
    final picked = s.chosenPicked?.preview;
    // Slivers: the album rows are built lazily. The body fits its content
    // (shrink-wrapped) until the list is expanded, then it fills the room it
    // has and scrolls.
    final body = CustomScrollView(
      controller: _scroll,
      shrinkWrap: !_suggestionsExpanded,
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const KGap(KSpace.x3),
              Center(
                child: CoverPreviewFrame(
                  kind: widget.kind,
                  itemKey: widget.itemKey,
                  state: s,
                  onOffset: ctl.setOffset,
                  onDrop: ctl.drop,
                  canDrop: !failed,
                ),
              ),
              CoverHintLine(kind: widget.kind, state: s),
              // The preview block's 8 dp bottom padding.
              const KGap(KSpace.x2),
              if (picked != null &&
                  (picked.width < smallCoverSide ||
                      picked.height < smallCoverSide))
                CoverSmallImageCard(width: picked.width, height: picked.height),
            ],
          ),
        ),
        // Row edges (full-bleed in the sheet, inset in the dialog) come from
        // the host (showKSheet).
        CoverOptionRows(
          kind: widget.kind,
          itemKey: widget.itemKey,
          state: s,
          suggestionsExpanded: _suggestionsExpanded,
          onToggleSuggestions: () =>
              setState(() => _suggestionsExpanded = !_suggestionsExpanded),
          onSelect: ctl.select,
          onRetry: () => ref.invalidate(
            coverDialogOptionsProvider((
              kind: widget.kind,
              itemKey: widget.itemKey,
            )),
          ),
        ),
        const SliverToBoxAdapter(child: KGap(KSpace.x2)),
      ],
    );
    // The sheet keeps its height when the content gets shorter: the spare room
    // goes above the footer.
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CoverDialogHead(
                itemName: s.options.value?.itemName ?? '',
                saving: s.saving,
                onPick: s.saving || failed
                    ? null
                    : () =>
                          ctl.pick(dialogLabel: widget.texts.linuxDialogLabel),
              ),
              Flexible(child: body),
            ],
          ),
        ),
        CoverDialogFooter(
          kind: widget.kind,
          formMode: widget.formMode,
          enabled: s.changed,
          saving: s.saving,
          onCancel: () => Navigator.of(context).pop(),
          onConfirm: _confirm,
        ),
      ],
    );
    // The Scaffold is only a host for the snack bars: it sits over the
    // content, takes no pointer input and paints nothing.
    final l10n = AppLocalizations.of(context);
    return KSheetDiscardGuard(
      needed: s.changed && !s.saving,
      ask: () => confirmAction(
        context,
        title: l10n.playlistDiscardTitle,
        confirmLabel: l10n.playlistDiscardConfirm,
        cancelLabel: l10n.playlistDiscardKeep,
        destructive: true,
      ),
      child: ScaffoldMessenger(
        key: _inner,
        child: Stack(
          // The column needs the sheet's kept (minimum) height.
          fit: StackFit.passthrough,
          children: [
            column,
            const Positioned.fill(
              child: IgnorePointer(
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  body: SizedBox.shrink(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
