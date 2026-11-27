import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../rows/query_row.dart';

/// The suggestions of the typed [query] (🔍 · text · ↖). With none, one row
/// holding the typed text itself, without ↖: Enter would search the same.
class SuggestionRows extends StatelessWidget {
  const SuggestionRows({
    super.key,
    required this.query,
    required this.suggestions,
    required this.onOpen,
    required this.onFill,
  });

  final String query;
  final List<String> suggestions;
  final ValueChanged<String> onOpen;
  final ValueChanged<String> onFill;

  @override
  Widget build(BuildContext context) {
    if (suggestions.isEmpty) {
      return QueryRow(
        icon: KIcons.search,
        query: query.trim(),
        onTap: () => onOpen(query.trim()),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final s in suggestions)
          QueryRow(
            key: ValueKey(s),
            icon: KIcons.search,
            query: s,
            onTap: () => onOpen(s),
            onFill: () => onFill(s),
          ),
      ],
    );
  }
}
