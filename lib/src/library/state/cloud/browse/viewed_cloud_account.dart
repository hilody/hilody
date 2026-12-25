import 'package:flutter_riverpod/flutter_riverpod.dart';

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
