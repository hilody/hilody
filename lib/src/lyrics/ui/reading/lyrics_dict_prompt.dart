import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../text/domain/dict_status.dart';
import '../../../text/domain/romanizer.dart';
import '../../../text/state/text_providers.dart';
import '../../state/reading/lyrics_reading_provider.dart';
import '../../state/reading/reading_settings.dart';
import '../lyrics_text_styles.dart';
import 'reading_names.dart';

/// Scale threshold above which action buttons move under the message text.
const double _stackScale = 1.5;

/// Downloads [lang] and says so when that failed, with a way to try again.
/// Takes no context: the lyrics may be closed by the time it ends.
Future<void> _downloadAndReport(
  DictCatalog catalog,
  ReadingLang lang,
  ScaffoldMessengerState messenger,
  AppLocalizations l,
) async {
  await catalog.download(lang);
  final status = catalog.statusOf(lang);
  if (status is DictError) _report(catalog, lang, status.kind, messenger, l);
}

void _report(
  DictCatalog catalog,
  ReadingLang lang,
  DictErrorKind kind,
  ScaffoldMessengerState messenger,
  AppLocalizations l,
) {
  if (!messenger.mounted) return;
  showAppSnackBarOn(
    messenger,
    readingDictErrorLabel(l, kind),
    actionLabel: l.lyricsStateRetry,
    onAction: () => unawaited(_downloadAndReport(catalog, lang, messenger, l)),
  );
}

/// One-time reminder strip shown above lyrics when kanji/hanzi readings need an
/// on-device dictionary that has not been downloaded yet.
///
/// Dismissing persists the per-language dismissal flag so the strip does not
/// reappear. While the dictionary downloads it says so in place of the buttons.
/// Tapping Download invokes [onDownload] when provided, or calls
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

  void _download(BuildContext context, WidgetRef ref, ReadingLang lang) {
    final callback = onDownload;
    if (callback != null) {
      callback(lang);
      return;
    }
    unawaited(
      _downloadAndReport(
        ref.read(dictCatalogProvider),
        lang,
        ScaffoldMessenger.of(context),
        AppLocalizations.of(context),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A dictionary that loads for the first time only when these lyrics are
    // read again fails after its download has ended.
    final read = ref.watch(lyricsEngineLangProvider(readingKey));
    if (read != null &&
        read.needsDictionary &&
        ref.watch(dictionariesPublishedProvider)) {
      ref.listen(dictStatusProvider(read), (previous, next) {
        final before = previous?.asData?.value;
        if (before == null || before is DictError) return;
        if (next.asData?.value case DictError(kind: DictErrorKind.loadFailed)) {
          _report(
            ref.read(dictCatalogProvider),
            read,
            DictErrorKind.loadFailed,
            ScaffoldMessenger.of(context),
            AppLocalizations.of(context),
          );
        }
      });
    }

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

    final status = ref.watch(dictStatusProvider(lang)).asData?.value;
    final busy = status is DictDownloading
        ? Text(
            readingDictBusyLabel(l10n, status.progress.fraction),
            style: lyricsNoteStyle(context),
          )
        : null;
    final dismiss = TextButton(
      onPressed: () => _dismiss(ref, lang),
      style: TextButton.styleFrom(
        minimumSize: const Size(0, KLayout.compactButton),
        padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
      ),
      child: Text(l10n.lyricsReadingDictDismiss),
    );
    final download = FilledButton.tonal(
      onPressed: () => _download(context, ref, lang),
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
                if (busy != null)
                  busy
                else ...[
                  dismiss,
                  const KGap(KSpace.x1),
                  download,
                ],
              ],
            ],
          ),
          if (stacked) ...[
            const KGap(KSpace.x1),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: KSpace.x2,
              runSpacing: KSpace.x1,
              children: busy != null ? [busy] : [dismiss, download],
            ),
          ],
        ],
      ),
    );
  }
}
