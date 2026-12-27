import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../extension/state/extension_providers.dart';
import '../../../../platform/state/platform_providers.dart';
import '../../settings_routes.dart';
import '../../state/app_edition.dart';
import '../settings_scaffold.dart';

/// The licence id shown on the page; the same as the repository's.
const String hilodyLicenseId = 'Hilody EULA';

/// About: name and edition, licence, and the native libraries in use.
class AboutSettingsPage extends ConsumerWidget {
  const AboutSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final edition = ref.watch(appEditionProvider);
    final native = ref.watch(nativeVersionsProvider);
    // By sentence, so sources that share one show it once.
    final said = {
      for (final s in ref.watch(extensionRegistryProvider).cloudSources)
        if (s.aboutText case final about?) about(context): s.name(context),
    };
    return SettingsScaffold(
      title: l10n.settingsAbout,
      parentPath: SettingsPaths.root,
      children: [
        _Header(
          edition: switch (edition) {
            AppEdition.free => l10n.settingsAboutEditionFree,
            AppEdition.pro => l10n.settingsAboutEditionPro,
          },
        ),
        SetupCard(
          children: [
            SetupRowFrame(
              leading: const Icon(KIcons.license),
              title: Text(l10n.settingsAboutLicense),
              subtitle: const Text(hilodyLicenseId),
            ),
            MergeSemantics(
              child: Semantics(
                button: true,
                enabled: true,
                child: SetupRowFrame(
                  leading: const Icon(KIcons.openSourceLicenses),
                  title: Text(l10n.settingsAboutLicenses),
                  trailing: const Icon(KIcons.chevronRight),
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: 'Hilody',
                  ),
                ),
              ),
            ),
          ],
        ),
        SetupSection(
          title: Text(l10n.settingsNativeVersions),
          children: [SetupNote(child: Text(native))],
        ),
        for (final MapEntry(key: text, value: name) in said.entries)
          SetupSection(
            title: Text(name),
            children: [SetupNote(child: Text(text))],
          ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.edition});

  final String edition;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      children: [
        const KGap(KSpace.x4),
        const HilodyLogo(size: KSpace.x10),
        const KGap(KSpace.x3),
        Text('Hilody', style: textTheme.headlineSmall),
        const KGap(KSpace.x1),
        Text(
          edition,
          style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
