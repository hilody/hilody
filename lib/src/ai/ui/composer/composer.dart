import 'dart:async';

import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/state/store_ops.dart';
import '../../domain/conversation/parts.dart';
import '../../domain/skills/ai_skill.dart';
import '../../domain/variables/mention.dart';
import '../../domain/variables/fill_issue.dart';
import '../../state/ai_skill_providers.dart';
import '../../state/chat_attachments.dart';
import '../../state/chat_session.dart';
import '../../state/chat_view/composer_draft.dart';
import '../../state/chat_view/composer_fold.dart';
import '../../state/chat_view/composer_inputs.dart';
import '../../state/chat_view/composer_send.dart';
import '../../state/chat_view/composer_skill.dart';
import '../../state/chat_view/composer_view.dart';
import '../../state/chat_view/prompt_apply.dart';
import '../composer_draft_binding.dart';
import 'chat_notice_card.dart';
import 'composer_buttons.dart';
import 'composer_field.dart';
import 'composer_text_controller.dart';
import 'fold_size.dart';
import 'model_picker.dart';
import 'prompt_chips.dart';
import 'send_button.dart';
import 'skill_slash.dart';

final _log = Logger('ai.composer');

/// The message box under the conversation: the field and the button row. The
/// chosen skill is the "/name" the field starts with: choosing one writes it,
/// and editing it chooses. With [showPromptChips] (the chat has messages) the saved
/// prompts scroll above it as small chips, unless the notice card is up.
///
/// On the phone shell an idle, empty box folds to one line: the field and
/// Send / Stop (see [composerFolded]).
///
/// Offered less height than the open box needs for one line of text, it takes
/// that one-line form on both shells, with the field and Send / Stop live; the
/// prompt chips step aside.
///
/// Which controls work follows the turn state (the lock table in
/// `composerViewProvider`); the field is always editable unless the chat's
/// plugin is gone.
class Composer extends StatelessWidget {
  const Composer({super.key, this.showPromptChips = false, this.noticeScroll});

  final bool showPromptChips;

  /// The notice card's scroll position, which says whether the card got the
  /// room it needs.
  final ScrollController? noticeScroll;

  @override
  Widget build(BuildContext context) {
    // Decided by the height offered alone, never by the box's own height, or
    // the form and the height would chase each other.
    return KAreaBuilder(
      builder: (context, offered) {
        final style = Theme.of(context).textTheme.bodyMedium!;
        final line =
            MediaQuery.textScalerOf(context).scale(style.fontSize!) *
            (style.height ?? 1);
        // Outer and inner padding, one line of text, the gap, the button row.
        final open =
            (KSpace.x1 + KSpace.x3) +
            (KSpace.x3 + KSpace.x1) +
            line +
            KSpace.x1 +
            kMinInteractiveDimension;
        final cramped = offered.height < open;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            KSpace.x3,
            KSpace.x1,
            KSpace.x3,
            cramped ? KSpace.x1 : KSpace.x3,
          ),
          child: ComposerDraftBinding(
            builder: (context, controller, focus) => _ComposerBox(
              controller: controller,
              focusNode: focus,
              cramped: cramped,
              noticeScroll: noticeScroll,
              // With the prompt chips' row and its gap on top.
              showPromptChips:
                  showPromptChips &&
                  offered.height >= open + kMinInteractiveDimension + KSpace.x2,
            ),
          ),
        );
      },
    );
  }
}

class _ComposerBox extends ConsumerStatefulWidget {
  const _ComposerBox({
    required this.controller,
    required this.focusNode,
    required this.showPromptChips,
    required this.cramped,
    required this.noticeScroll,
  });

  final ComposerTextController controller;
  final FocusNode focusNode;
  final bool showPromptChips;

  /// Too low for the open box: the one-line form, still live.
  final bool cramped;

  final ScrollController? noticeScroll;

  @override
  ConsumerState<_ComposerBox> createState() => _ComposerBoxState();
}

class _ComposerBoxState extends ConsumerState<_ComposerBox>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// Read in [initState]: a lazy read would already see the first change.
  late String _text;

  /// [_text] without the skill's "/name", which the app writes too.
  late String _words;

  /// Where the model picker asked for from outside the panel hangs.
  final _boxKey = GlobalKey();

  /// The change of form; at rest (1) heights change at once.
  late final AnimationController _fold = AnimationController(
    vsync: this,
    duration: KMotion.press,
    value: 1,
  );
  bool? _wasFolded;

  /// The focus is in the box: the field or, by keyboard, one of its buttons.
  bool _hasFocus = false;

  /// A sheet or picker opened from the box is up: it took the focus, and the
  /// box must not fold behind it.
  bool _panelOpen = false;

  /// The keyboard's height at the last metrics change.
  double _keyboard = 0;

  @override
  void initState() {
    super.initState();
    _text = widget.controller.text;
    _words = _wordsNow();
    widget.controller.addListener(_onChanged);
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(modelPickerRequestProvider, (_, pending) {
      if (pending) _takeModelRequest();
    }, fireImmediately: true);
    // The notice card sits outside the box and asks for a send.
    ref.listenManual(composerSendRequestProvider, (_, pending) {
      if (pending == null) return;
      final short = ref.read(composerSendRequestProvider.notifier).take();
      if (short != null) unawaited(_send(shortVersion: short));
    });
    // Later, not here: this may run while the tree is built, where the draft
    // cannot be written.
    ref.listenManual(
      composerSkillProvider,
      (_, _) => scheduleMicrotask(_seatSkill),
      fireImmediately: true,
    );
  }

  /// The chosen skill leads the field. While it is loading or cannot be read
  /// the text stays as it is.
  void _seatSkill() {
    if (!mounted) return;
    if (ref.read(composerSkillProvider) case AsyncData(:final value)) {
      ref.read(composerDraftProvider.notifier).seatSkill(skillToken(value));
    }
  }

  /// The skill a "/" typed in front of its name took off: the same one comes
  /// back with the name, also when a longer name begins like it.
  AiSkill? _left;

  AiSkill? _leftSkill() => (ref.read(chatSkillsProvider).value ?? const [])
      .where((s) => s.id == _left?.id)
      .firstOrNull;

  /// An edit of the leading "/name" chooses for the open chat.
  void _followText(String text) {
    final shown = ref.read(composerSkillProvider);
    if (shown is! AsyncData<AiSkill?>) return;
    // The field has not caught up yet: what it starts with may still be the
    // skill of the chat before.
    if (ref.read(composerSkillTokenProvider) != skillToken(shown.value)) return;
    final id = ref.read(chatSessionProvider).conversationId;
    if (id == null) return;
    final typed = skillAtStart(
      text,
      ref.read(chatSkillsProvider).value ?? const [],
      broken: ref.read(brokenSkillIdsProvider),
      prefer: shown.value ?? _leftSkill(),
    );
    _left = typed == null ? shown.value ?? _left : null;
    if (!text.contains(skillToken(_left) ?? '')) _left = null;
    if (typed?.id == shown.value?.id) return;
    ref
        .read(composerSkillOverridesProvider.notifier)
        .choose(
          id,
          typed == null ? SkillChoice.none : SkillChoice.skill(typed.id),
        );
    ref.read(composerDraftProvider.notifier).seatSkill(skillToken(typed));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keyboard = View.of(context).viewInsets.bottom;
  }

  /// Android's Back closes the keyboard and leaves the focus: take it too,
  /// so an empty box folds. Read from the view: `Scaffold` has already taken
  /// the inset out of this `MediaQuery`.
  @override
  void didChangeMetrics() {
    final keyboard = View.of(context).viewInsets.bottom;
    final closed = _keyboard > 0 && keyboard == 0;
    _keyboard = keyboard;
    if (closed) _leaveField();
  }

  /// The phone shell's "done with the box": the desktop keeps its focus, and
  /// so does a field with text (typed on while the message was being sent).
  void _leaveField() {
    if (mounted &&
        FormFactor.of(context) == FormFactor.mobile &&
        ref.read(composerBlankProvider)) {
      widget.focusNode.unfocus();
    }
  }

  /// Keeps the box whole while [open] shows a sheet or picker.
  Future<void> _holdOpen(Future<void> Function() open) async {
    setState(() => _panelOpen = true);
    try {
      await open();
    } finally {
      if (mounted) setState(() => _panelOpen = false);
    }
  }

  /// Opens the model picker for a request ("Đổi model" on an error card),
  /// after the frame so the box is laid out. A locked chat drops it.
  void _takeModelRequest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(modelPickerRequestProvider.notifier).consume()) return;
      if (!ref.read(composerViewProvider).modelPickerEnabled) return;
      unawaited(
        _holdOpen(() => showModelPicker(context, ref, anchor: _boxKey)),
      );
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    _fold.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  String _wordsNow() => restOf(
    widget.controller.value,
    ref.read(composerSkillTokenProvider),
  ).text;

  /// A refused send's note describes the words it refused: editing them ends
  /// it.
  void _onChanged() {
    final text = widget.controller.text;
    if (text == _text) return;
    final before = _text;
    _text = text;
    final words = _wordsNow();
    if (words != _words) {
      ref.read(composerSendNoticeProvider.notifier).clear();
    }
    _words = words;
    _followSelected(before, text);
    _followText(text);
  }

  /// An undo or a paste brings the whole `@selected` back and keeps its songs;
  /// typing it out adds to an "@" that was there.
  void _followSelected(String before, String text) {
    final at = findMentions(text, const [selectedMention]).firstOrNull;
    if (at != null &&
        at.start < before.length &&
        before[at.start] == '@' &&
        // Not a letter deleted behind it, nor put back before another "@".
        before.length < text.length &&
        !text.endsWith(before.substring(at.start)) &&
        findMentions(before, const [selectedMention]).isEmpty) {
      ref.read(chatAttachmentsProvider.notifier).renewSelected();
    }
  }

  Future<void> _send({bool shortVersion = false}) async {
    if (!ref.read(composerViewProvider).canSend) return;
    final text = _wordsNow();
    if (text.trim().isEmpty) return;
    // Of the very string that is sent: each name is looked up in it again.
    final mentions = ref.read(chatAttachmentsProvider).mentionsIn(text);
    // Taken before the await: the chat may leave the screen meanwhile (a panel
    // swap), and what was sent must leave the draft all the same.
    final draft = ref.read(composerDraftProvider.notifier);
    final notice = ref.read(composerSendNoticeProvider.notifier);
    final SendResult result;
    try {
      result = await sendFromComposer(
        session: ref.read(chatSessionProvider.notifier),
        notice: notice,
        text: text,
        mentions: mentions,
        shortVersion: shortVersion,
      );
    } on Object catch (e, s) {
      _log.warning('send failed: ${e.runtimeType}', e, s);
      // The full text can hold chat text or request details: never printed
      // in release (only the type is), kept for debug logs.
      _log.fine('send failed, detail: $e', e, s);
      notice.set(const NoticeSendFailed());
      _makeRoomForNotice();
      return;
    }
    // Clear only what was sent: typing meanwhile stays.
    if (result is SendSent) {
      draft.clearIfSent(text);
      _leaveField();
    }
    // A blank of a prompt that was left in: point at it.
    if (mounted &&
        result is SendMissingData &&
        result.issues.any(
          (i) => i is VariableIssue && i.issue is FillLeftoverInput,
        )) {
      final selected = selectInputBlank(widget.controller.value);
      if (selected != null) {
        widget.controller.value = selected;
        widget.focusNode.requestFocus();
        return;
      }
    }
    // A busy send left no new note: the keyboard stays.
    if (result is! SendBusy) _makeRoomForNotice();
  }

  /// Close the keyboard when it leaves the notice card less than it needs, or
  /// a refused send would look like nothing happened. Read after the frame
  /// that lays the card out: a card cut short has something left to scroll.
  void _makeRoomForNotice() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        final card = widget.noticeScroll;
        if (mounted &&
            _keyboard > 0 &&
            card != null &&
            card.hasClients &&
            card.position.maxScrollExtent > precisionErrorTolerance) {
          widget.focusNode.unfocus();
        }
      })
      ..ensureVisualUpdate();
  }

  void _stop() {
    unawaited(
      ref.read(chatSessionProvider.notifier).stop().catchError((
        Object e,
        StackTrace s,
      ) {
        _log.warning('stop failed: ${e.runtimeType}', e, s);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final view = ref.watch(composerViewProvider);
    final notice = view.notice;
    final blank = ref.watch(composerBlankProvider);
    final canSend = view.canSend && !blank;
    final folded = composerFolded(
      mobile: FormFactor.of(context) == FormFactor.mobile,
      focused: _hasFocus,
      blank: blank,
      panelOpen: _panelOpen,
    );
    if (_wasFolded != null &&
        _wasFolded != folded &&
        !widget.cramped &&
        !MediaQuery.disableAnimationsOf(context)) {
      _fold.forward(from: 0);
    }
    _wasFolded = folded;
    final oneLine = folded || widget.cramped;
    // Kept while folded, or the options button would open without its icon.
    if (view.plugin case final plugin?) {
      ref.watch(pluginIconProvider(plugin.installId));
    }
    // The field must keep its place in the tree between the two forms, or it
    // loses the focus and the keyboard: hence the keys around what comes and
    // goes.
    // A tap anywhere in the box, its buttons too, is not one outside the field.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: (value) => setState(() => _hasFocus = value),
      child: TextFieldTapRegion(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The notice card takes their place.
            if (widget.showPromptChips && notice == null)
              FoldSize(
                folded: oneLine,
                animation: _fold,
                child: oneLine
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(bottom: KSpace.x2),
                        child: PromptChips(large: false, onSent: _leaveField),
                      ),
              ),
            Flexible(
              key: const ValueKey('composer box'),
              child: ComposerField(
                controller: widget.controller,
                focusNode: widget.focusNode,
                editable: view.fieldEditable,
                missing: missingVariableNames(notice),
                warned: _warned(view),
                skillsEnabled: view.skillPickerEnabled,
                leftSkill: _leftSkill,
                onSubmit: _send,
                // The whole line of the folded box opens it, not only the text.
                frame: (field) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: oneLine ? widget.focusNode.requestFocus : null,
                  child: DecoratedBox(
                    key: _boxKey,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      // The app's button corner, folded and open alike.
                      borderRadius: KRadius.sm,
                    ),
                    child: FoldSize(
                      folded: oneLine,
                      animation: _fold,
                      child: Padding(
                        padding: oneLine
                            ? EdgeInsets.fromLTRB(
                                KSpace.x4,
                                // Cramped: every dp goes to the row.
                                widget.cramped ? 0 : KSpace.x1,
                                KSpace.x1,
                                widget.cramped ? 0 : KSpace.x1,
                              )
                            : const EdgeInsets.fromLTRB(
                                KSpace.x3,
                                KSpace.x3,
                                KSpace.x2,
                                KSpace.x1,
                              ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // In a short window the field scrolls; the
                            // buttons stay.
                            Flexible(
                              key: const ValueKey('composer field'),
                              child: Row(
                                children: [
                                  Expanded(child: field),
                                  if (oneLine)
                                    SendButton(
                                      action: view.action,
                                      canSend: canSend,
                                      toolsRunning: view.toolsRunning,
                                      onSend: _send,
                                      onStop: _stop,
                                    ),
                                ],
                              ),
                            ),
                            if (!oneLine) ...[
                              const SizedBox(height: KSpace.x1),
                              ComposerButtons(
                                view: view,
                                canSend: canSend,
                                holdOpen: _holdOpen,
                                onSend: _send,
                                onStop: _stop,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The names in the field that cannot be sent: a chip's whose tool is off or
  /// that the last send got no data for, and the skill's a note is about.
  Set<String> _warned(ComposerView view) {
    // Also repaints when the field gets another "/name".
    final token = ref.watch(composerSkillTokenProvider);
    final skill = view.notice?.skill != null ? token : null;
    final bad = [
      ...view.struckChips,
      if (view.notice case NoticeMissingData(:final issues))
        for (final issue in issues)
          ...switch (issue) {
            ChipUnavailable(:final chip) => [chip],
            ChipGroupOff(:final chip) => [chip],
            VariableIssue() => const <ChipPart>[],
          },
    ];
    if (bad.isEmpty) return {?skill};
    final mentions = ref.read(chatAttachmentsProvider).mentionsIn(_wordsNow());
    return {
      ?skill,
      for (final entry in mentions.entries)
        if (bad.any((chip) => sameChip(chip, entry.value))) entry.key,
    };
  }
}
