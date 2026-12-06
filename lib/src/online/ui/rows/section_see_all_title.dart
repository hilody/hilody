import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// The text of a section title: `titleMedium` w700, one line, a screen
/// reader's heading ([KSeeAllTitle] without a button).
class SectionTitleText extends StatelessWidget {
  const SectionTitleText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => KSeeAllTitle(text: text);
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
    return KSeeAllTitle(
      text: text,
      onSeeAll: onSeeAll,
      seeAllTooltip: l10n.libraryShelfSeeAll,
      seeAllLabel: l10n.onlineSeeAllOf(text),
    );
  }
}
