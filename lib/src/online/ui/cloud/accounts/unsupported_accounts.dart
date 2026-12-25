import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../extension/state/extension_providers.dart';
import '../../../../extension/state/extension_registry.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../cloud_routes.dart';
import 'account_list_page.dart';
import 'delete_account_dialog.dart';

/// The accounts whose source this build does not have, newest first.
List<CloudAccountView> unsupportedAccounts(
  ExtensionRegistry registry,
  // Newest first already, as `cloudAccountsProvider` gives them.
  Iterable<CloudAccountView> accounts,
) => [
  for (final a in accounts)
    if (registry.cloudSource(a.kind) == null) a,
];

TextStyle? _introStyle(ThemeData theme) => theme.textTheme.bodyMedium?.copyWith(
  color: theme.colorScheme.onSurfaceVariant,
);

class UnsupportedAccountsPage extends ConsumerStatefulWidget {
  const UnsupportedAccountsPage({super.key});

  @override
  ConsumerState<UnsupportedAccountsPage> createState() => _ListState();
}

class _ListState extends ConsumerState<UnsupportedAccountsPage> {
  Future<void> _open(CloudAccountView account) async {
    await context.push(cloudAccountPath(account.kind, account.uid));
    if (mounted) _closeWhenEmpty(ref.read(cloudAccountsProvider));
  }

  /// Nothing left to list: leave, unless another page covers this one.
  void _closeWhenEmpty(AsyncValue<List<CloudAccountView>> accounts) {
    final all = accounts.value;
    if (all == null || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    final registry = ref.read(extensionRegistryProvider);
    if (unsupportedAccounts(registry, all).isEmpty) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    ref.listen(cloudAccountsProvider, (_, next) => _closeWhenEmpty(next));
    final accounts = ref.watch(cloudAccountsProvider);
    final rows = unsupportedAccounts(
      ref.watch(extensionRegistryProvider),
      accounts.value ?? const [],
    );
    return CloudAccountPage(
      title: l.cloudUnsupportedAccounts,
      subtitle: l.cloudAccountCount(rows.length),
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
        else ...[
          Text(
            l.cloudUnsupportedListIntro,
            style: _introStyle(Theme.of(context)),
          ),
          const KGap(KSpace.x4),
          if (rows.isNotEmpty)
            SetupCard(
              children: [
                for (final a in rows)
                  SetupRowFrame(
                    leading: const Icon(KIcons.cloudDismiss),
                    title: Text(a.name),
                    subtitle: Text(l.cloudStoredKind(a.kind)),
                    trailing: const Icon(KIcons.chevronRight),
                    onTap: () => _open(a),
                  ),
              ],
            ),
        ],
      ],
    );
  }
}

class UnsupportedAccountPage extends ConsumerStatefulWidget {
  const UnsupportedAccountPage({
    super.key,
    required this.kind,
    required this.uid,
  });
  final String kind, uid;

  @override
  ConsumerState<UnsupportedAccountPage> createState() => _AccountState();
}

class _AccountState extends ConsumerState<UnsupportedAccountPage> {
  /// Kept: the account leaves the list before the page closes.
  CloudAccountView? _account;
  bool _locked = false, _deleting = false;

  Future<void> _delete(CloudAccountView account) async {
    if (_locked) return;
    _locked = true;
    try {
      await deleteAccount(
        context,
        ref,
        account,
        onConfirmed: () => setState(() => _deleting = true),
      );
    } finally {
      _locked = false;
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final accounts = ref.watch(cloudAccountsProvider);
    final a = _account ??= accounts.value
        ?.where((a) => a.uid == widget.uid && a.kind == widget.kind)
        .firstOrNull;
    return CloudAccountPage(
      title: l.cloudUnsupportedAccount,
      children: [
        if (a == null)
          if (accounts.isLoading)
            KProgressBar(semanticLabel: l.cloudLoading)
          else
            KInlineNotice(
              icon: KIcons.warning,
              message: l.scanSetupLoadFailed,
              actionLabel: l.scanSetupRetry,
              onAction: () => ref.invalidate(cloudAccountsProvider),
            )
        else ...[
          Text(l.cloudUnsupportedIntro, style: _introStyle(theme)),
          const KGap(KSpace.x4),
          SetupCard(
            children: [
              SetupRowFrame(
                leading: const Icon(KIcons.cloudDismiss),
                title: Text(a.name),
                subtitle: Text(l.cloudStoredKind(a.kind)),
              ),
            ],
          ),
          const KGap(KSpace.x5),
          SetupCard(
            children: [
              SetupRowFrame(
                leading: _deleting
                    ? SizedBox.square(
                        dimension: KIconSize.md,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          value: MediaQuery.disableAnimationsOf(context)
                              ? 0.25
                              : null,
                        ),
                      )
                    : Icon(KIcons.delete, color: theme.colorScheme.error),
                title: Text(
                  _deleting ? l.cloudDeleting : l.cloudDelete,
                  style: TextStyle(
                    color: _deleting
                        ? KRowColors.disabledTitle(
                            theme.colorScheme,
                            theme.brightness,
                            danger: true,
                          )
                        : theme.colorScheme.error,
                  ),
                ),
                enabled: !_deleting,
                onTap: _deleting ? null : () => _delete(a),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
