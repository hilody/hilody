import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../domain/playlists/playlist_models.dart';
import 'edit_playlist_cover.dart';
import 'edit_playlist_fields.dart';
import 'edit_playlist_save.dart';
import 'playlist_dialog_actions.dart';
import 'playlist_form_model.dart';

/// Desktop card width: keeps the previous 540 dp card (old 620 minus 80 side
/// insets).
const _desktopCardWidth = 540.0;

/// "Sửa playlist": name, description and cover of [summary]. A full-screen
/// dialog on the mobile shell, a 540 dp dialog (cover left, fields right) on
/// the desktop shell. Back, close, Esc and the scrim drop unsaved edits.
///
/// Resolves to `true` when edits were saved, `false` when cancelled.
Future<bool> showEditPlaylistDialog(
  BuildContext context,
  PlaylistSummary summary,
) {
  assert(!summary.isFavorites, 'Favorites cannot be edited');
  final container = ProviderScope.containerOf(context);
  // Captured before any await: the toast outlives the page that asked.
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  final save = PlaylistEditSave(container, messenger, l10n, summary);
  if (FormFactor.of(context) == FormFactor.desktop) {
    var saved = false;
    return showKDialog<void>(
      context,
      maxWidth: _desktopCardWidth,
      builder: (_) => _DesktopEditDialog(
        summary: summary,
        save: save,
        onSaved: () => saved = true,
      ),
    ).then((_) => saved);
  }
  // Captured now: the caller's element may be gone when Save finishes.
  final navigator = Navigator.of(context, rootNavigator: true);
  ModalRoute<void>? dialogRoute;
  var saved = false;
  final form = PlaylistFormModel(
    name: summary.name,
    description: summary.description,
  );
  return showKFullScreenDialog<void>(
    context,
    title: l10n.playlistEditTitle,
    closeTooltip: l10n.playlistClose,
    actionLabel: l10n.playlistSave,
    actionEnabledListenable: form.valid,
    onAction: () async {
      // The dialog does not pop itself: close this dialog's own route (not
      // whatever is on top, e.g. a picker opened meanwhile) when the save says so.
      final route = dialogRoute;
      if (!await save.run(form)) return;
      saved = true;
      if (route == null || !route.isActive) return;
      if (route.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(route);
      }
    },
    body: (bodyContext) {
      dialogRoute = ModalRoute.of(bodyContext);
      return PlaylistFormOwner(
        model: form,
        child: _EditBody(summary: summary, form: form, coverSize: 120),
      );
    },
  ).then((_) => saved);
}

/// Cover, name and description. The cover sits on top on mobile and on the
/// left on desktop ([wide]).
class _EditBody extends StatelessWidget {
  const _EditBody({
    required this.summary,
    required this.form,
    required this.coverSize,
    this.wide = false,
  });

  final PlaylistSummary summary;
  final PlaylistFormModel form;
  final double coverSize;
  final bool wide;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: form.saving,
    builder: (context, saving, _) => _layout(!saving),
  );

  Widget _layout(bool enabled) {
    final cover = PlaylistCoverEditor(
      summary: summary,
      form: form,
      dimension: coverSize,
      enabled: enabled,
    );
    final fields = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlaylistNameField(
          controller: form.nameController,
          autofocus: true,
          enabled: enabled,
          textInputAction: TextInputAction.next,
        ),
        const KGap(KSpace.x3),
        PlaylistDescriptionField(
          controller: form.descriptionController,
          enabled: enabled,
        ),
        ValueListenableBuilder<bool>(
          valueListenable: form.failed,
          builder: (context, failed, _) => failed
              ? KErrorLine(AppLocalizations.of(context).playlistSaveFailed)
              : const SizedBox.shrink(),
        ),
      ],
    );
    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: coverSize, child: cover),
          const KGap(KSpace.x6),
          Expanded(child: fields),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.all(KSpace.x4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [cover, const KGap(KSpace.x5), fields],
      ),
    );
  }
}

class _DesktopEditDialog extends StatefulWidget {
  const _DesktopEditDialog({
    required this.summary,
    required this.save,
    required this.onSaved,
  });

  final PlaylistSummary summary;
  final PlaylistEditSave save;
  final VoidCallback onSaved;

  @override
  State<_DesktopEditDialog> createState() => _DesktopEditDialogState();
}

class _DesktopEditDialogState extends State<_DesktopEditDialog>
    with KModalCloseOnce<_DesktopEditDialog> {
  late final PlaylistFormModel _form = PlaylistFormModel(
    name: widget.summary.name,
    description: widget.summary.description,
  );

  /// Locks the route in the very frame a save starts ([KBusyModalScope]).
  final _busy = ValueNotifier(false);

  @override
  void dispose() {
    _busy.dispose();
    _form.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy.value || !_form.valid.value) return;
    setState(() => _busy.value = true);
    final close = await widget.save.run(_form);
    if (!mounted) return;
    setState(() => _busy.value = false);
    if (close) {
      widget.onSaved();
      requestModalClose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final busy = _busy.value;
    return KBusyModalScope(
      busy: _busy,
      child: AlertDialog(
        titleTextStyle: pickerTitleStyle(Theme.of(context).textTheme),
        scrollable: true,
        title: kModalTitleRow(
          context,
          Text(l10n.playlistEditTitle),
          busy: busy,
        ),
        // Full width: the dialog sizes to its content, which would otherwise
        // shrink to the text fields' intrinsic width.
        content: SizedBox(
          width: double.maxFinite,
          child: _EditBody(
            summary: widget.summary,
            form: _form,
            coverSize: 200,
            wide: true,
          ),
        ),
        actions: playlistDialogActions(
          context,
          confirmLabel: l10n.playlistSave,
          enabled: _form.valid,
          busy: busy,
          onConfirm: () => unawaited(_save()),
          onCancel: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }
}
