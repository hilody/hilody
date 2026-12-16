import 'package:material_ui/material_ui.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../l10n/gen/app_localizations.dart';

class SearchPage extends StatelessWidget {
  const SearchPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KEmptyPage(
      title: l10n.navSearch,
      icon: KIcons.search,
      message: l10n.emptySearch,
    );
  }
}
