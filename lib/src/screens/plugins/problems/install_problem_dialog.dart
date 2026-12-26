import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/package/manifest_parser.dart';
import 'install_problem.dart';
import 'package_problem_dialog.dart';
import 'problem_texts.dart';

/// Shows the dialog for [problem]. True only when a mismatch dialog asked to
/// refresh the repository and try again.
Future<bool> showInstallProblem(BuildContext context, InstallProblem problem) {
  final l10n = AppLocalizations.of(context);
  final reasons = [for (final r in problem.reasons) reasonText(l10n, r)];
  switch (problem.kind) {
    case InstallProblemKind.invalid:
      return showPackageProblem(
        context,
        title: l10n.pluginsProblemTitle,
        body: problem.subjectIsFile
            ? l10n.pluginsProblemFileBody(problem.subject)
            : l10n.pluginsProblemPluginBody(problem.subject),
        reasonsTitle: l10n.pluginsProblemReasons,
        reasons: reasons,
        after: hasHostReason(problem)
            ? Text(
                l10n.pluginsProblemHostsNote,
                style: Theme.of(context).textTheme.bodySmall,
              )
            : null,
      );
    // The plugin uses an API (or a type) this app does not know: no reasons.
    case InstallProblemKind.newerApp:
      final version = problem.apiVersion;
      return showPackageProblem(
        context,
        title: l10n.pluginsProblemNewerTitle,
        body: version == null
            ? l10n.pluginsProblemNewerBody(problem.subject)
            : l10n.pluginsProblemNewerBodyVersion(
                problem.subject,
                '$version',
                supportedApiVersion,
              ),
      );
    case InstallProblemKind.mismatch:
      final repo = problem.repoLabel;
      return showPackageProblem(
        context,
        title: l10n.pluginsMismatchTitle,
        body: repo != null
            ? l10n.pluginsMismatchBody(problem.subject, repo)
            : problem.subject,
        reasonsTitle: l10n.pluginsMismatchDiffs,
        reasons: reasons,
        after: Text(l10n.pluginsMismatchHint),
        retryLabel: l10n.pluginsMismatchRetry,
      );
  }
}
