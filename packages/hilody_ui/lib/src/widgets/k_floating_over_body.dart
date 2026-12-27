import 'package:flutter/widgets.dart';

/// [bottom] takes the height it needs at the end, at most all of it, and
/// [body] the rest. [floating] takes no room from the body: it lies over its
/// end, right above [bottom].
///
/// With [insetBody] the body reads the floating widget's height as its bottom
/// padding, in the same frame. [body] stays the same instance across layouts,
/// so only the readers of that padding rebuild.
class KFloatingOverBody extends StatelessWidget {
  const KFloatingOverBody({
    super.key,
    required this.body,
    this.bottom,
    this.floating,
    this.insetBody = true,
  });

  final Widget body;
  final Widget? bottom;
  final Widget? floating;
  final bool insetBody;

  @override
  Widget build(BuildContext context) => CustomMultiChildLayout(
    delegate: _Delegate(),
    children: [
      LayoutId(
        id: _Slot.body,
        child: insetBody
            ? LayoutBuilder(
                builder: (context, constraints) {
                  final data = MediaQuery.of(context);
                  return MediaQuery(
                    data: data.copyWith(
                      padding: data.padding.copyWith(
                        bottom: (constraints as _BodyConstraints).floating,
                      ),
                    ),
                    child: body,
                  );
                },
              )
            : body,
      ),
      if (bottom != null) LayoutId(id: _Slot.bottom, child: bottom!),
      // Last: it is painted over the body.
      if (floating != null) LayoutId(id: _Slot.floating, child: floating!),
    ],
  );
}

enum _Slot { body, bottom, floating }

/// The body's constraints, carrying the height of what floats over its end.
class _BodyConstraints extends BoxConstraints {
  const _BodyConstraints({
    required this.floating,
    required super.maxWidth,
    required double height,
  }) : super(minHeight: height, maxHeight: height);

  final double floating;

  @override
  bool operator ==(Object other) =>
      other is _BodyConstraints && other.floating == floating && super == other;

  @override
  int get hashCode => Object.hash(super.hashCode, floating);
}

/// A `Column` gives a child that does not flex no bound at all, so it could
/// not shrink in a short window.
class _Delegate extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    var rest = size.height;
    if (hasChild(_Slot.bottom)) {
      final bottom = layoutChild(_Slot.bottom, BoxConstraints.loose(size));
      rest -= bottom.height;
      positionChild(
        _Slot.bottom,
        Offset((size.width - bottom.width) / 2, rest),
      );
    }
    var floating = Size.zero;
    if (hasChild(_Slot.floating)) {
      floating = layoutChild(
        _Slot.floating,
        BoxConstraints(maxWidth: size.width, maxHeight: rest),
      );
      positionChild(
        _Slot.floating,
        Offset((size.width - floating.width) / 2, rest - floating.height),
      );
    }
    layoutChild(
      _Slot.body,
      _BodyConstraints(
        floating: floating.height,
        maxWidth: size.width,
        height: rest,
      ),
    );
    positionChild(_Slot.body, Offset.zero);
  }

  @override
  bool shouldRelayout(_Delegate oldDelegate) => false;
}
