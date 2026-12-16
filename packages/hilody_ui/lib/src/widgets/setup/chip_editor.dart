import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../layout/form_factor.dart';
import '../../layout/k_button_metrics.dart';
import '../../tokens/k_font.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_space.dart';
import '../k_chip.dart';
import '../k_gap.dart';
import '../k_icon_button.dart';
import 'dashed_outline.dart';

/// An editable list of short text values shown as chips: [values] with a
/// remove button each, dashed [suggestions] that add themselves when tapped,
/// and an input with an add button.
///
/// The widget keeps no list: [onAdd] gets the typed text (or a suggestion) and
/// returns null when it was taken (the field clears) or a message to show
/// under the field. [onRemove] removes one value at once.
///
/// [display] turns a stored value into its label (a space shown as `␣`);
/// chip labels are monospaced (the input is not). With no [values] the [emptyNote] shows instead.
class KChipEditor extends StatefulWidget {
  const KChipEditor({
    super.key,
    required this.values,
    required this.onAdd,
    required this.onRemove,
    required this.inputHint,
    required this.addLabel,
    required this.removeTooltip,
    this.suggestions = const [],
    this.display = _same,
    this.emptyNote,
    this.collapseAt,
    this.showMoreLabel,
    this.showLessLabel,
  }) : assert(
         collapseAt == null ||
             (collapseAt > 0 && showMoreLabel != null && showLessLabel != null),
         'collapseAt requires positive count, showMoreLabel, and showLessLabel',
       );

  final List<String> values;

  /// Values offered as dashed chips; one already in [values] is hidden.
  final List<String> suggestions;

  /// Called with the text to add; returns an error message or null.
  final String? Function(String raw) onAdd;
  final ValueChanged<String> onRemove;
  final String inputHint;
  final String addLabel;

  /// Tooltip and accessible name of the remove button of a value.
  final String Function(String value) removeTooltip;
  final String Function(String value) display;

  /// Shown instead of the chips while [values] is empty.
  final String? emptyNote;

  /// When set and [values] has more than this many entries, only the first
  /// [collapseAt] chips render until expanded.
  final int? collapseAt;

  /// Label for expanding a collapsed list, given the hidden count.
  final String Function(int remaining)? showMoreLabel;

  /// Label for collapsing an expanded list back to [collapseAt].
  final String? showLessLabel;

  static String _same(String value) => value;

  @override
  State<KChipEditor> createState() => _KChipEditorState();
}

class _KChipEditorState extends State<KChipEditor> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  String? _error;
  bool _expanded = false;

  @override
  void didUpdateWidget(KChipEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final cap = widget.collapseAt;
    if (cap == null || widget.values.length <= cap) {
      _expanded = false;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Adds [raw]; a refusal shows under the field whether the text was typed
  /// or came from a suggestion.
  void _add(String raw, {required bool fromField}) {
    final error = widget.onAdd(raw);
    setState(() => _error = error);
    if (error == null && fromField) {
      _controller.clear();
      _focus.requestFocus();
    }
  }

  TextStyle _mono(BuildContext context) =>
      (Theme.of(context).textTheme.labelLarge ?? const TextStyle()).copyWith(
        fontFamily: KFont.mono,
        fontFamilyFallback: KFont.monoFallback,
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mono = _mono(context);
    // Same comparison as the host's duplicate check: any case.
    final have = {for (final v in widget.values) v.toLowerCase()};
    final open = [
      for (final s in widget.suggestions)
        if (!have.contains(s.toLowerCase())) s,
    ];
    final cap = widget.collapseAt;
    final canCollapse = cap != null && widget.values.length > cap;
    final shownValues = canCollapse && !_expanded
        ? widget.values.sublist(0, cap)
        : widget.values;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.values.isEmpty && widget.emptyNote != null)
          Padding(
            padding: const EdgeInsets.only(bottom: KSpace.x2),
            child: Text(
              widget.emptyNote!,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        Wrap(
          spacing: KSpace.x2,
          runSpacing: KSpace.x2,
          children: [
            for (final v in shownValues)
              KChip.static(
                label: Text(
                  widget.display(v),
                  style: mono.copyWith(color: scheme.onSurface),
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: KIconButton(
                  icon: KIcons.close,
                  size: KIconSize.sm,
                  tooltip: widget.removeTooltip(v),
                  onPressed: () => widget.onRemove(v),
                ),
              ),
            if (canCollapse)
              KChip(
                label: Text(
                  _expanded
                      ? widget.showLessLabel!
                      : widget.showMoreLabel!(widget.values.length - cap),
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(color: scheme.primary),
                ),
                onTap: () => setState(() => _expanded = !_expanded),
              ),
            for (final s in open)
              DashedOutline(
                color: scheme.outline,
                // The ring follows the chip's own corners.
                radius: KButtonMetrics.radius(FormFactor.of(context)).topLeft.x,
                child: KChip(
                  label: Text(
                    '+ ${widget.display(s)}',
                    style: mono.copyWith(color: scheme.primary),
                  ),
                  onTap: () => _add(s, fromField: false),
                ),
              ),
          ],
        ),
        const KGap(KSpace.x3),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                focusNode: _focus,
                // Field font (not mono) at bodyMedium so a long hint fits the
                // row beside the add button on a 411 dp phone.
                style: Theme.of(context).textTheme.bodyMedium,
                maxLines: 1,
                // Control characters never reach the list (the entry check
                // would strip them anyway).
                inputFormatters: [
                  FilteringTextInputFormatter.deny(RegExp(r'[\x00-\x1F\x7F]')),
                ],
                decoration: InputDecoration(
                  hintText: widget.inputHint,
                  hintStyle: Theme.of(context).textTheme.bodyMedium,
                  errorText: _error,
                  isDense: true,
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (v) => _add(v, fromField: true),
              ),
            ),
            const KGap(KSpace.x2),
            FilledButton.tonal(
              onPressed: () => _add(_controller.text, fromField: true),
              child: Text(widget.addLabel),
            ),
          ],
        ),
      ],
    );
  }
}
