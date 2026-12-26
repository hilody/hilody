import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../common/reason_box.dart';

/// Why a package was refused. True only when [retryLabel] was given and pressed.
Future<bool> showPackageProblem(
  BuildContext context, {
  required String title,
  required String body,
  String? reasonsTitle,
  List<String> reasons = const [],
  Widget? after,
  String? retryLabel,
}) async {
  final details = reasons.isEmpty && after == null
      ? null
      : Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: KSpace.x3,
          children: [
            if (reasons.isNotEmpty)
              ReasonBox(error: true, title: reasonsTitle!, lines: reasons),
            ?after,
          ],
        );
  if (retryLabel == null) {
    await showNotice(context, title: title, message: body, details: details);
    return false;
  }
  return confirmAction(
    context,
    title: title,
    message: body,
    details: details,
    confirmLabel: retryLabel,
    cancelLabel: AppLocalizations.of(context).pluginsPkgClose,
  );
}
