import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/install_ops.dart';
import '../common/reason_box.dart';

/// Body of the "Gỡ {tên}?" confirm: who wrote it and which version, then what
/// goes and (for a lyrics, translate or music source plugin) what stays. Only
/// what is true now is listed; nothing else is promised.
class RemovePluginDetails extends StatelessWidget {
  const RemovePluginDetails({
    super.key,
    required this.preview,
    this.storageKb = 0,
    this.savedLyrics = 0,
    this.keepsLyrics = false,
    this.seekNote,
  });

  final RemovePreview preview;

  /// Size of the plugin's own storage in KB (it goes with the plugin).
  final int storageKb;

  /// Songs with lyrics saved from this plugin (they stay after the remove).
  final int savedLyrics;

  /// A music source with a `lyrics` script: its saved and pinned lyrics stay,
  /// which the "Vẫn giữ" box says in one more line.
  final bool keepsLyrics;

  /// Seek bar plugin in use: "Thanh tua về Vạch." and / or "★ về Thanh phẳng.".
  final String? seekNote;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final author = preview.author.isEmpty
        ? l10n.pluginsAuthorUnknown
        : preview.author;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: KSpace.x3,
      children: [
        Text(l10n.pluginsRemoveBy(author, preview.version)),
        ReasonBox(
          error: true,
          title: l10n.pluginsRemoveWillDelete,
          // A seek bar plugin is its package only: no settings, storage or log.
          lines: preview.kind == PluginKind.seekbar
              ? [l10n.pluginsRemovePackage]
              : [
                  l10n.pluginsRemoveCode,
                  l10n.pluginsRemoveSettings,
                  l10n.pluginsRemoveStorage(storageKb),
                  l10n.pluginsRemoveLog,
                ],
        ),
        if (seekNote != null) Text(seekNote!),
        if (preview.kind == PluginKind.lyrics)
          ReasonBox(
            error: false,
            title: l10n.pluginsRemoveKeep,
            lines: [
              savedLyrics > 0
                  ? l10n.pluginsRemoveKeepLyrics(savedLyrics)
                  : l10n.pluginsRemoveKeepPinned,
              l10n.pluginsRemoveKeepLrc,
            ],
          ),
        if (preview.kind == PluginKind.streaming)
          ReasonBox(
            error: false,
            title: l10n.pluginsRemoveKeep,
            lines: [
              preview.fromRepository
                  ? l10n.pluginsRemoveKeepSongsAgain
                  : l10n.pluginsRemoveKeepSongs,
              l10n.pluginsRemoveKeepCovers,
              if (keepsLyrics)
                savedLyrics > 0
                    ? l10n.pluginsRemoveKeepLyrics(savedLyrics)
                    : l10n.pluginsRemoveKeepPinned,
            ],
          ),
        if (preview.kind == PluginKind.aiChat)
          ReasonBox(
            error: false,
            title: l10n.pluginsRemoveKeep,
            lines: [l10n.aiSetRemoveKeepChats],
          ),
        if (preview.kind == PluginKind.translate ||
            preview.kind == PluginKind.aiTranslate)
          ReasonBox(
            error: false,
            title: l10n.pluginsRemoveKeep,
            lines: [l10n.pluginsRemoveKeepTranslations],
          ),
      ],
    );
  }
}
