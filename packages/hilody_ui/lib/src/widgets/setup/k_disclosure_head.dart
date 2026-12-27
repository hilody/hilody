import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../layout/form_factor.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';
import '../k_press_surface.dart';

/// Room the toggle keeps free for [KDisclosureHead.action], before the chevron.
const double _actionRoom = 44;

/// The head of a block that opens and closes: an icon, a [label] and a chevron
/// that turns. The whole line is one button that says whether it is open;
/// [action] is a second button of its own, left of the chevron.
class KDisclosureHead extends StatelessWidget {
  const KDisclosureHead({
    super.key,
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.open,
    required this.onTap,
    this.detail,
    this.focusNode,
    this.action,
  });

  final IconData icon;
  final String label;

  /// Quieter words after the [label] (what the block is about).
  final String? detail;
  final String semanticLabel;
  final bool open;

  /// Null dims the head: there is nothing to open yet.
  final VoidCallback? onTap;
  final FocusNode? focusNode;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(fontWeight: FontWeight.w600, color: scheme.onSurface);
    final height = FormFactor.of(context) == FormFactor.desktop
        ? KSpace.x9 - KSpace.x1
        : KLayout.minTarget;
    final still = MediaQuery.disableAnimationsOf(context);
    final enabled = onTap != null;
    final toggle = MergeSemantics(
      child: Semantics(
        expanded: open,
        enabled: enabled,
        child: KPressSurface(
          onPressed: onTap,
          radius: KRadius.md,
          semanticLabel: semanticLabel,
          focusNode: focusNode,
          builder: (context, overlay, _) => ColoredBox(
            color: scheme.onSurface.withValues(alpha: overlay),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: height),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.x3,
                  vertical: KSpace.x1,
                ),
                child: ExcludeSemantics(
                  child: Row(
                    children: [
                      Icon(icon, size: 20, color: scheme.onSurfaceVariant),
                      const KGap(KSpace.x3),
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            text: label,
                            children: [
                              if (detail != null)
                                TextSpan(
                                  text: ' · $detail',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w500,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                          style: text,
                        ),
                      ),
                      if (action != null) const KGap(_actionRoom),
                      AnimatedRotation(
                        turns: open ? 0.5 : 0,
                        duration: still ? Duration.zero : KMotion.normal,
                        curve: KMotion.emphasized,
                        child: Icon(
                          KIcons.collapse,
                          size: 20,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final shown = enabled ? toggle : Opacity(opacity: 0.38, child: toggle);
    final extra = action;
    if (extra == null) return shown;
    return Stack(
      alignment: AlignmentDirectional.centerEnd,
      children: [
        shown,
        Padding(
          padding: const EdgeInsetsDirectional.only(end: _actionRoom - 2),
          child: extra,
        ),
      ],
    );
  }
}
