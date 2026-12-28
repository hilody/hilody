import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/cloud/cloud_account_prefs.dart';
import '../../../library/state/cloud/cloud_account_prefs_provider.dart';
import '../../../library/state/cloud/cloud_account_states_impl.dart';
import 'cloud_kinds.dart';

const _maxRecentAccounts = 3;

/// Width of the desktop account switcher panel anchored under the account
/// button; mobile uses a bottom sheet.
const desktopCloudAccountPanelWidth = 340.0;

/// Returns at most three most recently used accounts of [kind], with
/// [viewedUid] placed first whenever it belongs to the list.
List<CloudAccountView> recentCloudSheetAccounts(
  List<CloudAccountView> kindAccounts,
  CloudAccountPrefs prefs,
  String? viewedUid,
) {
  if (kindAccounts.isEmpty) return const [];
  final byUid = {for (final a in kindAccounts) a.uid: a};
  final orderedUids = prefs.sorted(byUid.keys);
  final top = <CloudAccountView>[];
  if (viewedUid != null && byUid.containsKey(viewedUid)) {
    top.add(byUid[viewedUid]!);
  }
  for (final uid in orderedUids) {
    if (top.length >= _maxRecentAccounts) break;
    if (uid == viewedUid) continue;
    final account = byUid[uid];
    if (account != null) top.add(account);
  }
  return top;
}

/// Single-choice sheet (mobile) or anchored panel (desktop) for switching the
/// viewed account of [kind] or opening the full account management list.
Future<void> showCloudAccountSheet(
  BuildContext context,
  WidgetRef ref, {
  required CloudKind kind,
  required GlobalKey anchor,
  required List<CloudAccountView> kindAccounts,
  required String? viewedUid,
}) async {
  if (kindAccounts.isEmpty) return;
  final l10n = AppLocalizations.of(context);
  final scheme = Theme.of(context).colorScheme;
  final prefs = ref.read(cloudAccountPrefsProvider);
  final top = recentCloudSheetAccounts(kindAccounts, prefs, viewedUid);
  final sync = ref.read(cloudSyncProvider);

  String? errorLine(CloudAccountView account) {
    final status = sync.status(account.uid);
    return switch (status.phase) {
      SyncPhase.needsLogin => l10n.cloudLogin,
      SyncPhase.failed =>
        status.error?.loginStoreUnavailable ?? false
            ? l10n.cloudKeyringTitle
            : l10n.cloudOffline,
      _ => null,
    };
  }

  var openManage = false;
  final chosen = await showSelectionPicker<String>(
    context,
    anchor: anchor,
    anchorAlign: KAnchorAlign.end,
    panelWidth: desktopCloudAccountPanelWidth,
    title: Text(l10n.cloudAccountSheetTitle(kind.shortTitle(context))),
    selected: viewedUid,
    options: [
      for (final account in top)
        SelectionOption<String>(
          value: account.uid,
          leading: Icon(kind.icon),
          title: Text(
            account.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: switch ((
            kind.accountLine(context, account.uid, account.root),
            errorLine(account),
          )) {
            (null, null) => null,
            (final line, final error) => _AccountSubtitle(
              line: line,
              error: error,
              errorColor: scheme.error,
            ),
          },
        ),
    ],
    footerAction: SelectionPickerAction.link(
      icon: KIcons.settings,
      label: l10n.cloudManageAccounts(kindAccounts.length),
      onPressed: (_) async {
        openManage = true;
        return const SelectionActionResult.close();
      },
    ),
  );

  if (openManage) {
    if (context.mounted) {
      await context.push<void>(kind.accountsPath);
    }
    return;
  }
  if (chosen != null && chosen != viewedUid) {
    if (!context.mounted) return;
    await ref
        .read(cloudAccountPrefsProvider.notifier)
        .select(kind.name, chosen);
  }
}

class _AccountSubtitle extends StatelessWidget {
  const _AccountSubtitle({
    required this.line,
    required this.error,
    required this.errorColor,
  });

  final String? line;
  final String? error;
  final Color errorColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (line case final line?)
          Text(line, maxLines: 1, overflow: TextOverflow.ellipsis),
        if (error case final error?)
          Text(
            error,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: errorColor),
          ),
      ],
    );
  }
}
