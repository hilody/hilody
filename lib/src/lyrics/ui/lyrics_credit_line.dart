import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../media/domain/track_id.dart';
import '../domain/lyrics.dart';
import '../state/translation/translation_credit_provider.dart';
import '../state/translation/translation_layout_provider.dart'
    show TranslationLayout;
import 'translation/translation_credit.dart';

/// Whether the lyrics list ends with a credit line: online lyrics name their
/// source, and a shown translation names its maker.
bool hasCreditItem(Lyrics lyrics, TranslationLayout? layout) =>
    lyrics.online != null || layout != null;

/// The line after the last lyric line, on one line of text: where online
/// lyrics came from ("Lời: LRCLIB") and, when a translation shows, who made
/// it ("· Dịch bởi plugin · ngôn ngữ"). Local lyrics have no "Lời: …" part.
///
/// The source part is plain text. Only a track with translation on
/// ([translatedTrack] set) watches the translation credit, which asks for the
/// translation like any lyrics view; lyrics with translation off start no
/// translation work. Nothing is drawn when there is nothing to say.
class LyricsCreditLine extends StatelessWidget {
  const LyricsCreditLine({
    super.key,
    required this.centered,
    this.sourceName,
    this.translatedTrack,
  });

  /// The plugin the online lyrics came from; null for local lyrics.
  final String? sourceName;

  /// The track whose translation is on; null while translation is off.
  final TrackId? translatedTrack;

  final bool centered;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final source = sourceName == null
        ? null
        : l10n.lyricsCreditSource(sourceName!);
    final track = translatedTrack;
    if (track == null) {
      return _CreditText(parts: [?source], centered: centered);
    }
    return _WithTranslation(track: track, source: source, centered: centered);
  }
}

class _WithTranslation extends ConsumerWidget {
  const _WithTranslation({
    required this.track,
    required this.source,
    required this.centered,
  });

  final TrackId track;
  final String? source;
  final bool centered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final credit = ref.watch(translationCreditProvider(track));
    final l10n = AppLocalizations.of(context);
    return _CreditText(
      parts: [?source, if (credit != null) translationCreditText(l10n, credit)],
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
