import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/browse/browse_items.dart';
import '../browse/group_play.dart';
import '../browse/library_labels.dart';
import '../browse/library_navigation.dart';
import '../library_locations.dart';
import '../menus/more_button.dart';
import '../menus/open_menu.dart';
import 'collection_parts.dart';

/// Language row: icon, display name, song count.
/// ▶ plays the whole language.
class LanguageTile extends ConsumerWidget {
  const LanguageTile({super.key, required this.language});

  final LanguageSummary language;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final name = languageDisplayName(l10n, language.code);
    void menu({bool viaKeyboard = false}) =>
        openLanguageMenu(context, language.code, viaKeyboard: viaKeyboard);
    return KContextRegion(
      onOpen: (at) => menu(viaKeyboard: at == null),
      child: KMediaCard(
        title: name,
        line2: l10n.librarySongCount(language.trackCount),
        leading: CategoryIcon.language(code: language.code),
        onAction: () => playLanguage(ref, context, language.code, name),
        actionLabel: l10n.libraryPlayAll,
        trailing: LibraryMoreButton(onPressed: menu),
        onTap: () =>
            openLibraryPage(context, LibraryLocations.language(language.code)),
      ),
    );
  }
}
