import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/state/database_providers.dart';
import '../../../platform/state/secret_store_provider.dart';
import '../../../platform/state/settings_providers.dart';
import '../../data/cloud/cloud_login_vault.dart';

final cloudLoginVaultProvider = Provider<CloudLoginVault>(
  (ref) => CloudLoginVault(
    ref.watch(appDatabaseProvider),
    ref.watch(secretStoreProvider),
    ref.watch(settingsStoreProvider),
  ),
);

/// Whether the device keyring takes a new login now. A sign-in page of a
/// `loginInKeyring` source asks before the user types anything.
final cloudKeyringCheckProvider = Provider<Future<bool> Function()>(
  (ref) => ref.watch(cloudLoginVaultProvider).works,
);

/// Watched once by the app root: cleans the keyring up after the first frame,
/// which a slow keyring must not delay.
final cloudLoginCleanupProvider = Provider<void>((ref) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (ref.mounted) unawaited(ref.read(cloudLoginVaultProvider).cleanUp());
  });
});
