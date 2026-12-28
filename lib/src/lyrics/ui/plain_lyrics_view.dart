import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../media/domain/track_id.dart';
import '../../text/domain/romanizer.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_display_prefs.dart';
import '../state/reading/lyrics_reading_provider.dart';
import '../state/reading/reading_settings.dart';
import '../state/translation/translation_layout_provider.dart';
import '../state/translation/translation_settings.dart';
import 'lyrics_credit_line.dart';
import 'lyrics_text_styles.dart';
import 'reading/lyrics_dict_prompt.dart';
import 'reading/reading_text_styles.dart';
import 'style/lyrics_style_look.dart';
import 'translation/line_translation.dart';
import 'translation/shown_translation.dart';
import 'translation/translated_line_text.dart';
import 'translation/translation_text_styles.dart';

/// Unsynchronized lyrics: the whole text, smaller than synced lines, no
/// highlight, no auto-scroll, no seek. A note line says why. Lines are built
/// lazily, so a huge file never lays out as one block.
class PlainLyricsView extends ConsumerWidget {
  const PlainLyricsView({
    super.key,
    required this.lyrics,
    required this.lineSize,
    required this.sidePadding,
    required this.align,
    this.trackId,
    this.onDownloadDict,
    this.dictPrompt = true,
    this.look = plainLyricsLook,
    this.column = double.infinity,
  });

  final Lyrics lyrics;

  /// The synced line size with the user's font scale applied; the text is
  /// [KLyricsMetrics.plainScale] of it.
  final double lineSize;
  final double sidePadding;
  final LyricsAlign align;

  /// The track whose translation shows under each line; null shows none.
  final TrackId? trackId;

  /// Optional override callback when the user taps Download on the dictionary
  /// prompt; defaults to `dictCatalogProvider.download(lang)`.
  final void Function(ReadingLang lang)? onDownloadDict;

  /// Whether the notice about a missing dictionary may take room here.
  final bool dictPrompt;

  /// The lyrics style, for one that writes lines without times its own way,
  /// and the width of the column it may set them in.
  final LyricsStyleLook look;
  final double column;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textAlign = lyricsTextAlign(align);
    final lines = lyrics.lines;
    final id = trackId;
    final readingKey = (trackId: id, lyrics: lyrics);
    final layout = id == null ? null : ref.watch(translationLayoutProvider(id));
    final trSize = ref.watch(translationSizeProvider);
    final reading = ref.watch(lyricsReadingProvider(readingKey)).asData?.value;
    final readingSize = ref.watch(readingSizeProvider);
    final lyricsLocale = readingLangLocale(
      ref.watch(lyricsDetectedLangProvider(readingKey)),
    );
    return TranslationPresence(
      trackId: id,
      active: layout != null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              sidePadding,
              KSpace.x1,
              sidePadding,
              KSpace.x2,
            ),
            child: Row(
              spacing: KSpace.x2,
              children: [
                Icon(
                  KIcons.lyricsNote,
                  size: KIconSize.sm,
                  color: scheme.onSurfaceVariant,
                ),
                Expanded(
                  child: Text(
                    l10n.lyricsPlainNote,
                    style: lyricsNoteStyle(context),
                  ),
                ),
              ],
            ),
          ),
          if (dictPrompt)
            LyricsDictPrompt(
              readingKey: readingKey,
              sidePadding: sidePadding,
              onDownload: onDownloadDict,
            ),
          Expanded(
            child: look.plainFrame(
              sidePadding,
              // Under the frame: a style may paint a ground of its own.
              (end) => Builder(
                builder: (context) {
                  final scheme = Theme.of(context).colorScheme;
                  final style = lyricsPlainStyle(
                    context,
                    size: lineSize * KLyricsMetrics.plainScale,
                  );
                  final lineStyle = lyricsLocale == null
                      ? style
                      : style.copyWith(locale: lyricsLocale);
                  // Desktop platforms add a scrollbar; lyrics scroll without one.
                  return ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context)
                        .copyWith(scrollbars: false),
                    child: ListView.builder(
                      // Hand the first move to the page even in a single-update drag.
                      dragStartBehavior: KPullScope.maybeOf(context) != null
                          ? DragStartBehavior.down
                          : DragStartBehavior.start,
                      padding: EdgeInsets.fromLTRB(
                        look.plainPadding(sidePadding),
                        0,
                        end ?? look.plainPadding(sidePadding),
                        KSpace.x6 + MediaQuery.paddingOf(context).bottom,
                      ),
                      // Online, translated, or transliterated: one more item for credit.
                      itemCount:
                          lines.length +
                          (hasCreditItem(lyrics, layout, reading: reading)
                              ? 1
                              : 0),
                      itemBuilder: (context, i) {
                        if (i == lines.length) {
                          // A style whose rows run to the edges of the list leaves
                          // the margin of this line to it.
                          return Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal:
                                  sidePadding - look.plainPadding(sidePadding),
                            ),
                            child: LyricsCreditLine(
                              sourceName: lyrics.online?.providerName,
                              translatedTrack: layout == null ? null : id,
                              readingSource: reading?.source,
                              centered: align == LyricsAlign.center,
                            ),
                          );
                        }
                        final line = lines[i];
                        final text = line.text;
                        final lineReading = reading?.readingFor(line);
                        Widget? styled(LineTranslation? translation) =>
                            look.plainRow(
                              index: i,
                              line: line,
                              size: lineSize,
                              column: column,
                              trackId: id,
                              translation: translation,
                              reading: lineReading,
                              readingSize: readingSize,
                              locale: lyricsLocale,
                            );
                        if (look.ownPlainRows) {
                          return id == null || layout == null || text.isEmpty
                              ? styled(null)!
                              : TranslatedLineScope(
                                  trackId: id,
                                  line: line,
                                  layout: layout,
                                  builder: (context, translation) =>
                                      styled(translation)!,
                                );
                        }
                        return Padding(
                          padding: const EdgeInsets.only(bottom: KSpace.x3),
                          // A blank line is the break between two stanzas.
                          child: text.isEmpty
                              ? SizedBox(height: style.fontSize! * 0.75)
                              : id == null || layout == null
                              ? (lineReading == null
                                    ? Text(
                                        text,
                                        style: lineStyle,
                                        locale: lyricsLocale,
                                        textAlign: textAlign,
                                      )
                                    : DefaultTextStyle(
                                        style: style,
                                        textAlign: textAlign,
                                        child: TranslatedLineText(
                                          original: text,
                                          reading: lineReading,
                                          readingSize: readingSize,
                                          readingStyle: plainReadingLineStyle(
                                            context,
                                            style,
                                            readingSize,
                                          ),
                                          rubyColor: scheme.onSurfaceVariant,
                                          locale: lyricsLocale,
                                          textAlign: textAlign,
                                          duration: Duration.zero,
                                        ),
                                      ))
                              : TranslatedLineScope(
                                  trackId: id,
                                  line: line,
                                  layout: layout,
                                  builder: (context, translation) =>
                                      DefaultTextStyle(
                                        style: style,
                                        textAlign: textAlign,
                                        child: TranslatedLineText(
                                          original: text,
                                          translation: translation,
                                          translationStyle:
                                              plainTranslationStyle(
                                                context,
                                                style,
                                                trSize,
                                              ),
                                          originalStyle:
                                              plainReplacedOriginalStyle(
                                                context,
                                                style,
                                                trSize,
                                              ),
                                          reading: lineReading,
                                          readingSize: readingSize,
                                          readingStyle: plainReadingLineStyle(
                                            context,
                                            style,
                                            readingSize,
                                          ),
                                          rubyColor: scheme.onSurfaceVariant,
                                          locale: lyricsLocale,
                                          textAlign: textAlign,
                                          duration: Duration.zero,
                                        ),
                                      ),
                                ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
