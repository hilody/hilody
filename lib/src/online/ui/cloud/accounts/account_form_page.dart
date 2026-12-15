import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../cloud_folder_picker_page.dart';
import '../cloud_kinds.dart';
import 'account_form_states.dart';
import 'account_list_page.dart';
import 'account_status_band.dart';
import 'delete_account_dialog.dart';
import 'rescan_actions.dart';

class CloudAccountFormPage extends ConsumerWidget {
  const CloudAccountFormPage({
    super.key,
    required this.kind,
    this.uid,
    this.prefill,
    this.setupPath,
  });
  final CloudKind kind;
  final String? uid, setupPath;
  final AccountPrefill? prefill;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = uid;
    if (id == null) {
      return _AccountForm(kind: kind, prefill: prefill, setupPath: setupPath);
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
        subtitle: kind.shortTitle,
        children: [
          if (rows.isLoading)
            KProgressBar(semanticLabel: l.cloudLoading)
          else
            KInlineNotice(
              icon: KIcons.warning,
              message: l.cloudOffline,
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
      setupPath: setupPath,
    );
  }
}

class _AccountForm extends ConsumerStatefulWidget {
  const _AccountForm({
    super.key,
    required this.kind,
    this.account,
    this.prefill,
    this.setupPath,
  });
  final CloudKind kind;
  final CloudAccountView? account;
  final AccountPrefill? prefill;
  final String? setupPath;
  @override
  ConsumerState<_AccountForm> createState() => _FormState();
}

class _FormState extends ConsumerState<_AccountForm> {
  final address = TextEditingController(),
      user = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController();
  final notice = GlobalKey();
  bool visible = false, customName = false, invalid = false;
  CancelToken? checking;
  SourceErrorKind? error;
  AccountPrefill? different;
  bool get busy => checking != null;
  bool get dav => widget.kind == CloudKind.webdav;
  bool get editing => widget.account != null;
  bool get enabled {
    final a = widget.account;
    if (busy || address.text.trim().isEmpty || user.text.trim().isEmpty) {
      return false;
    }
    if (a == null) return password.text.isNotEmpty;
    return address.text.trim() != a.root ||
        user.text.trim() != a.account ||
        password.text.isNotEmpty ||
        name.text.trim() != a.name;
  }

  @override
  void initState() {
    super.initState();
    final a = widget.account, p = widget.prefill;
    address.text = a?.root ?? p?.address ?? '';
    user.text = a?.account ?? p?.username ?? '';
    password.text = p?.password ?? '';
    customName = a != null;
    name.text = a?.name ?? parseServer(address.text)?.host ?? '';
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
  void dispose() {
    checking?.cancel();
    for (final field in [address, user, password, name]) {
      field.dispose();
    }
    super.dispose();
  }

  void _changed(String _) => setState(() {
    error = null;
    if (different != null) {
      different = AccountPrefill(
        widget.kind.name,
        different!.address,
        user.text.trim(),
        password.text.isEmpty ? different!.password : password.text,
      );
    }
  });
  void _addressChanged(String value) => setState(() {
    error = null;
    invalid = false;
    different = null;
    if (!customName) name.text = parseServer(value)?.host ?? '';
  });
  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = notice.currentContext;
      if (target != null) Scrollable.ensureVisible(target);
    });
  }

  void _replace(String path, Widget setup, {Object? extra}) {
    final welcome = widget.setupPath;
    if (welcome != null) {
      context.pushReplacement(welcome, extra: setup);
    } else {
      context.pushReplacement(path, extra: extra);
    }
  }

  Future<void> _submit([Set<String>? drop]) async {
    if (!enabled) return;
    final url = parseServer(address.text);
    if (url == null) {
      setState(() => invalid = true);
      _reveal();
      return;
    }
    final a = widget.account;
    final l = AppLocalizations.of(context);
    final token = CancelToken();
    setState(() {
      checking = token;
      error = null;
      different = null;
      address.text = url.toString();
    });
    final label = name.text.trim().isEmpty ? url.host : name.text.trim();
    final login = user.text.trim();
    final repo = ref.read(cloudAccountRepositoryProvider);
    final check = checkingRepository(repo, token);
    final kind = widget.kind;
    try {
      final result =
          await (a == null
                  ? check.add(
                      kind.name,
                      url.toString(),
                      login,
                      password.text,
                      label,
                    )
                  : check.edit(
                      a.uid,
                      address: url.toString(),
                      username: login,
                      password: password.text,
                      displayName: label,
                      dropFolderKeys: drop,
                    ))
              .timeout(const Duration(seconds: 10));
      if (!mounted || token.isCancelled) return;
      setState(() => checking = null);
      switch (result) {
        case Added(:final uid):
          showAppSnackBar(
            context,
            dav ? l.cloudAddedDav(label) : l.cloudAdded(label),
          );
          if (dav) {
            _replace(
              '${kind.accountsPath}/${Uri.encodeComponent(uid)}/folder',
              CloudFolderPickerPage(uid: uid, afterAdd: true),
              extra: true,
            );
          } else {
            Navigator.pop(context);
          }
        case Edited():
          showAppSnackBar(context, l.cloudSaved(label));
          Navigator.pop(context);
        case AlreadyAdded(:final uid) || DuplicateOf(:final uid):
          final existing = await repo.accounts.live(uid);
          if (!mounted) return;
          showAppSnackBar(context, l.cloudDuplicate(existing.source.name));
          _replace(
            '${kind.accountsPath}/${Uri.encodeComponent(uid)}',
            CloudAccountFormPage(
              kind: kind,
              uid: uid,
              setupPath: widget.setupPath,
            ),
          );
        case DifferentRoot(:final prefill):
          setState(() => different = prefill);
          _reveal();
        case NeedsFolderDecision(:final outsideKeys):
          if (await confirmAction(
                context,
                title: l.cloudDrop(outsideKeys.length),
                message: l.cloudDropDetail(outsideKeys.join('”, “'), url.path),
                details: Text(l.cloudRebase(a!.name)),
                confirmLabel: l.cloudDropSave,
                cancelLabel: l.scanSetupSheetCancel,
                destructive: true,
              ) &&
              mounted) {
            await _submit(outsideKeys);
          }
      }
    } catch (e) {
      if (!mounted || token.isCancelled) return;
      token.cancel();
      final kind = e is SourceError ? e.kind : SourceErrorKind.unreachable;
      if (a != null &&
          password.text.isEmpty &&
          kind == SourceErrorKind.authFailed) {
        ref.read(cloudSyncProvider).reportAuthFailed(a.uid);
      }
      setState(() {
        checking = null;
        error = kind;
      });
      _reveal();
    }
  }

  void _addNew() {
    final prefill = different!;
    final welcome = widget.setupPath;
    if (welcome != null) {
      context.push(
        welcome,
        extra: CloudAccountFormPage(
          kind: widget.kind,
          prefill: prefill,
          setupPath: welcome,
        ),
      );
    } else {
      context.push('${widget.kind.accountsPath}/add', extra: prefill);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.account;
    final status = a == null
        ? const CloudSyncStatus(SyncPhase.idle)
        : ref.watch(cloudStatusProvider(a.uid)).value ??
              const CloudSyncStatus(SyncPhase.idle);
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final url = parseServer(address.text);
    final warning = warnHttp(url);
    final bad = error == SourceErrorKind.authFailed;
    final rejected =
        status.phase == SyncPhase.needsLogin && password.text.isEmpty;
    final helper = [
      if (dav) l.cloudAppPassword,
      if (editing) l.cloudKeep,
    ].join(' ');
    void submit(String _) => _submit();
    final button = FilledButton(
      onPressed: enabled ? () => _submit() : null,
      child: Text(editing ? l.cloudCheckSave : l.cloudCheckAdd),
    );
    return CloudAccountPage(
      title: editing ? l.cloudEdit : l.cloudAdd,
      subtitle: editing ? widget.kind.shortTitle : widget.kind.title,
      children: [
        if (a == null)
          Text(
            dav ? l.cloudDavIntro : l.cloudSubIntro,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else
          AccountStatusBand(account: a, status: status),
        KGap(key: notice, KSpace.x4),
        if (different != null || error != null && !bad) ...[
          FormNotice(
            error: error,
            dav: dav,
            host: url?.host ?? '',
            addNew: different == null ? null : _addNew,
          ),
          const KGap(KSpace.x3),
        ],
        SetupCard(
          children: [
            Padding(
              padding: const EdgeInsets.all(KSpace.x4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: KSpace.x4,
                children: [
                  KTextFieldRow(
                    label: l.cloudAddress,
                    controller: address,
                    latin: KLatinInput.url,
                    enabled: !busy,
                    onChanged: _addressChanged,
                    onSubmitted: submit,
                    invalid: different != null,
                    error: invalid ? l.cloudInvalid : null,
                    warning: warning ? l.cloudHttp : null,
                    helper: warning
                        ? null
                        : dav
                        ? l.cloudDavHelp
                        : l.cloudSubHelp,
                  ),
                  KTextFieldRow(
                    label: l.cloudUser,
                    controller: user,
                    enabled: !busy,
                    onChanged: _changed,
                    onSubmitted: submit,
                    invalid: bad,
                  ),
                  TextField(
                    controller: password,
                    enabled: !busy,
                    obscureText: !visible,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.visiblePassword,
                    onSubmitted: submit,
                    onChanged: _changed,
                    decoration: InputDecoration(
                      labelText: l.cloudPassword,
                      border: const OutlineInputBorder(),
                      filled: false,
                      helperText: helper.isEmpty ? null : helper,
                      helperMaxLines: 24,
                      errorMaxLines: 8,
                      errorText: bad
                          ? l.cloudBadPassword
                          : rejected
                          ? l.cloudRejected
                          : null,
                      suffixIcon: KIconButton(
                        icon: visible ? KIcons.eyeOff : KIcons.eye,
                        tooltip: visible ? l.cloudHide : l.cloudShow,
                        onPressed: busy
                            ? null
                            : () => setState(() => visible = !visible),
                      ),
                    ),
                  ),
                  KTextFieldRow(
                    label: l.cloudName,
                    controller: name,
                    enabled: !busy,
                    onSubmitted: submit,
                    onChanged: (v) {
                      customName = true;
                      _changed(v);
                    },
                    helper: editing ? null : l.cloudAuto,
                  ),
                ],
              ),
            ),
          ],
        ),
        const KGap(KSpace.x4),
        if (busy)
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: KSpace.x3,
            children: [
              const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(),
              ),
              Text(l.cloudChecking),
              TextButton(
                onPressed: () {
                  checking?.cancel();
                  setState(() => checking = null);
                },
                child: Text(l.scanSetupSheetCancel),
              ),
            ],
          )
        else if (FormFactor.of(context) == FormFactor.desktop)
          Align(alignment: Alignment.centerRight, child: button)
        else
          button,
        if (a != null) ...[
          if (dav) ...[
            const KGap(KSpace.x5),
            RescanActions(account: a, status: status, busy: busy),
          ],
          const KGap(KSpace.x5),
          SetupCard(
            children: [
              SetupRowFrame(
                leading: Icon(KIcons.delete, color: theme.colorScheme.error),
                title: Text(
                  l.cloudDelete,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                enabled: !busy,
                onTap: busy ? null : () => deleteAccount(context, ref, a),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
