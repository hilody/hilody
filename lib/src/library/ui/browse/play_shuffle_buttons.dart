import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// The one pair of "play all" and "shuffle" buttons every library page uses:
/// play on the left, shuffle on the right, icon only on every shell (the label
/// is the tooltip).
///
/// [compact] (a list bar) draws two flat icon buttons, 16 dp glyphs with 8 dp
/// around them: play in `primary`, shuffle quiet. Otherwise (a page's hero
/// row) they are Material buttons: [labelled] makes play a filled button with
/// [playLabel], else a filled and a tonal icon button. A null callback
/// disables its button.
///
/// [shuffleOnly] drops play and makes shuffle the filled button (an artist
/// page has no single list to play from the top). [oneLine] keeps every button
/// on one row with a 2 dp gap, never wrapping: a [labelled] filled button that
/// has no room for its word becomes a round icon button.
class PlayShuffleButtons extends StatelessWidget {
  const PlayShuffleButtons({
    super.key,
    required this.onPlay,
    required this.onShuffle,
    required this.playLabel,
    this.compact = true,
    this.labelled = false,
    this.trailing = const [],
    this.shuffleOnly = false,
    this.oneLine = false,
    this.shuffleLabel,
  });

  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;
  final String playLabel;

  /// The flat icons of a list bar; false keeps the Material buttons (a page's
  /// hero row).
  final bool compact;

  /// Play is a filled button with [playLabel] (a page's hero row).
  final bool labelled;

  /// More buttons after shuffle (a page's ⋮), in the same wrapping run.
  final List<Widget> trailing;

  /// No play button; shuffle is the filled one.
  final bool shuffleOnly;

  /// One non-wrapping row instead of a wrapping run.
  final bool oneLine;

  /// The word on a [labelled] [shuffleOnly] button; the tooltip keeps the
  /// full "shuffle play".
  final String? shuffleLabel;

  /// Gap between buttons of a [oneLine] row.
  static const double oneLineGap = 2;

  /// A filled button with [label]; on a [oneLine] row with no room for the
  /// word, a round filled icon button.
  Widget _filled(
    BuildContext context,
    IconData icon,
    String label,
    String tooltip,
    VoidCallback? onPressed,
  ) {
    Widget button = FilledButton.icon(
      onPressed: onPressed,
      // Tighter than M3's 16 / 24: a 360 dp phone leaves 180 dp beside the
      // cover, and the word should still fit there.
      style: oneLine
          ? FilledButton.styleFrom(
              padding: const EdgeInsetsDirectional.only(start: 14, end: 16),
            )
          : null,
      icon: Icon(icon),
      label: Text(label, maxLines: 1, softWrap: false),
    );
    if (tooltip != label) button = Tooltip(message: tooltip, child: button);
    if (!oneLine) return button;
    final style = Theme.of(context).textTheme.labelLarge;
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final text = TextPainter(
          text: TextSpan(text: label, style: style),
          textScaler: scaler,
          textDirection: Directionality.of(context),
        )..layout();
        // Padding, glyph and gap around the word: 14 + 18 + 8 + 16.
        final needed = text.width + 56;
        text.dispose();
        if (needed <= constraints.maxWidth) return button;
        return KIconButton.yieldSpace(
          child: IconButton.filled(
            tooltip: tooltip,
            onPressed: onPressed,
            icon: Icon(icon),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final children = <Widget>[
      if (compact) ...[
        if (!shuffleOnly)
          KIconButton(
            tooltip: playLabel,
            onPressed: onPlay,
            icon: KIcons.play,
            size: KIconSize.xs,
            emphasis: KIconEmphasis.primary,
            padding: const EdgeInsets.all(KSpace.x2),
          ),
        KIconButton(
          tooltip: l10n.libraryShuffle,
          onPressed: onShuffle,
          icon: KIcons.shuffle,
          size: KIconSize.xs,
          padding: const EdgeInsets.all(KSpace.x2),
        ),
      ] else ...[
        if (!shuffleOnly)
          if (labelled)
            _filled(context, KIcons.play, playLabel, playLabel, onPlay)
          else
            KIconButton.yieldSpace(
              child: IconButton.filled(
                tooltip: playLabel,
                onPressed: onPlay,
                icon: const Icon(KIcons.play),
              ),
            ),
        if (shuffleOnly && labelled && shuffleLabel != null)
          _filled(
            context,
            KIcons.shuffle,
            shuffleLabel!,
            l10n.libraryShuffle,
            onShuffle,
          )
        else
          KIconButton.yieldSpace(
            child: shuffleOnly
                ? IconButton.filled(
                    tooltip: l10n.libraryShuffle,
                    onPressed: onShuffle,
                    icon: const Icon(KIcons.shuffle),
                  )
                : IconButton.filledTonal(
                    // 40, not 48: the worded ▶ needs the room.
                    style: oneLine
                        ? IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          )
                        : null,
                    tooltip: l10n.libraryShuffle,
                    onPressed: onShuffle,
                    icon: const Icon(KIcons.shuffle),
                  ),
          ),
      ],
      ...trailing,
    ];
    if (oneLine) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: oneLineGap,
        // The labelled button is first: it takes what the others leave.
        children: [
          if (labelled) Flexible(child: children.first) else children.first,
          ...children.skip(1),
        ],
      );
    }
    // Wraps onto a second line when large text leaves no room side by side.
    return Wrap(
      spacing: compact ? 0 : KSpace.x2,
      runSpacing: KSpace.x2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
  }
}
