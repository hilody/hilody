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
    final status = state.hasError
        ? const DictError(DictErrorKind.unknown)
        : state.asData?.value ?? catalog.statusOf(lang);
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
        progress == null
            ? l.lyricsReadingDictBusy
            : '${l.lyricsReadingDictBusy} ${(100 * progress).round()}%',
      DictDownloaded(:final sizeBytes) =>
        '${l.lyricsReadingDictReady} · ${formatBytes(sizeBytes, l.localeName)}',
      DictError() => l.lyricsReadingDictError,
    };
    final ready = status is DictDownloaded;
    return SetupRowFrame(
      leading: const Icon(KIcons.dictionary),
      title: Text(japanese ? l.lyricsReadingDictJa : l.lyricsReadingDictZh),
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
              child: Text(
                ready ? l.settingsDataClear : l.lyricsReadingDictDownload,
              ),
            ),
    );
  }
}
