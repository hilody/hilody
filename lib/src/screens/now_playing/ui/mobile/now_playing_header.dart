import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';

/// Height of the mobile page header at every text size.
const double nowPlayingHeaderHeight = 56;

/// Between the screen edge and a header button; the icon starts 24 from the
/// edge, as in the other full-screen headers.
const double _edge = KLayout.mobileHeaderEdge;

/// Each side of the title holds [_edge] and one header button: ⌄ on the left,
/// ⋮ on the right, so the title is centred on the screen.
const double _sideWidth = _edge + KIconButton.defaultWidth;

/// `[⌄] · pull area · [⋮]`: two bare icon buttons in `onSurface` and nothing
/// between them. The whole part between the side slots is the drag handle the
/// page owner attaches a gesture to ([dragHandle]); it has no semantics.
class NowPlayingHeader extends StatelessWidget implements PreferredSizeWidget {
  const NowPlayingHeader({
    super.key,
    required this.onClose,
    required this.onMore,
    required this.dragHandle,
  });

  @override
  Size get preferredSize => const Size.fromHeight(nowPlayingHeaderHeight);

  final VoidCallback onClose;
  final VoidCallback onMore;

  /// Wraps the empty middle with the drag-to-close gesture.
  final Widget Function(Widget child) dragHandle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    return SizedBox(
      height: nowPlayingHeaderHeight,
      child: Stack(
        children: [
          Positioned.fill(
            left: _sideWidth,
            right: _sideWidth,
            child: ExcludeSemantics(child: dragHandle(const SizedBox.expand())),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: _edge),
              child: KIconButton(
                icon: KIcons.collapse,
                tooltip: l10n.playbackMinimize,
                color: ink,
                onPressed: onClose,
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: _edge),
              child: KIconButton(
                icon: KIcons.moreVert,
                tooltip: l10n.playbackMore,
                color: ink,
                onPressed: onMore,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
