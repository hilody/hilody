import 'package:material_ui/material_ui.dart';

import '../k_icon_button_scope.dart';
import '../../tokens/k_space.dart';
import '../k_focus_ring.dart';

/// A suggestion tile of the colour dialog: a 28 dp dot in a 40 dp tap area.
/// The chosen tile has a `primary` ring around it; the "Màu app" tile
/// ([isApp]) has a light ring inside, to tell it from a cover colour that
/// happens to be the same.
class KColorPickerTile extends StatefulWidget {
  const KColorPickerTile({
    super.key,
    required this.color,
    required this.semanticLabel,
    required this.selected,
    required this.onTap,
    this.isApp = false,
  });

  final Color color;
  final String semanticLabel;
  final bool selected;
  final bool isApp;
  final VoidCallback onTap;

  @override
  State<KColorPickerTile> createState() => _KColorPickerTileState();
}

class _KColorPickerTileState extends State<KColorPickerTile> {
  static const double _dot = 28;
  static const double _area = 40;
  static const double _ring = 2;

  final FocusNode _focus = FocusNode();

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
    return Semantics(
      button: true,
      selected: widget.selected,
      focusable: true,
      label: widget.semanticLabel,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: KIconButtonScope(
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
                onTap: widget.onTap,
                child: SizedBox.square(
                  dimension: _area,
                  child: KFocusRing(
                    focused: _focus.hasPrimaryFocus,
                    radius: BorderRadius.circular(_area),
                    child: Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: widget.selected
                                ? scheme.primary
                                : const Color(0x00000000),
                            width: _ring,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(_ring),
                          child: SizedBox.square(
                            dimension: _dot,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: widget.color,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: scheme.onSurface.withValues(
                                    alpha: 0.15,
                                  ),
                                ),
                              ),
                              child: widget.isApp
                                  ? Padding(
                                      padding: const EdgeInsets.all(7),
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: const Color(0xD9FFFFFF),
                                            width: _ring,
                                          ),
                                        ),
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                        ),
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

/// A run of tiles with a small caption after them ("Màu app", "Bìa").
class KColorPickerTileGroup extends StatelessWidget {
  const KColorPickerTileGroup({
    super.key,
    required this.tiles,
    required this.caption,
  });

  final List<Widget> tiles;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: KSpace.x1,
      children: [
        ...tiles,
        Text(
          caption,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
