import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../library_settings_links.dart';

/// Shown instead of every list when the library holds no visible track.
/// "Chọn thư mục nhạc" opens Settings › Library at the music folders.
class LibraryEmptyState extends StatelessWidget {
  const LibraryEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KEmpty(
      aboveDock: true,
      icon: KIcons.library,
      title: l10n.libraryEmptyTitle,
      message: l10n.libraryEmptyMessage,
      actions: [
        FilledButton(
          onPressed: () => openLibrarySettings(context, folders: true),
          child: Text(l10n.libraryChooseFolders),
        ),
      ],
    );
  }
}
