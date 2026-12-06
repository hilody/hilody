import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/contract/online_page.dart';

/// The plugin's filter chips under the "Kết quả cho" heading. The first chip
/// ("Tất cả") is the unfiltered answer; [chip] is the chosen filter input,
/// null for that first chip. Choosing one calls [onChip] with its input.
///
/// One line that starts at the heading's left edge and scrolls sideways when
/// the chips do not fit (the gutter is its scroll padding, so on a phone the
/// chips bleed to the screen edges). The chosen chip is brought into view.
class ResultsChips extends StatefulWidget {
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
  State<ResultsChips> createState() => _ResultsChipsState();
}

class _ResultsChipsState extends State<ResultsChips> {
  final _chosen = GlobalKey();
  final _row = GlobalKey();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(ResultsChips old) {
    super.didUpdateWidget(old);
    if (old.chip != widget.chip) _reveal();
  }

  /// Centres the chosen chip by moving only this row, never an ancestor.
  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final chip = _chosen.currentContext?.findRenderObject();
    final row = _row.currentContext?.findRenderObject();
    if (!mounted || !_scroll.hasClients) return;
    if (chip is! RenderBox || row is! RenderBox) return;
    final left = chip.localToGlobal(Offset.zero, ancestor: row).dx;
    final position = _scroll.position;
    final target = left + chip.size.width / 2 - position.viewportDimension / 2;
    _scroll.jumpTo(target.clamp(0, position.maxScrollExtent));
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final gap = FormFactor.of(context) == FormFactor.desktop
        ? KSpace.x1 + 2
        : KSpace.x2;
    Widget chip(String? input, String title) {
      final selected = widget.chip == input;
      return KChip(
        key: selected ? _chosen : null,
        dense: true,
        selected: selected,
        label: Text(title),
        onTap: () => widget.onChip(input),
      );
    }

    final chips = [
      chip(null, l10n.onlineFilterAll),
      for (final f in widget.filters) chip(f.input, f.title),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.x3),
      child: Semantics(
        container: true,
        label: l10n.onlineFiltersLabel(widget.sourceName),
        // A mouse drags the row too, as on the app's shelves.
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(
            scrollbars: false,
            dragDevices: {
              ...ScrollConfiguration.of(context).dragDevices,
              PointerDeviceKind.mouse,
            },
          ),
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
            child: Row(
              key: _row,
              children: [
                for (var i = 0; i < chips.length; i++) ...[
                  if (i > 0) SizedBox(width: gap),
                  chips[i],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
