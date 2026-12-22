import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/lyrics.dart';
import '../../state/reading/lyrics_reading_provider.dart';
import '../../state/reading/reading_settings.dart';
import '../lyrics_credit_line.dart';
import '../lyrics_gap_mark.dart';
import '../reading/reading_text_styles.dart';

/// Base width of the `m:ss` column at 100 % text scale.
const double lyricsStampWidth = 44;

/// All lines of [lyrics], built lazily: the lyrics area's plain style, with
/// an `m:ss` column and the music-note mark at instrumental gaps when
/// [stamps] is on (synced lyrics only). Without stamps a gap is the break
/// between two stanzas. Desktop lets the text be selected.
class FullLyricsLines extends ConsumerWidget {
  const FullLyricsLines({
    super.key,
    required this.lyrics,
    required this.stamps,
    required this.selectable,
    this.trackId,
  });

  final Lyrics lyrics;
  final bool stamps;
  final bool selectable;
  final TrackId? trackId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.bodyMedium!.copyWith(
      height: 1.5,
      color: scheme.onSurface,
    );
    final stampStyle = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final stampWidth = MediaQuery.textScalerOf(context).scale(lyricsStampWidth);
    final reading = ref
        .watch(lyricsReadingProvider((trackId: trackId, lyrics: lyrics)))
        .asData
        ?.value;
    final readingSize = ref.watch(readingSizeProvider);
    final lyricsLocale = readingLangLocale(
      ref.watch(lyricsDetectedLangProvider((trackId: trackId, lyrics: lyrics))),
    );
    final lineStyle = lyricsLocale == null
        ? style
        : style.copyWith(locale: lyricsLocale);
    final lines = lyrics.lines;
    final hasCredit = hasReadingCredit(reading?.source);
    final list = ListView.builder(
      padding: EdgeInsets.fromLTRB(
        KSpace.x6,
        KSpace.x3,
        KSpace.x6,
        KSpace.x6 + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: lines.length + (hasCredit ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == lines.length) {
          return LyricsCreditLine(
            readingSource: reading!.source,
            centered: false,
          );
        }
        final line = lines[i];
        final lineReading = line.isGap ? null : reading?.readingFor(line);
        final Widget text;
        if (line.isGap) {
          text = stamps
              ? Semantics(
                  label: l10n.lyricsGapLabel,
                  excludeSemantics: true,
                  child: LyricsGapMark(active: false, color: style.color!),
                )
              : SizedBox(height: style.fontSize! * 0.75);
        } else if (lineReading == null) {
          text = Text(line.text, style: lineStyle, locale: lyricsLocale);
        } else {
          final shown = lineReading.shownText(line.text);
          final mainLine = lineReading.hasRuby
              ? KRubyText(
                  shown,
                  spans: toKRubySpans(lineReading.ruby),
                  style: lineStyle,
                  locale: lyricsLocale,
                  readingScale: readingSize.lineScale,
                  rubyColor: scheme.onSurfaceVariant,
                )
              : Text(shown, style: lineStyle, locale: lyricsLocale);
          text = lineReading.hasText
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    mainLine,
                    Text(
                      lineReading.text!,
                      style: plainReadingLineStyle(context, style, readingSize),
                    ),
                  ],
                )
              : mainLine;
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: KSpace.x2),
          child: stamps
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(minWidth: stampWidth),
                      child: Padding(
                        padding: const EdgeInsets.only(
                          top: 3,
                          right: KSpace.x2,
                        ),
                        child: Text(
                          formatClock(line.time),
                          style: stampStyle,
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                    ),
                    Expanded(child: text),
                  ],
                )
              : text,
        );
      },
    );
    return selectable ? SelectionArea(child: list) : list;
  }
}
