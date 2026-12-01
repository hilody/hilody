import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/state/online/lyrics_sources_provider.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import 'lyrics_display_section.dart';
import 'lyrics_find_section.dart';
import 'lyrics_soon_sections.dart';
import 'lyrics_sources_section.dart';
import 'lyrics_translation_section.dart';

/// Section id of the online sources in `/settings/lyrics?section=…`.
const String lyricsSettingsSourcesSection = 'sources';

/// Section id of the translation block in `/settings/lyrics?section=…`.
const String lyricsSettingsTranslationSection = 'translation';

/// Settings › Lyrics: live pickers and switches, the online sources, the
/// translation defaults, and a "coming soon" row for everything that waits
/// for the engine.
///
/// `?section=sources` scrolls to the online sources and `?section=translation`
/// to the translation block, pulsing it once; on desktop the keyboard focus
/// moves to its first row. The page waits for the sources rows first: their
/// height moves everything under them.
class LyricsSettingsPage extends ConsumerWidget {
  const LyricsSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return SettingsScaffold(
      title: l10n.settingsRootLyrics,
      parentPath: SettingsPaths.root,
      buildAll: true,
      revealable: true,
      revealReady: ref.watch(lyricsSourcesLoadedProvider),
      children: [
        const LyricsDisplaySection(),
        const LyricsFindSection(),
        const KRevealTarget(
          id: lyricsSettingsSourcesSection,
          child: LyricsSourcesSection(),
        ),
        lyricsWhereSection(context),
        const KRevealTarget(
          id: lyricsSettingsTranslationSection,
          child: LyricsTranslationSection(),
        ),
        lyricsSpeechSection(context),
      ],
    );
  }
}
