import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../lyric_sweep.dart';
import '../reading/reading_text_styles.dart' show toKRubySpans;
import 'dialog_box.dart';
import 'dialog_skin.dart';
import 'lyrics_style_look.dart';

/// Finds the tinted box of the sung line's row (tests read it).
const Key dialogLogCurrentKey = ValueKey('dialog-log-current');

const double _textSize = 15;

/// The row of one line in the log: its words whole, never typed, with its
/// time. It takes no press while the log is closed, and its height is the same
/// open and closed.
class DialogLogRow extends StatelessWidget {
  const DialogLogRow({
    super.key,
    required this.parts,
    required this.open,
    required this.shown,
    required this.hidden,
    this.drawing = const DialogDrawing(),
  });

  final DialogDrawing drawing;

  final LyricsRowParts parts;
  final ValueListenable<bool> open;

  /// The line shown for the one the song is at.
  final int Function(int active) shown;

  /// A stretch too short to be a row.
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    if (hidden) return const SizedBox.shrink();
    final row = RepaintBoundary(
      child: ListenableBuilder(
        listenable: parts.active,
        builder: (context, _) => _row(context, shown(parts.active.value)),
      ),
    );
    return ValueListenableBuilder<bool>(
      valueListenable: open,
      builder: (context, open, child) => IgnorePointer(
        ignoring: !open,
        child: ExcludeFocus(excluding: !open, child: child!),
      ),
      child: row,
    );
  }

  Widget _row(BuildContext context, int current) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final line = parts.line;
    final sung = current == parts.index;
    final reading = parts.reading;
    final translation = parts.translation;
    final translated = translation?.text;
    final replace = translated != null && translation!.replace;
    final original = reading?.shownText(line.text) ?? line.text;
    final style = dialogTextStyle(
      context,
      _textSize * drawing.type.scale,
      parts.locale,
      weight: drawing.rowWeight,
    );
    final sub = dialogSubStyle(context, scale: drawing.subScale);
    final text = line.isGap ? '• • •' : (replace ? translated : original);

    final words = !line.isGap && !replace && reading != null && reading.hasRuby
        ? KRubyText(
            original,
            spans: toKRubySpans(reading.ruby),
            style: style,
            locale: parts.locale,
            textDirection: lyricDirectionOf(original),
          )
        : Text(
            text,
            style: style,
            textDirection: replace && translation.rtl
                ? TextDirection.rtl
                : lyricDirectionOf(text),
          );
    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: KSpace.x3,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (replace)
                Text(
                  original,
                  style: sub,
                  textDirection: lyricDirectionOf(original),
                ),
              words,
              if (!line.isGap) ...[
                if (reading != null && reading.hasText)
                  Text(reading.text!, style: sub),
                if (!replace && translated != null)
                  Text(
                    translated,
                    style: sub,
                    textDirection: translation!.rtl ? TextDirection.rtl : null,
                  ),
              ],
            ],
          ),
        ),
        Text(formatClock(line.time), style: sub.copyWith(fontSize: 12)),
      ],
    );
    final label = line.isGap
        ? AppLocalizations.of(context).lyricsGapLabel
        : translated == null
        ? original
        : '$original, $translated';
    return Semantics(
      container: true,
      button: true,
      selected: sung,
      label: label,
      onTap: parts.onTap,
      onTapHint: AppLocalizations.of(context)
          .lyricsSeekHint(formatClock(line.time)),
      child: ExcludeSemantics(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: dialogMaxWidth),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
              child: InkWell(
                onTap: parts.onTap,
                excludeFromSemantics: true,
                borderRadius: KRadius.sm,
                child: DecoratedBox(
                  key: sung ? dialogLogCurrentKey : null,
                  decoration: sung
                      ? BoxDecoration(
                          color: scheme.onSurface.withValues(alpha: .14),
                          border: Border(
                            left: BorderSide(color: scheme.primary, width: 4),
                          ),
                        )
                      : const BoxDecoration(),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KSpace.x3,
                        vertical: KSpace.x2,
                      ),
                      child: content,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
