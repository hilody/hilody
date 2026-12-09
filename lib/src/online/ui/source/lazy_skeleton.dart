import 'package:kanaru_ui/kanaru_ui.dart' show KMediaCardSkeletonList;
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../states/shelf_skeleton_row.dart';

/// Grey placeholders: five rows for a list, one shelf row otherwise.
class LazySkeleton extends StatelessWidget {
  const LazySkeleton({super.key, required this.list});

  final bool list;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: AppLocalizations.of(context).onlineLoading,
      child: ExcludeSemantics(
        child: list
            ? KMediaCardSkeletonList(
                rowCount: 5,
                horizontalPadding: libraryRowGutter(context),
              )
            : const ShelfSkeletonRow(),
      ),
    );
  }
}
