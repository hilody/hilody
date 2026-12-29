import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../extension/state/extension_providers.dart';
import '../../../../library/state/cloud/cloud_accounts_providers.dart';
import '../../../../library/state/cloud/cloud_settings.dart';
import '../../../../platform/state/network_cost_provider.dart';

class CloudSettingsSection extends ConsumerStatefulWidget {
  const CloudSettingsSection({super.key});
  @override
  ConsumerState<CloudSettingsSection> createState() => _SectionState();
}

class _SectionState extends ConsumerState<CloudSettingsSection> {
  final anchor = GlobalKey();
  @override
  Widget build(BuildContext context) {
    final used = {
      for (final a in ref.watch(cloudAccountsProvider).value ?? const [])
        a.kind,
    };
    // The sources these settings act on: they scan, and have an account.
    final names = [
      for (final entry in ref.watch(extensionRegistryProvider).cloudSources)
        if (entry.source.traits.scansIntoLibrary &&
            used.contains(entry.source.kind))
          entry.shortName(context),
    ];
    if (names.isEmpty) return const SizedBox.shrink();
    final mobile = ref.watch(mobileDataDeviceProvider);
    final l = AppLocalizations.of(context);
    final kinds = names.length == 1
        ? names.single
        : l.cloudNamesAnd(
            names.sublist(0, names.length - 1).join(', '),
            names.last,
          );
    final intervals = {
      'launch': l.cloudLaunch,
      '15m': l.cloudQuarter,
      '1h': l.cloudHour,
      '6h': l.cloudSix,
      '1d': l.cloudDay,
      '7d': l.cloudWeek,
    };
    final current = ref.watch(cloudFullRescanIntervalProvider);
    return SetupSection(
      title: Text(l.cloudTitle),
      hint: l.cloudHint(kinds),
      hintTooltip: l.settingsSectionHintTooltip(l.cloudTitle),
      children: [
        if (mobile)
          KSwitchRow(
            title: Text(l.cloudMobile),
            subtitle: Text(l.cloudMobileHint),
            leading: const Icon(KIcons.online),
            value: ref.watch(cloudUseMeteredDataProvider),
            onChanged: ref.read(cloudUseMeteredDataProvider.notifier).set,
          ),
        SetupRowFrame(
          key: anchor,
          leading: const Icon(KIcons.rescan),
          title: Text(l.cloudInterval),
          subtitle: Text(intervals[current] ?? l.cloudDay),
          trailing: const Icon(KIcons.chevronRight),
          onTap: () async {
            final choice = await showSelectionPicker<String>(
              context,
              anchor: anchor,
              anchorAlign: KAnchorAlign.end,
              title: Text(l.cloudInterval),
              header: Text(
                [
                  l.cloudIntervalHint(kinds),
                  if (mobile) l.cloudIntervalWifi,
                ].join(' '),
              ),
              selected: current,
              options: [
                for (final item in intervals.entries)
                  SelectionOption(
                    value: item.key,
                    title: Text(item.value),
                    subtitle: item.key == '1d' ? Text(l.cloudDefault) : null,
                  ),
              ],
            );
            if (mounted && choice != null) {
              await ref
                  .read(cloudFullRescanIntervalProvider.notifier)
                  .set(choice);
            }
          },
        ),
      ],
    );
  }
}
