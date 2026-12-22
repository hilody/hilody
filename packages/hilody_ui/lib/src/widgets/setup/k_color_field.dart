import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_font.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_focus_ring.dart';
import 'k_color_choice.dart';

/// A colour box of a setting: an outlined button with a dot of the colour as
/// drawn, a [label] and the [source] of the colour under it. A tap opens the
/// colour dialog (`showKColorPicker`); the caller does that in [onTap].
///
/// [value] says where the colour comes from: an app colour keeps the source
/// text as it is, a custom one shows it as a code in the mono font. [shown] is
/// the colour to draw in the dot (already toned where the place tones it).
/// [source] is worded by the caller ("Màu app · Theo ảnh bìa" or `#RRGGBB`).
///
/// 56 dp tall on the mobile shell and 48 on desktop, taller with large text.
/// Layout of one box against two (the arrow, stacking at 200 % text) belongs
/// to the page.
class KColorField extends StatefulWidget {
  const KColorField({
    super.key,
    required this.label,
    required this.value,
    required this.shown,
    required this.source,
    required this.onTap,
  });

  final String label;
  final KColorChoice value;
  final Color shown;
  final String source;
  final VoidCallback onTap;

  @override
  State<KColorField> createState() => _KColorFieldState();
}

class _KColorFieldState extends State<KColorField> {
  static const double _heightMobile = 56;
  static const double _heightDesktop = 48;

  final FocusNode _focus = FocusNode();
  bool _hovered = false;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_rebuild);
  }

  @override
  void dispose() {
    _focus.removeListener(_rebuild);
    _focus.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final minHeight = FormFactor.of(context) == FormFactor.desktop
        ? _heightDesktop
        : _heightMobile;
    final overlay = _pressed ? 0.12 : (_hovered ? 0.08 : 0.0);
    final custom = widget.value is KColorChoiceCustom;
    final sourceStyle = text.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFamily: custom ? KFont.mono : null,
      fontFamilyFallback: custom ? KFont.monoFallback : null,
    );
    return Semantics(
      button: true,
      focusable: true,
      focused: _focus.hasPrimaryFocus,
      label: '${widget.label}, ${widget.source}',
      onTap: widget.onTap,
      excludeSemantics: true,
      child: KFocusRing(
        focused: _focus.hasPrimaryFocus,
        radius: KRadius.md,
        inset: 2,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Actions(
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) {
                  widget.onTap();
                  return null;
                },
              ),
            },
            child: Focus(
              focusNode: _focus,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (_) => setState(() => _pressed = true),
                onTapUp: (_) => setState(() => _pressed = false),
                onTapCancel: () => setState(() => _pressed = false),
                onTap: widget.onTap,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: Color.alphaBlend(
                      scheme.onSurface.withValues(alpha: overlay),
                      scheme.surface,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: KRadius.md,
                      side: BorderSide(color: scheme.outlineVariant),
                    ),
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: minHeight),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KSpace.x3,
                        vertical: KSpace.x2,
                      ),
                      child: Row(
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: widget.shown,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: scheme.onSurface.withValues(alpha: 0.15),
                              ),
                            ),
                            child: const SizedBox.square(dimension: KSpace.x7),
                          ),
                          const SizedBox(width: KSpace.x3),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  widget.label,
                                  style: text.labelLarge?.copyWith(
                                    color: scheme.onSurface,
                                  ),
                                ),
                                Text(widget.source, style: sourceStyle),
                              ],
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
        ),
      ),
    );
  }
}
