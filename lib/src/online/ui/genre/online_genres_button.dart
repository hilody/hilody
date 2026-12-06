import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../search/online_locations.dart';

/// The Thể loại icon of a source that has `genre.js`: opens its genre list.
/// It sits at the start of the tab bar, or in the root header when there is
/// no bar.
class OnlineGenresButton extends StatelessWidget {
  const OnlineGenresButton({super.key, required this.installId});

  final String installId;

  @override
  Widget build(BuildContext context) => KIconButton(
    icon: KIcons.genres,
    tooltip: AppLocalizations.of(context).onlineGenresTitle,
    onPressed: () => context.push<void>(OnlineLocations.genres(installId)),
  );
}

/// Whether the Thể loại icon goes in the root header: the source has
/// `genre.js`, the header still shows 🔍 ([blocked] false), and no tab bar
/// would carry it. That is a source without `home.js` that is not loading
/// ([hasPage] false), or a page that is ready with exactly one tab.
bool genresInHeader({
  required bool genre,
  required bool blocked,
  required bool loading,
  required bool hasPage,
  required int tabs,
}) => genre && !blocked && (hasPage ? tabs == 1 : !loading);
