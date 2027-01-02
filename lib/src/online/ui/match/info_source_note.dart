import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../state/match/info_note_setting.dart';
import '../../state/online_data_providers.dart';

/// The card at the top of a view-only source's page, until closed for good.
/// Nothing for a source that plays.
class InfoSourceNote extends ConsumerWidget {
  const InfoSourceNote({
    super.key,
    required this.installId,
    required this.sourceName,
  });

  final String installId;
  final String sourceName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plays = ref.watch(
      onlineCapabilitiesProvider(installId).select((c) => c?.plays ?? true),
    );
    if (plays) return const SizedBox.shrink();
    final id = infoNoteId(
      installId,
      ref.watch(
            installedPluginProvider(installId)
                .select((row) => row.value?.installedAt),
          ) ??
          0,
    );
    if (ref.watch(onlineInfoNoteClosedProvider.select((l) => l.contains(id)))) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x4,
        KSpace.x2,
        KSpace.x4,
        KSpace.x2,
      ),
      child: KInlineNotice(
        icon: KIcons.info,
        message: l10n.onlineMatchNote(sourceName),
        onDismiss: () =>
            ref.read(onlineInfoNoteClosedProvider.notifier).close(id),
        dismissLabel: l10n.onlineMatchNoteClose,
      ),
    );
  }
}
