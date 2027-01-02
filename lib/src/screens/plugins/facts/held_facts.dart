import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/install/held_package.dart';
import '../../../plugins/state/plugin_facts_provider.dart';
import 'facts_rows.dart';

/// "Dữ kiện tĩnh" of the install / update screen. It only informs: [Cài] never
/// waits for it.
class HeldFacts extends ConsumerWidget {
  const HeldFacts({super.key, required this.held});

  final HeldPackage held;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final update = held.review is UpdateReview;
    final facts = ref.watch(heldFactsProvider(held));
    final view = facts.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.x2,
      children: [
        SetupSection(
          title: Text(
            update ? l10n.pluginsPkgFactsUpdate : l10n.pluginsPkgFacts,
          ),
          hint: l10n.pluginsFactsHint,
          hintTooltip: l10n.pluginsPkgFacts,
          hintTitle: l10n.pluginsPkgFacts,
          children: view == null
              ? [
                  SetupRowFrame(
                    title: Text(
                      facts.isLoading
                          ? l10n.pluginsFactsReading
                          : l10n.pluginsFactsUnreadable,
                    ),
                  ),
                ]
              : factsRows(context, view),
        ),
        if (view != null) ...[
          if (update && view.changes == null)
            Text(
              l10n.pluginsFactsNoCompare,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          FactsHashLine(view: view, installed: false),
        ],
      ],
    );
  }
}
