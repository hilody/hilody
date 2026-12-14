import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/browse/selection_providers.dart';
import 'selection_panel.dart';

/// Slot for the multi-select panel. Both shells render it above the player
/// (mobile: in the dock above the mini player, which owns its margins and
/// gaps; desktop: floating above the player bar).
/// The mobile queue sheet mounts one more, floating over the end of its list
/// above the sheet's footer (the shell's is under the sheet there). On the
/// desktop the shell's one is hidden while Now Playing covers the page.
/// Empty while nothing is selected; the selection lives as long as the app,
/// so the panel follows the user from one screen to the next.
///
/// The desktop slot is a centred, 440 wide box: the empty slot and the space
/// beside the panel pass clicks to the page.
class LibrarySelectionBar extends ConsumerWidget {
  const LibrarySelectionBar({
    super.key,
    this.docked = false,
    this.aboveNowPlaying = false,
  });

  /// The panel is a block of the mobile shell's dock (its own look); false in
  /// the queue sheet and on desktop.
  final bool docked;

  /// True when hosted above Now Playing (the mobile queue sheet).
  final bool aboveNowPlaying;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(hasSelectionProvider)) return const SizedBox.shrink();
    return SelectionPanel(docked: docked, aboveNowPlaying: aboveNowPlaying);
  }
}
