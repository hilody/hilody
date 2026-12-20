import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../media/domain/track_id.dart';
import '../domain/lyrics.dart';
import '../domain/reading/lyrics_reading.dart';
import '../state/translation/translation_credit_provider.dart';
import '../state/translation/translation_layout_provider.dart'
    show TranslationLayout;
import 'reading/reading_text_styles.dart';
import 'translation/translation_credit.dart';

/// Whether [source] carries an end-of-lyrics credit label (engine or plugin,
/// never inline T10 bracket annotations alone).
bool hasReadingCredit(ReadingSource? source) =>
    source != null && source is! InlineReadingSource;

/// Whether the lyrics list ends with a credit line: online lyrics name their
/// source, a shown translation names its maker, and active transliteration
/// names its engine or plugin reading source.
bool hasCreditItem(
  Lyrics lyrics,
  TranslationLayout? layout, {
  LyricsReading? reading,
}) =>
    lyrics.online != null ||
    layout != null ||
    hasReadingCredit(reading?.source);

/// The line after the last lyric line, on one line of text: where online
/// lyrics came from ("Lời: LRCLIB"), when a translation shows who made it
/// ("· Dịch bởi plugin · ngôn ngữ"), and when transliteration shows who
/// produced it ("· Phiên âm bởi …" / "· Phiên âm trên máy"). Local lyrics have
/// no "Lời: …" part.
///
/// Only a track with translation on ([translatedTrack] set) watches the
/// translation credit, which asks for the translation like any lyrics view;
/// lyrics with translation off start no translation work. Nothing is drawn
/// when there is nothing to say.
class LyricsCreditLine extends StatelessWidget {
  const LyricsCreditLine({
    super.key,
    required this.centered,
    this.sourceName,
    this.translatedTrack,
    this.readingSource,
  });

  /// The plugin the online lyrics came from; null for local lyrics.
  final String? sourceName;

  /// The track whose translation is on; null while translation is off.
  final TrackId? translatedTrack;

  /// Source of the active transliteration; null when no readings are shown.
  final ReadingSource? readingSource;

  final bool centered;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final source = sourceName == null
        ? null
        : l10n.lyricsCreditSource(sourceName!);
    final reading = readingSource == null
        ? null
        : readingCreditText(l10n, readingSource!);
    final track = translatedTrack;
    if (track == null) {
      return _CreditText(parts: [?source, ?reading], centered: centered);
    }
    return _WithTranslation(
      track: track,
      source: source,
      reading: reading,
      centered: centered,
    );
  }
}

class _WithTranslation extends ConsumerWidget {
  const _WithTranslation({
    required this.track,
    required this.source,
    required this.reading,
    required this.centered,
  });

  final TrackId track;
  final String? source;
  final String? reading;
  final bool centered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final credit = ref.watch(translationCreditProvider(track));
    final l10n = AppLocalizations.of(context);
    return _CreditText(
      parts: [
        ?source,
        if (credit != null) translationCreditText(l10n, credit),
        ?reading,
      ],
      centered: centered,
    );
  }
}

class _CreditText extends StatelessWidget {
  const _CreditText({required this.parts, required this.centered});

  final List<String> parts;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    if (parts.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x4),
      child: Text(
        parts.join(' · '),
        textAlign: centered ? TextAlign.center : TextAlign.start,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
