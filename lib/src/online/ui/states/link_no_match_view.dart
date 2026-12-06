import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'online_plugin_links.dart';

/// No source can open the pasted link: says so and offers the plugin store
/// filtered to music sources.
class LinkNoMatchView extends StatelessWidget {
  const LinkNoMatchView({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KEmpty(
      icon: KIcons.linkOff,
      title: l10n.onlineLinkNoMatch,
      message: l10n.onlineLinkNoMatchHint,
      action: FilledButton.tonalIcon(
        onPressed: () => context.push<void>(onlineStreamingStoreLocation),
        icon: Icon(KIcons.add),
        label: Text(l10n.onlineFindInStore),
      ),
    );
  }
}
