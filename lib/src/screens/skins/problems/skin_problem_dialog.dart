import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/domain/document_picker.dart';
import '../../../plugins/domain/install/install_result.dart';
import '../../../plugins/domain/install/prepare_result.dart';
import '../../../plugins/domain/package/package_problem.dart';
import '../../../plugins/domain/skins/skin_install_result.dart';
import '../../../plugins/domain/skins/skin_install_rules.dart';
import '../../plugins/common/reason_box.dart';
import '../../plugins/problems/problem_texts.dart';

/// Which problem dialog to show when a skin cannot be previewed or installed.
enum SkinProblemKind { invalid, newerApp, mismatch }

/// Everything a skin problem dialog needs.
class SkinProblem {
  const SkinProblem({
    required this.kind,
    required this.subject,
    this.subjectIsFile = false,
    this.reasons = const [],
    this.held,
    this.repoLabel,
  });

  final SkinProblemKind kind;
  final String subject;
  final bool subjectIsFile;
  final List<String> reasons;
  final HeldSkinPackage? held;
  final String? repoLabel;
}

/// Maps a [PrepareFailure] to a [SkinProblem] dialog, or null when the failure
/// is a network/download error shown inline with Retry in Xem thử.
SkinProblem? skinProblemOfPrepareFailure(
  AppLocalizations l10n,
  PrepareFailure failure, {
  required String subject,
  required bool isFile,
}) => switch (failure) {
  PackageUnreadable(:final problem) => _problemOfPackage(
    l10n,
    problem,
    subject: subject,
    isFile: isFile,
  ),
  EntryNeedsNewerApp() => SkinProblem(
    kind: SkinProblemKind.newerApp,
    subject: subject,
    subjectIsFile: isFile,
  ),
  FileUnreadable(:final error) => SkinProblem(
    kind: SkinProblemKind.invalid,
    subject: subject,
    subjectIsFile: true,
    reasons: [
      error == DocumentError.tooLarge
          ? l10n.skinsReasonFileTooLarge
          : l10n.skinsReasonFileReadFailed,
    ],
  ),
  FileTimedOut() => SkinProblem(
    kind: SkinProblemKind.invalid,
    subject: subject,
    subjectIsFile: true,
    reasons: [l10n.skinsReasonFileTimedOut],
  ),
  _ => null,
};

SkinProblem _problemOfPackage(
  AppLocalizations l10n,
  PackageProblem problem, {
  required String subject,
  required bool isFile,
}) => switch (problem) {
  NeedsNewerApp() || UnsupportedFeature() || UnsupportedKind() => SkinProblem(
    kind: SkinProblemKind.newerApp,
    subject: subject,
    subjectIsFile: isFile,
  ),
  MissingManifest() => SkinProblem(
    kind: SkinProblemKind.invalid,
    subject: subject,
    subjectIsFile: isFile,
    reasons: [l10n.skinsReasonMissingManifest],
  ),
  _ => SkinProblem(
    kind: SkinProblemKind.invalid,
    subject: subject,
    subjectIsFile: isFile,
    reasons: [packageProblemText(l10n, problem)],
  ),
};

/// Maps blocking problems on a prepared [HeldSkinPackage] to a [SkinProblem],
/// or null when the package is ready to preview and install.
SkinProblem? skinProblemOfHeld(
  AppLocalizations l10n,
  HeldSkinPackage held, {
  String? repoLabel,
}) {
  if (!held.hasProblems) return null;
  final source = held.source;
  final isFile = source is FileSkinSource;
  final subject = isFile ? source.fileName : held.package.manifest.name;

  final onlyMismatch = held.problems.every((p) => p is SkinCatalogDiffers);
  if (onlyMismatch) {
    final fields = [
      for (final p in held.problems)
        for (final f in (p as SkinCatalogDiffers).fields)
          _mismatchFieldText(l10n, f),
    ];
    return SkinProblem(
      kind: SkinProblemKind.mismatch,
      subject: subject,
      reasons: fields,
      held: held,
      repoLabel:
          repoLabel ?? (source is RepoSkinSource ? source.repoUrl : null),
    );
  }

  final reasons = <String>[
    for (final p in held.problems)
      switch (p) {
        SkinDecodeFailed(:final problem) => l10n.skinsReasonDecodeFailed(
          problem.asset,
          problem.reason,
        ),
        SkinOtherOrigin() => l10n.skinsReasonOtherOrigin,
        SkinCatalogDiffers(:final fields) =>
          fields.map((f) => _mismatchFieldText(l10n, f)).join(', '),
      },
  ];
  return SkinProblem(
    kind: SkinProblemKind.invalid,
    subject: subject,
    subjectIsFile: isFile,
    reasons: reasons,
  );
}

/// Maps a [SkinInstallRefused] returned by `SkinOps.install` to a dialog.
SkinProblem skinProblemOfRefused(
  AppLocalizations l10n,
  SkinInstallRefused refused, {
  required String subject,
  required bool isFile,
  String? repoLabel,
}) {
  if (refused.failure == InstallFailure.needsNewerApp) {
    return SkinProblem(
      kind: SkinProblemKind.newerApp,
      subject: subject,
      subjectIsFile: isFile,
    );
  }
  if (refused.decodeProblem case final decode?) {
    return SkinProblem(
      kind: SkinProblemKind.invalid,
      subject: subject,
      subjectIsFile: isFile,
      reasons: [l10n.skinsReasonDecodeFailed(decode.asset, decode.reason)],
    );
  }
  if (refused.failure == InstallFailure.catalogMismatch &&
      refused.catalogMismatches.isNotEmpty) {
    return SkinProblem(
      kind: SkinProblemKind.mismatch,
      subject: subject,
      reasons: [
        for (final f in refused.catalogMismatches) _mismatchFieldText(l10n, f),
      ],
      repoLabel: repoLabel,
    );
  }
  final reason = switch (refused.failure) {
    InstallFailure.otherOrigin => l10n.skinsReasonOtherOrigin,
    InstallFailure.sameVersion => l10n.skinsReasonSameVersion,
    InstallFailure.olderVersion => l10n.skinsReasonOlderVersion,
    _ => l10n.pluginsReasonInvalidManifestPlain,
  };
  return SkinProblem(
    kind: SkinProblemKind.invalid,
    subject: subject,
    subjectIsFile: isFile,
    reasons: [reason],
  );
}

String _mismatchFieldText(AppLocalizations l10n, String field) =>
    switch (field) {
      'id' => l10n.skinsMismatchFieldId,
      'version' => l10n.pluginsMismatchVersion,
      'schema' => l10n.skinsMismatchFieldSchema,
      'parts' => l10n.skinsMismatchFieldParts,
      'size' => l10n.pluginsMismatchSize,
      'sha256' => l10n.pluginsMismatchSha,
      _ => field,
    };

/// Shows the skin problem dialog. Returns true only when a mismatch dialog
/// asked to refresh the repository and retry.
Future<bool> showSkinProblemDialog(
  BuildContext context,
  SkinProblem problem,
) async {
  // reuse-ok: confirm-dialog: skin problem notice with optional retry choice
  final result = await showKDialog<bool>(
    context,
    builder: (_) => switch (problem.kind) {
      SkinProblemKind.invalid => _SkinInvalidDialog(problem: problem),
      SkinProblemKind.newerApp => _SkinNewerAppDialog(problem: problem),
      SkinProblemKind.mismatch => _SkinMismatchDialog(problem: problem),
    },
  );
  return result ?? false;
}

class _SkinInvalidDialog extends StatelessWidget {
  const _SkinInvalidDialog({required this.problem});

  final SkinProblem problem;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.skinsProblemTitle),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: KSpace.x3,
          children: [
            Text(
              problem.subjectIsFile
                  ? l10n.skinsProblemFileBody(problem.subject)
                  : l10n.skinsProblemSkinBody(problem.subject),
            ),
            if (problem.reasons.isNotEmpty)
              ReasonBox(
                error: true,
                title: l10n.pluginsProblemReasons,
                lines: problem.reasons,
              ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.pluginsPkgClose),
        ),
      ],
    );
  }
}

class _SkinNewerAppDialog extends StatelessWidget {
  const _SkinNewerAppDialog({required this.problem});

  final SkinProblem problem;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.pluginsProblemNewerTitle),
      content: Text(l10n.skinsProblemNewerBody(problem.subject)),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.pluginsPkgClose),
        ),
      ],
    );
  }
}

class _SkinMismatchDialog extends StatelessWidget {
  const _SkinMismatchDialog({required this.problem});

  final SkinProblem problem;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final repo = problem.repoLabel;
    return AlertDialog(
      title: Text(l10n.pluginsMismatchTitle),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: KSpace.x3,
          children: [
            if (repo != null)
              Text(l10n.skinsMismatchBody(problem.subject, repo))
            else
              Text(problem.subject),
            if (problem.reasons.isNotEmpty)
              ReasonBox(
                error: true,
                title: l10n.pluginsMismatchDiffs,
                lines: problem.reasons,
              ),
            Text(l10n.pluginsMismatchHint),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.pluginsPkgClose),
        ),
        if (problem.held != null)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.pluginsMismatchRetry),
          ),
      ],
    );
  }
}
