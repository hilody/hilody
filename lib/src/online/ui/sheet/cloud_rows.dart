import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/text/text_fold.dart';
import '../../../plugins/state/plugin_actions_provider.dart';

/// One cloud service that is announced, not built yet.
class _Cloud {
  const _Cloud(this.name, this.desc, {this.pro = false});

  final String Function(AppLocalizations) name;
  final String Function(AppLocalizations) desc;
  final bool pro;
}

/// Subsonic / Navidrome first, and without a Pro label: it is the user's own
/// server, not a Pro service.
final List<_Cloud> _clouds = [
  _Cloud(
    (l) => l.onlineSourcesCloudSubsonic,
    (l) => l.onlineSourcesCloudSubsonicDesc,
  ),
  _Cloud(
    (l) => l.onlineSourcesCloudWebdav,
    (l) => l.onlineSourcesCloudWebdavDesc,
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

/// The cloud rows whose name contains [folded] (already folded; empty = all).
/// Dim, not tappable; Google Drive / Dropbox / OneDrive carry the Pro label
/// until Pro is unlocked.
class CloudRows extends ConsumerWidget {
  const CloudRows({super.key, required this.folded, required this.empty});

  final String folded;

  /// Shown when no row matches.
  final Widget empty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final unlocked = ref.watch(pluginStreamingUnlockedProvider);
    final scheme = Theme.of(context).colorScheme;
    final shown = [
      for (final c in _clouds)
        if (folded.isEmpty || foldDiacritics(c.name(l10n)).contains(folded)) c,
    ];
    if (shown.isEmpty) return empty;
    return Column(
      children: [
        for (final c in shown)
          SelectionRow(
            enabled: false,
            selected: false,
            leading: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
              ),
              child: SizedBox.square(
                dimension: 40,
                child: Icon(KIcons.cloud, color: scheme.onSurfaceVariant),
              ),
            ),
            title: Text(
              c.name(l10n),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(l10n.onlineSourcesSoon(c.desc(l10n))),
            proLabel: c.pro && !unlocked ? l10n.proBadge : null,
          ),
      ],
    );
  }
}
