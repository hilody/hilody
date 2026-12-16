import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// The SnackBar messenger of a folder picker sheet.
///
/// The sheet is as tall as its content, so the [Scaffold] that hosts the
/// SnackBars cannot hold the content (a scaffold body fills the sheet to its
/// maximum). It is laid over the content instead, with its bottom edge at the
/// top of the footer (the height [KFolderPickerFooterReport] measures), and
/// takes touches only where a SnackBar is drawn: the message, its action and
/// its swipe work, every other touch reaches the picker under it.
class KFolderPickerToastHost extends StatefulWidget {
  const KFolderPickerToastHost({super.key, required this.child});

  final Widget child;

  @override
  State<KFolderPickerToastHost> createState() => _KFolderPickerToastHostState();
}

class _KFolderPickerToastHostState extends State<KFolderPickerToastHost> {
  final _footerHeight = ValueNotifier<double>(0);

  @override
  void dispose() {
    _footerHeight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaffoldMessenger(
    child: _FooterScope(
      height: _footerHeight,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          Positioned.fill(
            child: ValueListenableBuilder<double>(
              valueListenable: _footerHeight,
              builder: (context, footer, _) => _SnackBarOnlyHit(
                child: Scaffold(
                  backgroundColor: const Color(0x00000000),
                  resizeToAvoidBottomInset: false,
                  // A SnackBar rests on top of the bottom bar: this empty one
                  // is the footer's place.
                  bottomNavigationBar: SizedBox(height: footer),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _FooterScope extends InheritedWidget {
  const _FooterScope({required this.height, required super.child});

  final ValueNotifier<double> height;

  @override
  bool updateShouldNotify(_FooterScope old) => height != old.height;
}

/// Tells the [KFolderPickerToastHost] above how tall the footer it wraps is,
/// so a SnackBar rests above it. Does nothing outside a host.
class KFolderPickerFooterReport extends StatefulWidget {
  const KFolderPickerFooterReport({super.key, required this.child});

  final Widget child;

  @override
  State<KFolderPickerFooterReport> createState() => _FooterReportState();
}

class _FooterReportState extends State<KFolderPickerFooterReport> {
  @override
  Widget build(BuildContext context) {
    final height = context
        .getInheritedWidgetOfExactType<_FooterScope>()
        ?.height;
    if (height == null) return widget.child;
    return KFolderPickerMeasureHeight(
      onHeight: (value) {
        // Listeners rebuild: not while the tree is being laid out.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && height.value != value) height.value = value;
        });
      },
      child: widget.child,
    );
  }
}

/// Tells [onHeight] how tall [child] is after each of its layouts. Called
/// during layout: do not rebuild from it, only note the value.
class KFolderPickerMeasureHeight extends SingleChildRenderObjectWidget {
  const KFolderPickerMeasureHeight({
    super.key,
    required this.onHeight,
    required super.child,
  });

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasureHeight(onHeight);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderMeasureHeight).onHeight = onHeight;
}

class _RenderMeasureHeight extends RenderProxyBox {
  _RenderMeasureHeight(this.onHeight);

  ValueChanged<double> onHeight;

  @override
  void performLayout() {
    super.performLayout();
    onHeight(size.height);
  }
}

/// Passes a touch to [child] only where a [SnackBar] below it is drawn.
class _SnackBarOnlyHit extends SingleChildRenderObjectWidget {
  const _SnackBarOnlyHit({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) {
    late final _RenderSnackBarOnlyHit render;
    render = _RenderSnackBarOnlyHit((position) {
      Element? found;
      void visit(Element element) {
        if (found != null) return;
        if (element.widget is SnackBar) {
          found = element;
          return;
        }
        element.visitChildren(visit);
      }

      context.visitChildElements(visit);
      final box = found?.renderObject;
      if (box is! RenderBox || !box.attached || !box.hasSize) return false;
      return box.size.contains(
        box.globalToLocal(render.localToGlobal(position)),
      );
    });
    return render;
  }
}

class _RenderSnackBarOnlyHit extends RenderProxyBox {
  _RenderSnackBarOnlyHit(this._onSnackBar);

  final bool Function(Offset position) _onSnackBar;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      _onSnackBar(position) && super.hitTest(result, position: position);
}
