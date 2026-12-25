import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/cloud/cloud_account_prefs_provider.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../cloud_kinds.dart';
import 'account_row.dart';

class CloudAccountPage extends StatelessWidget {
  const CloudAccountPage({
    super.key,
    required this.title,
    this.subtitle,
    required this.children,
    this.actions = const [],
  });
  final String title;
  final String? subtitle;
  final List<Widget> children, actions;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      bottom: false,
      child: KDetailTitleHost(
        child: Column(
          children: [
            PageHeader(
              title: title,
              onBack: () => Navigator.of(context).maybePop(),
              titleInContent: true,
              shellActions: false,
              actions: actions,
              backTooltip: AppLocalizations.of(context).tooltipBack,
            ),
            Expanded(
              child: KPage(
                buildAll: true,
                children: [
                  KDetailTitle(
                    title,
                    style: theme.textTheme.headlineMedium!.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 2,
                  ),
                  if (subtitle case final line?)
                    Text(
                      line,
                      style: theme.textTheme.titleSmall!.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  const KGap(KSpace.x4),
                  ...children,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CloudAccountListPage extends ConsumerWidget {
  const CloudAccountListPage({super.key, required this.kind});
  final CloudKind kind;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final accounts = ref.watch(cloudAccountsProvider);
    final rows = {
      for (final a in accounts.value ?? const <CloudAccountView>[])
        if (a.kind == kind.name) a.uid: a,
    };
    void add() => context.push('${kind.accountsPath}/add');
    return CloudAccountPage(
      title: kind.shortTitle(context),
      subtitle: l.cloudAccounts(rows.length),
      actions: [
        KIconButton(icon: KIcons.add, tooltip: l.cloudAdd, onPressed: add),
      ],
      children: [
        if (accounts.hasError)
          KInlineNotice(
            icon: KIcons.warning,
            message: l.libraryLoadFailed,
            actionLabel: l.scanSetupRetry,
            onAction: () => ref.invalidate(cloudAccountsProvider),
          )
        else if (!accounts.hasValue)
          KProgressBar(semanticLabel: l.cloudLoading)
        else if (rows.isEmpty)
          KEmpty(
            icon: kind.icon,
            message: l.cloudEmpty(kind.shortTitle(context)),
            action: FilledButton.icon(
              onPressed: add,
              icon: const Icon(KIcons.add),
              label: Text(l.cloudAdd),
            ),
          )
        else
          SetupCard(
            children: [
              for (final uid
                  in ref.watch(cloudAccountPrefsProvider).sorted(rows.keys))
                CloudAccountRow(
                  account: rows[uid]!,
                  onTap: () => context.push(
                    '${kind.accountsPath}/${Uri.encodeComponent(uid)}',
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
