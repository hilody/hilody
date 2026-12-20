import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../tokens/k_modal.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import 'k_menu_row.dart';

/// Opener coordinates relative to the centre of the dialog route.
typedef MenuLevel = ({KMenuPage page, KMenuRow? opener, Rect anchor});

class KMenuLayers extends StatelessWidget {
  const KMenuLayers({
    super.key,
    required this.desktop,
    required this.levels,
    required this.panel,
    required this.back,
    required this.width,
    required this.maxHeight,
  });

  static const double submenuWidth = 300;

  final bool desktop;
  final List<MenuLevel> levels;
  final IndexedWidgetBuilder panel;
  final VoidCallback back;
  final double width;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget layer(int i) {
      final covered = i < levels.length - 1;
      final page = ExcludeSemantics(
        excluding: covered,
        child: ExcludeFocus(
          excluding: covered,
          child: IgnorePointer(ignoring: covered, child: panel(context, i)),
        ),
      );
      if (desktop) {
        if (i == 0) {
          return Dialog(
            backgroundColor: scheme.surfaceContainerHigh,
            shape: KModal.dialogShape,
            insetPadding: const EdgeInsets.all(KSpace.x8),
            clipBehavior: Clip.antiAlias,
            child: Container(
              width: width,
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: page,
            ),
          );
        }
        return Positioned.fill(
          child: CustomSingleChildLayout(
            delegate: _BesideRow(levels[i].anchor, maxHeight),
            child: Material(
              shape: KModal.panelShape,
              clipBehavior: Clip.antiAlias,
              elevation: 4,
              color: scheme.surfaceContainerHigh,
              child: page,
            ),
          ),
        );
      }
      if (i == 0) return page;
      final reduce = MediaQuery.disableAnimationsOf(context);
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: reduce ? Duration.zero : KMotion.normal,
        curve: KMotion.dialogCurve,
        builder: (_, y, child) =>
            FractionalTranslation(translation: Offset(0, y), child: child),
        child: Material(
          shape: KModal.sheetShape,
          clipBehavior: Clip.antiAlias,
          elevation: 2,
          color: KModal.sheetSurface(scheme),
          child: page,
        ),
      );
    }

    // All mobile panels participate in sizing. The tallest determines the
    // sheet height and smaller panels sit flush against its lower edge.
    return Stack(
      alignment: Alignment.bottomCenter,
      children: [
        for (var i = 0; i < levels.length; i++) ...[
          if (i > 0)
            Positioned.fill(
              child: GestureDetector(
                excludeFromSemantics: true,
                behavior: HitTestBehavior.opaque,
                onTap: back,
                child: desktop
                    ? null
                    : ColoredBox(
                        color: KModalScrim.of(scheme, KModalScrim.light),
                      ),
              ),
            ),
          layer(i),
        ],
      ],
    );
  }
}

class _BesideRow extends SingleChildLayoutDelegate {
  const _BesideRow(this.anchor, this.maxHeight);
  final Rect anchor;
  final double maxHeight;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tightFor(width: KMenuLayers.submenuWidth)
          .copyWith(maxHeight: math.min(maxHeight, constraints.maxHeight));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final parent = anchor.shift(size.center(Offset.zero));
    final right = parent.right + KSpace.x2;
    final left = parent.left - KSpace.x2 - childSize.width;
    return Offset(
      right + childSize.width <= size.width ? right : math.max(0, left),
      parent.top.clamp(0, size.height - childSize.height),
    );
  }

  @override
  bool shouldRelayout(_BesideRow oldDelegate) =>
      anchor != oldDelegate.anchor || maxHeight != oldDelegate.maxHeight;
}
