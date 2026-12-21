import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../text/domain/romanizer.dart';
import '../../../domain/lyrics_status.dart';
import '../../../domain/reading/reading_prefs.dart';
import '../../../state/reading/lyrics_reading_provider.dart';
import '../../../state/reading/reading_prefs_provider.dart';
import '../../../state/reading/reading_settings.dart';
import '../../../state/track_lyrics_providers.dart';
import '../../../state/translation/translation_settings.dart';
import 'translate_frame.dart';
import 'translate_page_parts.dart';
import 'translate_language_row.dart' show detectedLanguageName;

String readingStyleName(AppLocalizations l, ReadingLang lang, String style) =>
    switch ((lang, style)) {
      (ReadingLang.ja, 'furiganaAndRomaji') => l.lyricsReadingBoth,
      (ReadingLang.ja, 'furiganaOnly') => l.lyricsReadingFurigana,
      (ReadingLang.ja, 'romajiOnly') => l.lyricsReadingRomaji,
      (ReadingLang.zh, 'pinyinUnder') => l.lyricsReadingPinyinUnder,
      (ReadingLang.zh, 'pinyinAbove') => l.lyricsReadingPinyinAbove,
      (ReadingLang.zh, 'pinyinBoth') => l.lyricsReadingPinyinBoth,
      (ReadingLang.ko, 'romaja') => l.lyricsReadingRomaja,
      (_, 'off') => l.lyricsReadingNone,
      _ => style,
    };
String readingGlobalStyle(
  AppLocalizations l,
  ReadingPrefs p,
  ReadingLang lang,
) => switch (lang) {
  ReadingLang.ja => readingStyleName(l, lang, p.jaStyle.name),
  ReadingLang.zh => readingStyleName(l, lang, p.zhStyle.name),
  ReadingLang.ko => readingStyleName(l, lang, p.koStyle.name),
};

class TranslatePhoneticRow extends ConsumerWidget {
  const TranslatePhoneticRow({
    super.key,
    required this.trackId,
    required this.control,
  });
  final TrackId trackId;
  final TranslateModalControl control;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final shown = ref.watch(trackLyricsProvider(trackId));
    final lang = shown is LyricsShown
        ? ref.watch(lyricsDetectedLangProvider(shown.lyrics))
        : null;
    if (lang == null) return const SizedBox.shrink();
    final enabled = ref.watch(readingEnabledProvider);
    if (!enabled)
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TranslateSectionTitle(l.lyricsTranslatePhoneticSection),
          KListRow(
            leading: const Icon(KIcons.languages),
            title: Text(l.lyricsTranslatePhoneticOff),
            subtitle: Text(l.lyricsTranslatePhoneticOffDesc),
            trailing: const Icon(KIcons.chevronRight),
            onTap: () {
              control.closeAll(closeParent: true);
              GoRouter.of(context).go('/settings/lyrics/reading');
            },
          ),
        ],
      );
    final ReadingPrefs prefs =
        ref.watch(readingPrefsProvider((trackId, lang.bcp47))).asData?.value ??
        ref.watch(globalReadingPrefsProvider);
    final override = ref
        .watch(trackReadingOverrideProvider(trackId))
        .asData
        ?.value;
    final global = ref.read(globalReadingPrefsProvider);
    final style = switch (lang) {
      ReadingLang.ja => prefs.jaStyle.name,
      ReadingLang.zh => prefs.zhStyle.name,
      ReadingLang.ko => prefs.koStyle.name,
    };
    final active = prefs.isActiveFor(lang);
    final source = override?.source ?? global.source;
    Future<void> save(TrackReadingOverride value) async {
      final ok = await ref
          .read(readingPrefsStoreProvider)
          .setOverride(
            trackId,
            value,
            now: DateTime.now().millisecondsSinceEpoch,
          );
      if (!ok && context.mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.lyricsTranslatePhoneticSaveFailed)),
        );
      ref.invalidate(trackReadingOverrideProvider(trackId));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TranslateSectionTitle(l.lyricsTranslatePhoneticSection),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.x4,
            vertical: KSpace.x1,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  detectedLanguageName(l, lang.bcp47),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              KSwitch(
                value: active,
                semanticLabel: l.lyricsTranslatePhoneticTitle,
                onChanged: (v) => unawaited(
                  save(
                    TrackReadingOverride(
                      enabled: v,
                      style: override?.style,
                      source: override?.source,
                    ),
                  ),
                ),
              ),
              const KGap(KSpace.x2),
              Expanded(
                child: TextButton(
                  onPressed: active
                      ? () => unawaited(
                          showTranslateFrame(
                            context,
                            control,
                            (_) => TranslatePhoneticStylePage(
                              lang: lang,
                              style: style,
                              trackOverride: override,
                              onSave: save,
                            ),
                            stacked: true,
                          ),
                        )
                      : null,
                  child: Text(
                    readingStyleName(l, lang, style),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (active)
          KListRow(
            leading: Icon(
              source == ReadingSourceMode.onDeviceOnly
                  ? KIcons.phone
                  : KIcons.extension,
            ),
            title: Text(
              source == ReadingSourceMode.auto
                  ? l.lyricsReadingAuto
                  : l.lyricsReadingLocal,
            ),
            subtitle: Text(
              override?.source != null
                  ? l.lyricsTranslatePhoneticPerSong(
                      readingGlobalStyle(l, global, lang),
                    )
                  : l.lyricsTranslatePhoneticGlobal,
            ),
            trailing: const Icon(KIcons.chevronRight),
            onTap: () => unawaited(
              showTranslateFrame(
                context,
                control,
                (_) => TranslatePhoneticSourcePage(
                  source: source,
                  trackOverride: override,
                  onSave: save,
                ),
                stacked: true,
              ),
            ),
          ),
      ],
    );
  }
}

class _SettingsHintPage extends StatelessWidget {
  const _SettingsHintPage();
  @override
  Widget build(BuildContext context) => TranslatePageHeader(
    title: AppLocalizations.of(context).lyricsTranslatePhoneticSection,
    onClose: () => Navigator.of(context).pop(),
  );
}

class TranslatePhoneticStylePage extends StatelessWidget {
  const TranslatePhoneticStylePage({
    super.key,
    required this.lang,
    required this.style,
    required this.trackOverride,
    required this.onSave,
  });
  final ReadingLang lang;
  final String style;
  final TrackReadingOverride? trackOverride;
  final Future<void> Function(TrackReadingOverride) onSave;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final values = switch (lang) {
      ReadingLang.ja => JaReadingStyle.values,
      ReadingLang.zh => ZhReadingStyle.values,
      ReadingLang.ko => KoReadingStyle.values,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TranslatePageHeader(
          title: l.lyricsTranslatePhoneticStyleTitle,
          onClose: () => Navigator.of(context).pop(),
        ),
        for (final value in values)
          SelectionRow(
            title: Text(readingStyleName(l, lang, value.name)),
            selected: value.name == style,
            onTap: () async {
              await onSave(
                TrackReadingOverride(
                  enabled: trackOverride?.enabled ?? true,
                  style: value.name,
                  source: trackOverride?.source,
                ),
              );
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        if (trackOverride?.style != null)
          SelectionRow(
            title: Text(l.lyricsTranslatePhoneticReset),
            selected: false,
            subtitle: Text(l.lyricsTranslatePhoneticResetDesc),
            onTap: () async {
              await onSave(
                TrackReadingOverride(
                  enabled: trackOverride?.enabled,
                  source: trackOverride?.source,
                ),
              );
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        const KGap(KSpace.x2),
      ],
    );
  }
}

class TranslatePhoneticSourcePage extends StatelessWidget {
  const TranslatePhoneticSourcePage({
    super.key,
    required this.source,
    required this.trackOverride,
    required this.onSave,
  });
  final ReadingSourceMode source;
  final TrackReadingOverride? trackOverride;
  final Future<void> Function(TrackReadingOverride) onSave;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TranslatePageHeader(
          title: l.lyricsTranslatePhoneticSourceTitle,
          onClose: () => Navigator.of(context).pop(),
        ),
        TranslateCaption(l.lyricsReadingSourceHint),
        for (final value in ReadingSourceMode.values)
          KListRow(
            leading: Icon(
              value == ReadingSourceMode.onDeviceOnly
                  ? KIcons.phone
                  : KIcons.extension,
            ),
            title: Text(
              value == ReadingSourceMode.auto
                  ? l.lyricsReadingAuto
                  : value == ReadingSourceMode.onDeviceOnly
                  ? l.lyricsReadingLocal
                  : l.lyricsReadingAi,
            ),
            subtitle: Text(
              value == ReadingSourceMode.aiPlugin
                  ? l.appComingSoon
                  : value == ReadingSourceMode.auto
                  ? l.lyricsReadingAutoDesc
                  : l.lyricsReadingLocalDesc,
            ),
            enabled: value != ReadingSourceMode.aiPlugin,
            onTap: value == ReadingSourceMode.aiPlugin
                ? null
                : () async {
                    await onSave(
                      TrackReadingOverride(
                        enabled: trackOverride?.enabled ?? true,
                        style: trackOverride?.style,
                        source: value,
                      ),
                    );
                    if (context.mounted) Navigator.of(context).pop();
                  },
          ),
        if (trackOverride?.source != null)
          SelectionRow(
            title: Text(l.lyricsTranslatePhoneticReset),
            selected: false,
            onTap: () async {
              await onSave(
                TrackReadingOverride(
                  enabled: trackOverride?.enabled,
                  style: trackOverride?.style,
                ),
              );
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        const KGap(KSpace.x2),
      ],
    );
  }
}
