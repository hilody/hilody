import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/conversation/parts.dart';
import '../../domain/skills/ai_skill.dart';
import '../../domain/variables/variable_catalog.dart';
import '../../state/ai_skill_providers.dart';
import '../../state/chat_attachments.dart';
import '../../state/chat_session.dart';
import '../../state/chat_view/composer_draft.dart';
import '../../state/chat_view/composer_inputs.dart';
import '../../state/chat_view/composer_skill.dart';
import '../ai_settings_link.dart';
import '../chat_host.dart';
import 'caret_handle.dart';
import 'composer_text_controller.dart';
import 'mention_list.dart';
import 'skill_slash.dart';
import 'variable_list.dart';
import 'whole_mention_delete.dart';

/// The message field: the painted `/skill`, mentions and `{{variables}}`, the
/// "@" and `{{` lists, the "/" list of skills and the keys.
///
/// The list floats above the whole message box, which [frame] builds around
/// the field.
///
/// Desktop: Enter sends, Shift+Enter starts a new line. Phone: Enter starts a
/// new line (the send button sends). While an input method composes text,
/// Enter and `{{` belong to it: nothing is sent and the `{{` list does not
/// open. While a "/word" opens the "/" list there is no other list.
///
/// On the phone shell a tap outside takes the focus away; a drag (scrolling
/// the messages) does not.
class ComposerField extends ConsumerStatefulWidget {
  const ComposerField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.editable,
    required this.onSubmit,
    required this.frame,
    this.missing = const {},
    this.warned = const {},
    this.skillsEnabled = false,
    required this.leftSkill,
  });

  final ComposerTextController controller;
  final FocusNode focusNode;

  /// False while the chat's plugin is gone: the field only shows its hint.
  final bool editable;

  /// Enter on a keyboard device; the caller decides whether a send happens.
  final VoidCallback onSubmit;

  /// The message box around the field: what the list is anchored to.
  final Widget Function(Widget field) frame;

  /// Names of variables the last send could not fill.
  final Set<String> missing;

  /// Mentions that cannot be sent.
  final Set<String> warned;

  /// False while a turn runs: the "/" and "@" lists stay away.
  final bool skillsEnabled;

  /// The skill the "/" being typed took off.
  final AiSkill? Function() leftSkill;

  @override
  ConsumerState<ComposerField> createState() => _ComposerFieldState();
}

class _ComposerFieldState extends ConsumerState<ComposerField> {
  static final _open = RegExp(r'\{\{([a-z_]*)$');

  /// Where a mention may start: the boundary `findMentions` asks for.
  static final _at = RegExp(r'''(?<=^|[\s(\[{"'“‘«])@([^\s@]*)$''');

  /// What follows `@` or `{{` so far; null while neither list is open.
  ({bool mention, String text})? _query;

  /// What follows the "/" at the start of the field, up to the caret; null
  /// with no list, and after it was closed.
  String? _slash;

  /// The row the arrow keys moved to; null until they do. A skill's row is
  /// kept by id: the list can change under it.
  int? _selected;
  String? _markedSkill;

  /// The pointer that went down outside the field while it had focus.
  int? _downPointer;
  Offset _downPosition = Offset.zero;

  // Unfocused on the lift, not the press: the list under the pointer must not
  // move before the tap on it lands.
  void _onTapOutside(PointerDownEvent event) {
    _downPointer = event.pointer;
    _downPosition = event.position;
  }

  void _onTapUpOutside(PointerUpEvent event) {
    final tapped =
        _downPointer == event.pointer &&
        (event.position - _downPosition).distance <= kTouchSlop;
    _downPointer = null;
    if (tapped) widget.focusNode.unfocus();
  }

  @override
  void initState() {
    super.initState();
    _bindNames();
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
    _bindNames();
    widget.controller.addListener(_onChanged);
  }

  void _bindNames() {
    widget.controller
      ..knownNames = (() => ref.read(chatAttachmentsProvider).names)
      ..skillToken = () => ref.read(composerSkillTokenProvider);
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
    if (!widget.focusNode.hasFocus && (_query != null || _slash != null)) {
      _close();
    }
  }

  /// The rows of the "@" or `{{` list: chips or variables.
  List<Object> get _matches {
    final query = _query;
    if (query == null) return const [];
    if (query.mention) {
      if (!_mentionsOpen) return const [];
      return mentionMatches(
        AppLocalizations.of(context),
        ref.read(chatAttachmentsProvider).suggestions,
        _nameOf,
        query.text,
      );
    }
    return [
      for (final v in variableCatalog)
        // {{input}} is the prompts' blank, not something to insert by hand.
        if (v != AiVariable.input && v.name.startsWith(query.text)) v,
    ];
  }

  bool get _mentionsOpen => widget.editable && widget.skillsEnabled;

  /// A bare "@" with nothing to offer: the list says how to get something.
  bool get _noOffers =>
      _mentionsOpen &&
      _query == (mention: true, text: '') &&
      ref.read(chatAttachmentsProvider).suggestions.isEmpty;

  String _nameOf(ChipPart chip) =>
      ref.read(chatAttachmentsProvider.notifier).nameFor(chip);

  void _onChanged() {
    final value = widget.controller.value;
    final slash = widget.focusNode.hasFocus ? slashQuery(value) : null;
    ({bool mention, String text})? query;
    if (widget.focusNode.hasFocus &&
        value.selection.isValid &&
        value.selection.isCollapsed) {
      final caret = value.selection.baseOffset;
      final before = value.text.substring(0, caret);
      // "@" opens while composing too, as "/" does: it only filters.
      final mention = _at.firstMatch(before)?[1];
      if (slash != null) {
        // The "/" list has the field.
      } else if (mention != null &&
          !widget.controller
              .tokensIn(value.text)
              .any((t) => t.start < caret && caret <= t.end)) {
        query = (mention: true, text: mention);
      } else if (!isComposing(value)) {
        // Losing the focus ends composing: that change must not open the list.
        final variable = _open.firstMatch(before)?[1];
        if (variable != null) query = (mention: false, text: variable);
      }
    }
    if (query == _query && slash == _slash) return;
    setState(() {
      _query = query;
      _slash = slash;
      _selected = null;
      _markedSkill = null;
    });
  }

  /// Closes the list; the text stays.
  void _close() => setState(() {
    _query = null;
    _slash = null;
  });

  /// The "/" list's skills; null while it is not shown.
  List<AiSkill>? _skills(List<AiSkill>? all) {
    final query = _slash;
    if (query == null ||
        all == null ||
        !widget.editable ||
        !widget.skillsEnabled ||
        ref.read(chatSessionProvider).conversationId == null ||
        _inSkillName) {
      return null;
    }
    return slashMatches(all, query);
  }

  /// The caret is inside or right behind the chosen skill's "/name", which
  /// asks for no list: Enter there sends.
  bool get _inSkillName {
    final value = widget.controller.value;
    return value.selection.baseOffset <=
        skillHeadLength(value.text, ref.read(composerSkillTokenProvider));
  }

  /// The rows of [skills] that can be chosen.
  List<int> _usable(List<AiSkill> skills) {
    final broken = ref.read(brokenSkillIdsProvider);
    return [
      for (final (i, s) in skills.indexed)
        if (!broken.contains(s.id)) i,
    ];
  }

  /// Whether Enter sends and a row is tinted: any computer, and a wide window.
  bool get _keyboardDevice =>
      FormFactor.of(context) == FormFactor.desktop ||
      switch (defaultTargetPlatform) {
        TargetPlatform.android || TargetPlatform.iOS => false,
        _ => true,
      };

  /// The row Enter would use: the one the arrow keys marked, or the first
  /// usable one once that is gone. Unmarked, the first on a keyboard device
  /// and none on the phone.
  int? _highlightedSkill(List<AiSkill> skills) {
    final usable = _usable(skills);
    if (usable.isEmpty) return null;
    final marked = _markedSkill;
    if (marked != null) {
      return usable.firstWhere(
        (i) => skills[i].id == marked,
        orElse: () => usable.first,
      );
    }
    return _keyboardDevice ? usable.first : null;
  }

  /// [query] is what the list was showing: the caret may have left since.
  void _chooseSkill(AiSkill skill, String query) {
    final id = ref.read(chatSessionProvider).conversationId;
    if (id == null) return;
    // Only the "/word" goes, and the "/name" of another skill it was typed in
    // front of; a draft written after them stays.
    var rest = TextEditingValue(
      text: widget.controller.text,
      selection: const TextSelection.collapsed(offset: 0),
    );
    if (rest.text.startsWith('/$query')) {
      final cut = query.length + 1;
      rest = rest.copyWith(
        text: rest.text.substring(
          rest.text.startsWith(' ', cut) ? cut + 1 : cut,
        ),
      );
    }
    final old = skillAtStart(
      rest.text,
      ref.read(chatSkillsProvider).value ?? const [],
      broken: ref.read(brokenSkillIdsProvider),
      prefer: widget.leftSkill(),
    );
    widget.controller.value = restOf(rest, skillToken(old));
    ref
        .read(composerSkillOverridesProvider.notifier)
        .choose(id, SkillChoice.skill(skill.id));
    ref.read(composerDraftProvider.notifier).seatSkill(skillToken(skill));
    widget.focusNode.requestFocus();
  }

  /// Leaves the "/" list for the settings page at [location].
  void _openSkills(String location) {
    _close();
    ref.read(chatHostProvider).openSettings(location);
  }

  /// The keys of the open "/" list; null leaves the key to the field.
  KeyEventResult? _onSkillKey(KeyEvent event, List<AiSkill> skills) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (KEscClaim.take(event)) _close();
      return KeyEventResult.handled;
    }
    final at = _highlightedSkill(skills);
    final usable = _usable(skills);
    final down = key == LogicalKeyboardKey.arrowDown;
    if (usable.isNotEmpty && (down || key == LogicalKeyboardKey.arrowUp)) {
      final from = at == null ? -1 : usable.indexOf(at);
      final to = from < 0
          ? 0
          : (from + (down ? 1 : -1) + usable.length) % usable.length;
      setState(() => _markedSkill = skills[usable[to]].id);
      return KeyEventResult.handled;
    }
    // The phone chooses by tap: its Enter stays a new line.
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (_keyboardDevice &&
        (enter || key == LogicalKeyboardKey.tab) &&
        at != null) {
      _chooseSkill(skills[at], _slash!);
      return KeyEventResult.handled;
    }
    // While the list has rows Enter never sends, also when none can be chosen.
    if (_keyboardDevice &&
        enter &&
        skills.isNotEmpty &&
        !HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.handled;
    }
    return null;
  }

  void _choose(Object item) => switch (item) {
    ChipPart() => _chooseMention(item),
    AiVariable() => _chooseVariable(item),
    _ => throw StateError('not a row of this field'),
  };

  void _chooseMention(ChipPart chip) {
    final value = widget.controller.value;
    final cursor = value.selection.baseOffset;
    final match = _at.firstMatch(value.text.substring(0, cursor));
    if (match == null) return;
    final name = ref.read(chatAttachmentsProvider.notifier).attach(chip);
    widget.controller.value = writeMention(
      value.text,
      match.start,
      cursor,
      name,
    );
    widget.focusNode.requestFocus();
  }

  void _chooseVariable(AiVariable variable) {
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

  /// The tinted row: the first one on a keyboard device, none on the phone
  /// (rows are tapped there) until an arrow key is used.
  int? _highlighted(List<Object> matches) {
    if (matches.isEmpty) return null;
    final selected = _selected ?? (_keyboardDevice ? 0 : null);
    return selected?.clamp(0, matches.length - 1);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (isComposing(widget.controller.value)) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final skills = _skills(ref.read(chatSkillsProvider).value);
    if (skills != null) {
      final handled = _onSkillKey(event, skills);
      if (handled != null) return handled;
    }
    final matches = _matches;
    if (_noOffers && key == LogicalKeyboardKey.escape) {
      if (KEscClaim.take(event)) _close();
      return KeyEventResult.handled;
    }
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
    if (enter && _keyboardDevice && !HardwareKeyboard.instance.isShiftPressed) {
      // A key held since it chose a row must not send.
      if (event is KeyDownEvent) widget.onSubmit();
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
      ..missing = widget.missing
      ..warned = widget.warned;
    // The offers and the names in the "@" list follow both.
    ref
      ..watch(chatAttachmentsProvider)
      // The "/name" the field paints.
      ..watch(composerSkillTokenProvider);
    final matches = _matches;
    // Watched with no "/" typed too, so the list is there on its first key.
    final skills = _skills(ref.watch(chatSkillsProvider).value);
    final broken = ref.watch(brokenSkillIdsProvider);
    final lines = ref.watch(skillLinesProvider);
    final slash = skills == null ? null : _slash;
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    widget.controller.slashEnd = slash == null ? 0 : slash.length + 1;
    final field = Focus(
      onKeyEvent: _onKey,
      child: Semantics(
        label: l10n.aiChatComposerLabel,
        // reuse-ok: raw-text-field: the composer: one to six lines, no box of its own
        child: TextField(
          controller: widget.controller,
          focusNode: widget.focusNode,
          selectionControls: composerSelectionControls,
          onTapOutside: mobile ? _onTapOutside : null,
          onTapUpOutside: mobile ? _onTapUpOutside : null,
          readOnly: !widget.editable,
          inputFormatters: [WholeMentionDelete(widget.controller.tokensIn)],
          minLines: 1,
          maxLines: 6,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          style: Theme.of(context).textTheme.bodyMedium,
          decoration: InputDecoration.collapsed(
            hintText: widget.editable
                ? l10n.aiChatComposerHint
                : l10n.aiChatComposerHintLocked,
          ).copyWith(hintMaxLines: 1, focusedBorder: InputBorder.none),
        ),
      ),
    );
    return KSuggestionAnchor(
      list: skills != null
          ? SkillSlashList(
              query: slash!,
              items: skills,
              broken: broken,
              lines: lines,
              selected: _highlightedSkill(skills),
              onChoose: (skill) => _chooseSkill(skill, slash),
              onStore: () => _openSkills(aiSettingsSkillStoreLocation),
              onManage: () => _openSkills(aiSettingsSkillsLocation),
            )
          : matches.isEmpty && !_noOffers
          ? null
          : _query!.mention
          ? MentionList(
              query: _query!.text,
              items: matches.cast(),
              nameOf: _nameOf,
              selected: _highlighted(matches),
              onChoose: _choose,
            )
          : VariableList(
              items: matches.cast(),
              selected: _highlighted(matches),
              onChoose: _choose,
            ),
      onDismiss: _close,
      child: widget.frame(field),
    );
  }
}
