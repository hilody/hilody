import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/install/repo_results.dart';
import '../../../plugins/state/skins/skin_ops.dart';
import '../../../plugins/state/store_ops.dart';
import '../../plugins/common/plugin_labels.dart';

/// Full-width dashed row suggesting the official Hilody skins repository
/// (`hilody-skins`). Used in the empty skin store (below [Thêm repository]) and
/// in the empty Repositories page when opened from the skin store.
class HilodySkinSuggestionRow extends ConsumerStatefulWidget {
  const HilodySkinSuggestionRow({super.key});

  @override
  ConsumerState<HilodySkinSuggestionRow> createState() =>
      _HilodySkinSuggestionRowState();
}

class _HilodySkinSuggestionRowState
    extends ConsumerState<HilodySkinSuggestionRow> {
  var _adding = false;

  Future<void> _add() async {
    if (_adding) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    setState(() => _adding = true);
    final result = await ref.read(storeOpsProvider).add(hilodySkinsRepoUrl);
    if (mounted) setState(() => _adding = false);
    switch (result) {
      case RepoAdded():
        showAppSnackBarOn(messenger, l10n.skinsAddedHilodyRepo);
      case RepoAddFailed():
        showAppSnackBarOn(messenger, addRepoFailureText(l10n, result));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final radius = KRadius.lg.topLeft.x;
    return Semantics(
      button: true,
      enabled: !_adding,
      label: l10n.skinsSuggestHilodySemantics,
      child: DashedOutline(
        color: scheme.outline,
        radius: radius,
        child: ClipRRect(
          borderRadius: KRadius.lg,
          child: SetupRowFrame(
            enabled: !_adding,
            onTap: () => unawaited(_add()),
            leading: const SizedBox.square(
              dimension: KIconSize.lg,
              child: Icon(KIcons.repository),
            ),
            title: Text(
              l10n.skinsSuggestHilodyTitle,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: _adding
                    ? KRowColors.disabledTitle(
                        scheme,
                        Theme.of(context).brightness,
                      )
                    : scheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(l10n.skinsSuggestHilodySubtitle),
            trailing: _adding
                ? const SizedBox.square(
                    dimension: KIconSize.md,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(KIcons.add, color: scheme.primary),
          ),
        ),
      ),
    );
  }
}
