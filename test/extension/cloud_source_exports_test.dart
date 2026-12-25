import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody_source_api/hilody_source_api.dart' show SourceError;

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

/// The page needs the app's translations to be pumped, which this group does
/// not export: what is checked here is that it compiles from the package alone.
void main() {
  test('an extension builds its account page from the package', () {
    const page = _AccountPage(prefill: AccountPrefill('fake-cloud', '', null));
    expect(page.prefill?.kind, 'fake-cloud');
    expect(cloudAccountsProvider, isNotNull);
    expect(cloudAccountRepositoryProvider, isNotNull);
  });
}
