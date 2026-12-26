import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/domain/lyrics_style.dart';
import '../../../../lyrics/domain/lyrics_style_choice.dart';
import '../../../../lyrics/state/lyrics_scene_provider.dart';
import '../../../../lyrics/state/lyrics_settings.dart';
import '../../../../lyrics/state/resolved_lyrics_style_provider.dart';
import '../../../../lyrics/ui/style/lyrics_style_look.dart';
import '../../../../plugins/domain/package/lyrics_spec.dart';
import '../../../../plugins/domain/skins/skin_parts.dart';
import '../../../../plugins/state/skins/installed_skin_lyrics_source.dart';
import '../../../skins/skin_paths.dart';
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

  void _choose(
    BuildContext context,
    WidgetRef ref,
    LyricsStyleChoice next,
    String name,
  ) {
    final before = ref.read(lyricsStyleChoiceProvider);
    if (before == next) return;
    final l10n = AppLocalizations.of(context);
    // The snack bar may outlive this page.
    final style = ProviderScope.containerOf(context)
        .read(lyricsStyleChoiceProvider.notifier);
    unawaited(_store(style.set(next)));
    showAppSnackBar(
      context,
      l10n.lyricsStyleUsing(name),
      actionLabel: l10n.settingsSeekBarColourUndo,
      onAction: () => unawaited(_store(style.set(before))),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final choice = ref.watch(lyricsStyleChoiceProvider);
    final resolved = ref.watch(resolvedLyricsStyleProvider);
    final selected = resolved.style;
    // Hidden until the app draws lyrics skins: no store, no skin cards.
    final parts = isDrawableSkinPart('lyrics');
    final installed = parts
        ? ref.watch(installedLyricsSkinsSourceProvider)
        : const AsyncData(<InstalledLyricsSkinRecord>[]);
    final skins = installed.value ?? const <InstalledLyricsSkinRecord>[];
    final loading = installed.isLoading && !installed.hasValue;
    final failed = ref.watch(lyricsSceneFailuresProvider);
    bool unreadable(InstalledLyricsSkinRecord skin) =>
        skin.spec == null || failed.contains(skin.scene?.id);
    final names = {
      for (final style in LyricsStyle.values)
        BuiltinLyricsStyle(style): lyricsStyleName(l10n, style),
    };
    final waiting = skins
        .where((s) => unreadable(s) && choice == SkinLyricsStyle(s.installId))
        .firstOrNull;
    void openStore() => unawaited(context.push(SkinPaths.storeFor('lyrics')));
    void openSkin(String id) =>
        unawaited(context.push(SkinPaths.previewInstalled(id, part: 'lyrics')));

    return SettingsScaffold(
      title: l10n.lyricsStyleSetting,
      parentPath: SettingsPaths.lyrics,
      maxWidth: KLayout.settingsWide,
      children: [
        SetupSection(
          title: Text(
            parts ? l10n.lyricsStyleSetting : l10n.lyricsStyleBuiltIn,
          ),
          card: false,
          action: parts
              ? TextButton(
                  onPressed: openStore,
                  child: Text(
                    l10n.skinsStoreButton,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                )
              : null,
          children: [
            KPreviewCardGroup<LyricsStyleChoice?>(
              selected: choice,
              onChanged: (next) {
                if (next == null) return;
                _choose(
                  context,
                  ref,
                  next,
                  names[next] ??
                      skins
                          .firstWhere(
                            (s) => next == SkinLyricsStyle(s.installId),
                          )
                          .name,
                );
              },
              addAction: parts && installed.hasValue && skins.isEmpty
                  ? KPreviewAddAction(
                      label: l10n.skinsAddCardLabel,
                      semanticLabel: l10n.skinsAddCardSemantics,
                      onTap: openStore,
                    )
                  : null,
              options: [
                for (final style in LyricsStyle.values)
                  KPreviewOption(
                    value: BuiltinLyricsStyle(style),
                    preview: LyricsStylePreview(style: style),
                    title: lyricsStyleName(l10n, style),
                    fullPicture: true,
                  ),
                for (final skin in skins)
                  KPreviewOption(
                    value: SkinLyricsStyle(skin.installId),
                    preview: _SkinPicture(skin: skin),
                    title: skin.name,
                    status: unreadable(skin)
                        ? (skin == waiting
                              ? l10n.skinsStateWaiting
                              : l10n.skinsStateUnreadable)
                        : skin.hasUpdate
                        ? l10n.skinsStateHasUpdate
                        : null,
                    unreadable: unreadable(skin),
                    onReselect: () => openSkin(skin.installId),
                  ),
                // Where the skins will be, while they are listed.
                if (loading)
                  const KPreviewOption(
                    value: null,
                    preview: SizedBox.shrink(),
                    title: '',
                    enabled: false,
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: KSpace.x3),
              child: Text(
                waiting != null
                    ? l10n.lyricsStyleUnreadableNote(waiting.name)
                    : switch (selected) {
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

/// The still preview picture a lyrics skin carries.
class _SkinPicture extends ConsumerWidget {
  const _SkinPicture({required this.skin});

  final InstalledLyricsSkinRecord skin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final path = dark
        ? skin.previewDark ?? skin.previewLight
        : skin.previewLight ?? skin.previewDark;
    final empty = Center(
      child: Icon(
        KIcons.imageOff,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
    final picture = path == null || skin.readPreview == null
        ? empty
        : switch (ref.watch(
            _pictureProvider((
              installId: skin.installId,
              spec: skin.spec,
              path: path,
            )),
          )) {
            AsyncData(value: final bytes?) => KPreviewImage(
              bytes: bytes,
              intrinsicSize: const Size(800, 320),
              height: 64,
              borderRadius: KRadius.sm,
              errorBuilder: (_, _, _) => empty,
            ),
            AsyncLoading() => const SizedBox.shrink(),
            _ => empty,
          };
    return ExcludeSemantics(
      child: SizedBox(height: 134, child: Center(child: picture)),
    );
  }
}

// The reader is new on every list; the manifest is new only with a new
// package, so the picture is read once per package.
final _pictureProvider = FutureProvider.autoDispose
    .family<Uint8List?, ({String installId, LyricsSpec? spec, String path})>((
      ref,
      key,
    ) async {
      final read = ref
          .read(installedLyricsSkinsSourceProvider)
          .value
          ?.where((s) => s.installId == key.installId)
          .firstOrNull
          ?.readPreview;
      return read?.call(key.path);
    });
