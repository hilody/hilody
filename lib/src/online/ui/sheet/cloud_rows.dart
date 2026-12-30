import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../extension/state/extension_providers.dart';
import '../../../extension/state/extension_registry.dart';
import '../../../foundation/text/text_fold.dart';
import '../../../library/state/cloud/cloud_accounts_providers.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../plugins/state/plugin_actions_provider.dart';
import '../../domain/source/source_prefs.dart';
import '../../state/source/cloud_kind_setting.dart';
import '../../state/source/online_source_prefs_provider.dart';
import '../cloud/accounts/unsupported_accounts.dart';
import '../cloud/cloud_kinds.dart';
import '../cloud/cloud_routes.dart';
import 'source_hold.dart';

/// A service that is announced but not built yet: a dim "Coming soon" row,
/// with a Pro label until Pro is unlocked.
class _Soon {
  const _Soon(this.name, this.desc);

  final String Function(AppLocalizations) name;
  final String Function(AppLocalizations) desc;
}

final List<_Soon> _soon = [
  _Soon((l) => l.onlineSourcesCloudDrive, (l) => l.onlineSourcesCloudDriveDesc),
  _Soon(
    (l) => l.onlineSourcesCloudDropbox,
    (l) => l.onlineSourcesCloudDropboxDesc,
  ),
  _Soon(
    (l) => l.onlineSourcesCloudOnedrive,
    (l) => l.onlineSourcesCloudOnedriveDesc,
  ),
];

/// How many cloud rows the sheet lists (the "N" of its title).
int cloudRowCount(ExtensionRegistry registry) =>
    registry.cloudSources.length + _soon.length;

/// Cloud kind rows matching [folded] (already folded; empty = all).
/// Registered sources are tappable single-choice icon rows; coming-soon
/// services stay dim with a Pro label until Pro is unlocked.
class CloudRows extends ConsumerWidget {
  const CloudRows({
    super.key,
    required this.folded,
    required this.empty,
    required this.onPickKind,
    required this.onOpen,
    required this.onPin,
  });

  final String folded;

  /// Shown when no row matches.
  final Widget empty;

  final ValueChanged<CloudKind> onPickKind;

  /// Opens a page, by its location.
  final ValueChanged<String> onOpen;

  /// Pins or unpins an entry of the pins, with Pro.
  final ValueChanged<String> onPin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final unlocked = ref.watch(pluginStreamingUnlockedProvider);
    final activeKind = ref.watch(cloudKindSettingProvider);
    final pins = ref.watch(onlineSourcePrefsProvider.select((p) => p.pins));
    final accounts = ref.watch(cloudAccountsProvider).value ?? const [];
    final counts = <String, int>{};
    for (final account in accounts) {
      counts[account.kind] = (counts[account.kind] ?? 0) + 1;
    }
    bool matches(String name) =>
        folded.isEmpty || foldDiacritics(name).contains(folded);
    final registry = ref.watch(extensionRegistryProvider);
    final sources = [
      for (final e in registry.cloudSources)
        if (matches(e.name(context))) e,
    ];
    final soon = [
      for (final c in _soon)
        if (matches(c.name(l10n))) c,
    ];
    final unsupported = unsupportedAccounts(registry, accounts);
    final showUnsupported =
        unsupported.isNotEmpty && matches(l10n.cloudUnsupportedAccounts);
    if (sources.isEmpty && soon.isEmpty && !showUnsupported) return empty;
    return Column(
      children: [
        for (final e in sources)
          _row(
            context,
            kind: CloudKind(e),
            activeKind: activeKind,
            count: counts[e.source.kind] ?? 0,
            pinned: unlocked ? pins.contains(cloudPinId(e.source.kind)) : null,
          ),
        for (final c in soon) _soonRow(l10n, c, unlocked),
        if (showUnsupported) ...[
          ExcludeSemantics(
            child: Divider(
              height: 1,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          SelectionRow.action(
            key: const ValueKey('cloud-unsupported'),
            opensMore: true,
            leading: const Icon(KIcons.cloudDismiss),
            // Under the name on both shells, as in the rows above: beside it
            // the desktop row leaves the name half the width and cuts it.
            title: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.cloudUnsupportedAccounts),
                Text(
                  l10n.cloudAccountCount(unsupported.length),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            onTap: () => onOpen(
              unsupported.length == 1
                  ? cloudAccountPath(
                      unsupported.single.kind,
                      unsupported.single.uid,
                    )
                  : cloudUnsupportedAccountsPath,
            ),
          ),
        ],
      ],
    );
  }

  Widget _row(
    BuildContext context, {
    required CloudKind kind,
    required String? activeKind,
    required int count,
    // Null without Pro: there is no pin.
    required bool? pinned,
  }) {
    final l10n = AppLocalizations.of(context);
    final selected = activeKind == kind.name;
    final subtitle = selected
        ? l10n.onlineSourcesInUse
        : count > 0
        ? l10n.cloudAccountCount(count)
        : kind.entry.hint(context);
    void pin() => onPin(cloudPinId(kind.name));
    return HoldMenuRow(
      header: MenuHeader(
        image: MenuImage.tile,
        title: kind.title(context),
        subtitle: subtitle,
        tileIcon: kind.icon,
      ),
      items: [if (pinned != null) pinMenuRow(l10n, pinned: pinned, onTap: pin)],
      builder: (onLongPress, actions) => SelectionRow(
        key: ValueKey('cloud-kind-${kind.name}'),
        onLongPress: onLongPress,
        customSemanticsActions: actions,
        enabled: true,
        selected: selected,
        leading: Icon(kind.icon),
        title: Text(
          kind.title(context),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        onTap: () => onPickKind(kind),
        actions: [
          if (pinned != null)
            SelectionRowAction(
              icon: KIcons.pin,
              selectedIcon: KIcons.pinFilled,
              toggled: pinned,
              tooltip: pinned ? l10n.onlineSourcesUnpin : l10n.onlineSourcesPin,
              onPressed: pin,
            ),
        ],
      ),
    );
  }

  Widget _soonRow(AppLocalizations l10n, _Soon service, bool unlocked) =>
      SelectionRow(
        enabled: false,
        selected: false,
        leading: const Icon(KIcons.cloud),
        title: Text(
          service.name(l10n),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(l10n.onlineSourcesSoon(service.desc(l10n))),
        proLabel: unlocked ? null : l10n.proBadge,
      );
}
