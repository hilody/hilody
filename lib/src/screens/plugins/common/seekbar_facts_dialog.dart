import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/package/seekbar_spec.dart';
import 'seekbar_facts_card.dart';

/// Opens the "Dữ kiện tĩnh" of an installed seek bar plugin: a box 560 wide on
/// desktop, a full page on mobile. Shows the card of the install screen with
/// "gói đang cài"; it has no "Hỏi AI" (there is no code to read).
Future<void> showSeekbarFacts(
  BuildContext context, {
  required String name,
  required int version,
  required SeekbarSpec spec,
  required Iterable<String> assetNames,
  required int? sizeBytes,
  required String sha256,
}) {
  Widget content(BuildContext context, {required bool full}) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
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
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.pluginsPkgFacts, style: text.titleLarge),
                    Text(
                      l10n.pluginsSkFactsDialogSub(name, version),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              KIconButton(
                tooltip: l10n.pluginsPkgClose,
                icon: KIcons.close,
                onPressed: () => Navigator.of(context).pop(),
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
            child: SeekbarFactsCard(
              spec: spec,
              assetNames: assetNames,
              sizeBytes: sizeBytes,
              sha256: sha256,
              installed: true,
            ),
          ),
        ),
      ],
    );
  }

  if (FormFactor.of(context) == FormFactor.mobile) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) =>
            Scaffold(body: SafeArea(child: content(context, full: true))),
      ),
    );
  }
  return showKDialog<void>(
    context,
    maxWidth: 560,
    builder: (context) => Dialog(
      insetPadding: const EdgeInsets.symmetric(vertical: 24),
      child: content(context, full: false),
    ),
  );
}
