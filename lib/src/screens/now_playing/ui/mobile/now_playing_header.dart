import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/track_info_providers.dart';

/// Height of the mobile page header.
const double nowPlayingHeaderHeight = 56;

/// Height from 200 % text on, so the two title lines fit.
const double nowPlayingHeaderTallHeight = 72;

/// Between the screen edge and a header button. With the button's own padding
/// the icon starts 16 from the edge, as in the other full-screen headers.
const double _edge = KSpace.x2;

/// Each side of the title holds [_edge] and one header button: ⌄ on the left,
/// ⋮ on the right, so the title is centred on the screen.
const double _sideWidth = _edge + KIconButton.defaultWidth;

/// `[⌄] · position over album · [⋮]` (the album line is empty when the track
/// has none). The whole part between the side slots is the drag handle the
/// page owner attaches a gesture to ([dragHandle]).
class NowPlayingHeader extends ConsumerWidget {
  const NowPlayingHeader({
    super.key,
    required this.onClose,
    required this.onMore,
    required this.dragHandle,
  });

  final VoidCallback onClose;
  final VoidCallback onMore;

  /// Wraps the title area with the drag-to-close gesture.
  final Widget Function(Widget child) dragHandle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final place = ref.watch(
      nowPlayingProvider.select((n) => (n.value?.index, n.value?.length)),
    );
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    final album = id == null
        ? null
        : ref.watch(trackInfoProvider(id).select((i) => i.value?.album));
    final (index, length) = place;
    final tall = MediaQuery.textScalerOf(context).scale(1) >= 2;
    return SizedBox(
      height: tall ? nowPlayingHeaderTallHeight : nowPlayingHeaderHeight,
      child: Stack(
        children: [
          Positioned.fill(
            left: _sideWidth,
            right: _sideWidth,
            child: dragHandle(
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (index != null)
                      Text(
                        '${index + 1}/$length',
                        style: text.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    Text(
                      album ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: _edge),
              child: KIconButton(
                icon: KIcons.collapse,
                tooltip: l10n.playbackMinimize,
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
                onPressed: onMore,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
