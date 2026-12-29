import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_server_ui/hilody_server_ui.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../state/source/cloud_kind_setting.dart';
import '../../search/online_locations.dart';
import '../cloud_folder_picker_page.dart';
import '../cloud_kinds.dart';
import 'account_list_page.dart';
import 'account_status_band.dart';
import 'delete_account_dialog.dart';
import 'library_section.dart';
import 'rescan_actions.dart';

/// The line of the first run that says which servers can be connected.
String serverSourcesHint(BuildContext context) =>
    ServerStrings.of(context).setupHint;

class CloudAccountFormPage extends ConsumerWidget {
  const CloudAccountFormPage({
    super.key,
    required this.kind,
    required this.server,
    this.uid,
    this.prefill,
    this.setupPath,
  });
  final CloudKind kind;

  /// The words and rules of the sign-in form.
  final ServerKind server;
  final String? uid, setupPath;
  final AccountPrefill? prefill;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = uid;
    if (id == null) {
      return _AccountForm(
        kind: kind,
        server: server,
        prefill: prefill,
        setupPath: setupPath,
      );
    }
    final rows = ref.watch(cloudAccountsProvider);
    ref.watch(cloudSongCountProvider(id));
    final account = rows.value
        ?.where((a) => a.uid == id && a.kind == kind.name)
        .firstOrNull;
    final l = AppLocalizations.of(context);
    if (account == null) {
      return CloudAccountPage(
        title: l.cloudEdit,
        subtitle: kind.shortTitle(context),
        children: [
          if (rows.isLoading)
            KProgressBar(semanticLabel: l.cloudLoading)
          else
            KInlineNotice(
              icon: KIcons.warning,
              message: l.scanSetupLoadFailed,
              actionLabel: l.scanSetupRetry,
              onAction: () => ref.invalidate(cloudAccountsProvider),
            ),
        ],
      );
    }
    return _AccountForm(
      key: ValueKey(id),
      account: account,
      kind: kind,
      server: server,
      setupPath: setupPath,
    );
  }
}

/// The account form of the source, wired to the accounts and routes of the app.
class _AccountForm extends ConsumerStatefulWidget {
  const _AccountForm({
    super.key,
    required this.kind,
    required this.server,
    this.account,
    this.prefill,
    this.setupPath,
  });
  final CloudKind kind;
  final ServerKind server;
  final CloudAccountView? account;
  final AccountPrefill? prefill;
  final String? setupPath;
  @override
  ConsumerState<_AccountForm> createState() => _FormState();
}

class _FormState extends ConsumerState<_AccountForm>
    implements ServerAccountApp {
  @override
  void initState() {
    super.initState();
    final a = widget.account;
    if (a != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(
            ref.read(cloudAccountRepositoryProvider).events.touch(a.uid),
          );
        }
      });
    }
  }

  @override
  Future<ServerSaved> save(
    ServerLogin login, {
    Set<String>? dropFolders,
    required CancelToken cancel,
    required VoidCallback onCommit,
  }) async {
    // Read before any wait: the page may be gone by the time the check ends.
    final repo = ref.read(cloudAccountRepositoryProvider);
    final check = checkingRepository(repo, cancel);
    final a = widget.account;
    final result = await (a == null
        ? check.add(
            widget.kind.name,
            login.address,
            login.username,
            login.password,
            login.name,
            cancel: cancel,
            onCommit: onCommit,
          )
        : check.edit(
            a.uid,
            address: login.address,
            username: login.username,
            password: login.password,
            displayName: login.name,
            dropFolderKeys: dropFolders,
            cancel: cancel,
            onCommit: onCommit,
          ));
    switch (result) {
      case Added(:final uid):
        return ServerAdded(uid);
      case Edited():
        return ServerEdited();
      case AlreadyAdded(:final uid) || DuplicateOf(:final uid):
        final existing = await repo.accounts.live(uid);
        return ServerExists(uid, existing.source.name);
      case DifferentRoot(:final prefill):
        return ServerOtherRoot((
          address: prefill.address,
          username: prefill.username,
          password: prefill.password,
        ));
      case NeedsPassword():
        return ServerNeedsPassword();
      case NeedsFolderDecision(:final outsideKeys):
        return ServerDropsFolders(outsideKeys);
    }
  }

  @override
  Future<void> added(String uid) async {
    if (widget.setupPath != null) return;
    await ref.read(cloudKindSettingProvider.notifier).select(widget.kind.name);
  }

  @override
  void goOn(String uid) {
    final scans = widget.kind.traits.scansIntoLibrary;
    final welcome = widget.setupPath;
    if (welcome != null) {
      if (scans) {
        context.pushReplacement(
          welcome,
          extra: CloudFolderPickerPage(uid: uid, afterAdd: true),
        );
      } else {
        Navigator.of(context).pop();
      }
    } else {
      // Leave the form first: a bare `go` keeps it in the desktop
      // history, and Back would open it empty.
      final router = GoRouter.of(context);
      if (router.canPop()) router.pop();
      if (scans) {
        router.go(
          '${widget.kind.accountsPath}/${Uri.encodeComponent(uid)}/folder',
          extra: true,
        );
      } else {
        router.go(OnlineLocations.root);
      }
    }
  }

  @override
  void openExisting(String uid) {
    final welcome = widget.setupPath;
    if (welcome != null) {
      context.pushReplacement(
        welcome,
        extra: CloudAccountFormPage(
          kind: widget.kind,
          server: widget.server,
          uid: uid,
          setupPath: welcome,
        ),
      );
    } else {
      context.pushReplacement(
        '${widget.kind.accountsPath}/${Uri.encodeComponent(uid)}',
      );
    }
  }

  @override
  void addAsNew(ServerPrefill prefill) {
    final next = AccountPrefill(
      widget.kind.name,
      prefill.address,
      prefill.username,
      prefill.password,
    );
    final welcome = widget.setupPath;
    if (welcome != null) {
      context.push(
        welcome,
        extra: CloudAccountFormPage(
          kind: widget.kind,
          server: widget.server,
          prefill: next,
          setupPath: welcome,
        ),
      );
    } else {
      context.push('${widget.kind.accountsPath}/add', extra: next);
    }
  }

  @override
  void savedLoginRefused() =>
      ref.read(cloudSyncProvider).reportAuthFailed(widget.account!.uid);

  @override
  Widget build(BuildContext context) {
    final a = widget.account, p = widget.prefill;
    final status = a == null
        ? const CloudSyncStatus(SyncPhase.idle)
        : ref.watch(cloudStatusProvider(a.uid)).value ??
              const CloudSyncStatus(SyncPhase.idle);
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return ServerAccountForm(
      kind: widget.server,
      app: this,
      account: a == null
          ? null
          : (address: a.root, username: a.account, name: a.name),
      prefill: p == null
          ? null
          : (address: p.address, username: p.username, password: p.password),
      needsLogin: status.phase == SyncPhase.needsLogin,
      status: a == null ? null : AccountStatusBand(account: a, status: status),
      frame: (children) => CloudAccountPage(
        title: a == null ? l.cloudAdd : l.cloudEdit,
        subtitle: a == null
            ? widget.kind.title(context)
            : widget.kind.shortTitle(context),
        children: children,
      ),
      below: a == null
          ? null
          : ({required busy}) => [
              if (widget.kind.traits.scansIntoLibrary) ...[
                const KGap(KSpace.x5),
                CloudLibrarySection(
                  account: a,
                  kind: widget.kind,
                  status: status,
                  busy: busy,
                  setupPath: widget.setupPath,
                ),
                const KGap(KSpace.x5),
                RescanActions(account: a, status: status, busy: busy),
              ],
              const KGap(KSpace.x5),
              SetupCard(
                children: [
                  SetupRowFrame(
                    leading: Icon(
                      KIcons.delete,
                      color: theme.colorScheme.error,
                    ),
                    title: Text(
                      l.cloudDelete,
                      style: TextStyle(
                        color: busy
                            ? KRowColors.disabledTitle(
                                theme.colorScheme,
                                theme.brightness,
                                danger: true,
                              )
                            : theme.colorScheme.error,
                      ),
                    ),
                    enabled: !busy,
                    onTap: busy ? null : () => deleteAccount(context, ref, a),
                  ),
                ],
              ),
            ],
    );
  }
}
