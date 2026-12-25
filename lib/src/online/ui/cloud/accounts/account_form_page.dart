import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../state/source/cloud_kind_setting.dart';
import '../../search/online_locations.dart';
import '../cloud_folder_picker_page.dart';
import '../cloud_kinds.dart';
import 'account_form_states.dart';
import 'account_list_page.dart';
import 'account_status_band.dart';
import 'delete_account_dialog.dart';
import 'library_section.dart';
import 'rescan_actions.dart';

final _log = Logger('cloud.account_form');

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
  bool customName = false,
      invalid = false,
      needPassword = false,
      committing = false,
      cancelling = false,
      _onPrefillOrigin = false;
  String? _prefillSecret;
  SourceAddress? _prefillOrigin;
  CancelToken? checking;
  ({SourceErrorKind? kind})? failure;
  AccountPrefill? different;
  bool get busy => checking != null;
  // This form serves Subsonic and WebDAV; only WebDAV scans.
  bool get dav => widget.kind.traits.scansIntoLibrary;
  bool get editing => widget.account != null;
  bool _originChanged(SourceAddress? url) {
    final root = widget.account?.root;
    if (root == null || url == null) return false;
    final saved = parseServer(root);
    return saved != null && !sameCloudOrigin(saved, url);
  }

  bool _samePrefillOrigin(SourceAddress? url) =>
      url != null &&
      _prefillOrigin != null &&
      sameCloudOrigin(_prefillOrigin!, url);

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
    if (a == null && (p?.password?.isNotEmpty ?? false)) {
      _prefillSecret = p!.password;
      _prefillOrigin = parseServer(p.address);
      _onPrefillOrigin = true;
    }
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
    failure = null;
    if (editing) needPassword = false;
    if (different != null) {
      different = AccountPrefill(
        widget.kind.name,
        different!.address,
        user.text.trim(),
        password.text.isEmpty ? different!.password : password.text,
      );
    }
  });
  void _passwordChanged(String value) => setState(() {
    failure = null;
    needPassword = false;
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
    failure = null;
    invalid = false;
    different = null;
    final next = parseServer(value);
    if (_prefillSecret != null) {
      if (next != null) {
        if (!_samePrefillOrigin(next) &&
            (_onPrefillOrigin || password.text == _prefillSecret)) {
          password.clear();
          _onPrefillOrigin = false;
          needPassword = true;
        } else if (_samePrefillOrigin(next)) {
          _onPrefillOrigin = true;
        }
      }
    } else if (editing) {
      needPassword = false;
    }
    if (!customName) name.text = next?.host ?? '';
  });
  void _finishCheck() => setState(() {
    checking = null;
    committing = false;
    cancelling = false;
  });
  void _cancel() {
    if (committing || cancelling) return;
    checking?.cancel();
    setState(() => cancelling = true);
  }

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
    final submittedPassword = password.text;
    if (a != null && submittedPassword.isEmpty && _originChanged(url)) {
      setState(() => needPassword = true);
      _reveal();
      return;
    }
    if (a == null &&
        _prefillSecret != null &&
        !_samePrefillOrigin(url) &&
        (_onPrefillOrigin || submittedPassword == _prefillSecret)) {
      password.clear();
      setState(() {
        _onPrefillOrigin = false;
        needPassword = true;
      });
      _reveal();
      return;
    }
    final l = AppLocalizations.of(context);
    final route = ModalRoute.of(context);
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final token = CancelToken();
    setState(() {
      checking = token;
      committing = false;
      cancelling = false;
      needPassword = false;
      failure = null;
      different = null;
      address.text = url.toString();
    });
    final label = name.text.trim().isEmpty ? url.host : name.text.trim();
    final login = user.text.trim();
    void markCommit() {
      if (mounted && checking == token && !committing) {
        setState(() => committing = true);
      }
    }

    try {
      final repo = ref.read(cloudAccountRepositoryProvider);
      final check = checkingRepository(repo, token);
      final kind = widget.kind;
      final result = await (a == null
          ? check.add(
              kind.name,
              url.toString(),
              login,
              submittedPassword,
              label,
              cancel: token,
              onCommit: markCommit,
            )
          : check.edit(
              a.uid,
              address: url.toString(),
              username: login,
              password: submittedPassword,
              displayName: label,
              dropFolderKeys: drop,
              cancel: token,
              onCommit: markCommit,
            ));
      if (!mounted || checking != token) return;
      if (token.isCancelled && !committing) {
        _finishCheck();
        return;
      }
      switch (result) {
        case Added(:final uid):
          if (widget.setupPath == null) {
            await ref.read(cloudKindSettingProvider.notifier).select(kind.name);
            if (!mounted || checking != token) return;
          }
          _finishCheck();
          if (messenger != null && messenger.mounted) {
            showAppSnackBarOn(
              messenger,
              dav ? l.cloudAddedDav(label) : l.cloudAdded(label),
            );
          }
          if (route?.isCurrent != true) return;
          final welcome = widget.setupPath;
          if (welcome != null) {
            if (dav) {
              context.pushReplacement(
                welcome,
                extra: CloudFolderPickerPage(uid: uid, afterAdd: true),
              );
            } else if (nav.mounted) {
              nav.pop();
            }
          } else {
            // Leave the form first: a bare `go` keeps it in the desktop
            // history, and Back would open it empty.
            final router = GoRouter.of(context);
            if (router.canPop()) router.pop();
            if (dav) {
              router.go(
                '${kind.accountsPath}/${Uri.encodeComponent(uid)}/folder',
                extra: true,
              );
            } else {
              router.go(OnlineLocations.root);
            }
          }
        case Edited():
          _finishCheck();
          if (messenger != null && messenger.mounted) {
            showAppSnackBarOn(messenger, l.cloudSaved(label));
          }
          if (route?.isCurrent == true && nav.mounted) nav.pop();
        case AlreadyAdded(:final uid) || DuplicateOf(:final uid):
          final existing = await repo.accounts.live(uid);
          if (!mounted || checking != token) return;
          if (token.isCancelled) {
            _finishCheck();
            return;
          }
          _finishCheck();
          if (route?.isCurrent != true) return;
          if (messenger != null && messenger.mounted) {
            showAppSnackBarOn(
              messenger,
              l.cloudDuplicate(existing.source.name),
            );
          }
          _replace(
            '${kind.accountsPath}/${Uri.encodeComponent(uid)}',
            CloudAccountFormPage(
              kind: kind,
              uid: uid,
              setupPath: widget.setupPath,
            ),
          );
        case DifferentRoot(:final prefill):
          setState(() {
            checking = null;
            committing = false;
            cancelling = false;
            different = prefill;
          });
          _reveal();
        case NeedsPassword():
          setState(() {
            checking = null;
            committing = false;
            cancelling = false;
            needPassword = true;
          });
          _reveal();
        case NeedsFolderDecision(:final outsideKeys):
          _finishCheck();
          if (route?.isCurrent != true) return;
          final parts = url.path.split('/');
          final path = parts.length > 3
              ? '…/${parts.sublist(parts.length - 2).join('/')}'
              : url.path;
          final names = outsideKeys.map(
            (key) => key.isEmpty ? '/' : key.split('/').last,
          );
          if (await confirmAction(
                context,
                title: l.cloudDrop(outsideKeys.length),
                message: l.cloudDropDetail(names.join('”, “'), path),
                details: Text(l.cloudRebase(a!.name)),
                confirmLabel: l.cloudDropSave,
                cancelLabel: l.scanSetupSheetCancel,
                destructive: true,
              ) &&
              mounted) {
            await _submit(outsideKeys);
          }
      }
    } on Object catch (e) {
      final kind = e is SourceError ? e.kind : null;
      if (e is! SourceError) {
        final op = a == null ? 'add' : 'edit';
        _log.warning('cloud account $op failed: ${e.runtimeType}');
      }
      if (!mounted || checking != token) return;
      if (token.isCancelled || kind == SourceErrorKind.cancelled) {
        _finishCheck();
        return;
      }
      token.cancel();
      final saved = a?.root == null ? null : parseServer(a!.root!);
      if (a != null &&
          submittedPassword.isEmpty &&
          saved == url &&
          login == a.account &&
          kind == SourceErrorKind.authFailed) {
        ref.read(cloudSyncProvider).reportAuthFailed(a.uid);
      }
      setState(() {
        checking = null;
        committing = false;
        cancelling = false;
        failure = (kind: kind);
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
    final bad = failure?.kind == SourceErrorKind.authFailed;
    final rejected =
        status.phase == SyncPhase.needsLogin && password.text.isEmpty;
    final helper = [
      if (dav) l.cloudAppPassword,
      if (editing && !_originChanged(url)) l.cloudKeep,
    ].join(' ');
    void submit(String _) => _submit();
    final button = FilledButton(
      onPressed: enabled ? () => _submit() : null,
      child: Text(editing ? l.cloudCheckSave : l.cloudCheckAdd),
    );
    return PopScope(
      canPop: !committing,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !committing) {
          checking?.cancel();
          checking = null;
        }
      },
      child: CloudAccountPage(
        title: editing ? l.cloudEdit : l.cloudAdd,
        subtitle: editing
            ? widget.kind.shortTitle(context)
            : widget.kind.title(context),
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
          if (different != null || failure != null && !bad) ...[
            FormNotice(
              error: failure?.kind,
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
                      latin: KLatinInput.code,
                      enabled: !busy,
                      onChanged: _changed,
                      onSubmitted: submit,
                      invalid: bad,
                    ),
                    KTextFieldRow(
                      label: l.cloudPassword,
                      controller: password,
                      enabled: !busy,
                      obscure: true,
                      visibilityLabels: (show: l.cloudShow, hide: l.cloudHide),
                      onSubmitted: submit,
                      onChanged: _passwordChanged,
                      helper: helper.isEmpty ? null : helper,
                      error: needPassword
                          ? l.cloudOriginPassword
                          : bad
                          ? l.cloudBadPassword
                          : rejected
                          ? l.cloudRejected
                          : null,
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
            Row(
              spacing: KSpace.x3,
              children: [
                Expanded(
                  child: KStatusLine(
                    leading: CircularProgressIndicator(
                      strokeWidth: 2,
                      value: MediaQuery.disableAnimationsOf(context)
                          ? 0.25
                          : null,
                    ),
                    text: l.cloudChecking,
                  ),
                ),
                TextButton(
                  onPressed: committing || cancelling ? null : _cancel,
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
                  leading: Icon(KIcons.delete, color: theme.colorScheme.error),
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
        ],
      ),
    );
  }
}
