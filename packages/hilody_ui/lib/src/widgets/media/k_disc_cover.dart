import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import 'k_record.dart';
import 'now_playing_cover_box.dart';
import 'turntable_geometry.dart';

/// The record with the album cover in front, as shares of the box's side.
const double _recordLeft = 0.02, _recordTop = 0.09, _recordSide = 0.82;
const double _albumLeft = 0.345, _albumTop = 0.18, _albumSide = 0.64;

/// Label and hole, as shares of the record.
const double discLabelShare = 0.4;
const double discHoleShare = 0.044;

/// The disc kind of cover in a square box [side] wide: the record behind, the
/// album cover in front. The record turns with the [KRecordTurner] above.
class KDiscCover extends StatelessWidget {
  const KDiscCover({
    super.key,
    required this.side,
    required this.label,
    required this.album,
    this.wrapRecord,
    this.wrapAlbum,
  });

  final double side;

  /// The picture in the middle of the record, `side * _recordSide *
  /// discLabelShare` wide, and the one in front, [albumSide] wide.
  final Widget label;
  final Widget album;

  /// Wrap the record, and the album cover with its shadow, as the page needs
  /// them for a flight.
  final Widget Function(Widget record)? wrapRecord;
  final Widget Function(Widget album)? wrapAlbum;

  static const BorderRadius albumRadius = BorderRadius.all(Radius.circular(8));

  /// The side of the album cover in a box [side] wide.
  static double albumSide(double side) => side * _albumSide;

  @override
  Widget build(BuildContext context) {
    final record = KRecord(
      labelShare: discLabelShare,
      holeShare: discHoleShare,
      label: label,
    );
    final cover = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: albumRadius,
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.35),
            blurRadius: KSpace.x6,
            offset: const Offset(0, KSpace.x2),
          ),
        ],
      ),
      child: ClipRRect(borderRadius: albumRadius, child: album),
    );
    return SizedBox.square(
      dimension: side,
      child: Stack(
        children: [
          Positioned(
            left: side * _recordLeft,
            top: side * _recordTop,
            width: side * _recordSide,
            height: side * _recordSide,
            child: wrapRecord?.call(record) ?? record,
          ),
          Positioned(
            left: side * _albumLeft,
            top: side * _albumTop,
            width: albumSide(side),
            height: albumSide(side),
            child: wrapAlbum?.call(cover) ?? cover,
          ),
        ],
      ),
    );
  }
}

/// Gives [builder] how far apart the pages of a swipe over disc covers stand
/// ([discCoverStep]) in the room there is, the cover box taking at most
/// [heightBudget] of height.
class KDiscSteps extends StatelessWidget {
  const KDiscSteps({
    super.key,
    required this.heightBudget,
    required this.builder,
  });

  final double heightBudget;
  final Widget Function(BuildContext context, double step) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => builder(
      context,
      discCoverStep(
        box.maxWidth,
        NowPlayingCoverBox.sideWithin(box.maxWidth, heightBudget),
      ),
    ),
  );
}
