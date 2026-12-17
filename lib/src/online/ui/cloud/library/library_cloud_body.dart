import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../library/data/cloud/cloud_accounts_query.dart';
import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../cloud_kinds.dart';
import '../cloud_routes.dart';
import '../page/cloud_page_states.dart';
import 'library_cloud_tabs.dart';
import 'library_search_results.dart';

/// Content body for a structured music-library cloud page (Subsonic / Navidrome).
///
/// Renders [LibraryCloudTabs] when [query] is blank (keyed by [account.uid] so
/// switching accounts resets to the first tab), whole-body failure views when
/// initial tab-0 loading fails, or [LibrarySearchResults] while searching.
class LibraryCloudBody extends ConsumerWidget {
  const LibraryCloudBody({
    super.key,
    required this.kind,
    required this.account,
    required this.query,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (query.trim().isNotEmpty) {
      return LibrarySearchResults(kind: kind, account: account, query: query);
    }
    final newest = ref.watch(cloudNewestAlbumsProvider(kind.name));
    if (newest.accountUid == account.uid &&
        newest.items.isEmpty &&
        !newest.loading) {
      void retry() => unawaited(
        ref.read(cloudNewestAlbumsProvider(kind.name).notifier).refresh(),
      );
      if (newest.offline) {
        return CloudOfflineView(onRetry: retry);
      }
      if (newest.error?.kind == SourceErrorKind.authFailed) {
        return CloudNeedsLoginView(
          accountName: account.name,
          onSignIn: () => openCloudAccountPage(context, kind.name, account.uid),
        );
      }
      if (newest.error?.kind == SourceErrorKind.rateLimited) {
        return Align(
          alignment: Alignment.topCenter,
          child: CloudServerBusyNotice(
            kind: kind,
            accountName: account.name,
            onRetry: retry,
          ),
        );
      }
      if (newest.error != null) {
        return CloudUnreachableView(accountName: account.name, onRetry: retry);
      }
    }
    return LibraryCloudTabs(
      key: ValueKey(account.uid),
      kind: kind,
      account: account,
    );
  }
}
