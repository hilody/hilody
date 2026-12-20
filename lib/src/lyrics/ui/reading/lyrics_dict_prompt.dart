import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../text/domain/romanizer.dart';
import '../../../text/state/text_providers.dart';
import '../../state/reading/lyrics_reading_provider.dart';
import '../../state/reading/reading_settings.dart';
import '../lyrics_text_styles.dart';

/// Scale threshold above which action buttons move under the message text.
const double _stackScale = 1.5;

/// One-time reminder strip shown above lyrics when kanji/hanzi readings need an
/// on-device dictionary that has not been downloaded yet.
///
/// Dismissing persists the per-language dismissal flag so the strip does not
/// reappear. Tapping Download invokes [onDownload] when provided, or calls
/// `dictCatalogProvider.download(lang)`.
class LyricsDictPrompt extends ConsumerWidget {
  const LyricsDictPrompt({
    super.key,
    required this.readingKey,
    required this.sidePadding,
    this.onDownload,
  });

  final LyricsReadingKey readingKey;
  final double sidePadding;
  final void Function(ReadingLang lang)? onDownload;

  void _dismiss(WidgetRef ref, ReadingLang lang) {
    switch (lang) {
      case ReadingLang.ja:
        unawaited(
          ref.read(readingJaDictPromptDismissedProvider.notifier).set(true),
        );
      case ReadingLang.zh:
        unawaited(
          ref.read(readingZhDictPromptDismissedProvider.notifier).set(true),
        );
      case ReadingLang.ko:
        break;
    }
  }

  void _download(WidgetRef ref, ReadingLang lang) {
    final callback = onDownload;
    if (callback != null) {
      callback(lang);
      return;
    }
    unawaited(ref.read(dictCatalogProvider).download(lang));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(lyricsDictPromptProvider(readingKey));
    if (lang == null) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final message = switch (lang) {
      ReadingLang.ja => l10n.lyricsReadingDictNoticeJa,
      ReadingLang.zh => l10n.lyricsReadingDictNoticeZh,
      ReadingLang.ko => '',
    };
    if (message.isEmpty) return const SizedBox.shrink();

    final dismiss = TextButton(
      onPressed: () => _dismiss(ref, lang),
      style: TextButton.styleFrom(
        minimumSize: const Size(0, KLayout.compactButton),
        padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
      ),
      child: Text(l10n.lyricsReadingDictDismiss),
    );
    final download = FilledButton.tonal(
      onPressed: () => _download(ref, lang),
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, KLayout.compactButton),
        padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
      ),
      child: Text(l10n.lyricsReadingDictDownload),
    );

    final baseSize = Theme.of(context).textTheme.bodyMedium!.fontSize!;
    final stacked =
        MediaQuery.textScalerOf(context).scale(baseSize) / baseSize >=
        _stackScale;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        sidePadding,
        KSpace.x1,
        sidePadding,
        KSpace.x2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                KIcons.dictionary,
                size: KIconSize.sm,
                color: scheme.onSurfaceVariant,
              ),
              const KGap(KSpace.x2),
              Expanded(child: Text(message, style: lyricsNoteStyle(context))),
              if (!stacked) ...[
                const KGap(KSpace.x2),
                dismiss,
                const KGap(KSpace.x1),
                download,
              ],
            ],
          ),
          if (stacked) ...[
            const KGap(KSpace.x1),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: KSpace.x2,
              runSpacing: KSpace.x1,
              children: [dismiss, download],
            ),
          ],
        ],
      ),
    );
  }
}
