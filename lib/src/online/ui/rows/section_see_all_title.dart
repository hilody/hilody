import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// The text of a section title: `titleMedium` w700, one line, a screen
/// reader's heading.
class SectionTitleText extends StatelessWidget {
  const SectionTitleText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

/// A section title that opens the Xem tất cả page: the title (a tap opens it,
/// kept out of the semantics tree) and a `›` button that screen readers and
/// the keyboard reach, labelled "Xem tất cả: <title>".
class SectionSeeAllTitle extends StatelessWidget {
  const SectionSeeAllTitle({
    super.key,
    required this.text,
    required this.onSeeAll,
  });

  final String text;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: onSeeAll,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: KLayout.minTarget),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SectionTitleText(text),
              ),
            ),
          ),
        ),
        KIconButton(
          icon: KIcons.chevronRight,
          tooltip: l10n.libraryShelfSeeAll,
          semanticLabel: l10n.onlineSeeAllOf(text),
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          onPressed: onSeeAll,
        ),
      ],
    );
  }
}
