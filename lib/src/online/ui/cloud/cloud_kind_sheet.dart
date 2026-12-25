import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../extension/state/extension_providers.dart';
import 'cloud_kinds.dart';

Future<CloudKind?> showCloudKindSheet(BuildContext context, GlobalKey anchor) {
  final l = AppLocalizations.of(context);
  final registry = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(extensionRegistryProvider);
  return showSelectionPicker<CloudKind>(
    context,
    anchor: anchor,
    title: Text(l.cloudConnect),
    header: Text(l.cloudChoose),
    selected: null,
    options: [
      for (final entry in registry.cloudSources)
        SelectionOption(
          value: CloudKind(entry),
          title: Text(entry.name(context)),
          leading: Icon(entry.icon),
          subtitle: Text(entry.hint(context)),
        ),
    ],
  );
}
