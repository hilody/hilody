import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_layout.dart';
import '../pull/pull_widgets.dart';
import 'k_overlay_page_frames.dart';
import 'k_overlay_page_scope.dart';

/// Body of the route `showKOverlayPage` opens: picks page or box from the
/// width it is given (so a resize while open changes it at once) and keeps
/// [builder]'s subtree alive across the change with a global key.
class KOverlayPageShell extends StatefulWidget {
  const KOverlayPageShell({
    super.key,
    required this.title,
    required this.subtitle,
    required this.builder,
    required this.actions,
    required this.boxHeader,
    required this.maxWidth,
    required this.closeTooltip,
    required this.viaKeyboard,
  });

  final String title;
  final String? subtitle;
  final WidgetBuilder builder;
  final List<Widget> actions;
  final WidgetBuilder? boxHeader;
  final double maxWidth;
  final String closeTooltip;
  final bool viaKeyboard;

  @override
  State<KOverlayPageShell> createState() => _KOverlayPageShellState();
}

class _KOverlayPageShellState extends State<KOverlayPageShell> {
  /// Keeps the body's state when the shell switches between page and box.
  final GlobalKey _bodyKey = GlobalKey(debugLabel: 'KOverlayPage body');

  final _scroll = KPullScrollController();

  // One node per kind: only one header is built at a time, but both exist in
  // the frame where the window crosses the breakpoint.
  final FocusNode _pageHeader = FocusNode(debugLabel: 'KOverlayPage bar');
  final FocusNode _boxHeader = FocusNode(debugLabel: 'KOverlayPage header');

  @override
  void initState() {
    super.initState();
    if (widget.viaKeyboard) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final node = _pageHeader.context != null ? _pageHeader : _boxHeader;
        for (final d in node.descendants) {
          if (d.canRequestFocus && !d.skipTraversal) {
            d.requestFocus();
            return;
          }
        }
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _pageHeader.dispose();
    _boxHeader.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).maybePop();

  Widget _page(BuildContext context, Widget body) {
    KPullDrag onStart() => KPullPageRoute.startPullOf(context);
    return KPullScope(
      onStart: onStart,
      pulling: KPullPageRoute.pullingOf(context),
      child: KPullArea(
        onStart: onStart,
        devices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
        },
        child: KOverlayPageFrame(
          headerNode: _pageHeader,
          title: widget.title,
          subtitle: widget.subtitle,
          actions: widget.actions,
          closeTooltip: widget.closeTooltip,
          onClose: _close,
          body: body,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = KeyedSubtree(
      key: _bodyKey,
      child: Builder(builder: widget.builder),
    );
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
      // A scope, not a plain Focus: when the focused child disappears, focus
      // falls back here (below the shortcuts) and Esc still closes the layer.
      child: FocusScope(
        autofocus: !widget.viaKeyboard,
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: widget.title,
          onDismiss: _close,
          // Keep the primary controller above the Scaffold for iOS status
          // bar taps, and keep it across changes between page and box.
          child: PrimaryScrollController(
            controller: _scroll,
            automaticallyInheritForPlatforms: const {
              TargetPlatform.android,
              TargetPlatform.iOS,
            },
            child: ScaffoldMessenger(
              child: Scaffold(
                backgroundColor: Colors.transparent,
                body: FocusTraversalGroup(
                  child: LayoutBuilder(
                    builder: (context, c) {
                      final page = c.maxWidth < KBreakpoints.compactSheet;
                      return KOverlayPageScope(
                        kind: page ? KOverlayKind.page : KOverlayKind.box,
                        child: page
                            ? _page(context, body)
                            : KOverlayBoxFrame(
                                headerNode: _boxHeader,
                                title: widget.title,
                                subtitle: widget.subtitle,
                                header: widget.boxHeader?.call(context),
                                actions: widget.actions,
                                closeTooltip: widget.closeTooltip,
                                onClose: _close,
                                maxWidth: widget.maxWidth,
                                // 85 % of the window; under 760 high, all but 48.
                                maxHeight: math.max(
                                  0.0,
                                  c.maxHeight < 760
                                      ? c.maxHeight - 48
                                      : c.maxHeight * 0.85,
                                ),
                                body: body,
                              ),
                      );
                    },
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
