import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/browse/library_list_scaffold.dart';

/// `● source · group` above the rows of one genre: a 12 dp dot of the
/// genre's name colour (the theme's `primary` without one), then the source and
/// the genre's group. A page that shows it while loading and when loaded
/// keeps its content from jumping.
class GenreHeadLine extends StatelessWidget {
  const GenreHeadLine({
    super.key,
    required this.sourceName,
    required this.group,
    this.seed,
  });

  final String sourceName;

  /// The group the genre belongs to, already worded for the user.
  final String group;

  /// The genre's name: the dot takes the ink of the tile colour the library
  /// gives that name. Null = `primary`.
  final String? seed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final seed = this.seed;
    final dot = seed == null
        ? scheme.primary
        : KCoverPlaceholderColors.of(seed, Theme.of(context).brightness).ink;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        libraryGutter(context),
        KSpace.x1,
        libraryGutter(context),
        KSpace.x2,
      ),
      child: Row(
        children: [
          ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              child: const SizedBox.square(dimension: 12),
            ),
          ),
          const KGap(KSpace.x2),
          Expanded(
            child: Text(
              '$sourceName · $group',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
