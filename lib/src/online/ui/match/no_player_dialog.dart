import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../states/online_plugin_links.dart';

/// No source plays music: offers the store.
Future<void> showNoPlayerDialog(
  BuildContext context, {
  required String sourceName,
}) async {
  final l10n = AppLocalizations.of(context);
  final router = GoRouter.of(context);
  final get = await confirmAction(
    context,
    title: l10n.onlineMatchNoPlayerTitle,
    message: l10n.onlineMatchNoPlayerBody(sourceName),
    confirmLabel: l10n.onlineMatchGetSource,
    cancelLabel: l10n.onlineMatchLater,
  );
  if (get) await router.push<void>(onlineStreamingStoreLocation);
}
