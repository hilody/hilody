import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import '../k_sheet.dart';
import '../picker_frame.dart';
import 'k_fast_scroll_sections.dart';
import 'k_fast_scroll_tile.dart';

/// Words of the jump sheet, given by the caller (the widget knows no
/// language).
class KFastScrollSheetTexts {
  const KFastScrollSheetTexts({
    required this.title,
    required this.subtitle,
    required this.countLabel,
  });

  final String title;

  /// Line under the title, e.g. "Sorted by title · 1,204 songs".
  final String subtitle;

  /// Count line of a group tile, e.g. `(n) => '$n songs'`. Letter grids show
  /// no count.
  final String Function(int count) countLabel;
}

const _letters = <String>[
  '#',
  'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M', //
  'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z',
];

/// Opens the jump sheet and returns the index into `sections.sections` the
/// user picked, or null when the sheet was dismissed.
Future<int?> showKFastScrollSheet(
  BuildContext context, {
  required KFastScrollSections sections,
  required int currentIndex,
  required KFastScrollSheetTexts texts,
}) => showKSheet<int>(
  context,
  alwaysBottom: true,
  builder: (context) =>
      _JumpBody(sections: sections, currentIndex: currentIndex, texts: texts),
);

class _JumpBody extends StatelessWidget {
  const _JumpBody({
    required this.sections,
    required this.currentIndex,
    required this.texts,
  });

  final KFastScrollSections sections;
  final int currentIndex;
  final KFastScrollSheetTexts texts;

  /// Tiles as (label, section index or -1 when the group has no rows).
  List<(String, int)> _tiles() {
    if (!sections.alphabet) {
      return [
        for (var i = 0; i < sections.sections.length; i++)
          (sections.sections[i].label, i),
      ];
    }
    final labels = [..._letters];
    final extra = sections.sectionIndexOfLabel('?');
    if (extra >= 0) labels.add('?');
    return [for (final l in labels) (l, sections.sectionIndexOfLabel(l))];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final alphabet = sections.alphabet;
    final large = scaler.scale(14) / 14 > 1.3;
    // Tile height follows the text so 200 % text never clips a label.
    final tileHeight = alphabet
        ? math.max(KSpace.x9, scaler.scale(18 * 1.4) + KSpace.x6)
        : math.max(
            KSpace.x10 - KSpace.x2,
            scaler.scale(14 * 1.4 * (large ? 2 : 1) + 12 * 1.4) + KSpace.x4,
          );
    final tiles = _tiles();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x4,
        KSpace.x2,
        KSpace.x4,
        KSpace.x4,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              texts.title,
              style: pickerTitleStyle(theme.textTheme, compact: false),
            ),
          ),
          Text(texts.subtitle, style: pickerCaptionStyle(theme)),
          const SizedBox(height: KSpace.x3),
          Flexible(
            child: GridView.builder(
              shrinkWrap: true,
              itemCount: tiles.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: alphabet ? 6 : 3,
                mainAxisExtent: tileHeight,
                mainAxisSpacing: KSpace.x2,
                crossAxisSpacing: KSpace.x2,
              ),
              itemBuilder: (context, i) {
                final (label, index) = tiles[i];
                final present = index >= 0;
                return KFastScrollTile(
                  label: label,
                  count: alphabet || !present
                      ? null
                      : texts.countLabel(sections.sections[index].count),
                  enabled: present,
                  selected: present && index == currentIndex,
                  onTap: () => Navigator.of(context).pop(index),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
