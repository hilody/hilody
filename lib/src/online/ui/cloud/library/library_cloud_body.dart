import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:material_ui/material_ui.dart';

// reuse-ok: ui-no-data: only the type CloudAccountView
import '../../../../library/data/cloud/cloud_accounts_query.dart';
import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../source/refresh_keys.dart';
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
    Future<void> refresh() =>
        ref.read(cloudNewestAlbumsProvider(kind.name).notifier).refresh();
    void retry() => unawaited(refresh());
    // With a page token left, the tab itself says how reading on went.
    final initialEmpty =
        newest.accountUid == account.uid &&
        newest.items.isEmpty &&
        !newest.hasMore &&
        !newest.loading;
    final initialBusy =
        initialEmpty && newest.error?.kind == SourceErrorKind.rateLimited;

    Widget child;
    if (initialEmpty) {
      if (newest.offline) {
        child = CloudOfflineView(onRetry: retry);
      } else if (newest.error?.kind == SourceErrorKind.authFailed) {
        child = CloudNeedsLoginView(
          kind: kind,
          accountName: account.name,
          onSignIn: () => openCloudAccountPage(context, kind.name, account.uid),
        );
      } else if (initialBusy) {
        child = RefreshKeys(
          onRefresh: retry,
          child: CloudServerBusyView(
            kind: kind,
            accountName: account.name,
            onRefresh: refresh,
          ),
        );
      } else if (newest.error != null) {
        child = CloudUnreachableView(
          kind: kind,
          accountName: account.name,
          onRetry: retry,
          error: newest.error,
          onSignInAgain: () => signInCloudAccountAgain(context, kind, account),
        );
      } else {
        child = LibraryCloudTabs(
          key: ValueKey(account.uid),
          kind: kind,
          account: account,
        );
      }
    } else {
      child = LibraryCloudTabs(
        key: ValueKey(account.uid),
        kind: kind,
        account: account,
      );
    }

    return CloudBusyAutoReloader(
      busy: initialBusy,
      hasContent: newest.accountUid == account.uid && newest.items.isNotEmpty,
      retryAfter: newest.error?.retryAfter,
      scopeKey: account.uid,
      onReload: retry,
      child: child,
    );
  }
}
