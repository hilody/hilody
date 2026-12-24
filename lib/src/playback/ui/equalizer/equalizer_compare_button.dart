import 'package:flutter/services.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// Hears the original only while held: by finger or mouse, or by holding
/// Space / Enter. Lifting, sliding off and losing focus all give it back. A
/// screen reader cannot hold, so activating toggles it.
class EqualizerCompareButton extends StatefulWidget {
  const EqualizerCompareButton({
    super.key,
    required this.holding,
    required this.onHold,
    required this.enabled,
  });

  final bool holding;
  final ValueChanged<bool> onHold;
  final bool enabled;

  @override
  State<EqualizerCompareButton> createState() => _EqualizerCompareButtonState();
}

class _EqualizerCompareButtonState extends State<EqualizerCompareButton> {
  static final _keys = {
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.select,
  };

  void _hold(bool on) {
    // Not compared with [holding]: a press and release can share a frame.
    if (widget.enabled || !on) widget.onHold(on);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!_keys.contains(event.logicalKey)) return KeyEventResult.ignored;
    if (event is KeyDownEvent) _hold(true);
    if (event is KeyUpEvent) _hold(false);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      onFocusChange: (focused) {
        if (!focused) _hold(false);
      },
      child: Builder(
        builder: (context) => KDragArea(
          onStart: (_, _) => _hold(true),
          onUpdate: (at) {
            final size = context.size;
            if (size != null && !(Offset.zero & size).contains(at)) {
              _hold(false);
            }
          },
          onEnd: () => _hold(false),
          child: MergeSemantics(
            child: Semantics(
              toggled: widget.holding,
              onDidLoseAccessibilityFocus: () => _hold(false),
              // Only a screen reader gets here: the drag area takes every
              // pointer, the focus above takes the keys.
              child: FilledButton.tonalIcon(
                onPressed: widget.enabled ? () => _hold(!widget.holding) : null,
                style: widget.holding
                    ? FilledButton.styleFrom(
                        backgroundColor: scheme.primary,
                        foregroundColor: scheme.onPrimary,
                      )
                    : null,
                icon: const Icon(KIcons.compare),
                label: Text(
                  widget.holding
                      ? l10n.playbackEqOriginal
                      : l10n.playbackEqCompare,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
