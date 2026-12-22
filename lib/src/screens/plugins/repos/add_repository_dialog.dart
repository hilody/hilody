import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/install/repo_results.dart';
import '../../../plugins/state/store_ops.dart';
import '../../../plugins/state/store_view_models.dart';
import '../common/plugin_labels.dart';

final _log = Logger('plugins.repositories');

/// Opens the "Thêm repository" dialog, with [initialUrl] already in the
/// field (the install-from-link flow hands over a `plugins.json` link). On
/// success it closes and says "Đã thêm {tên} · n plugin".
Future<void> showAddRepositoryDialog(
  BuildContext context, {
  String initialUrl = '',
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  final added = await showKDialog<({String name, int plugins, int skins})>(
    context,
    maxWidth: KLayout.dialog,
    builder: (_) => _AddRepositoryDialog(initialUrl: initialUrl),
  );
  if (added == null) return;
  showAppSnackBarOn(
    messenger,
    l10n.pluginsAddedRepo(
      repoCountsLabel(l10n, added.plugins, added.skins),
      added.name,
    ),
  );
}

class _AddRepositoryDialog extends ConsumerStatefulWidget {
  const _AddRepositoryDialog({required this.initialUrl});

  final String initialUrl;

  @override
  ConsumerState<_AddRepositoryDialog> createState() => _AddDialogState();
}

class _AddDialogState extends ConsumerState<_AddRepositoryDialog>
    with KModalCloseOnce<_AddRepositoryDialog> {
  late final _url = TextEditingController(text: widget.initialUrl);

  /// Locks the route in the very frame a submit starts ([KBusyModalScope]).
  final _loading = ValueNotifier(false);
  String? _error;

  @override
  void dispose() {
    _loading.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _url.text.trim();
    if (_loading.value || text.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _loading.value = true;
      _error = null;
    });
    final ops = ref.read(storeOpsProvider);
    RepoAddResult result;
    try {
      result = await ops.add(text);
    } on Object catch (error) {
      // The type only: the message may hold the address.
      _log.warning('Adding a repository failed: ${error.runtimeType}');
      result = const RepoAddFailed(RepoError.storageFailed);
    }
    if (!mounted) return;
    switch (result) {
      case final RepoAddFailed failed:
        setState(() {
          _loading.value = false;
          _error = addRepoFailureText(l10n, failed);
        });
      case RepoAdded(:final repoId):
        RepoView? repo;
        try {
          repo = await ops.describe(repoId);
        } on Object catch (error) {
          // It is added: close and name it by its address.
          _log.warning(
            'Reading the added repository failed: ${error.runtimeType}',
          );
        }
        requestModalClose((
          name: repo?.name ?? text,
          plugins: repo?.pluginCount ?? 0,
          skins: repo?.skinCount ?? 0,
        ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final loading = _loading.value;
    return KBusyModalScope(
      busy: _loading,
      child: KInputDialog(
        busy: loading,
        title: Text(l10n.pluginsAddRepository),
        content: KTextFieldRow(
          label: l10n.pluginsAddDialogUrlLabel,
          controller: _url,
          hint: l10n.pluginsAddDialogUrlHint,
          helper: l10n.pluginsAddDialogHelper,
          error: _error,
          enabled: !loading,
          autofocus: true,
          latin: KLatinInput.url,
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(
            onPressed: loading ? null : () => Navigator.of(context).maybePop(),
            child: Text(l10n.pluginsCancel),
          ),
          ListenableBuilder(
            listenable: _url,
            builder: (context, _) => FilledButton(
              onPressed: loading || _url.text.trim().isEmpty ? null : _submit,
              child: loading
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: KSpace.x2,
                      children: [
                        const SizedBox.square(
                          dimension: KIconSize.sm,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        Text(l10n.pluginsAddDialogLoading),
                      ],
                    )
                  : Text(l10n.pluginsAddDialogConfirm),
            ),
          ),
        ],
      ),
    );
  }
}
