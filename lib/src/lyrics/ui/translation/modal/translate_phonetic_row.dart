import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../domain/lyrics_status.dart';
import '../../../domain/reading/reading_prefs.dart';
import '../../../state/reading/ai_reading_providers.dart';
import '../../../state/reading/lyrics_reading_provider.dart';
import '../../../state/reading/reading_commands.dart';
import '../../../state/reading/reading_prefs_provider.dart';
import '../../../state/track_lyrics_providers.dart';
import '../../lyrics_plain_rows.dart';
import '../../reading/reading_names.dart';
import 'translate_frame.dart';
import 'translate_links.dart';
import 'translate_page_parts.dart';
import 'translate_phonetic_pages.dart';
import 'translate_reading_row.dart';
import 'translate_switch_row.dart';

/// The "Phiên âm" block of "Dịch lời" for Japanese, Chinese and Korean
/// lyrics: this song's switch and style, then its source. With
/// transliteration off in Settings only the row leading there.
class TranslatePhoneticRow extends ConsumerStatefulWidget {
  const TranslatePhoneticRow({super.key, required this.control});

  final TranslateModalControl control;

  @override
  ConsumerState<TranslatePhoneticRow> createState() =>
      _TranslatePhoneticRowState();
}

class _TranslatePhoneticRowState extends ConsumerState<TranslatePhoneticRow> {
  bool _failed = false;

  /// What the switch was last tapped to while that write is on its way, so a
  /// second tap before the stored value is back turns it back.
  bool? _asked;

  /// Turns this song from [active] to the other way; [fallback] is the style
  /// to store when turning on a song whose style is off.
  Future<void> _toggle(bool active, {Enum? fallback}) async {
    final next = !(_asked ?? active);
    _asked = next;
    final saved = await ref
        .read(readingCommandsProvider)
        .setTrackEnabled(
          widget.control.trackId,
          next,
          style: next ? fallback : null,
        );
    if (_asked == next) _asked = null;
    if (mounted) setState(() => _failed = !saved);
  }

  void _open(WidgetBuilder page) {
    // The page says for itself how its own write went.
    if (_failed) setState(() => _failed = false);
    unawaited(showTranslateFrame(context, widget.control, page, stacked: true));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final control = widget.control;
    final shown = ref.watch(trackLyricsProvider(control.trackId));
    if (shown is! LyricsShown) return const SizedBox.shrink();
    final key = (trackId: control.trackId, lyrics: shown.lyrics);
    final lang = ref.watch(lyricsReadingLangProvider(key));
    if (lang == null) return const SizedBox.shrink();
    // A reading shown as its plugin sent it has no style to choose.
    final styled = ref.watch(lyricsEngineLangProvider(key)) != null;
    final global = ref.watch(globalReadingPrefsProvider);
    final title = TranslateSectionTitle(l.lyricsTranslatePhoneticSection);
    if (!global.enabled) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          title,
          LyricsPlainRows(
            child: KListRow(
              leading: const Icon(KIcons.languages),
              title: Text(l.lyricsTranslatePhoneticOff),
              subtitle: Text(l.lyricsTranslatePhoneticOffDesc),
              onTap: () => openReadingSettings(context, ref, control),
            ),
          ),
        ],
      );
    }
    final stored = ref.watch(trackReadingOverrideProvider(control.trackId));
    // Nothing until this song's choice is read, so the values of every song
    // never flash first.
    if (!stored.hasValue && !stored.hasError) return const SizedBox.shrink();
    final own = stored.value ?? TrackReadingOverride.empty;
    final prefs = own.applyTo(global, trackLang: lang);
    final active = prefs.isActiveFor(lang);
    final chosen = readingStyleOf(prefs, lang);
    final fallback = readingStyleOf(ReadingPrefs.defaults, lang);
    // With the style off the button names what the switch would turn on.
    final styleOff = !prefs.copyWith(enabled: true).isActiveFor(lang);
    final style = readingStyleButtonName(l, styleOff ? fallback : chosen);
    final source = prefs.source;
    final name = readingLangName(l, lang);
    final sourceName = globalSourceName(
      l,
      global,
      ref.watch(readingPluginsProvider).value,
    );
    final scope = own.source != null || own.aiPlugin != null
        ? l.lyricsTranslatePhoneticPerSong(sourceName)
        : l.lyricsTranslatePhoneticGlobal;
    void openSource() =>
        _open((_) => TranslatePhoneticSourcePage(control: control));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title,
        TranslateSwitchRow(
          label: name,
          value: active,
          labelTooltip: l.lyricsTranslatePhoneticLanguageHint,
          switchLabel: l.lyricsTranslatePhoneticForSong,
          switchTooltip: l.lyricsTranslatePhoneticForSong,
          onChanged: (_) =>
              unawaited(_toggle(active, fallback: styleOff ? fallback : null)),
          choice: styled ? style : null,
          choiceLabel: '${l.lyricsTranslatePhoneticStyleTitle}: $style',
          onChoose: active
              ? () => _open(
                  (_) =>
                      TranslatePhoneticStylePage(control: control, lang: lang),
                )
              : null,
        ),
        if (_failed)
          TranslateCaption(l.lyricsTranslatePhoneticSaveFailed, error: true),
        if (active && source == ReadingSourceMode.aiPlugin)
          TranslateAiReadingRow(
            control: control,
            lyrics: shown.lyrics,
            choice: prefs.aiPlugin,
            scope: scope,
            onTap: openSource,
          )
        else if (active)
          LyricsPlainRows(
            child: KListRow(
              leading: Icon(readingSourceIcon(source)),
              title: Text(readingSourceShortName(l, source)),
              subtitle: Text(scope),
              trailing: const Icon(KIcons.chevronRight),
              onTap: openSource,
            ),
          ),
      ],
    );
  }
}
