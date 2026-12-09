import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'online_icons.dart';

/// The source understood the link or page but the item is gone from its site:
/// the server-down look with its own [title], no second line, no store button
/// (the plugin is installed), and Thử lại. Shared by the pasted-link page and
/// the album, playlist and artist pages.
class GoneView extends StatelessWidget {
  const GoneView({super.key, required this.title, required this.onRetry});

  final String title;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: KEmpty(
      icon: onlineServerDownIcon,
      title: title,
      actions: [
        KErrorAction(
          label: AppLocalizations.of(context).onlineRetry,
          onPressed: onRetry,
        ),
      ],
    ),
  );
}
