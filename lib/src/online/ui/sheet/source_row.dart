import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/history/history_days.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../../plugins/state/store_ops.dart' show pluginIconProvider;
import '../../domain/contract/online_capabilities.dart';
import '../../domain/source/source_list.dart';
import '../../domain/source/source_site.dart';
import '../../state/source/source_group_provider.dart';
import 'source_hold.dart';

/// One streaming plugin in the sources sheet: picture, name, one line (its
/// site and when it was last used, or what is wrong), ⚙ (its plugin page) and,
/// with Pro, 📌. The current source is the tinted row; a locked one is dimmed
/// with a Pro label but still takes taps.
class SourceRow extends ConsumerWidget {
  const SourceRow({
    super.key,
    required this.row,
    required this.unlocked,
    required this.now,
    required this.onPick,
    required this.onSettings,
    required this.onPin,
    required this.onWeb,
  });

  final SourceRowData row;

  /// Pro is active: pins are available.
  final bool unlocked;
  final DateTime now;
  final VoidCallback onPick;
  final VoidCallback onSettings;
  final VoidCallback onPin;

  /// Opens a web page of this row's plugin.
  final ValueChanged<Uri> onWeb;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    // The config problem is this row's own business, so only this row
    // rebuilds when a plugin's settings change.
    final missing = ref
        .watch(pluginConfigStatusProvider(row.installId))
        .value
        ?.missingRequired;
    final needs = missing == null || missing.isEmpty
        ? null
        : missing.first.title;
    final page = row.webPage;
    final site =
        ref.watch(sourceGroupProvider)?.installs[row.installId] ??
        (page == null ? null : siteOf(page));
    var line = _line(l10n, needs, site);
    if (!row.playsMusic && !line.problem) {
      // First, so a cut line never loses it; only the short "in use" leads.
      line = (
        text: row.isCurrent
            ? [
                l10n.onlineSourcesInUse,
                l10n.onlineSourcesViewOnly,
                ?site,
              ].join(' · ')
            : [l10n.pluginsAbilityViewOnly, ?line.text].join(' · '),
        problem: false,
      );
    }
    final locked = row.locked;
    final pinnable = unlocked && !locked;
    final url = sourceWebPage(ref, row);
    final image = ref.watch(pluginIconProvider(row.installId)).value;
    // On the phone ⚙ stays only where it is needed: the source in use, a
    // locked one (to remove it) and a problem to fix.
    final gear =
        FormFactor.of(context) != FormFactor.mobile ||
        row.isCurrent ||
        locked ||
        line.problem;
    return HoldMenuRow(
      header: MenuHeader(
        image: MenuImage.tile,
        title: row.name,
        subtitle: line.text,
        leadingBuilder: (_, side) =>
            KSourceAvatar(label: row.name, size: side, imageBytes: image),
      ),
      items: [
        if (url != null)
          KMenuRow(
            icon: KIcons.openInApp,
            title: l10n.onlineSourcesWeb,
            subtitle: url.host.replaceFirst(RegExp(r'^www\.'), ''),
            onTap: () => onWeb(url),
          ),
        KMenuRow(
          icon: KIcons.settings,
          title: l10n.navSettings,
          onTap: onSettings,
        ),
        if (pinnable) pinMenuRow(l10n, pinned: row.pinned, onTap: onPin),
      ],
      builder: (onLongPress, actions) => SelectionRow(
        key: ValueKey(row.installId),
        onLongPress: onLongPress,
        customSemanticsActions: actions,
        selected: row.isCurrent,
        leading: KSourceAvatar(label: row.name, size: 40, imageBytes: image),
        title: Text(row.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: line.text == null
            ? null
            : Text(
                line.text!,
                // "In use · view only" wraps rather than lose its end.
                maxLines: row.isCurrent && !row.playsMusic ? 2 : 1,
                overflow: TextOverflow.ellipsis,
              ),
        problem: line.problem,
        proLabel: locked ? l10n.proBadge : null,
        hint: locked ? l10n.onlineSourcesLockedHint : null,
        onTap: onPick,
        actions: [
          if (gear)
            SelectionRowAction(
              icon: KIcons.settings,
              tooltip: l10n.onlineSourcesSettings(row.name),
              quiet: true,
              onPressed: onSettings,
            ),
          if (pinnable)
            SelectionRowAction(
              icon: KIcons.pin,
              selectedIcon: KIcons.pinFilled,
              toggled: row.pinned,
              tooltip: row.pinned
                  ? l10n.onlineSourcesUnpin
                  : l10n.onlineSourcesPin,
              onPressed: onPin,
            ),
        ],
      ),
    );
  }

  /// The line under the name; [site] is where the source's music is from and
  /// takes the place of what the plugin can do. A locked row never shows an
  /// error: its plugin does not run, so a setup problem is not what the user
  /// can act on.
  ({String? text, bool problem}) _line(
    AppLocalizations l10n,
    String? needs,
    String? site,
  ) {
    if (!row.locked) {
      if (row.broken) return (text: l10n.pluginsPageBrokenTitle, problem: true);
      if (needs != null) {
        return (text: l10n.onlineNeedsConfigTitle(needs), problem: true);
      }
      if (row.isCurrent) {
        return (
          text: [l10n.onlineSourcesInUse, ?site].join(' · '),
          problem: false,
        );
      }
    }
    final used = usedLine(l10n, row.usedAt, now);
    return (
      text: site == null
          ? used ?? _capability(l10n)
          : [site, ?used].join(' · '),
      problem: false,
    );
  }

  String? _capability(AppLocalizations l10n) {
    final c = row.capabilities;
    if (c == null) return null;
    if (c.home || c.genre) return capabilityParts(l10n, c).join(' · ');
    return c.resolve
        ? l10n.onlineSourcesCapSearchLink
        : l10n.onlineSourcesCapSearchOnly;
  }
}

/// "Trang chủ · Thể loại · Tìm · Link": the parts [c] has.
List<String> capabilityParts(AppLocalizations l10n, OnlineCapabilities c) => [
  if (c.home) l10n.onlineSourcesCapHome,
  if (c.genre) l10n.onlineSourcesCapGenre,
  l10n.onlineSourcesCapSearch,
  if (c.resolve) l10n.onlineSourcesCapLink,
];

/// "Dùng hôm nay / hôm qua / n ngày trước" by calendar day; null when the
/// source was never used.
String? usedLine(AppLocalizations l10n, DateTime? usedAt, DateTime now) {
  if (usedAt == null) return null;
  final days = daysBetween(usedAt, now);
  if (days <= 0) return l10n.onlineSourcesUsedToday;
  if (days == 1) return l10n.onlineSourcesUsedYesterday;
  return l10n.onlineSourcesUsedDaysAgo(days);
}
