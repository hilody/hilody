import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'cloud_kinds.dart';

Future<CloudKind?> showCloudKindSheet(BuildContext context, GlobalKey anchor) {
  final l = AppLocalizations.of(context);
  return showSelectionPicker<CloudKind>(
    context,
    anchor: anchor,
    title: Text(l.cloudConnect),
    header: Padding(
      padding: const EdgeInsets.all(KSpace.x4),
      child: Text(l.cloudChoose),
    ),
    selected: null,
    options: [
      for (final kind in CloudKind.values)
        SelectionOption(
          value: kind,
          title: Text(kind.title),
          leading: Icon(kind.icon),
          subtitle: Text(
            kind == CloudKind.subsonic
                ? 'Navidrome, Gonic, Airsonic…'
                : 'Nextcloud, Synology, rclone…',
          ),
        ),
    ],
  );
}
