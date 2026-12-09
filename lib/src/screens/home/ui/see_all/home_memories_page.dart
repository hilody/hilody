import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/home/home_see_all_list.dart';
import 'home_song_list_page.dart';

/// Kí ức: the songs played around this day last year.
class HomeMemoriesPage extends ConsumerWidget {
  const HomeMemoriesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return HomeSongListPage(
      title: l10n.homeShelfMemories,
      shelfId: 'memories',
      provider: homeSeeAllMemoriesProvider,
      emptyText: l10n.homeMemoriesEmpty,
    );
  }
}
