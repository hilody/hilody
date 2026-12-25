import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/ui/flight_source.dart';
import '../now_playing_seek_controls.dart';
import '../now_playing_seek_slot.dart';
import 'now_playing_controls.dart';
import 'now_playing_title_row.dart';

/// The least height the seek band takes, and the header's height.
const double _row = kMinInteractiveDimension;

/// The play disc sideways.
const double _disc = 64;

/// The column of controls beside the cover on a phone held sideways: header,
/// title, seek and transport, spread over its height.
class NowPlayingSideColumn extends StatelessWidget {
  const NowPlayingSideColumn({
    super.key,
    required this.flight,
    required this.onClose,
    required this.onLyrics,
    required this.onQueue,
    required this.onMore,
    required this.onFormat,
    required this.onSkip,
    required this.title,
    this.panelProgress,
  });

  /// The least height the column fits in.
  static double heightFor(BuildContext context) =>
      _row +
      NowPlayingTitleRow.heightFor(context) +
      _row +
      nowPlayingTimeBlockHeight(context) +
      _disc;

  final FlightSource flight;
  final VoidCallback onClose;
  final VoidCallback? onLyrics;
  final VoidCallback? onQueue;
  final VoidCallback onMore;
  final VoidCallback onFormat;
  final VoidCallback onSkip;

  /// The title row, with its ♥.
  final Widget title;
  final ValueListenable<double>? panelProgress;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    Widget button(IconData icon, String tooltip, VoidCallback? onPressed) =>
        KIconButton(
          icon: icon,
          padding: const EdgeInsets.all((_row - KIconSize.md) / 2),
          tooltip: tooltip,
          color: Theme.of(context).colorScheme.onSurface,
          onPressed: onPressed,
        );
    // Spare height goes to the band first, so a scene that fills it does not lie
    // under the times.
    return LayoutBuilder(
      builder: (context, constraints) {
        final spare = constraints.maxHeight - heightFor(context);
        final band = (_row + math.max(0.0, spare)).clamp(
          _row,
          nowPlayingSeekSlotHeight,
        );
        return Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            KPanelFade(
              progress: panelProgress,
              fadeInStart: KPanelFeel.detailFadeInStart,
              child: SizedBox(
                height: _row,
                child: Row(
                  children: [
                    button(KIcons.collapse, l10n.playbackMinimize, onClose),
                    const Spacer(),
                    button(KIcons.lyrics, l10n.playbackLyricsCard, onLyrics),
                    button(KIcons.queue, l10n.playbackNavQueue, onQueue),
                    button(KIcons.moreVert, l10n.playbackMore, onMore),
                  ],
                ),
              ),
            ),
            title,
            // A fixed size: the time lays out again on every playback tick, and
            // that stops here.
            SizedBox(
              width: double.infinity,
              height: band + nowPlayingTimeBlockHeight(context),
              child: NowPlayingSeekControls(
                slotHeight: band,
                discSize: _disc,
                panelProgress: panelProgress,
                // The gap to the cover and the right margin are this wide.
                skinBleed: KSpace.x4,
                onFormat: onFormat,
                controls: const SizedBox.shrink(),
              ),
            ),
            NowPlayingControls(discSize: _disc, flight: flight, onSkip: onSkip),
          ],
        );
      },
    );
  }
}
