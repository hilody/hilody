import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';

/// Keeps the visible surface of a [MenuAnchor] menu [KSpace.x4] away from the
/// left and right window edges.
///
/// `MenuAnchor` respects the ambient `MediaQuery` padding but clamps its panel
/// to the window with a zero margin and ignores `reservedPadding` for the
/// position. So the panel itself is made transparent and the visible surface
/// is drawn [inset] inside it sideways, and [shadowRoom] inside it vertically
/// (the panel clips its child, so the shadow needs that room). Use the parts
/// together: `MenuAnchor(reservedPadding: KMenuEdgeInset.reservedPadding,
/// style: KMenuEdgeInset.style(), alignmentOffset:
/// KMenuEdgeInset.alignmentOffset, menuChildren: [KMenuEdgeInset.surface(
/// color: …, child: rows)])`.
///
/// Trade-off: the transparent strips around the surface count as part of the
/// menu, so a tap on one does not dismiss it.
abstract final class KMenuEdgeInset {
  /// Margin between the visible surface and the window edge.
  static const double inset = KSpace.x4;

  /// Shifts the panel left so an unclamped menu shows its surface exactly
  /// where a plain menu would (mirrors in right-to-left).
  static const Offset alignmentOffset = Offset(-inset, -shadowRoom);

  /// Transparent room above and below the surface, for its shadow.
  static const double shadowRoom = KSpace.x2;

  /// The panel may use the whole window width: the [surface] insets already
  /// leave the margin, and the default 8 dp reserve would squeeze the panel.
  static const EdgeInsets reservedPadding = EdgeInsets.zero;

  /// Panel without a surface of its own: the [surface] draws it. With
  /// [anchorTop] the panel hangs from the top edge of the anchor instead of
  /// its bottom edge (see [KEdgeInsetMenu]).
  static MenuStyle style({bool anchorTop = false}) => MenuStyle(
    backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
    surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
    shadowColor: const WidgetStatePropertyAll(Colors.transparent),
    elevation: const WidgetStatePropertyAll(0),
    padding: const WidgetStatePropertyAll(EdgeInsets.zero),
    alignment: anchorTop ? AlignmentDirectional.topStart : null,
  );

  /// The visible menu surface (default menu elevation and radius), inset from
  /// both sides of the panel.
  static Widget surface({required Color color, required Widget child}) =>
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: inset,
          vertical: shadowRoom,
        ),
        child: Material(
          color: color,
          elevation: 3,
          shape: const RoundedRectangleBorder(borderRadius: KRadius.xxs),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      );
}

/// A [MenuAnchor] with the [KMenuEdgeInset] parts wired together, and an
/// optional placement above the anchor.
///
/// With [above] the menu is measured once it is built (it stays invisible for
/// that one frame) and placed with the lower edge of its surface at the top
/// edge of the anchor. When there is not enough room above (the anchor is too
/// near the top of the overlay or the safe area) it opens below instead, as
/// without [above]. A click outside the open menu only closes it; a press on
/// the anchor itself is the anchor's own (it closes the menu when its handler
/// says so). Sideways, [KMenuEdgeInset] keeps the surface
/// [KMenuEdgeInset.inset] from both window edges in either placement. System
/// Back closes the open menu first (when a `Router` is above).
class KEdgeInsetMenu extends StatefulWidget {
  const KEdgeInsetMenu({
    super.key,
    required this.controller,
    required this.color,
    required this.menu,
    required this.builder,
    this.above = false,
  });

  final MenuController controller;

  /// Fill of the menu surface.
  final Color color;

  /// The rows; the surface around them is added here.
  final Widget menu;

  /// The anchor (the button that opens the menu).
  final MenuAnchorChildBuilder builder;

  /// Opens upwards when there is room, else downwards.
  final bool above;

  @override
  State<KEdgeInsetMenu> createState() => _KEdgeInsetMenuState();
}

class _KEdgeInsetMenuState extends State<KEdgeInsetMenu> {
  final _menuKey = GlobalKey();
  bool _open = false;

  /// Height of the menu panel (surface plus shadow room) measured while it is
  /// open; null until then. Only used with `above`.
  double? _height;

  /// Whether the measured menu fits between the safe area and the anchor.
  bool _fitsAbove = false;

  /// A context inside the open menu, for finding the menu's focus scope.
  BuildContext? _menuContext;

  void _opened() {
    _open = true;
    if (widget.above) setState(() => _height = null);
    SchedulerBinding.instance.addPostFrameCallback((_) => _claimFocus());
  }

  /// `MenuAnchor` moves the focus into the menu only through the anchor's own
  /// focus scope, which leaves the primary focus alone when that scope has no
  /// focus (the last click was in a text field or outside the page). Then
  /// Esc and the shortcuts would go to whatever is behind the menu. When
  /// neither the anchor's scope nor the menu has the focus, give it to the
  /// menu; where it returns on close is left to `MenuAnchor`.
  void _claimFocus() {
    final menuContext = _menuContext;
    if (!mounted || !_open || menuContext == null || !menuContext.mounted) {
      return;
    }
    final menuScope = FocusScope.of(menuContext);
    if (menuScope.hasFocus || FocusScope.of(context).hasFocus) return;
    menuScope.requestFocus();
  }

  void _closed() {
    _open = false;
    _menuContext = null;
  }

  void _measure() {
    if (!mounted || !_open || !widget.above) return;
    final menu = _menuKey.currentContext?.findRenderObject();
    final anchor = context.findRenderObject();
    final overlayContext = Overlay.maybeOf(context)?.context;
    final overlay = overlayContext?.findRenderObject();
    if (overlayContext == null ||
        menu is! RenderBox ||
        anchor is! RenderBox ||
        overlay is! RenderBox ||
        !menu.hasSize ||
        !anchor.attached) {
      return;
    }
    final height = menu.size.height;
    final anchorTop = anchor.localToGlobal(Offset.zero, ancestor: overlay).dy;
    // The overlay's own padding: the anchor may sit under a SafeArea, which
    // zeroes the padding its context sees.
    final safeTop = MediaQuery.paddingOf(overlayContext).top;
    final fits = anchorTop + KMenuEdgeInset.shadowRoom - height >= safeTop;
    if (height != _height || fits != _fitsAbove) {
      setState(() {
        _height = height;
        _fitsAbove = fits;
      });
    }
  }

  /// System Back closes the open menu and goes no further. The listener sits
  /// in the menu's own overlay content, so it exists only while the menu is
  /// open and the anchor's tree is untouched. Apps without a `Router` above
  /// (a plain Navigator, a test host) have no back dispatcher to listen to.
  Widget _closeOnBack(Widget child) {
    if (Router.maybeOf(context) == null) return child;
    return BackButtonListener(
      onBackButtonPressed: () async {
        widget.controller.close();
        return true;
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final height = _height;
    final measuring = widget.above && height == null;
    final placeAbove = widget.above && height != null && _fitsAbove;
    if (widget.above) {
      // The rows grow with the text scale: measure again when it changes.
      MediaQuery.textScalerOf(context);
      SchedulerBinding.instance.addPostFrameCallback((_) => _measure());
    }
    Widget surface = KMenuEdgeInset.surface(
      color: widget.color,
      child: widget.menu,
    );
    if (widget.above) {
      // Invisible and untouchable until measured, so the first frame does
      // not show the menu in the wrong place.
      surface = Opacity(
        opacity: measuring ? 0 : 1,
        child: IgnorePointer(
          ignoring: measuring,
          child: KeyedSubtree(key: _menuKey, child: surface),
        ),
      );
    }
    return MenuAnchor(
      controller: widget.controller,
      reservedPadding: KMenuEdgeInset.reservedPadding,
      style: KMenuEdgeInset.style(anchorTop: placeAbove),
      alignmentOffset: placeAbove
          ? Offset(
              KMenuEdgeInset.alignmentOffset.dx,
              KMenuEdgeInset.shadowRoom - height,
            )
          : KMenuEdgeInset.alignmentOffset,
      // A click outside only closes the menu, as for the app's other
      // dropdowns: it must not also act on what lies under the pointer.
      consumeOutsideTap: true,
      onOpen: _opened,
      onClose: _closed,
      menuChildren: [
        Builder(
          builder: (menuContext) {
            _menuContext = menuContext;
            return _closeOnBack(surface);
          },
        ),
      ],
      builder: widget.builder,
    );
  }
}
