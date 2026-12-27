import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show SemanticsValidationResult;

import 'package:flutter/services.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/tags/tag_editor.dart';

/// The words and names of one field's suggestions.
typedef TagSuggestions = ({
  Future<List<NameCount>> Function() names,

  /// The text before the part being typed, and that part.
  (String, String) Function(String text) split,
  Iterable<String> Function(String prefix) taken,
  String inLibrary,
  String top,
  IconData icon,
  String Function(NameCount name) detail,
});

/// An open suggestion list, for the shell that docks it above the keyboard.
typedef DockedSuggestions = ({Object owner, Widget panel});

/// One text field of the edit screen: filled, with "(changed)" after its
/// label, the ↶ button at its end, the line under it and, for name fields,
/// suggestions while typing (under the field on desktop, docked above the
/// keyboard on mobile).
class TagField extends StatefulWidget {
  const TagField({
    super.key,
    required this.controller,
    required this.label,
    required this.onChanged,
    this.changedMark,
    this.hint,
    this.support,
    this.error,
    this.undoLabel,
    this.undoIcon,
    this.onUndo,
    this.enabled = true,
    this.lines = 1,
    this.numeric = false,
    this.autofocus = false,
    this.suggestions,
    this.dock,
    required this.desktop,
  });

  final bool desktop;
  final TextEditingController controller;
  final String label;

  /// Shown after the label once changed.
  final String? changedMark;

  /// "Several values".
  final String? hint;
  final String? support;
  final String? error;
  final String? undoLabel;
  final IconData? undoIcon;
  final VoidCallback? onUndo;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final int lines;
  final bool numeric;
  final bool autofocus;
  final TagSuggestions? suggestions;

  /// Where a mobile list goes; null draws it under the field.
  final ValueNotifier<DockedSuggestions?>? dock;

  @override
  State<TagField> createState() => _TagFieldState();
}

class _TagFieldState extends State<TagField> {
  final _focus = FocusNode();
  final _link = LayerLink();
  final _overlay = OverlayPortalController();
  Timer? _timer;
  Future<List<NameCount>>? _names;
  List<NameMatch> _matches = const [];

  /// The text the list was made for: once it differs, no row can be picked.
  String _listed = '';
  final _scroll = ScrollController();
  final _highlighted = GlobalKey();
  bool _top = false;
  int _highlight = -1;

  bool get _desktop => widget.dock == null;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!_focus.hasFocus) {
      _close();
      _trim();
      return;
    }
    if (widget.suggestions == null) return;
    // Only an empty field or a place right after a separator offers names
    // before anything is typed.
    final (_, part) = widget.suggestions!.split(widget.controller.text);
    if (part.isEmpty) unawaited(_show());
  }

  /// Blanks at both ends go when the field is left, never while typing.
  void _trim() {
    final text = widget.controller.text.trim();
    if (text == widget.controller.text) return;
    widget.controller.text = text;
    widget.onChanged(text);
  }

  void _typed(String text) {
    widget.onChanged(text);
    if (widget.suggestions == null) return;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 150), _show);
  }

  /// Reads the field again when the names arrive: a late answer never
  /// replaces newer text.
  Future<void> _show() async {
    final source = widget.suggestions!;
    final List<NameCount> names;
    try {
      names = await (_names ??= source.names());
    } on Object {
      _names = null;
      return;
    }
    if (!mounted || !_focus.hasFocus) return;
    final text = widget.controller.text;
    final (prefix, part) = source.split(text);
    final matches = suggestNames(
      names,
      part.trim(),
      taken: source.taken(prefix),
      limit: _desktop ? 6 : 5,
    );
    setState(() {
      _listed = text;
      _matches = matches;
      _top = part.trim().isEmpty;
      // Nothing typed, nothing selected: Enter must not fill a name in.
      _highlight = _desktop && !_top && matches.isNotEmpty ? 0 : -1;
    });
    // A new list starts at its first row.
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _publish();
  }

  void _publish() {
    if (_desktop) {
      _matches.isEmpty ? _overlay.hide() : _overlay.show();
      return;
    }
    final dock = widget.dock!;
    if (_matches.isEmpty) {
      if (dock.value?.owner == this) dock.value = null;
      return;
    }
    dock.value = (owner: this, panel: _panel(context));
    // The list takes room: keep the field above it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focus.hasFocus) {
        unawaited(Scrollable.ensureVisible(context, alignment: 0.1));
      }
    });
  }

  void _close() {
    _timer?.cancel();
    if (!mounted || _matches.isEmpty) return;
    setState(() => _matches = const []);
    _publish();
  }

  bool get _stale => widget.controller.text != _listed;

  void _pick(NameCount name) {
    if (_stale) return;
    final (prefix, _) = widget.suggestions!.split(widget.controller.text);
    final text = '$prefix${name.name}';
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    widget.onChanged(text);
    _close();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (_matches.isEmpty || event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final count = _matches.length;
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    final composing = widget.controller.value.composing;
    if (composing.isValid &&
        !composing.isCollapsed &&
        (enter || key == LogicalKeyboardKey.escape)) {
      // The input method's: it commits or drops the text being composed.
      return KeyEventResult.skipRemainingHandlers;
    }
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final step = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
      final before = _highlight;
      setState(
        () => _highlight = _highlight < 0
            ? (step > 0 ? 0 : count - 1)
            : (_highlight + step) % count,
      );
      _reveal(down: _highlight > before);
    } else if (enter && _highlight >= 0) {
      _pick(_matches[_highlight].name);
    } else if (key == LogicalKeyboardKey.escape) {
      // The list only, not the dialog.
      _close();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Scrolls the list alone, never the form behind it.
  void _reveal({required bool down}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _highlighted.currentContext?.findRenderObject();
      if (row == null || !_scroll.hasClients) return;
      unawaited(
        _scroll.position.ensureVisible(
          row,
          alignmentPolicy: down
              ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
              : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ),
      );
    });
  }

  /// Under the field, or above it when there is more room there.
  Widget _floating(BuildContext context) {
    // Laid out by now.
    final box = this.context.findRenderObject()! as RenderBox;
    final window =
        Overlay.of(this.context, rootOverlay: true).context.findRenderObject()!
            as RenderBox;
    final top = box.localToGlobal(Offset.zero, ancestor: window).dy;
    final below = window.size.height - top - box.size.height - KSpace.x2;
    final above = top - KSpace.x2;
    final up = below < _maxList && above > below;
    return Align(
      alignment: Alignment.topLeft,
      child: CompositedTransformFollower(
        link: _link,
        targetAnchor: up ? Alignment.topLeft : Alignment.bottomLeft,
        followerAnchor: up ? Alignment.bottomLeft : Alignment.topLeft,
        showWhenUnlinked: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: box.size.width,
            minWidth: box.size.width,
            maxHeight: math.max(0, up ? above : below),
          ),
          child: _panel(context),
        ),
      ),
    );
  }

  static const _maxList = 232.0;

  Widget _panel(BuildContext context) {
    final source = widget.suggestions!;
    final theme = Theme.of(context);
    final title = _top ? source.top : source.inLibrary;
    return TextFieldTapRegion(
      child: Semantics(
        container: true,
        label: title,
        child: Material(
          color: _desktop
              ? theme.colorScheme.surfaceContainerHigh
              : theme.colorScheme.surfaceContainer,
          elevation: 3,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: _desktop
                ? KRadius.md
                : const BorderRadius.vertical(top: Radius.circular(16)),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: _maxList),
            child: ListView(
              controller: _scroll,
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: KSpace.x2),
              children: [
                if (!_desktop)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
                    child: Text(title, style: theme.textTheme.labelSmall),
                  ),
                for (final (i, m) in _matches.indexed)
                  _row(context, source, i, m),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, TagSuggestions source, int i, NameMatch m) {
    final theme = Theme.of(context);
    final name = m.name.name;
    return Semantics(
      key: i == _highlight ? _highlighted : null,
      button: true,
      selected: i == _highlight,
      child: InkWell(
        canRequestFocus: false,
        onTap: () => _pick(m.name),
        child: ColoredBox(
          color: i == _highlight
              ? theme.colorScheme.secondaryContainer
              : Colors.transparent,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: _desktop ? 40 : 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: KSpace.x4,
                vertical: KSpace.x1,
              ),
              child: Row(
                spacing: KSpace.x3,
                children: [
                  Icon(source.icon, size: KIconSize.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: name.substring(0, m.start)),
                              TextSpan(
                                text: name.substring(m.start, m.end),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              TextSpan(text: name.substring(m.end)),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          source.detail(m.name),
                          style: theme.textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = widget.error;
    final mark = widget.changedMark;
    // reuse-ok: raw-text-field: a labelled field with suggestions
    final field = TextField(
      controller: widget.controller,
      focusNode: _focus,
      autofocus: widget.autofocus,
      enabled: widget.enabled,
      minLines: widget.lines,
      maxLines: widget.lines == 1 ? 1 : 8,
      keyboardType: widget.numeric
          ? TextInputType.number
          : (widget.lines > 1 ? TextInputType.multiline : TextInputType.text),
      onChanged: _typed,
      // A tap on a suggestion keeps the focus.
      onTapOutside: _matches.isEmpty ? null : (_) => _close(),
      decoration: tagFieldDecoration(
        context,
        desktop: widget.desktop,
        label: tagFieldLabel(widget.label, mark),
        hint: widget.hint,
        helper: widget.support,
        error: error,
        suffix: widget.undoIcon == null
            ? null
            : KIconButton(
                icon: widget.undoIcon!,
                tooltip: widget.undoLabel!,
                onPressed: widget.enabled
                    ? () {
                        _close();
                        widget.onUndo?.call();
                      }
                    : null,
              ),
      ),
      style: theme.textTheme.bodyLarge,
    );
    // The line under the field says the error; this says which field it is on.
    // Always wrapped: a change of shape would drop the keyboard connection.
    final marked = Semantics(
      validationResult: error == null
          ? SemanticsValidationResult.none
          : SemanticsValidationResult.invalid,
      child: field,
    );
    if (widget.suggestions == null) return marked;
    final suggesting = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: _desktop
          ? CompositedTransformTarget(
              link: _link,
              child: OverlayPortal(
                controller: _overlay,
                overlayChildBuilder: _floating,
                child: marked,
              ),
            )
          : marked,
    );
    // The list lies over the form: the floating player makes way for it.
    return KFloatingCover(active: _matches.isNotEmpty, child: suggesting);
  }
}

/// A field's label, with "(changed)" in italics after it.
Widget tagFieldLabel(String label, String? mark) => Text.rich(
  TextSpan(
    text: label,
    children: [
      if (mark != null)
        TextSpan(
          text: ' $mark',
          style: const TextStyle(fontStyle: FontStyle.italic),
        ),
    ],
  ),
  // One line, cut like the mockup's: a second one would cover the value.
  maxLines: 1,
  overflow: TextOverflow.ellipsis,
);

/// A rounded ring that is not an outline border to the decorator: the label
/// floats inside the field, as in the mockup, not across its top edge.
class _FieldBorder extends OutlineInputBorder {
  const _FieldBorder({super.borderSide = BorderSide.none})
    : super(borderRadius: KRadius.md);

  @override
  bool get isOutline => false;

  @override
  _FieldBorder copyWith({
    BorderSide? borderSide,
    BorderRadius? borderRadius,
    double? gapPadding,
  }) => _FieldBorder(borderSide: borderSide ?? this.borderSide);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is _FieldBorder
      ? _FieldBorder(borderSide: BorderSide.lerp(a.borderSide, borderSide, t))
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is _FieldBorder
      ? _FieldBorder(borderSide: BorderSide.lerp(borderSide, b.borderSide, t))
      : super.lerpTo(b, t);

  // No gap for the label.
  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0,
    double gapPercentage = 0,
    TextDirection? textDirection,
  }) => super.paint(canvas, rect, textDirection: textDirection);
}

/// The filled look every field of the screen shares.
InputDecoration tagFieldDecoration(
  BuildContext context, {
  required bool desktop,
  required Widget label,
  String? hint,
  String? helper,
  String? error,
  Widget? suffix,
}) {
  final scheme = Theme.of(context).colorScheme;
  _FieldBorder ring(Color color) =>
      _FieldBorder(borderSide: BorderSide(color: color, width: 2));
  return InputDecoration(
    label: label,
    hintText: hint,
    hintStyle: const TextStyle(fontStyle: FontStyle.italic),
    // The hint shows without focus only while the label floats.
    floatingLabelBehavior: hint == null ? null : FloatingLabelBehavior.always,
    helperText: helper,
    helperMaxLines: 5,
    error: error == null
        ? null
        : Semantics(
            liveRegion: true,
            child: Row(
              spacing: KSpace.x1,
              children: [
                Icon(KIcons.errorCircle, size: 16, color: scheme.error),
                Expanded(
                  child: Text(error, style: TextStyle(color: scheme.error)),
                ),
              ],
            ),
          ),
    suffixIcon: suffix,
    // A dialog is surfaceContainerHigh: the theme's fill would not show.
    fillColor: desktop ? scheme.surfaceContainerHighest : null,
    border: const _FieldBorder(),
    enabledBorder: const _FieldBorder(),
    disabledBorder: const _FieldBorder(),
    contentPadding: const EdgeInsets.fromLTRB(
      KSpace.x4,
      KSpace.x2,
      KSpace.x3,
      KSpace.x2,
    ),
    focusedBorder: ring(scheme.primary),
    errorBorder: ring(scheme.error),
    focusedErrorBorder: ring(scheme.error),
  );
}
