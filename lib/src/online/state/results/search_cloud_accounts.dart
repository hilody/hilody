import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../extension/state/extension_providers.dart';
import '../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../plugins/state/plugin_actions_provider.dart';

/// The cloud accounts the Search screen may ask: those of a source this build
/// has and whose feature is not locked, only while more than the Free limit of
/// streaming plugins may work. Null until the accounts are read.
final searchCloudAccountsProvider =
    Provider.autoDispose<List<CloudAccountView>?>((ref) {
      final kinds = ref.watch(usableCloudKindsProvider);
      // Nothing to ask: the accounts are not even read.
      if (kinds.isEmpty) return const [];
      if (!ref.watch(pluginStreamingUnlockedProvider)) return const [];
      final read = ref.watch(cloudAccountsProvider);
      // A list that cannot be read is an empty one.
      final accounts = read.value ?? (read.hasError ? const [] : null);
      if (accounts == null) return null;
      return [
        for (final account in accounts)
          if (kinds.contains(account.kind)) account,
      ];
    });
