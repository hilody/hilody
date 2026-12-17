import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/text/text_fold.dart';
import '../../../library/state/cloud/cloud_accounts_providers.dart';
import '../../../plugins/state/plugin_actions_provider.dart';
import '../../state/source/cloud_kind_setting.dart';
import '../cloud/cloud_kinds.dart';

/// One cloud kind in the source sheet: either an implemented self-hosted kind
/// ([kind] non-null, tappable) or an announced service (dim, "Coming soon").
class _Cloud {
  const _Cloud(this.name, this.desc, {this.kind, this.pro = false});

  final String Function(AppLocalizations) name;
  final String Function(AppLocalizations) desc;
  final CloudKind? kind;
  final bool pro;
}

/// Subsonic / Navidrome and WebDAV first (self-hosted, free, tappable);
/// Google Drive, Dropbox and OneDrive stay dim with a Pro label until Pro is
/// unlocked.
final List<_Cloud> _clouds = [
  _Cloud(
    (l) => l.onlineSourcesCloudSubsonic,
    (l) => l.onlineSourcesCloudSubsonicDesc,
    kind: CloudKind.subsonic,
  ),
  _Cloud(
    (l) => l.onlineSourcesCloudWebdav,
    (l) => l.onlineSourcesCloudWebdavDesc,
    kind: CloudKind.webdav,
  ),
  _Cloud(
    (l) => l.onlineSourcesCloudDrive,
    (l) => l.onlineSourcesCloudDriveDesc,
    pro: true,
  ),
  _Cloud(
    (l) => l.onlineSourcesCloudDropbox,
    (l) => l.onlineSourcesCloudDropboxDesc,
    pro: true,
  ),
  _Cloud(
    (l) => l.onlineSourcesCloudOnedrive,
    (l) => l.onlineSourcesCloudOnedriveDesc,
    pro: true,
  ),
];

/// How many cloud rows the sheet lists (the "N" of its title).
int get cloudRowCount => _clouds.length;

/// Cloud kind rows matching [folded] (already folded; empty = all).
/// Implemented kinds (Subsonic / Navidrome, WebDAV) are tappable single-choice
/// icon rows; coming-soon services stay dim with a Pro label until Pro is
/// unlocked.
class CloudRows extends ConsumerWidget {
  const CloudRows({
    super.key,
    required this.folded,
    required this.empty,
    required this.onPickKind,
  });

  final String folded;

  /// Shown when no row matches.
  final Widget empty;

  final ValueChanged<CloudKind> onPickKind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final unlocked = ref.watch(pluginStreamingUnlockedProvider);
    final activeKind = ref.watch(cloudKindSettingProvider);
    final accounts = ref.watch(cloudAccountsProvider).value ?? const [];
    final counts = <String, int>{};
    for (final account in accounts) {
      counts[account.kind] = (counts[account.kind] ?? 0) + 1;
    }
    final shown = [
      for (final c in _clouds)
        if (folded.isEmpty || foldDiacritics(c.name(l10n)).contains(folded)) c,
    ];
    if (shown.isEmpty) return empty;
    return Column(
      children: [
        for (final c in shown)
          _row(
            l10n: l10n,
            entry: c,
            activeKind: activeKind,
            count: c.kind == null ? 0 : (counts[c.kind!.name] ?? 0),
            unlocked: unlocked,
          ),
      ],
    );
  }

  Widget _row({
    required AppLocalizations l10n,
    required _Cloud entry,
    required String? activeKind,
    required int count,
    required bool unlocked,
  }) {
    final kind = entry.kind;
    if (kind != null) {
      final selected = activeKind == kind.name;
      final subtitle = selected
          ? l10n.onlineSourcesInUse
          : count > 0
          ? l10n.cloudAccountCount(count)
          : entry.desc(l10n);
      return SelectionRow(
        key: ValueKey('cloud-kind-${kind.name}'),
        enabled: true,
        selected: selected,
        leading: Icon(kind.icon),
        title: Text(
          entry.name(l10n),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        onTap: () => onPickKind(kind),
      );
    }
    return SelectionRow(
      enabled: false,
      selected: false,
      leading: const Icon(KIcons.cloud),
      title: Text(
        entry.name(l10n),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(l10n.onlineSourcesSoon(entry.desc(l10n))),
      proLabel: entry.pro && !unlocked ? l10n.proBadge : null,
    );
  }
}
