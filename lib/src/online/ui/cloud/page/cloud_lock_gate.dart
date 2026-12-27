import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../extension/domain/cloud_source_block.dart';
import '../../../../extension/state/extension_providers.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../../library/ui/detail/detail_header.dart';
import '../../search/online_locations.dart';
import '../cloud_kinds.dart';

/// Whether [kind] is closed because its Pro feature is locked.
bool watchCloudLocked(WidgetRef ref, String kind) =>
    ref.watch(cloudSourceBlockProvider(kind)) == CloudSourceBlock.locked;

/// What a browse page shows instead of its content while [kind] is locked.
class CloudLockedView extends ConsumerWidget {
  const CloudLockedView({super.key, required this.kind});

  final CloudKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final accounts = [
      for (final a
          in ref.watch(cloudAccountsProvider).value ??
              const <CloudAccountView>[])
        if (a.kind == kind.name) a,
    ].length;
    final name = kind.shortTitle(context);
    final lapsed = ref.watch(cloudSourceLapsedProvider(kind.name));
    return KEmpty(
      announce: true,
      aboveDock: true,
      icon: KIcons.lockClosed,
      // An account kept here means Pro was on once, so it says Pro is gone.
      title: lapsed
          ? l10n.cloudLockedLapsedTitle
          : accounts == 0
          ? l10n.cloudLockedTitle(name)
          : l10n.cloudLockedOutTitle(name),
      message: switch ((lapsed, accounts > 0)) {
        (true, true) =>
          kind.entry.lapsedText?.call(context) ??
              l10n.cloudLockedLapsedMessage(name),
        (true, false) => l10n.cloudLockedLapsedNoAccount,
        (false, true) =>
          kind.entry.lockedText?.call(context, hasAccount: true) ??
              l10n.cloudLockedMessage(name),
        (false, false) =>
          kind.entry.lockedText?.call(context, hasAccount: false) ??
              l10n.cloudLockedNoAccount(name),
      },
      actions: [
        if (accounts > 0)
          FilledButton.tonal(
            onPressed: () => unawaited(context.push<void>(kind.accountsPath)),
            child: Text(l10n.cloudManageAccounts(accounts)),
          ),
      ],
    );
  }
}

/// Puts [locked] over [child] while the source is locked. A child that was
/// already shown stays mounted underneath, so unlocking returns to the same
/// place; a page opened locked does not build it, so nothing is asked.
class CloudLockGate extends ConsumerStatefulWidget {
  const CloudLockGate({
    super.key,
    required this.kind,
    required this.child,
    this.locked,
  });

  /// The gate of a pushed page, which keeps a header with a back button.
  static Widget page(CloudKind kind, Widget child) => CloudLockGate(
    kind: kind,
    locked: Builder(
      builder: (context) => DetailFrame(
        title: kind.shortTitle(context),
        titleInContent: false,
        shellActions: false,
        fallback: OnlineLocations.root,
        child: CloudLockedView(kind: kind),
      ),
    ),
    child: child,
  );

  final CloudKind kind;
  final Widget child;

  /// Null = [CloudLockedView] alone.
  final Widget? locked;

  @override
  ConsumerState<CloudLockGate> createState() => _CloudLockGateState();
}

class _CloudLockGateState extends ConsumerState<CloudLockGate> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    final locked = watchCloudLocked(ref, widget.kind.name);
    _shown = _shown || !locked;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_shown)
          Offstage(
            offstage: locked,
            child: TickerMode(
              enabled: !locked,
              child: ExcludeFocus(excluding: locked, child: widget.child),
            ),
          )
        else
          const SizedBox.shrink(),
        if (locked) widget.locked ?? CloudLockedView(kind: widget.kind),
      ],
    );
  }
}
