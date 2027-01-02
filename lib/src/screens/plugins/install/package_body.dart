import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/install/held_package.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/chat_plugins_usable_provider.dart';
import '../../../plugins/state/plugin_actions_provider.dart';
import '../../settings/ui/soon_row.dart';
import '../plugin_slots.dart';
import 'package_controller.dart';
import 'package_band.dart';
import 'install_progress.dart';
import 'source_card.dart';

/// The scrolling body of the install / update screen, by phase.
class PackageBody extends ConsumerWidget {
  const PackageBody({
    super.key,
    required this.controller,
    required this.onCancel,
  });

  final PackageController controller;

  /// Leaves the screen while the package is still on its way.
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final c = controller;
    final held = c.held;
    final notice = c.notice;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.x4,
      children: [
        if (notice != null)
          KInlineNotice(
            icon: KIcons.info,
            message: notice == PackageNotice.stale
                ? l10n.pluginsPkgNoticeStale
                : l10n.pluginsPkgNoticeExpired,
          ),
        if (held != null)
          SourceCard(source: held.source, size: held.package.size),
        if (c.fullSlot case final slot?)
          KInlineNotice(
            icon: KIcons.permission,
            tone: KInlineNoticeTone.errorFilled,
            title: l10n.pluginsPkgProTitle,
            message: l10n.pluginsFreeLimit(
              slot.name,
              ref.watch(freePluginLimitsProvider)[slot]!,
            ),
          ),
        if (c.phase == PackagePhase.loading)
          InstallProgress(
            progress: c.progress,
            file: c.subject.isFile,
            checkLine: l10n.pluginsPkgChecking,
            cancelLabel: c.subject.named
                ? l10n.downloadCancel(c.subject.name)
                : l10n.pluginsCancel,
            onCancel: onCancel,
          ),
        if (c.phase == PackagePhase.failed)
          PackageErrorBand(
            prepareFailure: c.prepareFailure,
            writeFailure: c.writeFailure,
            onRetry: c.prepare,
          ),
        if (held != null && c.phase != PackagePhase.failed)
          ..._package(context, ref, held),
      ],
    );
  }

  List<Widget> _package(BuildContext context, WidgetRef ref, HeldPackage held) {
    final l10n = AppLocalizations.of(context);
    final manifest = held.package.manifest;
    final review = held.review;
    final update = review is UpdateReview;
    return [
      if (!update) ...[
        if (manifest.description.isNotEmpty)
          Text(
            manifest.description,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        // Installing is where the risk is told; an update says nothing.
        Text(
          [
            if (manifest.kind == PluginKind.metadata)
              l10n.pluginsPkgMetadataSends,
            if (manifest.kind == PluginKind.streaming && !manifest.playsMusic)
              l10n.pluginsPkgViewOnlySends,
            l10n.pluginsPkgConsentInstall,
          ].join(' '),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (readSlot(
              'plugin install note',
              () => ref.watch(pluginInstallNoteProvider)(
                context,
                held.package.manifestText,
              ),
            )
            case final note?)
          KInlineNotice(
            icon: KIcons.info,
            title: note.title,
            message: note.message,
          ),
      ],
      _SoonRows(
        facts: update ? l10n.pluginsPkgFactsUpdate : l10n.pluginsPkgFacts,
        ask: update ? l10n.pluginsPkgAskAiUpdate : l10n.pluginsPkgAskAi,
      ),
    ];
  }
}

/// The two parts that come later (static facts, ask the AI), shown dimmed.
class _SoonRows extends ConsumerWidget {
  const _SoonRows({required this.facts, required this.ask});

  final String facts;
  final String ask;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      children: [
        SoonRow(icon: KIcons.stats, title: Text(facts)),
        if (ref.watch(chatPluginsUsableProvider))
          SoonRow(icon: KIcons.ai, title: Text(ask)),
      ],
    );
  }
}
