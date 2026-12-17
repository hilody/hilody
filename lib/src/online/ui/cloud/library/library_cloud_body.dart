import 'package:material_ui/material_ui.dart';

import '../../../../library/data/cloud/cloud_accounts_query.dart';
import '../cloud_kinds.dart';
import 'library_cloud_tabs.dart';
import 'library_search_results.dart';

/// Content body for a structured music-library cloud page (Subsonic / Navidrome).
///
/// Renders [LibraryCloudTabs] when [query] is blank (keyed by [account.uid] so
/// switching accounts resets to the first tab), or [LibrarySearchResults] while
/// searching.
class LibraryCloudBody extends StatelessWidget {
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
  Widget build(BuildContext context) {
    if (query.trim().isNotEmpty) {
      return LibrarySearchResults(kind: kind, account: account, query: query);
    }
    return LibraryCloudTabs(
      key: ValueKey(account.uid),
      kind: kind,
      account: account,
    );
  }
}
