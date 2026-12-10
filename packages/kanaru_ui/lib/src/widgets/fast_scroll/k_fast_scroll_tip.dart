import 'package:material_ui/material_ui.dart';

import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';

/// The hint at the bottom of the list while typing a name ("Jump to: sh").
/// Fills its parent (a stack); sits above the bottom padding and [inset] (a
/// floating selection panel).
class KFastScrollTip extends StatelessWidget {
  const KFastScrollTip({
    super.key,
    required this.text,
    required this.prefix,
    required this.inset,
  });

  final String? text;

  /// What was typed; its last occurrence in [text] is set bold.
  final String prefix;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final t = text;
    if (t == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom + inset + KSpace.x4,
            left: KSpace.x4,
            right: KSpace.x4,
          ),
          child: Semantics(
            liveRegion: true,
            container: true,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: scheme.inverseSurface,
                shape: KShape.of(KRadius.xs),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.x4,
                  vertical: KSpace.x2,
                ),
                child: Text.rich(
                  _spans(Theme.of(context).textTheme, scheme, t),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  TextSpan _spans(TextTheme text, ColorScheme scheme, String t) {
    final base = text.bodyMedium?.copyWith(color: scheme.onInverseSurface);
    final at = prefix.isEmpty ? -1 : t.lastIndexOf(prefix);
    if (at < 0) return TextSpan(text: t, style: base);
    return TextSpan(
      style: base,
      children: [
        TextSpan(text: t.substring(0, at)),
        TextSpan(
          text: prefix,
          style: text.bodyLarge?.copyWith(
            color: scheme.onInverseSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
        TextSpan(text: t.substring(at + prefix.length)),
      ],
    );
  }
}
