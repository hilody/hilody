import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/scan/artist_split.dart';

/// The line the artist example splits (artist names, so not translated).
const String artistSplitExample =
    'Daft Punk feat. Pharrell Williams / Nile Rodgers';

/// The line the genre example splits (genre names, so not translated).
const String genreSplitExample = 'Indie Rock; Synth-Pop / R&B/Soul, Electronic';

/// Card "Example": [example] split by [rules] as they are now, plus a [note]
/// explaining how adding `,` or `&` interacts with Keep whole.
class SplitExampleCard extends StatelessWidget {
  const SplitExampleCard({
    super.key,
    required this.example,
    required this.rules,
    required this.note,
  });

  final String example;
  final ArtistSplitRules rules;
  final String note;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final names = splitArtists([example], rules: rules);
    return Material(
      color: scheme.surfaceContainerLow,
      shape: KShape.of(KRadius.lg),
      child: Padding(
        padding: const EdgeInsets.all(KSpace.x4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.settingsArtistSplitExample,
              style: textTheme.titleSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const KGap(KSpace.x2),
            Text.rich(
              TextSpan(
                style: textTheme.bodyLarge,
                children: [
                  for (final part in rules.segments(example))
                    if (part.separator)
                      WidgetSpan(
                        alignment: PlaceholderAlignment.baseline,
                        baseline: TextBaseline.alphabetic,
                        // The `WidgetSpan` already follows the text size.
                        child: MediaQuery.withNoTextScaling(
                          child: _SeparatorMark(part.text),
                        ),
                      )
                    else
                      TextSpan(text: part.text),
                ],
              ),
            ),
            const KGap(KSpace.x2),
            Wrap(
              spacing: KSpace.x2,
              runSpacing: KSpace.x2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(
                  KIcons.arrowForward,
                  size: KIconSize.xs,
                  color: scheme.onSurfaceVariant,
                ),
                for (final name in names) _NamePill(name),
              ],
            ),
            const KGap(KSpace.x3),
            Text.rich(
              _noteWithCode(
                note,
                textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                scheme,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// [note] with each standalone `,` or `&` (a token between spaces) shown as
/// code: monospace on the same highlight as the separators in the example.
TextSpan _noteWithCode(String note, TextStyle? style, ColorScheme scheme) {
  final token = RegExp(r'(?<=\s)[,&](?=\s)');
  final children = <InlineSpan>[];
  var from = 0;
  for (final m in token.allMatches(note)) {
    children.add(TextSpan(text: note.substring(from, m.start)));
    children.add(
      TextSpan(
        text: m.group(0),
        style: TextStyle(
          fontFamily: KFont.mono,
          fontFamilyFallback: KFont.monoFallback,
          color: scheme.primary,
          fontWeight: FontWeight.w700,
          backgroundColor: scheme.primary.withValues(alpha: 0.18),
        ),
      ),
    );
    from = m.end;
  }
  children.add(TextSpan(text: note.substring(from)));
  return TextSpan(style: style, children: children);
}

/// A separator the rules would split at, highlighted in the example line.
class _SeparatorMark extends StatelessWidget {
  const _SeparatorMark(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(KSpace.x1),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodyLarge
              ?.copyWith(color: scheme.primary, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

/// One resulting name: a small static pill (not a choice).
class _NamePill extends StatelessWidget {
  const _NamePill(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      shape: KShape.of(KRadius.full),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.x3,
          vertical: KSpace.x1,
        ),
        child: Text(
          name,
          style: Theme.of(context).textTheme.labelLarge
              ?.copyWith(color: scheme.onSecondaryContainer),
        ),
      ),
    );
  }
}
