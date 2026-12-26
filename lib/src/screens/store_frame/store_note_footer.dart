import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show Theme;

/// Foot of a store list: how many entries need a newer Hilody, when any, and
/// the sentence about what an entry may do.
class StoreNoteFooter extends StatelessWidget {
  const StoreNoteFooter({super.key, this.newerLine, required this.note});

  final String? newerLine;
  final String note;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: scheme.onSurfaceVariant);
    return Column(
      children: [
        if (newerLine case final line?) ...[
          Text(line, style: style, textAlign: TextAlign.center),
          const KGap(KSpace.x3),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              KIcons.sandbox,
              size: KIconSize.xs,
              color: scheme.onSurfaceVariant,
            ),
            const KGap(KSpace.x2),
            Expanded(child: Text(note, style: style)),
          ],
        ),
      ],
    );
  }
}
