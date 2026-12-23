import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import 'k_record.dart';

/// The record with the album cover in front, as shares of the box's side.
const double _recordLeft = 0.02, _recordTop = 0.09, _recordSide = 0.82;
const double _albumLeft = 0.345, _albumTop = 0.18, _albumSide = 0.64;

/// Label and hole, as shares of the record.
const double discLabelShare = 0.4;
const double discHoleShare = 0.044;

const BorderRadius _albumRadius = BorderRadius.all(Radius.circular(8));

/// The disc kind of cover in a square box [side] wide: the record behind, the
/// album cover in front. The record turns with the [KRecordTurner] above.
class KDiscCover extends StatelessWidget {
  const KDiscCover({
    super.key,
    required this.side,
    required this.label,
    required this.album,
  });

  final double side;

  /// The picture in the middle of the record, `side * _recordSide *
  /// discLabelShare` wide, and the one in front, [albumSide] wide.
  final Widget label;
  final Widget album;

  /// The side of the album cover in a box [side] wide.
  static double albumSide(double side) => side * _albumSide;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: side,
    child: Stack(
      children: [
        Positioned(
          left: side * _recordLeft,
          top: side * _recordTop,
          width: side * _recordSide,
          height: side * _recordSide,
          child: KRecord(
            labelShare: discLabelShare,
            holeShare: discHoleShare,
            label: label,
          ),
        ),
        Positioned(
          left: side * _albumLeft,
          top: side * _albumTop,
          width: albumSide(side),
          height: albumSide(side),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: _albumRadius,
              boxShadow: [
                BoxShadow(
                  color: Theme.of(context).colorScheme.shadow
                      .withValues(alpha: 0.35),
                  blurRadius: KSpace.x6,
                  offset: const Offset(0, KSpace.x2),
                ),
              ],
            ),
            child: ClipRRect(borderRadius: _albumRadius, child: album),
          ),
        ),
      ],
    ),
  );
}
