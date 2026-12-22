import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// "Ảnh bìa" and the item's name. The desktop dialog also has a close action.
class CoverDialogHead extends StatelessWidget {
  const CoverDialogHead({
    super.key,
    required this.itemName,
    required this.onPick,
  });

  final String itemName;

  /// Opens the image chooser; null while the dialog is saving.
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final sheet = kHostIsSheet(context);
    return Padding(
      // Desktop: 24 above the title. Mobile: the sheet's grip already sits
      // above. 4 below on both.
      padding: EdgeInsets.fromLTRB(
        KSpace.x6,
        sheet ? 0 : KSpace.x6,
        KSpace.x6,
        KSpace.x1,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: _HeadLayout(
              textDirection: Directionality.of(context),
              children: [..._titles(context, theme), _pickButton(l10n)],
            ),
          ),
          if (!sheet) kModalCloseButton(context, busy: onPick == null),
        ],
      ),
    );
  }

  Widget _pickButton(AppLocalizations l10n) => FilledButton.tonalIcon(
    style: FilledButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.x6),
    ),
    onPressed: onPick,
    icon: const Icon(KIcons.imageAdd, size: KIconSize.sm),
    // No line limit: the words are never cut.
    label: Text(l10n.coverPick),
  );

  /// The heading, then the item's name when it has one.
  List<Widget> _titles(BuildContext context, ThemeData theme) => [
    Semantics(
      header: true,
      child: Text(
        AppLocalizations.of(context).coverDialogTitle,
        style: pickerTitleStyle(theme.textTheme),
      ),
    ),
    if (itemName.isNotEmpty)
      Text(
        itemName,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
  ];
}

/// Children: the heading, optionally the name, the button last. The button
/// keeps its own width at the end and the titles take the rest. When the
/// heading does not fit beside it on one line, the button goes under the
/// titles. `Row`, `Wrap` and `OverflowBar` cannot do this: they would either
/// share the width or move the button down for a long name.
class _HeadLayout extends MultiChildRenderObjectWidget {
  const _HeadLayout({required this.textDirection, required super.children});

  final TextDirection textDirection;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHeadLayout(textDirection);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderHeadLayout renderObject,
  ) {
    renderObject.textDirection = textDirection;
  }
}

class _HeadParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderHeadLayout extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _HeadParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _HeadParentData> {
  _RenderHeadLayout(this._textDirection);

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _HeadParentData) {
      child.parentData = _HeadParentData();
    }
  }

  List<RenderBox> get _titles => getChildrenAsList()..removeLast();

  Size _layout(BoxConstraints constraints, ChildLayouter layout, bool place) {
    final width = constraints.maxWidth;
    final button = lastChild!;
    final titles = _titles;
    final buttonSize = layout(button, BoxConstraints(maxWidth: width));
    final beside = width - KSpace.x3 - buttonSize.width;
    final stacked = firstChild!.getMaxIntrinsicWidth(double.infinity) > beside;
    final titleConstraints = BoxConstraints(maxWidth: stacked ? width : beside);
    final sizes = [for (final t in titles) layout(t, titleConstraints)];
    final titlesHeight = sizes.fold(0.0, (h, s) => h + s.height);
    final height = stacked
        ? titlesHeight + KSpace.x2 + buttonSize.height
        : math.max(titlesHeight, buttonSize.height);
    if (place) {
      final rtl = _textDirection == TextDirection.rtl;
      void put(RenderBox child, double start, double top) {
        final x = rtl ? width - start - child.size.width : start;
        (child.parentData! as _HeadParentData).offset = Offset(x, top);
      }

      var y = stacked ? 0.0 : (height - titlesHeight) / 2;
      for (var i = 0; i < titles.length; i++) {
        put(titles[i], 0, y);
        y += sizes[i].height;
      }
      put(
        button,
        width - buttonSize.width,
        stacked ? y + KSpace.x2 : (height - buttonSize.height) / 2,
      );
    }
    return constraints.constrain(Size(width, height));
  }

  @override
  void performLayout() {
    size = _layout(constraints, ChildLayoutHelper.layoutChild, true);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _layout(constraints, ChildLayoutHelper.dryLayoutChild, false);

  @override
  double computeMinIntrinsicWidth(double height) => getChildrenAsList().fold(
    0.0,
    (w, c) => math.max(w, c.getMinIntrinsicWidth(double.infinity)),
  );

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _titles.fold(
        0.0,
        (w, c) => math.max(w, c.getMaxIntrinsicWidth(double.infinity)),
      ) +
      KSpace.x3 +
      lastChild!.getMaxIntrinsicWidth(double.infinity);

  @override
  double computeMinIntrinsicHeight(double width) =>
      getDryLayout(BoxConstraints(maxWidth: width)).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
