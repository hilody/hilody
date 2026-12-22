import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/ui/downloads/download_status.dart';
import '../../../../library/ui/info/song_info_formats.dart';
import '../../../../lyrics/ui/reading/reading_names.dart';
import '../../../../text/domain/dict_status.dart';
import '../../../../text/domain/romanizer.dart';
import '../../../../text/state/text_providers.dart';

class ReadingDictionarySection extends StatelessWidget {
  const ReadingDictionarySection({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return SetupSection(
      title: Text(l.lyricsReadingDicts),
      hint: l.lyricsReadingDictHint,
      hintTitle: l.lyricsReadingDicts,
      hintTooltip: l.settingsSectionHintTooltip(l.lyricsReadingDicts),
      children: const [
        _DictionaryRow(ReadingLang.ja),
        _DictionaryRow(ReadingLang.zh),
      ],
    );
  }
}

class _DictionaryRow extends ConsumerWidget {
  const _DictionaryRow(this.lang);
  final ReadingLang lang;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final catalog = ref.watch(dictCatalogProvider);
    final state = ref.watch(dictStatusProvider(lang));
    final current = state.hasError
        ? const DictError(DictErrorKind.unknown)
        : state.asData?.value ?? catalog.statusOf(lang);
    final status = current == const DictError(DictErrorKind.cancelled)
        ? const DictNotDownloaded()
        : current;
    final japanese = lang == ReadingLang.ja;
    final title = japanese ? l.lyricsReadingDictJa : l.lyricsReadingDictZh;
    final Widget description;
    final Widget button;
    switch (status) {
      case DictNotDownloaded(:final estimatedSizeBytes):
        description = Text(
          [
            if (estimatedSizeBytes != null)
              formatBytes(estimatedSizeBytes, l.localeName),
            japanese ? l.lyricsReadingDictKana : l.lyricsReadingDictChinese,
          ].join(' · '),
        );
        button = KDownloadButton(
          icon: KIcons.download,
          tooltip: '${l.lyricsReadingDictDownload} $title',
          onPressed: () => catalog.download(lang),
        );
      case DictDownloading(:final progress):
        description = DownloadStatusText(progress);
        button = downloadRunningButton(
          l,
          progress,
          name: title,
          onCancel: () => catalog.cancel(lang),
        );
      case DictDownloaded(:final sizeBytes):
        description = Text(
          '${l.lyricsReadingDictReady} · '
          '${formatBytes(sizeBytes, l.localeName)}',
        );
        button = KDownloadButton(
          icon: KIcons.delete,
          tooltip: '${l.settingsDataClear} $title',
          emphasis: KIconEmphasis.normal,
          onPressed: () => catalog.remove(lang),
        );
      case DictError(:final kind):
        description = Semantics(
          liveRegion: true,
          child: Text(
            readingDictErrorLabel(l, kind),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        );
        button = KDownloadButton(
          icon: KIcons.refresh,
          tooltip: l.downloadRetry(title),
          onPressed: () => catalog.download(lang),
        );
    }
    return SetupRowFrame(
      leading: const Icon(KIcons.dictionary),
      title: Text(title),
      subtitle: description,
      contentPadding: const EdgeInsets.fromLTRB(
        KSpace.x4,
        KSpace.x2,
        KSpace.x2,
        KSpace.x2,
      ),
      trailing: button,
    );
  }
}
