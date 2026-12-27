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
import '../../../../plugins/domain/package/image_header.dart';
import '../../../../plugins/domain/package/lyrics_spec.dart';
import '../../../../plugins/domain/skins/skin_parts.dart';
import '../../../../plugins/state/skins/installed_skin_lyrics_source.dart';
import '../../../skins/skin_paths.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import '../style_strip_section.dart';
import 'lyrics_display_section.dart';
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

/// The skin the lyrics are drawn with, null while a built-in style shows.
InstalledLyricsSkinRecord? _drawnSkin(WidgetRef ref) {
  final choice = ref.watch(lyricsStyleChoiceProvider);
  if (ref.watch(resolvedLyricsStyleProvider).skin == null ||
      choice is! SkinLyricsStyle) {
    return null;
  }
  return ref
      .watch(installedLyricsSkinsSourceProvider)
      .value
      ?.where((s) => s.installId == choice.installId)
      .firstOrNull;
}

/// The name of the style the lyrics show in: a drawn skin is named, not the
/// built-in style it draws over.
String lyricsStyleInUseName(WidgetRef ref, AppLocalizations l10n) =>
    _drawnSkin(ref)?.name ??
    lyricsStyleName(l10n, ref.watch(resolvedLyricsStyleProvider).style);

/// Settings › Appearance › Lyrics style: the styles in one row, applied at
/// once, then how any style shows the lyrics. With [all], the grid of every
/// style, which goes back once one is chosen.
class LyricsStylePage extends ConsumerWidget {
  const LyricsStylePage({super.key, this.all = false});

  final bool all;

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
    final ownWords = _drawnSkin(ref)?.description ?? '';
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
    void back() =>
        SettingsScaffold.back(context, ref, SettingsPaths.lyricsStyle);
    void choose(LyricsStyleChoice? next) {
      if (next == null) return;
      _choose(
        context,
        ref,
        next,
        names[next] ??
            skins.firstWhere((s) => next == SkinLyricsStyle(s.installId)).name,
      );
      if (all) back();
    }

    final options = [
      for (final style in LyricsStyle.values)
        KPreviewOption<LyricsStyleChoice?>(
          value: BuiltinLyricsStyle(style),
          preview: LyricsStylePreview(style: style),
          title: lyricsStyleName(l10n, style),
          onReselect: all ? back : null,
        ),
      for (final skin in skins)
        KPreviewOption<LyricsStyleChoice?>(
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
          onReselect: all && !unreadable(skin)
              ? back
              : () => openSkin(skin.installId),
        ),
    ];
    final addAction = parts && installed.hasValue && skins.isEmpty
        ? KPreviewAddAction(
            label: l10n.skinsAddCardLabel,
            semanticLabel: l10n.skinsAddCardSemantics,
            onTap: openStore,
          )
        : null;
    String position(String name, int index, int count) =>
        l10n.settingsStripPosition(name, index, count);

    if (all) {
      return SettingsScaffold(
        title: l10n.lyricsStyleAll,
        parentPath: SettingsPaths.lyricsStyle,
        maxWidth: KLayout.settingsWide,
        children: [
          KPreviewCardGroup<LyricsStyleChoice?>(
            tiles: true,
            chooseOnArrows: false,
            selected: choice,
            onChanged: choose,
            positionLabel: position,
            addAction: addAction,
            options: options,
          ),
        ],
      );
    }

    return SettingsScaffold(
      title: l10n.lyricsStyleSetting,
      parentPath: SettingsPaths.appearance,
      children: [
        StyleStripSection(
          title: l10n.lyricsStyleSetting,
          onSeeAll: () => context.push(SettingsPaths.lyricsStyleAll),
          showStore: parts,
          onStore: openStore,
          child: KPreviewStrip<LyricsStyleChoice?>(
            label: l10n.lyricsStyleSetting,
            positionLabel: position,
            scrollBackLabel: l10n.settingsStripBack,
            scrollForwardLabel: l10n.settingsStripForward,
            selected: choice,
            onChanged: choose,
            loading: loading,
            addAction: addAction,
            options: options,
            below: [
              StyleDescription(
                waiting != null
                    ? l10n.lyricsStyleUnreadableNote(waiting.name)
                    : ownWords.isNotEmpty
                    ? ownWords
                    : switch (selected) {
                        LyricsStyle.list => l10n.lyricsStyleListDesc,
                        LyricsStyle.chat => l10n.lyricsStyleChatDesc,
                        LyricsStyle.route => l10n.lyricsStyleRouteDesc,
                        LyricsStyle.code => l10n.lyricsStyleCodeDesc,
                        LyricsStyle.dialog => l10n.lyricsStyleDialogDesc,
                      },
              ),
              KDependentRows(
                visible: lyricsStyleLook(
                  selected,
                  const [],
                  skin: resolved.skin,
                ).hints,
                child: _ownSwitch(
                  KSwitchRow(
                    leading: const Icon(KIcons.lyricsHint),
                    title: Text(l10n.lyricsStyleHint),
                    subtitle: Text(l10n.lyricsStyleHintDesc),
                    switchLabel: l10n.lyricsStyleHint,
                    value: ref.watch(lyricsHintProvider),
                    onChanged: (on) => unawaited(
                      _store(ref.read(lyricsHintProvider.notifier).set(on)),
                    ),
                  ),
                ),
              ),
              KDependentRows(
                visible: selected == LyricsStyle.chat,
                child: _ownSwitch(
                  KSwitchRow(
                    leading: const Icon(KIcons.reply),
                    title: Text(l10n.lyricsStyleReply),
                    subtitle: Text(l10n.lyricsStyleReplyDesc),
                    switchLabel: l10n.lyricsStyleReply,
                    value: ref.watch(lyricsChatReplyProvider),
                    onChanged: (on) => unawaited(
                      _store(
                        ref.read(lyricsChatReplyProvider.notifier).set(on),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const LyricsDisplaySection(),
      ],
    );
  }
}

/// A switch of the style in use, under a line that parts it from the words
/// about the style.
Widget _ownSwitch(Widget row) => Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    // The theme's divider has no height of its own: the row would cover it.
    const Divider(
      height: 1,
      thickness: 1,
      indent: KSpace.x4,
      endIndent: KSpace.x4,
    ),
    row,
  ],
);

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
            AsyncData(value: final bytes?) => SizedBox.expand(
              child: KPreviewImage(
                bytes: bytes,
                intrinsicSize: _sizeOf(path, bytes),
                borderRadius: BorderRadius.zero,
                errorBuilder: (_, _, _) => empty,
              ),
            ),
            AsyncLoading() => const SizedBox.shrink(),
            _ => empty,
          };
    return picture;
  }
}

/// The size the picture says it has, so it is decoded at the size drawn.
/// Null (a header that cannot be read) decodes it as it is.
Size? _sizeOf(String path, Uint8List bytes) {
  final header = readImageHeader(path.split('/').last, bytes);
  return header.problem != null
      ? null
      : Size(header.width.toDouble(), header.height.toDouble());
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
