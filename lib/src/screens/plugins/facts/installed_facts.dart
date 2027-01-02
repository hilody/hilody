import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/state/plugin_facts_provider.dart';
import '../../../plugins/state/plugin_page_provider.dart';
import '../common/plugin_icon.dart';
import 'facts_rows.dart';

/// The "Dữ kiện tĩnh" row of the plugin page: a summary that opens the facts
/// of the installed package.
class InstalledFactsRow extends ConsumerWidget {
  const InstalledFactsRow({super.key, required this.data});

  final PluginPageData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final facts = ref.watch(installedFactsProvider(data.row));
    final view = facts.value;
    final summary = view == null ? null : factsSummary(l10n, view.facts);
    if (view == null || summary == null) {
      // Nothing to open: no chevron.
      return SetupRowFrame(
        leading: const Icon(KIcons.staticFacts),
        title: Text(l10n.pluginsPkgFacts),
        subtitle: Text(
          facts.isLoading
              ? l10n.pluginsFactsReading
              : l10n.pluginsFactsUnreadable,
        ),
      );
    }
    return SetupValueRow(
      icon: KIcons.staticFacts,
      title: Text(l10n.pluginsPkgFacts),
      value: Text(
        summary.text,
        style: summary.flag
            ? TextStyle(color: Theme.of(context).colorScheme.error)
            : null,
      ),
      onTap: () => unawaited(_showFacts(context, data, view)),
    );
  }
}

Future<void> _showFacts(
  BuildContext context,
  PluginPageData data,
  PackageFactsView view,
) {
  final page = _FactsPage(data: data, view: view);
  if (FormFactor.of(context) == FormFactor.mobile) {
    return showKFullPage<void>(
      context,
      fullscreenDialog: true,
      builder: (_) => Scaffold(body: SafeArea(child: page)),
    );
  }
  return showKDialog<void>(
    context,
    maxWidth: _FactsPage.boxWidth,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.symmetric(vertical: 24),
      constraints: const BoxConstraints(
        maxWidth: _FactsPage.boxWidth,
        maxHeight: _FactsPage.boxMaxHeight,
      ),
      child: page,
    ),
  );
}

class _FactsPage extends StatelessWidget {
  const _FactsPage({required this.data, required this.view});

  static const double boxWidth = 560;
  static const double boxMaxHeight = 760;

  final PluginPageData data;
  final PackageFactsView view;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x5,
            KSpace.x4,
            KSpace.x3,
            KSpace.x3,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: KSpace.x3,
            children: [
              PluginIcon(
                installId: data.row.installId,
                kind: data.kind,
                dimension: 40,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Semantics(
                            header: true,
                            child: Text(
                              l10n.pluginsPkgFacts,
                              style: pickerTitleStyle(text),
                            ),
                          ),
                        ),
                        KHelpIcon(
                          message: l10n.pluginsFactsHint,
                          tooltip: l10n.pluginsPkgFacts,
                          title: l10n.pluginsPkgFacts,
                        ),
                      ],
                    ),
                    Text(
                      l10n.pluginsFactsInstalled(
                        data.row.name,
                        data.row.version,
                      ),
                      style: text.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              KIconButton(
                icon: KIcons.close,
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: () => Navigator.maybePop(context),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x5,
              0,
              KSpace.x5,
              KSpace.x5,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: KSpace.x2,
              children: [
                SetupCard(children: factsRows(context, view)),
                FactsHashLine(view: view, installed: true),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
