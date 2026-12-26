import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../layout/form_factor.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import '../copy_text.dart';
import '../k_icon_button.dart';
import 'k_info_row_value.dart';
import 'k_overlay_page_scope.dart';

/// One label + value line of a [KInfoGroup], at least 48 dp tall.
///
/// Label column 112 on a page, 148 in a box ([KOverlayPageScope]); at 200 %
/// text the label sits above the value. Shows, first match: [soon] (dimmed,
/// never copied), [value], [valueWidget] (links: no copy, no selection),
/// [unknownText] (italic). [missing]: `error`, struck through.
///
/// Copy (decided here, not by the call site): desktop shell = selectable text,
/// hover tints 4 % and shows a 32 dp copy button; mobile / tablet = long
/// press copies and flashes the row; a mouse hovering shows the button on any
/// shell. It copies [copyText] or [value], then calls [onCopied] (the
/// SnackBar is the caller's). Semantics: "label: value".
class KInfoRow extends StatefulWidget {
  const KInfoRow({
    super.key,
    required this.label,
    this.value,
    this.valueWidget,
    this.unknownText,
    this.soon,
    this.copyText,
    this.onCopied,
    this.onCopyFailed,
    this.trailing,
    this.edit,
    this.missing = false,
  }) : assert(
         value != null ||
             valueWidget != null ||
             unknownText != null ||
             soon != null,
         'a row needs a value, a widget, unknownText or soon',
       );

  final String label;
  final String? value;
  final Widget? valueWidget;

  /// Shown italic when there is no value ("Không rõ"; the caller localises).
  final String? unknownText;

  /// A not-yet-available field: this text ("Sắp có") dims the row.
  final String? soon;

  /// What is copied when it differs from [value] (the raw path, say).
  final String? copyText;
  final ValueChanged<String>? onCopied;

  /// The system refused the copy (the message is the caller's too).
  final VoidCallback? onCopyFailed;

  /// Buttons at the end of the row (path actions).
  final Widget? trailing;

  /// A button at the very end of the row (after copy), its target centred on
  /// the first line of the value and reaching into the row padding.
  final Widget? edit;
  final bool missing;

  @override
  State<KInfoRow> createState() => _KInfoRowState();
}

class _KInfoRowState extends State<KInfoRow> {
  bool _hover = false;
  bool _flash = false;
  Timer? _flashTimer;

  String? get _copyable {
    if (widget.soon != null || widget.valueWidget != null) return null;
    final text = widget.copyText ?? widget.value;
    return (text == null || text.isEmpty) ? null : text;
  }

  Future<void> _copy() async {
    final text = _copyable;
    if (text == null) return;
    final copied = await copyText(context, text);
    if (!mounted) return;
    if (!copied) return widget.onCopyFailed?.call(); // No flash either.
    setState(() => _flash = true);
    _flashTimer?.cancel();
    _flashTimer = Timer(KMotion.flash, () {
      if (mounted) setState(() => _flash = false);
    });
    widget.onCopied?.call(text);
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final stacked = MediaQuery.textScalerOf(context).scale(10) >= 17.5;
    final box = KOverlayPageScope.maybeKindOf(context) == KOverlayKind.box;
    final copyable = _copyable != null;
    final link = widget.valueWidget != null && widget.soon == null;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final copyHint = MaterialLocalizations.of(context).copyButtonLabel;

    final shown = widget.soon ?? widget.value;
    // What a screen reader says after the label; null for a row of links.
    final spoken = link ? null : (shown ?? widget.unknownText);
    final value = buildInfoRowValue(
      context,
      valueWidget: link ? widget.valueWidget : null,
      shown: shown,
      unknownText: widget.unknownText,
      missing: widget.missing,
      selectable: desktop && copyable,
    );
    final content = buildInfoRowContent(
      context,
      label: widget.label,
      value: value,
      stacked: stacked,
      labelWidth: box ? 148 : 112,
    );
    final showButton = copyable && _hover;
    final edit = widget.edit;
    // With an edit button the row aligns to the top, the first line of the
    // value where a one-line row without a button has it. The bottom padding
    // goes with the text, so the button does not make the row taller.
    final target = desktop ? 40.0 : KLayout.minTarget;
    final line = MediaQuery.textScalerOf(context).scale(20);
    final top = math.max(KSpace.x2, (KLayout.minTarget - line) / 2);
    Widget atFirstLine(double height, double offset, Widget child) =>
        edit == null
        ? child
        : Padding(
            padding: EdgeInsets.only(
              top: math.max(0, top + offset + (line - height) / 2),
            ),
            child: child,
          );
    // Where the value starts under a label of its own line.
    final valueOffset = stacked ? line + KSpace.x1 : 0.0;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPress: copyable && !desktop ? _copy : null,
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : KMotion.fast,
          color: _flash
              ? scheme.onSurface.withValues(alpha: 0.08)
              : _hover && copyable
              ? scheme.onSurface.withValues(alpha: 0.04)
              : const Color(0x00000000),
          constraints: const BoxConstraints(minHeight: KLayout.minTarget),
          alignment: edit == null ? Alignment.centerLeft : Alignment.topLeft,
          padding: edit == null
              ? const EdgeInsets.symmetric(
                  horizontal: KSpace.x4,
                  vertical: KSpace.x2,
                )
              : EdgeInsets.only(
                  left: KSpace.x4,
                  right: desktop ? KSpace.x2 : KSpace.x1,
                ),
          child: Opacity(
            opacity: widget.soon != null ? 0.5 : 1,
            child: Row(
              crossAxisAlignment: edit == null
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: edit == null
                        ? EdgeInsets.zero
                        : EdgeInsets.only(top: top, bottom: KSpace.x2),
                    child: Semantics(
                      container: true,
                      label: spoken == null ? null : '${widget.label}: $spoken',
                      hint: copyable ? copyHint : null,
                      onLongPress: copyable ? _copy : null,
                      child: ExcludeSemantics(
                        excluding: spoken != null,
                        child: content,
                      ),
                    ),
                  ),
                ),
                if (widget.trailing != null) widget.trailing!,
                if ((desktop && copyable) || showButton)
                  atFirstLine(
                    32,
                    valueOffset,
                    SizedBox(
                      width: 32,
                      child: showButton
                          ? KIconButton(
                              tooltip: copyHint,
                              icon: KIcons.copy,
                              size: KIconSize.sm,
                              padding: const EdgeInsets.all(6),
                              onPressed: _copy,
                            )
                          : null,
                    ),
                  ),
                if (edit != null) atFirstLine(target, valueOffset, edit),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
