import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/package/plugin_package.dart';
import '../common/seekbar_facts_card.dart';

/// "Dữ kiện tĩnh" of a seek bar package about to be installed: the card every
/// kind shares (host, code, image, size, base) and the sha line.
class SeekbarFactsBlock extends StatelessWidget {
  const SeekbarFactsBlock({super.key, required this.package});

  final PluginPackage package;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final spec = package.manifest.seekbar;
    return SetupSection(
      title: Text(l10n.pluginsPkgFacts),
      hint: l10n.pluginsPkgFactsHint,
      hintTooltip: l10n.pluginsPkgFactsHintTooltip,
      hintTitle: l10n.pluginsPkgFacts,
      card: false,
      children: [
        if (spec != null)
          SeekbarFactsCard(
            spec: spec,
            assetNames: package.assets.keys,
            sizeBytes: package.keptBytes,
            sha256: package.sha256,
          ),
      ],
    );
  }
}
