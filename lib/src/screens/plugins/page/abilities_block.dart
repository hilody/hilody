import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../online/domain/contract/online_capabilities.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/domain/package/plugin_manifest.dart';
import '../common/plugin_icon.dart';

/// "Plugin này làm được": one read-only row per role of the plugin, with what
/// its manifest says it can do in that role; nothing it lacks is named.
class AbilitiesBlock extends StatelessWidget {
  const AbilitiesBlock({super.key, required this.manifest});

  final PluginManifest manifest;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SetupSection(
      title: Text(l10n.pluginsPageAbilities),
      children: [
        for (final (icon, role, abilities) in _roles(l10n))
          SetupRowFrame(
            leading: Icon(icon),
            title: Text(role),
            subtitle: Text(abilities.join(' · ')),
          ),
      ],
    );
  }

  List<(IconData, String, List<String>)> _roles(AppLocalizations l10n) {
    final kind = manifest.kind;
    final glyph = PluginIcon.glyphOf(kind);
    final lyrics = [
      if (manifest.lyrics?.synced ?? false) l10n.pluginsAbilitySynced,
      if (manifest.lyrics?.wordTimed ?? false) l10n.pluginsAbilityWordTimed,
      if (manifest.lyrics?.romanized ?? false) l10n.lyricsSettingsRomanize,
    ];
    switch (kind) {
      case PluginKind.streaming:
        final can = OnlineCapabilities.fromScripts(manifest.scripts.keys);
        // A link is only opened when there is also a pattern to match it.
        final opensLinks = can.resolve && (manifest.regexp ?? '').isNotEmpty;
        return [
          (
            glyph,
            l10n.pluginsKindStreaming,
            [
              can.plays
                  ? l10n.pluginsAbilitySearchMusic
                  : l10n.pluginsAbilityViewOnly,
              if (can.home) l10n.pluginsAbilityDiscover,
              if (can.genre) l10n.onlineSourcesCapGenre,
              if (can.album) l10n.onlineKindAlbum,
              if (can.playlist) l10n.onlineKindPlaylist,
              if (can.artist) l10n.onlineKindArtist,
              if (can.radio) l10n.pluginsAbilityRadio,
              if (opensLinks) l10n.onlineOpenLink,
            ],
          ),
          if (manifest.scripts.containsKey('music.lyrics'))
            (
              KIcons.lyrics,
              l10n.pluginsKindLyrics,
              [l10n.pluginsAbilitySourceLyrics, ...lyrics],
            ),
        ];
      case PluginKind.lyrics:
        return [
          (
            glyph,
            l10n.pluginsKindLyrics,
            [l10n.pluginsAbilityFindLyrics, ...lyrics],
          ),
        ];
      case PluginKind.translate:
        return [
          (glyph, l10n.pluginsKindTranslate, [l10n.pluginsAbilityTranslate]),
        ];
      case PluginKind.aiTranslate:
        return [
          (glyph, l10n.pluginsKindTranslate, [l10n.pluginsAbilityTranslateAi]),
          if (manifest.romanize != null)
            (
              KIcons.dictionary,
              l10n.lyricsSettingsRomanize,
              [l10n.pluginsAbilityRomanizeAi],
            ),
        ];
      case PluginKind.metadata:
        return [
          (glyph, l10n.pluginsKindMetadata, [l10n.pluginsAbilityMetadata]),
        ];
      case PluginKind.aiChat:
        return [
          (glyph, l10n.pluginsKindAiChat, [l10n.pluginsAbilityAiChat]),
        ];
      case PluginKind.web:
        return [
          (glyph, l10n.pluginsKindWeb, [l10n.pluginsAbilityWeb]),
        ];
    }
  }
}
