import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:logging/logging.dart';

import '../cloud_account_prefs_provider.dart';
import '../cloud_account_states_impl.dart';

/// Currently viewed cloud account uid for [kind], resolved from
/// [cloudAccountPrefsProvider] and the live accounts in [cloudAccountsProvider].
final viewedCloudAccountUidProvider = Provider.family<String?, String>((
  ref,
  kind,
) {
  final accounts = ref.watch(cloudAccountsProvider).value;
  if (accounts == null) return null;
  final kindUids = [
    for (final account in accounts)
      if (account.kind == kind) account.uid,
  ];
  if (kindUids.isEmpty) return null;
  return ref.watch(cloudAccountPrefsProvider).viewing(kind, kindUids);
}, isAutoDispose: true);

final _log = Logger('cloud.viewed');

/// Before something of [uid] is used away from the Cloud page: saves the
/// account that page shows as the chosen one of its kind. With none saved it
/// shows the account used last, and would move to [uid].
Future<void> keepViewedCloudAccount(
  T Function<T>(ProviderListenable<T> provider) read,
  String uid,
) async {
  try {
    final kind = read(cloudAccountsProvider).value
        ?.where((a) => a.uid == uid)
        .firstOrNull
        ?.kind;
    if (kind == null || read(cloudAccountPrefsProvider).view[kind] != null) {
      return;
    }
    final viewed = read(viewedCloudAccountUidProvider(kind));
    if (viewed == null) return;
    await read(cloudAccountPrefsProvider.notifier).select(kind, viewed);
  } on Object catch (e) {
    _log.warning('viewed account not saved: ${e.runtimeType}');
  }
}

/// Currently viewed [CloudAccountView] for [kind], or null when none is live.
final viewedCloudAccountProvider = Provider.family<CloudAccountView?, String>((
  ref,
  kind,
) {
  final uid = ref.watch(viewedCloudAccountUidProvider(kind));
  if (uid == null) return null;
  final accounts = ref.watch(cloudAccountsProvider).value;
  if (accounts == null) return null;
  for (final account in accounts) {
    if (account.uid == uid) return account;
  }
  return null;
}, isAutoDispose: true);
