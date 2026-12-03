import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

/// What one colour box of the Màu section shows.
class SeekColourBox {
  const SeekColourBox({
    required this.label,
    required this.value,
    required this.shown,
    required this.source,
    required this.onTap,
  });

  final String label;

  /// Where the colour comes from (app or picked).
  final KColorChoice value;

  /// The colour as drawn (toned for the theme).
  final Color shown;

  /// "Màu app · Theo ảnh bìa" or `#RRGGBB`.
  final String source;
  final VoidCallback onTap;
}

/// The colour boxes of the Màu section, always visible: one box, or two with
/// an arrow between them (Đầu → Cuối, Thấp → Cao). From 200 % text they stack
/// with no arrow. [note] is the line under them when a visible box is a
/// picked colour.
class SeekBarColourBoxes extends StatelessWidget {
  const SeekBarColourBoxes({super.key, required this.boxes, this.note});

  final List<SeekColourBox> boxes;
  final String? note;

  /// From this text scale the boxes stack.
  static const double _stackScale = 2;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final stacked =
        MediaQuery.textScalerOf(context).scale(14) / 14 >= _stackScale;
    Widget field(SeekColourBox b) => KColorField(
      label: b.label,
      value: b.value,
      shown: b.shown,
      source: b.source,
      onTap: b.onTap,
    );
    final Widget row;
    if (boxes.length == 1) {
      row = field(boxes.single);
    } else if (stacked) {
      row = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [field(boxes[0]), const KGap(KSpace.x2), field(boxes[1])],
      );
    } else {
      row = IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: field(boxes[0])),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.x2),
              child: Center(
                child: ExcludeSemantics(
                  child: Icon(
                    KIcons.arrowForward,
                    size: KIconSize.sm,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            Expanded(child: field(boxes[1])),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        if (note != null) ...[
          const KGap(KSpace.x2),
          Text(
            note!,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}
