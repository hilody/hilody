import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../states/online_plugin_links.dart';
import 'online_root_header.dart';

/// Trực tuyến with no streaming plugin installed: a way to the store and the
/// sources button (same sheet, empty state). No search: nothing to search.
class NoSourcePage extends StatelessWidget {
  const NoSourcePage({
    super.key,
    required this.onSources,
    required this.focusNode,
  });

  final VoidCallback onSources;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return OnlineRootFrame(
      title: l10n.onlineTitle,
      actions: [
        OnlineSourcesButton(onPressed: onSources, focusNode: focusNode),
      ],
      child: KEmpty(
        aboveDock: true,
        icon: KIcons.online,
        title: l10n.onlineNoSourceTitle,
        message: l10n.onlineNoSourceMessage,
        actions: [
          FilledButton(
            onPressed: () => context.push<void>(onlineStreamingStoreLocation),
            child: Text(l10n.onlineAddSource),
          ),
        ],
      ),
    );
  }
}
