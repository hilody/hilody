import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../ai/domain/skills/ai_skill.dart';
import '../../../../ai/domain/skills/skill_md_codec.dart';
import '../../../../foundation/result.dart';
import '../../../../platform/domain/document_picker.dart';
import '../../../../platform/state/document_picker_provider.dart';
import 'skill_file_gate.dart';

final _log = Logger('settings.ai_skill_export');

/// "Xuất ra tệp…": [skill] as one `<slug>.md` at a place the user picks in the
/// system dialog, asking before a file is replaced. [context] is that of the
/// page the export started on: once it is gone nothing is asked or said. Only
/// the type of an error is logged.
Future<void> exportSkillFile(
  BuildContext context,
  WidgetRef ref,
  AiSkill skill,
) async {
  // A menu can outlive its page, and the page's [ref] with it.
  if (!context.mounted) return;
  final gate = ref.read(skillFileGateProvider);
  if (gate.busy) return;
  gate.busy = true;
  final l10n = AppLocalizations.of(context);
  final picker = ref.read(documentPickerProvider);
  try {
    await _export(context, picker, skill, l10n);
  } on DocumentPickerException catch (e) {
    _log.warning('the save dialog failed: ${e.failure.name}');
    if (e.failure != DocumentPickerFailure.busy && context.mounted) {
      showAppSnackBar(context, l10n.aiSetSkillExpErrPicker(skill.name));
    }
  } on Object catch (e, st) {
    _log.warning('exporting a skill failed: ${e.runtimeType}', null, st);
    if (context.mounted) {
      await showKDialog<void>(
        context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(l10n.aiSetSkillExpErrTitle),
          content: Text(l10n.aiSetSkillExpErrOther(skill.name)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(MaterialLocalizations.of(context).closeButtonLabel),
            ),
          ],
        ),
      );
    }
  } finally {
    gate.busy = false;
  }
}

Future<void> _export(
  BuildContext context,
  DocumentPicker picker,
  AiSkill skill,
  AppLocalizations l10n,
) async {
  final file = '${skillSlug(skill.name, skill.id)}.md';
  final bytes = utf8.encode(writeSkillMd(skill));
  void say(String message) {
    if (context.mounted) showAppSnackBar(context, message);
  }

  // iOS saves a complete file through its own dialog.
  final export = picker.exportDocument;
  if (export != null) {
    if (await export(file, bytes) != null) {
      say(l10n.aiSetSkillExpDone(skill.name));
    }
    return;
  }

  final target = await picker.createDocument(
    suggestedName: file,
    filter: DocumentFilter(
      label: l10n.aiSetSkillImpFileType,
      extensions: const ['md'],
    ),
  );
  if (target == null) return;
  if (target.exists) {
    if (!context.mounted) return;
    final replace = await confirmAction(
      context,
      title: l10n.aiSetSkillExpReplaceTitle(target.name),
      message: l10n.aiSetSkillExpReplaceBody,
      confirmLabel: l10n.aiSetSkillExpReplace,
      destructive: true,
    );
    // The question can outlive the page: nothing is written unsaid.
    if (!replace || !context.mounted) return;
  }
  var written = false;
  try {
    written = await picker.write(target, bytes) is Ok;
  } finally {
    // Android already made an empty document: it must not stay.
    if (!written) await picker.discard(target);
  }
  say(
    written
        ? l10n.aiSetSkillExpDone(skill.name)
        : l10n.aiSetSkillExpErrWrite(skill.name),
  );
}
