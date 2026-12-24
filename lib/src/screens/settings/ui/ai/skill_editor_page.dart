import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../ai/domain/skills/ai_skill.dart';
import '../../../../ai/domain/skills/skill_validation.dart';
import '../../../../ai/domain/variables/variable_catalog.dart';
import '../../../../ai/state/ai_skill_providers.dart';
import '../../../../ai/state/skill_ops.dart';
import '../../../../ai/ui/ai_builtin_texts.dart';
import '../../../../platform/state/document_picker_provider.dart';
import '../../settings_routes.dart';
import '../../state/ai_prompt_editor_guard.dart';
import '../../state/ai_skill_editor.dart';
import '../settings_scaffold.dart';
import 'prompt_editor_fields.dart' show LimitedController;
import 'prompt_editor_footer.dart';
import 'skill_editor_sections.dart';
import 'skill_export_flow.dart';

/// Settings › AI chat › Skill › "Sửa skill" / "Skill mới". Typing changes
/// nothing until Lưu; every way out of an edited form asks "Bỏ thay đổi?"
/// first, as the prompt editor does.
class AiSkillEditorPage extends ConsumerStatefulWidget {
  /// No [id] opens an empty skill. With [copy] the new skill is filled from
  /// [id], or from [shown], what another editor had on screen.
  const AiSkillEditorPage({super.key, this.id, this.copy = false, this.shown});

  final String? id;
  final bool copy;
  final SkillDraft? shown;

  @override
  ConsumerState<AiSkillEditorPage> createState() => _AiSkillEditorPageState();
}

class _AiSkillEditorPageState extends ConsumerState<AiSkillEditorPage> {
  final _name = LimitedController(maxChars: skillNameMaxChars);
  final _description = LimitedController(maxChars: skillDescriptionMaxChars);
  final _instructions = LimitedController(maxChars: skillInstructionsMaxChars);
  final _instructionsFocus = FocusNode();
  late final PromptEditorGuard _guard;

  SkillEditorTarget? _target;
  ProviderSubscription<AsyncValue<SkillEditorState?>>? _loading;

  /// The fields hold the loaded skill; false again, and the form read-only,
  /// until a reload has filled them.
  bool _filled = false;
  bool _everFilled = false;
  bool _asking = false;

  /// A save or delete is running: the form is read-only.
  bool _writing = false;

  /// A save, delete or leave is under way: a second tap does nothing.
  bool _busy = false;
  bool _popping = false;

  /// The user chose to leave: nothing asks again.
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _guard = ref.read(promptEditorGuardProvider);
    _name.addListener(() => _editor.setName(_name.text));
    _description.addListener(() => _editor.setDescription(_description.text));
    _instructions.addListener(
      () => _editor.setInstructions(_instructions.text),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_target != null) return;
    final id = widget.id;
    final target = _target = id == null
        ? SkillEditorTarget.create()
        : widget.copy
        ? SkillEditorTarget.copyOf(
            id,
            copySuffix: ' ${AppLocalizations.of(context).aiSetSkillCopySuffix}',
            shown: widget.shown,
          )
        : SkillEditorTarget.edit(id);
    _guard.attach(_confirmLeave);
    _loading = ref.listenManual(
      skillEditorProvider(target),
      (_, next) => _fill(next),
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _guard.detach(_confirmLeave);
    _loading?.close();
    _name.dispose();
    _description.dispose();
    _instructions.dispose();
    _instructionsFocus.dispose();
    super.dispose();
  }

  SkillEditor get _editor => ref.read(skillEditorProvider(_target!).notifier);

  void _fill(AsyncValue<SkillEditorState?> next) {
    if (_filled || next.isLoading || !next.hasValue) return;
    final state = next.value;
    if (state == null) {
      // A stale link: the skill is not there any more.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go(SettingsPaths.aiSkills);
      });
      return;
    }
    _setFields(state);
    _filled = _everFilled = true;
  }

  void _setFields(SkillEditorState state) {
    // Not from a listener of a field: they write to the editor.
    _name.text = state.name;
    _description.text = state.description;
    _instructions.text = state.instructions;
  }

  void _retry() {
    ref
      ..invalidate(aiSkillsProvider)
      ..invalidate(skillEditorProvider(_target!));
  }

  /// Fills the form again from the stored skill. The typed text stays when
  /// that cannot be read.
  Future<void> _reload(void Function(String) say) async {
    final l10n = AppLocalizations.of(context);
    setState(() => _filled = false);
    final List<AiSkill> skills;
    try {
      skills = await ref.refresh(aiSkillsProvider.future);
    } on Object {
      if (!mounted || _filled) return;
      setState(() => _filled = true);
      say(l10n.aiSetSkillSaveFailed);
      return;
    }
    // Filled meanwhile: "Bỏ" ended the reload with the text of before.
    if (!mounted || _filled) return;
    if (!skills.any((s) => s.id == widget.id)) {
      setState(() => _filled = true);
      say(l10n.aiSetSkillGone);
      return;
    }
    ref.invalidate(skillEditorProvider(_target!));
  }

  Future<bool> _askDiscard() async {
    if (_asking) return false;
    _asking = true;
    final l10n = AppLocalizations.of(context);
    final discard = await confirmAction(
      context,
      title: l10n.aiSetEdDiscardTitle,
      message: l10n.aiSetSkillDiscardBody,
      confirmLabel: l10n.aiSetEdDiscardConfirm,
      cancelLabel: l10n.aiSetEdDiscardKeep,
      destructive: true,
    );
    _asking = false;
    return discard;
  }

  bool get _dirty =>
      ref.read(skillEditorProvider(_target!)).value?.dirty ?? false;

  /// The router asks before it leaves; never while a write runs, which ends by
  /// leaving on its own. On "Bỏ" the form goes back to what it opened with: a
  /// page kept alive behind another branch comes back clean.
  Future<bool> _confirmLeave() async {
    if (_leaving) return true;
    if (_writing) return false;
    if (!_dirty) return true;
    final discard = await _askDiscard();
    if (discard && mounted) {
      _editor.reset();
      final state = ref.read(skillEditorProvider(_target!)).value;
      if (state != null) _setFields(state);
    }
    return discard;
  }

  /// The page's own exits (Huỷ, ←, Back, Esc): ask when edited, then leave.
  Future<void> _close() async {
    if (_busy) return;
    setState(() => _busy = true);
    final leave = !_dirty || await _askDiscard();
    if (!mounted) return;
    if (leave) {
      _leave();
    } else {
      setState(() => _busy = false);
    }
  }

  /// Back to the Skill page. Once. Not a pop: that would close a sheet opened
  /// over the page instead.
  void _leave() {
    if (_popping) return;
    _popping = true;
    setState(() {
      _leaving = true;
      _busy = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.go(SettingsPaths.aiSkills);
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final name = cleanSkillLine(_name.text);
    await _write(
      () => _editor.save(),
      done: l10n.aiSetSkillSaved(name),
      messenger: messenger,
    );
  }

  Future<void> _delete() async {
    if (_busy) return;
    setState(() => _busy = true);
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final name = cleanSkillLine(_name.text);
    final confirmed = await confirmAction(
      context,
      title: l10n.aiSetSkillDeleteTitle(name),
      message: l10n.aiSetSkillDeleteBody,
      confirmLabel: l10n.aiSetEdDeleteConfirm,
      destructive: true,
    );
    if (!mounted) return;
    if (!confirmed) {
      setState(() => _busy = false);
      return;
    }
    await _write(
      () => _editor.delete(),
      done: l10n.aiSetSkillDeleted(name),
      messenger: messenger,
    );
  }

  /// Runs a save or delete: leaves with [done] when it wrote, else says why
  /// and keeps the typed text.
  Future<void> _write(
    Future<SkillWrite?> Function() write, {
    required String done,
    required ScaffoldMessengerState? messenger,
  }) async {
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = _writing = true);
    final result = await write();
    if (!mounted) return;
    void say(String message) {
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, message);
      }
    }

    if (result is SkillWritten) {
      _leave();
      say(done);
      return;
    }
    setState(() => _writing = false);
    if (result is SkillStale) {
      await _offerReload(say);
    } else {
      say(
        result is SkillNameTaken
            ? l10n.aiSetSkillNameTaken(cleanSkillLine(_name.text))
            : l10n.aiSetSkillSaveFailed,
      );
    }
    if (mounted) setState(() => _busy = false);
  }

  /// The skill changed elsewhere since it was read.
  Future<void> _offerReload(void Function(String) say) async {
    final l10n = AppLocalizations.of(context);
    final List<AiSkill> skills;
    try {
      skills = await ref.refresh(aiSkillsProvider.future);
    } on Object {
      if (mounted) say(l10n.aiSetSkillSaveFailed);
      return;
    }
    if (!mounted) return;
    if (!skills.any((s) => s.id == widget.id)) {
      // The editor is left alone: the typed text stays, "Nhân bản" keeps it.
      say(l10n.aiSetSkillGone);
      return;
    }
    final reload = await confirmAction(
      context,
      title: l10n.aiSetSkillStale,
      message: l10n.aiSetSkillReloadBody,
      confirmLabel: l10n.aiSetSkillReload,
      cancelLabel: l10n.aiSetSkillReloadKeep,
    );
    if (reload && mounted) await _reload(say);
  }

  /// "Nhân bản": a new skill from what is on screen, which takes the unsaved
  /// edits with it, so nothing is asked.
  void _duplicate(SkillEditorState state) {
    if (_busy) return;
    setState(() => _leaving = true);
    context.go(SettingsPaths.aiSkillCopy(widget.id!), extra: state.draft);
  }

  /// What is on screen, cleaned as Lưu would store it; the form stays unsaved.
  void _export(SkillEditorState state) {
    if (_busy) return;
    unawaited(
      exportSkillFile(
        context,
        ref,
        AiSkill(
          id: widget.id!,
          name: cleanSkillLine(state.name),
          description: cleanSkillLine(state.description),
          instructions: cleanSkillInstructions(state.instructions),
          tools: state.tools,
        ),
      ),
    );
  }

  void _insert(AiVariable variable) {
    if (_writing || !_filled) return;
    _instructions.insertAtCaret(variableToken(variable));
    _instructionsFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final target = _target!;
    final l10n = AppLocalizations.of(context);
    final async = ref.watch(skillEditorProvider(target));
    final state = async.value;
    final issues = ref.watch(skillEditorIssuesProvider(target));
    final title = target.isEdit
        ? l10n.aiSetSkillEdTitleEdit
        : l10n.aiSetSkillEdTitleNew;
    return PopScope(
      canPop: _leaving || !_writing && !(state?.dirty ?? false),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
        child: Focus(
          autofocus: true,
          child: Column(
            children: [
              Expanded(
                child: SettingsScaffold(
                  title: title,
                  parentPath: SettingsPaths.aiSkills,
                  headerBuilder: (context, _) => PageHeader(
                    title: title,
                    onBack: _close,
                    backTooltip: l10n.tooltipBack,
                  ),
                  children: state == null || !_everFilled
                      ? [SkillLoadCard(failed: async.hasError, onRetry: _retry)]
                      : skillEditorSections(
                          context,
                          target: target,
                          state: state,
                          issues: issues,
                          name: _name,
                          description: _description,
                          instructions: _instructions,
                          instructionsFocus: _instructionsFocus,
                          readOnly: _writing || !_filled,
                          onInsert: _insert,
                          onDuplicate: () => _duplicate(state),
                          onDelete: _delete,
                          filesSupported: ref.watch(
                            documentPickerSupportedProvider,
                          ),
                          onExport:
                              _filled && !_writing && state.canSave(issues)
                              ? () => _export(state)
                              : null,
                        ),
                ),
              ),
              PromptEditorFooter(
                onCancel: _close,
                onSave:
                    state != null && _filled && state.canSave(issues) && !_busy
                    ? _save
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
