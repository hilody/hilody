import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../icons/k_icons.dart';
import '../layout/form_factor.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_space.dart';
import 'anchored_panel_layout.dart';
import 'k_esc_claim.dart';
import 'k_help_panel.dart';
import 'k_icon_button.dart';
import 'k_modal_esc_scope.dart';
import 'k_sheet.dart';

/// The ⓘ after a section title in Settings. Short [message]: a popover
/// anchored to the icon. Longer than [longMessageLength] characters: a bottom
/// sheet on mobile, an anchored panel with [title] on desktop.
///
/// Mobile opens on tap. Desktop opens on hover, click (pins it) or keyboard
/// focus + Enter. Esc, Back or a tap outside closes it.
class KHelpIcon extends StatefulWidget {
  const KHelpIcon({
    super.key,
    required this.message,
    required this.tooltip,
    this.title,
    this.closeLabel,
  });

  /// Longer messages open as a sheet / panel instead of a popover.
  static const int longMessageLength = 140;

  /// Width of a short popover.
  static const double popoverWidth = 280;

  /// Width of the desktop panel for long messages.
  static const double panelWidth = 360;

  final String message;

  /// Accessible name of the icon button (the caller localises it).
  final String tooltip;

  /// Heading of the sheet / panel; none for a popover.
  final String? title;

  /// Tooltip of the long panel's close button; the Material one when null.
  final String? closeLabel;

  @override
  State<KHelpIcon> createState() => _KHelpIconState();
}

class _KHelpIconState extends State<KHelpIcon> with WidgetsBindingObserver {
  static const _hoverDelay = Duration(milliseconds: 120);
  static const _leaveDelay = Duration(milliseconds: 160);
  static const _buttonPad = KSpace.x2;

  final _portal = OverlayPortalController();
  ScrollPosition? _scroll;
  Timer? _timer;
  final _panelFocus = FocusNode(debugLabel: 'KHelpIcon panel');
  final _trigger = FocusNode(debugLabel: 'KHelpIcon trigger');
  bool _closing = false;
  bool _hadPanelFocus = false;
  bool _pinned = false;

  bool get _long => widget.message.length > KHelpIcon.longMessageLength;
  bool get _mobile => FormFactor.of(context) == FormFactor.mobile;

  void _open({required bool pin}) {
    _timer?.cancel();
    final wasPinned = _pinned;
    if (pin) _pinned = true;
    if (_portal.isShowing) {
      if (pin && !wasPinned && !_mobile) _takeFocus();
      setState(() {});
      return;
    }
    _portal.show();
    HardwareKeyboard.instance.addHandler(_onKey);
    WidgetsBinding.instance.addObserver(this);
    _scroll = Scrollable.maybeOf(context)?.position;
    _scroll?.addListener(_close);
    if (pin && !_mobile) _takeFocus();
    setState(() {});
  }

  /// A pinned desktop popover holds focus so Esc is consumed here and never reaches
  /// the page's own Esc shortcut; focus goes back on close.
  void _takeFocus() {
    _hadPanelFocus = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _portal.isShowing) _panelFocus.requestFocus();
    });
  }

  /// Tab out of a pinned panel closes it, so Esc never hits a stale one.
  void _panelFocusChanged() {
    if (_panelFocus.hasFocus) {
      _hadPanelFocus = true;
    } else if (_hadPanelFocus) {
      _hadPanelFocus = false;
      _close(restoreFocus: false);
    }
  }

  @override
  void initState() {
    super.initState();
    _panelFocus.addListener(_panelFocusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled && _portal.isShowing) {
      _timer?.cancel();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !TickerMode.valuesOf(context).enabled) {
          _close(restoreFocus: false);
        }
      });
    }
  }

  void _close({bool restoreFocus = true}) {
    _timer?.cancel();
    _pinned = false;
    if (!_portal.isShowing) return;
    // Removing the pinned barrier re-enters the trigger under a stationary
    // mouse. Ignore that synthetic enter until hit testing has finished.
    _closing = true;
    WidgetsBinding.instance.endOfFrame.then((_) => _closing = false);
    _portal.hide();
    _scroll?.removeListener(_close);
    _scroll = null;
    HardwareKeyboard.instance.removeHandler(_onKey);
    WidgetsBinding.instance.removeObserver(this);
    if (restoreFocus && _panelFocus.hasFocus && _trigger.canRequestFocus) {
      _trigger.requestFocus();
    }
    setState(() {});
  }

  bool _onKey(KeyEvent event) {
    if (!_panelFocus.hasFocus &&
        event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      // The pinned panel holds focus and consumes Esc itself; a hover popover
      // only closes. The popover is the topmost thing: it closes whoever got
      // there first, and claims the press when it is still free, so the shell
      // does not also go back on it.
      KEscClaim.take(event);
      _close();
    }
    // Never consumed here: dialogs or fields above still see Esc.
    return false;
  }

  @override
  void didChangeMetrics() => _close();

  void _hover(bool inside) {
    if (_mobile || _pinned || _closing) return;
    _timer?.cancel();
    _timer = Timer(inside ? _hoverDelay : _leaveDelay, () {
      if (!mounted) return;
      inside ? _open(pin: false) : _close();
    });
  }

  void _press() {
    if (_mobile && _long) {
      showKSheet<void>(
        context,
        stacked: kRouteIsSheet(context),
        builder: (_) =>
            KHelpSheetBody(message: widget.message, title: widget.title),
      );
    } else if (_portal.isShowing && _pinned) {
      _close();
    } else {
      _open(pin: true);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _panelFocus.removeListener(_panelFocusChanged);
    _panelFocus.dispose();
    _trigger.dispose();
    _scroll?.removeListener(_close);
    HardwareKeyboard.instance.removeHandler(_onKey);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back closes the popover; apps without a `Router` (a bare test host)
  /// have no back dispatcher to listen to.
  Widget _closeOnBack(Widget child) {
    if (Router.maybeOf(context) == null) return child;
    return BackButtonListener(
      onBackButtonPressed: () async {
        _close();
        return true;
      },
      child: child,
    );
  }

  Widget _overlay(BuildContext overlayContext, OverlayChildLayoutInfo info) {
    final raw = MatrixUtils.transformRect(
      info.childPaintTransform,
      Offset.zero & info.childSize,
    );
    final anchor = raw.height > 2 * _buttonPad
        ? Rect.fromLTRB(
            raw.left,
            raw.top + _buttonPad,
            raw.right,
            raw.bottom - _buttonPad,
          )
        : raw;
    final card = KHelpPopoverCard(
      message: widget.message,
      title: _long ? widget.title : null,
      onClose: _long ? _close : null,
      closeLabel: widget.closeLabel,
      maxWidth: _long ? KHelpIcon.panelWidth : KHelpIcon.popoverWidth,
    );
    return Stack(
      children: [
        if (_pinned)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _close,
            ),
          ),
        CustomSingleChildLayout(
          delegate: AnchoredPanelLayout(
            anchor,
            bottomInset: MediaQuery.paddingOf(overlayContext).bottom,
          ),
          child: _closeOnBack(
            MouseRegion(
              onEnter: (_) => _timer?.cancel(),
              onExit: (_) => _hover(false),
              // Hover and mobile leave focus with the underlying control.
              child: _pinned && !_mobile
                  ? KModalEscScope(
                      onDismiss: _close,
                      child: Focus(focusNode: _panelFocus, child: card),
                    )
                  : card,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: _overlay,
      child: MouseRegion(
        onEnter: (_) => _hover(true),
        onExit: (_) => _hover(false),
        child: KIconButton(
          focusNode: _trigger,
          icon: KIcons.help,
          size: KIconSize.xs,
          tooltip: widget.tooltip,
          showTooltip: false,
          padding: const EdgeInsets.all(_buttonPad),
          onPressed: _press,
        ),
      ),
    );
  }
}
