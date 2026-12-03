import 'package:material_ui/material_ui.dart';

import '../icons/k_icons.dart';
import '../tokens/k_icon_size.dart';

/// Small globe on a dark round backing that marks a picture fetched from the
/// web (for example an artist photo from Wikipedia). The badge only draws the
/// mark; the screen that shows the picture places it.
///
/// The black 55 % backing and the white globe are the same in every theme on
/// purpose: the badge is a scrim over any picture, not a themed surface.
///
/// Fixed size: it does not scale with the text, like the picture it sits on.
/// [label] is the one thing screen readers hear ("Ảnh từ mạng (Wikipedia)");
/// the tooltip shows the same words to a pointer without being read twice.
class KWebImageBadge extends StatelessWidget {
  const KWebImageBadge({super.key, required this.label});

  final String label;

  /// Side of the round backing.
  static const double size = 24;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: ExcludeSemantics(
          child: SizedBox.square(
            dimension: size,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.55),
              ),
              child: const Center(
                child: Icon(
                  KIcons.online,
                  size: KIconSize.xs,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
