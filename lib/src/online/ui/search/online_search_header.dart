import 'package:flutter/services.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/contract/contract_limits.dart';

/// Header of the input page. Mobile: `[←] [field] [×]` on one row with a
/// hairline under it. Desktop: a `[←]` page header, then a rounded bar
/// (🔍, field, × "Clear text (Esc)") that stays above the scrolling list.
///
/// [controller] and [focusNode] belong to the page (it fills and focuses the
/// field). The × shows only while the field has text. Esc clears the text;
/// with the field empty it calls [onEscapeWhenEmpty]. Text is limited to
/// [maxQueryRunes] characters, without a counter.
class OnlineSearchHeader extends StatefulWidget {
  const OnlineSearchHeader({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.placeholder,
    required this.onBack,
    required this.onSubmitted,
    required this.onChanged,
    required this.onEscapeWhenEmpty,
    required this.onArrowDown,
    this.title = '',
    this.fieldLabel,
    this.autofocus = true,
    this.onEditingComplete,
    this.trailing,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String placeholder;

  /// Null: no back button (a root page on desktop, which then shows [title]).
  final VoidCallback? onBack;
  final ValueChanged<String> onSubmitted;
  final ValueChanged<String> onChanged;
  final ValueChanged<KeyEvent> onEscapeWhenEmpty;

  /// ↓ in the field: moves on to the rows under it; false when there is none.
  final bool Function() onArrowDown;

  /// The desktop page title.
  final String title;

  /// Screen-reader name of the field.
  final String? fieldLabel;
  final bool autofocus;

  /// Null: Enter drops the focus (the keyboard closes).
  final VoidCallback? onEditingComplete;

  /// One more button at the end of the row, after the ×.
  final Widget? trailing;

  @override
  State<OnlineSearchHeader> createState() => _OnlineSearchHeaderState();
}

class _OnlineSearchHeaderState extends State<OnlineSearchHeader> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_rebuild);
    widget.focusNode.addListener(_onFocus);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_rebuild);
    widget.focusNode.removeListener(_onFocus);
    super.dispose();
  }

  void _rebuild() => setState(() {});

  /// Desktop: gaining focus selects the text, so typing replaces it.
  void _onFocus() {
    // The desktop bar's focus ring follows focus in both directions.
    setState(() {});
    if (!widget.focusNode.hasFocus) return;
    if (FormFactor.of(context) != FormFactor.desktop) return;
    final c = widget.controller;
    c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
  }

  void _clear() {
    widget.controller.clear();
    widget.onChanged('');
    widget.focusNode.requestFocus();
  }

  /// Esc with the field empty, and ↓. The empty case stays out of
  /// [KFieldEscape]: that claims the press, and the shell's "go back" leaves a
  /// claimed press alone.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      // A held Esc that just cleared the field does not go on to leave.
      if (event is KeyDownEvent) widget.onEscapeWhenEmpty(event);
      return KeyEventResult.handled;
    }
    return event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.arrowDown &&
            widget.onArrowDown()
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final hasText = widget.controller.text.isNotEmpty;
    final field = Semantics(
      label: widget.fieldLabel ?? l10n.onlineSearchFieldLabel,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: KFieldEscape(
          controller: widget.controller,
          onEscape: _clear,
          canEscape: () => widget.controller.text.isNotEmpty,
          // reuse-ok: raw-text-field: the page's search box, submitted by the keyboard
          child: TextField(
            controller: widget.controller,
            focusNode: widget.focusNode,
            autofocus: widget.autofocus,
            onEditingComplete: widget.onEditingComplete,
            textInputAction: TextInputAction.search,
            inputFormatters: [_RuneLimit(maxQueryRunes)],
            onChanged: widget.onChanged,
            onSubmitted: widget.onSubmitted,
            style: Theme.of(context).textTheme.bodyLarge,
            cursorColor: scheme.primary,
            decoration: InputDecoration(
              hintText: widget.placeholder,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              // Mockup: the text sits 3 px inside the field box on mobile.
              contentPadding: desktop
                  ? null
                  : const EdgeInsetsDirectional.only(start: 3),
            ),
          ),
        ),
      ),
    );
    final clear = hasText
        ? KIconButton(
            icon: KIcons.close,
            tooltip: desktop ? l10n.onlineClearTextEsc : l10n.onlineClearText,
            semanticLabel: l10n.onlineClearText,
            size: desktop ? KIconSize.sm : KIconSize.md,
            onPressed: _clear,
          )
        : null;
    if (!desktop) {
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          // Mockup `.ksv`: icons 24 from the screen edge (the header edge + the
          // button's own padding), gap 4, the field text 3 px into its box.
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KLayout.mobileHeaderEdge,
            ),
            child: Row(
              spacing: KSpace.x1,
              children: [
                if (widget.onBack != null)
                  KIconButton(
                    icon: KIcons.back,
                    tooltip: MaterialLocalizations.of(context)
                        .backButtonTooltip,
                    onPressed: widget.onBack,
                  ),
                Expanded(child: field),
                ?clear,
                ?widget.trailing,
              ],
            ),
          ),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PageHeader(
          title: widget.title,
          onBack: widget.onBack,
          shellActions: false,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: KSpace.x2),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: KRadius.xl,
              border: widget.focusNode.hasFocus
                  ? Border.all(color: scheme.primary, width: 2)
                  : null,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: KLayout.minTarget),
              child: Row(
                children: [
                  const SizedBox(width: KSpace.x4),
                  Icon(KIcons.search, color: scheme.onSurfaceVariant),
                  const SizedBox(width: KSpace.x3),
                  Expanded(child: field),
                  ?clear,
                  ?widget.trailing,
                  const SizedBox(width: KSpace.x1),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Caps the field at [max] characters (runes, not UTF-16 units).
class _RuneLimit extends TextInputFormatter {
  const _RuneLimit(this.max);

  final int max;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.runes.length <= max) return newValue;
    return oldValue;
  }
}
