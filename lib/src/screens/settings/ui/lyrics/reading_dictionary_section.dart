import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/ui/info/song_info_formats.dart';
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
    final description = switch (status) {
      DictNotDownloaded(:final estimatedSizeBytes) => [
        l.lyricsReadingDictMissing,
        if (estimatedSizeBytes != null)
          l.lyricsReadingDictEstimate(
            formatBytes(estimatedSizeBytes, l.localeName),
          ),
        japanese ? l.lyricsReadingDictKana : l.lyricsReadingDictChinese,
      ].join(' · '),
      DictDownloading(:final progress) =>
        progress == null || !progress.isFinite
            ? l.lyricsReadingDictBusy
            : '${l.lyricsReadingDictBusy} ${l.settingsPercent((100 * progress).round())}',
      DictDownloaded(:final sizeBytes) =>
        '${l.lyricsReadingDictReady} · ${formatBytes(sizeBytes, l.localeName)}',
      DictError() => l.lyricsReadingDictError,
    };
    final ready = status is DictDownloaded;
    final title = japanese ? l.lyricsReadingDictJa : l.lyricsReadingDictZh;
    final action = ready ? l.settingsDataClear : l.lyricsReadingDictDownload;
    return SetupRowFrame(
      leading: const Icon(KIcons.dictionary),
      title: Text(title),
      subtitle: Text(
        description,
        style: status is DictError
            ? TextStyle(color: Theme.of(context).colorScheme.error)
            : null,
      ),
      trailing: status is DictDownloading
          ? null
          : FilledButton.tonal(
              onPressed: () =>
                  ready ? catalog.remove(lang) : catalog.download(lang),
              child: Text(action, semanticsLabel: '$action $title'),
            ),
    );
  }
}
