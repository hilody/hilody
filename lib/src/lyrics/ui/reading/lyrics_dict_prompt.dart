import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/async/download_progress.dart';
import '../../../library/ui/downloads/download_status.dart';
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
  if (await catalog.download(lang)) return;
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
  // A download started on the prompt ends both in its caller and in the
  // listener; the later note replaces the earlier one in the same frame.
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
/// reappear. While the dictionary downloads it says how far it is and offers to
/// cancel. Tapping Download invokes [onDownload] when provided, or calls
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
        // A cancel, offered only before installing, can leave an older load
        // failure: not news.
        if (before == null ||
            before is DictError ||
            before is DictDownloading &&
                before.progress.stage != DownloadStage.installing) {
          return;
        }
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

    if (lang == ReadingLang.ko) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final name = lang == ReadingLang.ja
        ? l10n.lyricsReadingDictJa
        : l10n.lyricsReadingDictZh;
    final status = ref.watch(dictStatusProvider(lang)).asData?.value;
    final progress = status is DictDownloading ? status.progress : null;
    final failed = status is DictError && status.kind != DictErrorKind.cancelled
        ? status.kind
        : null;
    final message = switch (progress?.stage) {
      DownloadStage.waiting => l10n.lyricsReadingDictPromptWaiting(lang.name),
      DownloadStage.downloading => l10n.lyricsReadingDictPromptRunning(
        lang.name,
        ((progress!.fraction ?? 0) * 100).floor(),
      ),
      DownloadStage.installing => l10n.lyricsReadingDictPromptInstalling(
        lang.name,
      ),
      null when failed == DictErrorKind.network =>
        l10n.lyricsReadingDictPromptNetworkError,
      null when failed != null => l10n.lyricsReadingDictError,
      null when lang == ReadingLang.ja => l10n.lyricsReadingDictNoticeJa,
      null => l10n.lyricsReadingDictNoticeZh,
    };
    final dismiss = progress == null && failed == null
        ? TextButton(
            onPressed: () => _dismiss(ref, lang),
            style: TextButton.styleFrom(
              minimumSize: const Size(0, KLayout.compactButton),
              padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
            ),
            child: Text(l10n.lyricsReadingDictDismiss),
          )
        : null;
    final button = progress != null
        ? downloadRunningButton(
            l10n,
            progress,
            name: name,
            onCancel: () => ref.read(dictCatalogProvider).cancel(lang),
          )
        : KDownloadButton(
            icon: failed != null ? KIcons.refresh : KIcons.download,
            tooltip: failed != null
                ? l10n.downloadRetry(name)
                : '${l10n.lyricsReadingDictDownload} $name',
            onPressed: () => _download(context, ref, lang),
          );
    final text = Semantics(
      liveRegion: progress?.stage != DownloadStage.downloading,
      child: Text(
        message,
        style: lyricsNoteStyle(context)?.copyWith(
          color: failed != null ? scheme.error : null,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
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
              Expanded(child: text),
              if (!stacked) ...[
                const KGap(KSpace.x2),
                if (dismiss != null) ...[dismiss, const KGap(KSpace.x1)],
                button,
              ],
            ],
          ),
          if (stacked) ...[
            const KGap(KSpace.x1),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: KSpace.x2,
              runSpacing: KSpace.x1,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [?dismiss, button],
            ),
          ],
        ],
      ),
    );
  }
}
