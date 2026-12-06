import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';

ThemeData _headingTheme(ThemeData theme) => theme.copyWith(
  textTheme: theme.textTheme.copyWith(
    titleLarge: theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w700,
    ),
  ),
);

/// The "Kết quả cho “…”" heading sliver.
Widget resultsHeadingSliver(BuildContext context, String query) {
  final gutter = libraryGutter(context);
  return SliverPadding(
    padding: EdgeInsets.fromLTRB(gutter, KSpace.x2, gutter, KSpace.x3),
    sliver: SliverToBoxAdapter(
      // Mockup `.kdt.olrh`: 24/32 w700, the M3 headlineSmall role.
      // KGridHeading reads titleLarge, so it gets that role swapped here
      // instead of a new style in kanaru_ui.
      child: Theme(
        data: _headingTheme(Theme.of(context)),
        child: KGridHeading(
          title: AppLocalizations.of(context).onlineResultsTitle(query),
        ),
      ),
    ),
  );
}
