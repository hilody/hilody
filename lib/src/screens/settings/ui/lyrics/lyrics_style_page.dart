import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/domain/lyrics_style.dart';
import '../../../../lyrics/domain/lyrics_style_choice.dart';
import '../../../../lyrics/state/lyrics_settings.dart';
import '../../../../lyrics/state/resolved_lyrics_style_provider.dart';
import '../../../../lyrics/ui/style/lyrics_style_look.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import 'lyrics_style_preview.dart';

final _log = Logger('settings.lyrics_style');

String lyricsStyleName(AppLocalizations l10n, LyricsStyle style) =>
    switch (style) {
      LyricsStyle.list => l10n.lyricsStyleList,
      LyricsStyle.chat => l10n.lyricsStyleChat,
      LyricsStyle.route => l10n.lyricsStyleRoute,
      LyricsStyle.code => l10n.lyricsStyleCode,
      LyricsStyle.dialog => l10n.lyricsStyleDialog,
    };

/// Settings › Lyrics › Lyrics style: one card per style, applied at once.
class LyricsStylePage extends ConsumerWidget {
  const LyricsStylePage({super.key});

  Future<void> _store(Future<void> write) async {
    try {
      await write;
    } on Object catch (e, st) {
      _log.warning('saving the lyrics style failed: $e', e, st);
    }
  }

  void _choose(BuildContext context, WidgetRef ref, LyricsStyle next) {
    final before = ref.read(lyricsStyleChoiceProvider);
    if (before == BuiltinLyricsStyle(next)) return;
    final l10n = AppLocalizations.of(context);
    // The snack bar may outlive this page.
    final style = ProviderScope.containerOf(context)
        .read(lyricsStyleChoiceProvider.notifier);
    unawaited(_store(style.set(BuiltinLyricsStyle(next))));
    showAppSnackBar(
      context,
      l10n.lyricsStyleUsing(lyricsStyleName(l10n, next)),
      actionLabel: l10n.settingsSeekBarColourUndo,
      onAction: () => unawaited(_store(style.set(before))),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final selected = ref.watch(resolvedLyricsStyleProvider).style;
    return SettingsScaffold(
      title: l10n.lyricsStyleSetting,
      parentPath: SettingsPaths.lyrics,
      maxWidth: KLayout.settingsWide,
      children: [
        SetupSection(
          title: Text(l10n.lyricsStyleBuiltIn),
          card: false,
          children: [
            KPreviewCardGroup<LyricsStyle>(
              selected: selected,
              onChanged: (next) => _choose(context, ref, next),
              options: [
                for (final style in LyricsStyle.values)
                  KPreviewOption(
                    value: style,
                    preview: LyricsStylePreview(style: style),
                    title: lyricsStyleName(l10n, style),
                    fullPicture: true,
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: KSpace.x3),
              child: Text(
                switch (selected) {
                  LyricsStyle.list => l10n.lyricsStyleListDesc,
                  LyricsStyle.chat => l10n.lyricsStyleChatDesc,
                  LyricsStyle.route => l10n.lyricsStyleRouteDesc,
                  LyricsStyle.code => l10n.lyricsStyleCodeDesc,
                  LyricsStyle.dialog => l10n.lyricsStyleDialogDesc,
                },
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        if (lyricsStyleLook(selected, const []).hints)
          SetupCard(
            children: [
              KSwitchRow(
                title: Text(l10n.lyricsStyleHint),
                subtitle: Text(l10n.lyricsStyleHintDesc),
                value: ref.watch(lyricsHintProvider),
                onChanged: (on) => unawaited(
                  _store(ref.read(lyricsHintProvider.notifier).set(on)),
                ),
              ),
            ],
          ),
        if (selected == LyricsStyle.chat)
          SetupCard(
            children: [
              KSwitchRow(
                title: Text(l10n.lyricsStyleReply),
                subtitle: Text(l10n.lyricsStyleReplyDesc),
                value: ref.watch(lyricsChatReplyProvider),
                onChanged: (on) => unawaited(
                  _store(ref.read(lyricsChatReplyProvider.notifier).set(on)),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
