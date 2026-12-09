import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// The source answered with nothing for the query.
class NoResultsView extends StatelessWidget {
  const NoResultsView({
    super.key,
    required this.sourceName,
    required this.query,
    this.withHint = true,
  });

  final String sourceName;
  final String query;

  /// The "try other keywords" line belongs to a search with no results at
  /// all, not to one chip that answered nothing.
  final bool withHint;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KEmpty(
      icon: KIcons.search,
      title: l10n.onlineNoResults(sourceName, query),
      message: withHint ? l10n.onlineNoResultsHint : null,
    );
  }
}
