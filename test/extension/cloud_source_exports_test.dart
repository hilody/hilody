import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody_source_api/hilody_source_api.dart'
    show Ok, Result, SourceError;

/// What an extension writes for the accounts of its own source.
class _AccountPage extends ConsumerWidget {
  const _AccountPage({this.prefill});
  final AccountPrefill? prefill;

  Future<String> _save(WidgetRef ref, CancelToken cancel) async {
    final CloudAccountRepository repo = checkingRepository(
      ref.read(cloudAccountRepositoryProvider),
      cancel,
    );
    try {
      final AccountResult result = await repo.add(
        'fake-cloud',
        prefill?.address ?? '',
        prefill?.username,
        prefill?.password ?? '',
        'Fake',
      );
      return _said(result);
    } on SourceError catch (error) {
      return error.kind.name;
    }
  }

  static String _said(AccountResult result) => switch (result) {
    Added(:final uid) => 'added $uid',
    AlreadyAdded(:final uid) => 'already $uid',
    Edited() => 'edited',
    DuplicateOf(:final uid) => 'duplicate of $uid',
    DifferentRoot(:final prefill) => 'other root ${prefill.address}',
    NeedsFolderDecision(:final outsideKeys) => 'folders $outsideKeys',
    NeedsPassword() => 'password',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<CloudAccountView> accounts =
        ref.watch(cloudAccountsProvider).value ?? const [];
    return CloudAccountPage(
      title: 'Fake cloud',
      subtitle: 'Accounts',
      actions: [
        TextButton(
          onPressed: () => _save(ref, CancelToken()),
          child: const Text('Save'),
        ),
      ],
      children: [
        for (final account in accounts)
          TextButton(
            onPressed: () => deleteAccount(context, ref, account),
            child: Text(account.name),
          ),
      ],
    );
  }
}

/// What the page of a source that signs in itself adds: the state of the
/// account (the keyring notice and its two buttons) and a borrowed connection.
Widget _state(WidgetRef ref, CloudAccountView account) {
  final CloudSyncStatus? status = ref
      .watch(cloudStatusProvider(account.uid))
      .value;
  return status == null || status.phase == SyncPhase.idle
      ? const SizedBox.shrink()
      : AccountStatusBand(account: account, status: status);
}

Future<Result<void, SourceError>> _ask(WidgetRef ref, String uid) =>
    withCloudAccount<void>(
      ref,
      uid,
      (provider, cancel) async => const Ok(null),
    );

/// What the source keeps outside its pages: the flow of a sign-in.
class _Flow extends Notifier<void> {
  @override
  void build() {}

  Future<Object?> run(String uid) async {
    final bool keyring = await ref.read(cloudKeyringCheckProvider)();
    final SecureScreen screen = ref.read(secureScreenProvider);
    final LinkOpener links = ref.read(linkOpenerProvider);
    final release = screen.hold();
    final result = await withCloudAccountFrom<void>(
      ref,
      uid,
      (provider, cancel) async => const Ok(null),
    );
    release();
    refreshCloudRoot(ref, 'fake-cloud', uid);
    forgetCloudListings(ref, 'fake-cloud', uid);
    return (keyring, links, result);
  }
}

/// What a source of folders puts between the songs.
List<FolderInsert> _inserts(
  WidgetRef ref, {
  required String uid,
  required String folderId,
}) => const [
  FolderInsert(beforeSong: 0, key: ValueKey('note'), builder: _note),
];

Widget _note(BuildContext context) => const SizedBox.shrink();

/// The account page of a source of folders, and the way to one of its folders.
List<Widget> _library(
  CloudSourceEntry entry,
  CloudAccountView account,
  CloudSyncStatus status,
) => [
  CloudLibrarySection(
    account: account,
    kind: CloudKind(entry),
    status: status,
    busy: false,
  ),
  RescanActions(account: account, status: status, busy: false),
];

String _folderPage(String uid, String folderKey) =>
    FolderLocation(sourceUid: uid, key: folderKey).path;

/// The page needs the app's translations to be pumped, which this group does
/// not export: what is checked here is that it compiles from the package alone.
void main() {
  test('the account page export group is complete', () {
    final group = File('lib/hilody.dart')
        .readAsLinesSync()
        .skipWhile((l) => !l.startsWith('// What the account page'))
        .takeWhile((l) => l.isNotEmpty)
        .where((l) => !l.startsWith('//'))
        .join(' ');
    final exports = [
      for (final m in RegExp(r'export\s[^;]*;').allMatches(group))
        m[0]!.replaceAll(RegExp(r'\s+'), ' '),
    ];
    expect(exports, [
      "export 'src/library/data/cloud/cloud_account_repository.dart' show AccountPrefill, AccountResult, Added, AlreadyAdded, CloudAccountRepository, DifferentRoot, DuplicateOf, Edited, NeedsFolderDecision, NeedsPassword;",
      "export 'src/library/data/cloud/cloud_accounts_query.dart' show CloudAccountView;",
      "export 'src/library/state/cloud/browse/folder_browse_controller.dart' show forgetCloudListings, refreshCloudRoot;",
      "export 'src/library/state/cloud/cloud_account_states_impl.dart' show checkingRepository, cloudStatusProvider, withCloudAccount, withCloudAccountFrom;",
      "export 'src/library/state/cloud/cloud_accounts_providers.dart' show cloudAccountRepositoryProvider, cloudAccountsProvider;",
      "export 'src/library/state/cloud/cloud_sync_controller.dart' show CloudSyncStatus, SyncPhase;",
      "export 'src/online/ui/cloud/accounts/account_list_page.dart' show CloudAccountPage;",
      "export 'src/online/ui/cloud/accounts/account_status_band.dart' show AccountStatusBand;",
      "export 'src/online/ui/cloud/accounts/delete_account_dialog.dart' show deleteAccount;",
      "export 'src/online/ui/cloud/accounts/library_section.dart' show CloudLibrarySection;",
      "export 'src/online/ui/cloud/accounts/rescan_actions.dart' show RescanActions;",
      "export 'src/online/ui/cloud/cloud_kinds.dart' show CloudKind;",
      "export 'src/library/ui/folders/folder_locations.dart' show FolderLocation;",
      "export 'src/online/ui/cloud/cloud_routes.dart' show openCloudAccountPage;",
      "export 'src/library/state/cloud/cloud_login_vault_provider.dart' show cloudKeyringCheckProvider;",
      "export 'src/platform/domain/link_opener.dart' show ExternalLinkOpener, LinkOpener;",
      "export 'src/platform/domain/secure_screen.dart' show SecureScreen;",
      "export 'src/platform/state/link_opener_provider.dart' show externalLinkOpenerProvider, linkOpenerProvider;",
      "export 'src/platform/state/secure_screen_provider.dart' show secureScreenProvider;",
    ]);
  });

  test('an extension builds its account page from the package', () {
    const page = _AccountPage(prefill: AccountPrefill('fake-cloud', '', null));
    expect(page.prefill?.kind, 'fake-cloud');
    expect(cloudAccountsProvider, isNotNull);
    expect(cloudAccountRepositoryProvider, isNotNull);
    expect(<Function>[
      _state,
      _ask,
      _inserts,
      _Flow.new,
      _library,
      _folderPage,
    ], isNotEmpty);
  });
}
