import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';

/// Grey placeholders: five rows for a list, one shelf row otherwise.
class LazySkeleton extends StatelessWidget {
  const LazySkeleton({super.key, required this.list});

  final bool list;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final scheme = Theme.of(context).colorScheme;
    final gutter = libraryGutter(context);
    return Semantics(
      container: true,
      label: AppLocalizations.of(context).onlineLoading,
      child: ExcludeSemantics(
        child: list
            ? Column(
                children: [
                  for (var i = 0; i < 5; i++)
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: gutter),
                      child: SizedBox(
                        height: KMediaCard.extentOf(scaler),
                        child: Row(
                          spacing: KSpace.x3,
                          children: [
                            SizedBox.square(
                              dimension: KMediaCard.coverSize,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerHigh,
                                  borderRadius: KMediaCard.coverRadius,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  KSkeletonLine(
                                    fontSize: 14,
                                    widthFactor: 0.6,
                                    color: scheme.surfaceContainerHighest,
                                  ),
                                  KSkeletonLine(
                                    fontSize: 12,
                                    widthFactor: 0.35,
                                    color: scheme.surfaceContainerHighest,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              )
            : SizedBox(
                height: 140 + KGridCard.footerExtent(scaler),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  itemCount: 5,
                  separatorBuilder: (_, _) => const KGap(KSpace.x3),
                  itemBuilder: (_, _) => SizedBox(
                    width: 140,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: KMediaCard.coverRadius,
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
