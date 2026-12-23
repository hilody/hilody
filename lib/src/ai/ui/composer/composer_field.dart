import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/variables/variable_catalog.dart';
import '../../state/chat_view/composer_inputs.dart';
import 'composer_text_controller.dart';
import 'variable_list.dart';

/// The message field: painted `{{variables}}`, the `{{` list, and the keys.
///
/// The list floats above the whole message box, which [frame] builds around
/// the field.
///
/// Desktop: Enter sends, Shift+Enter starts a new line. Phone: Enter starts a
/// new line (the send button sends). While an input method composes text,
/// Enter and `{{` belong to it: nothing is sent and no list opens.
class ComposerField extends ConsumerStatefulWidget {
  const ComposerField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.editable,
    required this.onSubmit,
    required this.frame,
    this.missing = const {},
  });

  final ComposerTextController controller;
  final FocusNode focusNode;

  /// False while the chat's plugin is gone: the field only shows its hint.
  final bool editable;

  /// Enter on the desktop shell; the caller decides whether a send happens.
  final VoidCallback onSubmit;

  /// The message box around the field: what the list is anchored to.
  final Widget Function(Widget field) frame;

  /// Names of variables the last send could not fill.
  final Set<String> missing;

  @override
  ConsumerState<ComposerField> createState() => _ComposerFieldState();
}

class _ComposerFieldState extends ConsumerState<ComposerField> {
  static final _open = RegExp(r'\{\{([a-z_]*)$');

  /// What follows `{{` so far; null while no list is open.
  String? _query;

  /// The row the arrow keys moved to; null until they do.
  int? _selected;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
    widget.focusNode.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(ComposerField old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      old.focusNode.removeListener(_onFocus);
      widget.focusNode.addListener(_onFocus);
    }
    if (old.controller == widget.controller) return;
    old.controller.removeListener(_onChanged);
    widget.controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    widget.focusNode.removeListener(_onFocus);
    super.dispose();
  }

  // Another text field shares the default tap group, so a click into it is not
  // a tap outside the list.
  void _onFocus() {
    if (!widget.focusNode.hasFocus && _query != null) _close();
  }

  List<AiVariable> get _matches {
    final query = _query;
    if (query == null) return const [];
    return [
      for (final v in variableCatalog)
        // {{input}} is the prompts' blank, not something to insert by hand.
        if (v != AiVariable.input && v.name.startsWith(query)) v,
    ];
  }

  void _onChanged() {
    final value = widget.controller.value;
    String? query;
    // Losing the focus ends composing: that change must not open the list.
    if (widget.focusNode.hasFocus &&
        !isComposing(value) &&
        value.selection.isValid &&
        value.selection.isCollapsed) {
      final before = value.text.substring(0, value.selection.baseOffset);
      query = _open.firstMatch(before)?[1];
    }
    if (query == _query) return;
    setState(() {
      _query = query;
      _selected = null;
    });
  }

  /// Closes the list; the text stays.
  void _close() => setState(() => _query = null);

  void _choose(AiVariable variable) {
    final value = widget.controller.value;
    final cursor = value.selection.baseOffset;
    final match = _open.firstMatch(value.text.substring(0, cursor));
    if (match == null) return;
    // A `}}` already after the cursor is part of what is replaced.
    final end = value.text.startsWith('}}', cursor) ? cursor + 2 : cursor;
    final insert = '{{${variable.name}}}';
    widget.controller.value = TextEditingValue(
      text: value.text.replaceRange(match.start, end, insert),
      selection: TextSelection.collapsed(offset: match.start + insert.length),
    );
    widget.focusNode.requestFocus();
  }

  /// The tinted row: the first one on the desktop shell, none on the phone
  /// (rows are tapped there) until an arrow key is used.
  int? _highlighted(List<AiVariable> matches) {
    final selected =
        _selected ?? (FormFactor.of(context) == FormFactor.desktop ? 0 : null);
    return selected?.clamp(0, matches.length - 1);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (isComposing(widget.controller.value)) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final matches = _matches;
    if (matches.isNotEmpty) {
      final at = _highlighted(matches);
      if (key == LogicalKeyboardKey.arrowDown) {
        setState(() => _selected = at == null ? 0 : (at + 1) % matches.length);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        setState(
          () => _selected = at == null
              ? 0
              : (at - 1 + matches.length) % matches.length,
        );
        return KeyEventResult.handled;
      }
      // With no row tinted (phone) Enter stays a new line.
      if (key == LogicalKeyboardKey.tab ||
          at != null &&
              (key == LogicalKeyboardKey.enter ||
                  key == LogicalKeyboardKey.numpadEnter)) {
        _choose(matches[at ?? 0]);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.escape) {
        // The list's press: the chat around it must not close as well.
        if (KEscClaim.take(event)) _close();
        return KeyEventResult.handled;
      }
    }
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (enter &&
        FormFactor.of(context) == FormFactor.desktop &&
        !HardwareKeyboard.instance.isShiftPressed) {
      widget.onSubmit();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(composerSettingsProvider);
    widget.controller
      ..groupEnabled = settings.groupEnabled
      ..missing = widget.missing;
    final matches = _matches;
    final field = Focus(
      onKeyEvent: _onKey,
      child: Semantics(
        label: l10n.aiChatComposerLabel,
        child: TextField(
          controller: widget.controller,
          focusNode: widget.focusNode,
          readOnly: !widget.editable,
          minLines: 1,
          maxLines: 6,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          style: Theme.of(context).textTheme.bodyMedium,
          decoration: InputDecoration.collapsed(
            hintText: widget.editable
                ? l10n.aiChatComposerHint
                : l10n.aiChatComposerHintLocked,
          ),
        ),
      ),
    );
    return KSuggestionAnchor(
      list: matches.isEmpty
          ? null
          : VariableList(
              items: matches,
              selected: _highlighted(matches),
              onChoose: _choose,
            ),
      onDismiss: _close,
      child: widget.frame(field),
    );
  }
}
