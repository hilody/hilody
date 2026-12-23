import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../ai/domain/skills/ai_skill.dart';
import '../../../../ai/domain/skills/skill_md_codec.dart';
import '../../../../ai/domain/skills/skill_validation.dart';
import '../../../../ai/state/skill_ops.dart';
import '../../../../foundation/result.dart';
import '../../../../library/ui/info/song_info_formats.dart' show formatBytes;
import '../../../../platform/domain/document_picker.dart';
import '../../../../platform/state/document_picker_provider.dart';
import '../../settings_routes.dart';
import 'skill_file_gate.dart';
import 'skill_import_dialog.dart';

final _log = Logger('settings.ai_skill_import');

/// Most bytes a skill file may have.
const int skillFileMaxBytes = 64 * 1024;

/// "Nhập từ tệp (.md)…": the system dialog, then the consent dialog with what
/// would be stored, then the import. [context] is that of the Skill page: once
/// it is gone nothing more is asked or said. The file is untrusted, and only
/// the type of an error is logged.
Future<void> importSkillFile(BuildContext context, WidgetRef ref) async {
  final gate = ref.read(skillFileGateProvider);
  if (gate.busy) return;
  gate.busy = true;
  final l10n = AppLocalizations.of(context);
  try {
    await _import(context, ref, l10n);
  } on Object catch (e, st) {
    _log.warning('importing a skill failed: ${e.runtimeType}', null, st);
    if (context.mounted) await _refuse(context, l10n.aiSetSkillImpErrOther);
  } finally {
    gate.busy = false;
  }
}

Future<void> _import(
  BuildContext context,
  WidgetRef ref,
  AppLocalizations l10n,
) async {
  final picker = ref.read(documentPickerProvider);
  final ops = ref.read(skillOpsProvider);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final router = GoRouter.of(context);
  // A MIME type widens the filter of the Linux dialog.
  final filter = DocumentFilter(
    label: l10n.aiSetSkillImpFileType,
    extensions: const ['md'],
    mimeTypes: defaultTargetPlatform == TargetPlatform.android
        ? const ['text/markdown', 'text/x-markdown', 'text/plain']
        : const [],
  );

  final PickedDocument? doc;
  try {
    doc = await picker.openDocument(filter);
  } on DocumentPickerException catch (e) {
    _log.warning('the open dialog failed: ${e.failure.name}');
    if (e.failure == DocumentPickerFailure.busy || !context.mounted) return;
    await _refuse(context, l10n.aiSetSkillImpErrPicker);
    return;
  }
  if (doc == null || !context.mounted) return;
  final file = cleanSkillLine(doc.name);
  if (!filter.matchesName(doc.name)) {
    await _refuse(context, l10n.aiSetSkillImpErrNotMd(file));
    return;
  }

  final read = await picker.read(doc, maxBytes: skillFileMaxBytes);
  if (!context.mounted) return;
  final Uint8List bytes;
  switch (read) {
    case Ok(:final value):
      bytes = value;
    case Err(:final error):
      await _refuse(
        context,
        error == DocumentError.tooLarge
            ? l10n.aiSetSkillImpErrBig(file)
            : l10n.aiSetSkillImpErrRead(file),
      );
      return;
  }

  String? text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    // Refused below.
  }
  if (text == null || text.contains('\u0000')) {
    if (!context.mounted) return;
    await _refuse(context, l10n.aiSetSkillImpErrUtf8(file));
    return;
  }

  final SkillMdResult parsed;
  switch (parseSkillMd(text)) {
    case SkillMdError(:final kind, :final line):
      if (!context.mounted) return;
      await _refuse(
        context,
        kind == SkillMdErrorKind.missingOpening ||
                kind == SkillMdErrorKind.missingClosing
            ? l10n.aiSetSkillImpErrFront(file)
            : l10n.aiSetSkillImpErrLine(file, line),
      );
      return;
    case final SkillMdResult result:
      parsed = result;
  }
  final length = parsed.instructions.runes.length;
  final refusal = parsed.name.isEmpty || !parsed.hasDescription
      ? l10n.aiSetSkillImpErrMissing(file)
      : parsed.instructions.trim().isEmpty
      ? l10n.aiSetSkillImpErrEmpty(file)
      : length > skillInstructionsMaxChars
      ? l10n.aiSetSkillImpErrLong(
          NumberFormat.decimalPattern(l10n.localeName).format(length),
        )
      : null;
  if (refusal != null) {
    if (!context.mounted) return;
    await _refuse(context, refusal);
    return;
  }

  final draft = await ops.importDraft(parsed);
  if (!context.mounted) return;
  final agreed = await confirmSkillImport(
    context,
    file: '$file · ${formatBytes(bytes.length, l10n.localeName)}',
    parsed: parsed,
    draft: draft,
  );
  if (!agreed || !context.mounted) return;

  final written = await ops.importSkill(draft);
  if (!context.mounted) return;
  if (written is! SkillWritten) {
    await _refuse(
      context,
      written is SkillNameTaken
          ? l10n.aiSetSkillImpErrTaken
          : l10n.aiSetSkillImpErrOther,
    );
    return;
  }
  if (messenger == null || !messenger.mounted) return;
  showAppSnackBarOn(
    messenger,
    l10n.aiSetSkillImpDone(draft.name),
    actionLabel: l10n.aiSetSkillEdit,
    // Not push: an open editor with unsaved text must ask first.
    onAction: () => router.go(SettingsPaths.aiSkill(written.id)),
  );
}

Future<void> _refuse(BuildContext context, String message) => showKDialog<void>(
  context,
  builder: (context) => AlertDialog(
    scrollable: true,
    title: Text(AppLocalizations.of(context).aiSetSkillImpErrTitle),
    content: Text(message),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(MaterialLocalizations.of(context).closeButtonLabel),
      ),
    ],
  ),
);
