import 'package:material_ui/material_ui.dart';

import 'k_strip_layout.dart';
import 'k_time_row.dart';
import 'waveform_bars.dart' show seekBandHeight;
import 'now_playing_split_geometry.dart';

/// The bottom strip of the desktop "lyrics only" view: a cover button and the
/// title on the left, the seek group (elapsed, bar, total) at the centre of
/// the body and the controls on the right, over a gradient that goes from
/// clear to 85 % surface so lyrics stay readable under it.
///
/// The seek bar is [splitSeekWidth] long, as in every view mode, and the group
/// is centred in the body while both sides fit. A body too narrow gives way in
/// a fixed order: the [text] is cut and dropped below
/// [KStripPlan.minTextWidth]; then the group moves off centre; only then the
/// seek bar shortens, never under [KStripPlan.minSeekWidth]. The times and the
/// controls are never cut. A dropped [text] is not painted, hit-tested, focused
/// or read.
///
/// Tab order follows the order of the slots: [leading], [text], [elapsed],
/// [seek], [total], [controls]. The strip is [heightFor] tall.
class KNowPlayingStrip extends StatelessWidget {
  const KNowPlayingStrip({
    super.key,
    required this.leading,
    required this.text,
    required this.elapsed,
    required this.seek,
    required this.total,
    required this.controls,
  });

  /// The cover (48 dp).
  final Widget leading;

  /// Title and artist; takes the room the centred group leaves.
  final Widget text;

  /// The elapsed and total time labels (styled by the strip).
  final Widget elapsed;
  final Widget total;

  /// The seek bar; the strip gives it a tight width and the band's height.
  final Widget seek;

  /// The transport buttons, as one row at their natural width.
  final Widget controls;

  /// Line heights of the title and the artist under the strip's text.
  static const double titleLine = 24;
  static const double artistLine = 16;

  /// Height of the strip: the seek band, or two text lines when the text scale
  /// makes them taller.
  static double heightFor(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final lines = scaler.scale(titleLine) + scaler.scale(artistLine);
    return lines > seekBandHeight ? lines : seekBandHeight;
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    final shown = surface.withValues(alpha: 0.85);
    return SizedBox(
      height: heightFor(context),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [surface.withValues(alpha: 0), shown, shown],
            stops: const [0, 0.25, 1],
          ),
        ),
        child: DefaultTextStyle.merge(
          style: KTimeRow.styleOf(context),
          child: KStripLayout(
            children: [leading, text, elapsed, seek, total, controls],
          ),
        ),
      ),
    );
  }
}
