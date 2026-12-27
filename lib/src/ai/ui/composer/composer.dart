import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/state/store_ops.dart';
import '../../domain/skills/ai_skill.dart';
import '../../domain/variables/variable_filler.dart';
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
import 'composer_buttons.dart';
import 'composer_field.dart';
import 'composer_notice.dart';
import 'composer_text_controller.dart';
import 'context_chips.dart';
import 'fold_size.dart';
import 'model_picker.dart';
import 'plugin_picker.dart';
import 'prompt_chips.dart';
import 'send_button.dart';
import 'skill_chip.dart';

final _log = Logger('ai.composer');

/// The message box under the conversation: a note, the context chips, the
/// field and the button row. With [showPromptChips] (the chat has messages)
/// the saved prompts scroll above it as small chips.
///
/// On the phone shell an idle, empty box folds to one line: the field and
/// Send / Stop (see [composerFolded]).
///
/// Which controls work follows the turn state (the lock table in
/// `composerViewProvider`); the field is always editable unless the chat's
/// plugin is gone.
class Composer extends StatelessWidget {
  const Composer({super.key, this.showPromptChips = false});

  final bool showPromptChips;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x3,
        KSpace.x1,
        KSpace.x3,
        KSpace.x3,
      ),
      child: ComposerDraftBinding(
        builder: (context, controller, focus) => _ComposerBox(
          controller: controller,
          focusNode: focus,
          showPromptChips: showPromptChips,
        ),
      ),
    );
  }
}

class _ComposerBox extends ConsumerStatefulWidget {
  const _ComposerBox({
    required this.controller,
    required this.focusNode,
    required this.showPromptChips,
  });

  final ComposerTextController controller;
  final FocusNode focusNode;
  final bool showPromptChips;

  @override
  ConsumerState<_ComposerBox> createState() => _ComposerBoxState();
}

class _ComposerBoxState extends ConsumerState<_ComposerBox>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// Read in [initState]: a lazy read would already see the first change.
  late String _text;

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
    widget.controller.addListener(_onChanged);
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(modelPickerRequestProvider, (_, pending) {
      if (pending) _takeModelRequest();
    }, fireImmediately: true);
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
        widget.controller.text.trim().isEmpty) {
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

  void _rebuild() => setState(() {});

  /// A refused send's note describes the text it refused: editing ends it.
  void _onChanged() {
    final text = widget.controller.text;
    if (text == _text) return;
    // Text written or removed by someone else (a prompt) can change the form.
    if (text.trim().isEmpty != _text.trim().isEmpty) _rebuild();
    _text = text;
    ref.read(composerSendNoticeProvider.notifier).clear();
  }

  Future<void> _send({bool shortVersion = false}) async {
    if (!ref.read(composerViewProvider).canSend) return;
    final text = widget.controller.text;
    final chips = ref.read(chatAttachmentsProvider).attached;
    if (text.trim().isEmpty && chips.isEmpty) return;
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
        shortVersion: shortVersion,
      );
    } on Object catch (e, s) {
      _log.warning('send failed: ${e.runtimeType}', e, s);
      // The full text can hold chat text or request details: never printed
      // in release (only the type is), kept for debug logs.
      _log.fine('send failed, detail: $e', e, s);
      notice.set(const NoticeSendFailed());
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
      }
    }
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
    final skill = ref.watch(composerSkillProvider).value;
    final folded = composerFolded(
      mobile: FormFactor.of(context) == FormFactor.mobile,
      focused: _hasFocus,
      text: widget.controller.text,
      hasChips: ref.watch(
        chatAttachmentsProvider.select((a) => a.attached.isNotEmpty),
      ),
      hasSkill: skill != null,
      notice: notice,
      panelOpen: _panelOpen,
    );
    if (_wasFolded != null &&
        _wasFolded != folded &&
        !MediaQuery.disableAnimationsOf(context)) {
      _fold.forward(from: 0);
    }
    _wasFolded = folded;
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
            if (widget.showPromptChips)
              FoldSize(
                folded: folded,
                animation: _fold,
                child: folded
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
                skillsEnabled: view.skillPickerEnabled,
                onSubmit: _send,
                // The whole line of the folded box opens it, not only the text.
                frame: (field) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: folded ? widget.focusNode.requestFocus : null,
                  child: DecoratedBox(
                    key: _boxKey,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      // Half of the one line's height: a stadium at rest,
                      // and no wider while a tall box shrinks to it.
                      borderRadius: folded ? KRadius.xl : KRadius.lg,
                    ),
                    child: FoldSize(
                      folded: folded,
                      animation: _fold,
                      child: Padding(
                        padding: folded
                            ? const EdgeInsets.fromLTRB(
                                KSpace.x4,
                                KSpace.x1,
                                KSpace.x1,
                                KSpace.x1,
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
                            // In a short window what is above the field scrolls;
                            // the field and the buttons stay.
                            if (!folded) Flexible(child: _above(view, skill)),
                            Row(
                              key: const ValueKey('composer field'),
                              children: [
                                Expanded(child: field),
                                if (folded)
                                  SendButton(
                                    action: view.action,
                                    // Folded means there is nothing to send.
                                    canSend: false,
                                    toolsRunning: view.toolsRunning,
                                    onSend: _send,
                                    onStop: _stop,
                                  ),
                              ],
                            ),
                            if (!folded) ...[
                              const SizedBox(height: KSpace.x1),
                              ComposerButtons(
                                view: view,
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

  /// The note and the chips above the field.
  Widget _above(ComposerView view, AiSkill? skill) {
    final notice = view.notice;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (notice != null) ...[
            ComposerNoticeView(
              notice: notice,
              model: view.model,
              onPickPlugin: () =>
                  _holdOpen(() => showPluginPicker(context, ref)),
              // Taken by the request listener above.
              onPickModel: () =>
                  ref.read(modelPickerRequestProvider.notifier).request(),
              onSendShort: () => _send(shortVersion: true),
            ),
            const SizedBox(height: KSpace.x2),
          ],
          if (view.fieldEditable) ...[
            ContextChips(
              struck: view.struckChips,
              leading: skill == null
                  ? null
                  : SkillChip(
                      skill: skill,
                      struck: notice?.skill?.skillId == skill.id,
                    ),
            ),
            const SizedBox(height: KSpace.x2),
          ],
        ],
      ),
    );
  }
}
