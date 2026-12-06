import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/contract/online_page.dart';

/// The plugin's filter chips under the "Kết quả cho" heading. The first chip
/// ("Tất cả") is the unfiltered answer; [chip] is the chosen filter input,
/// null for that first chip. Choosing one calls [onChip] with its input.
class ResultsChips extends StatelessWidget {
  const ResultsChips({
    super.key,
    required this.filters,
    required this.chip,
    required this.sourceName,
    required this.onChip,
  });

  final List<PageFilter> filters;
  final String? chip;
  final String sourceName;
  final ValueChanged<String?> onChip;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: libraryGutter(context),
        right: libraryGutter(context),
        bottom: KSpace.x3,
      ),
      child: Semantics(
        container: true,
        label: l10n.onlineFiltersLabel(sourceName),
        child: KChipLine(
          children: [
            KChip(
              dense: true,
              selected: chip == null,
              label: Text(l10n.onlineFilterAll),
              onTap: () => onChip(null),
            ),
            for (final f in filters)
              KChip(
                dense: true,
                selected: chip == f.input,
                label: Text(f.title),
                onTap: () => onChip(f.input),
              ),
          ],
        ),
      ),
    );
  }
}
