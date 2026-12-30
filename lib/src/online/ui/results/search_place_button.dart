import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/covers/source_mark.dart';
import '../../domain/results/search_place.dart';

/// The end of the search field: the picture of the place searched now; a tap
/// opens the places.
class SearchPlaceButton extends StatelessWidget {
  const SearchPlaceButton({
    super.key,
    required this.place,
    required this.name,
    required this.onPressed,
  });

  final SearchPlace place;

  /// The place's name, for the tooltip and the screen reader.
  final String name;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => KIconButton(
    tooltip: AppLocalizations.of(context).searchPlaceButton(name),
    onPressed: onPressed,
    child: switch (place) {
      PluginPlace(:final installId) => SourceMark.plugin(
        installId,
        name,
        size: KIconSize.md,
      ),
      CloudPlace(:final accountUid) => SourceMark.cloud(
        accountUid,
        size: KIconSize.md,
        bare: true,
      ),
      AllPlaces() => const Icon(KIcons.online),
      LibraryPlace() => const Icon(KIcons.library),
    },
  );
}
