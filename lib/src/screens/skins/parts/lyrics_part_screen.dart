import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../lyrics/domain/lyrics_style.dart';
import '../../../lyrics/domain/lyrics_style_choice.dart';
import '../../../lyrics/state/lyrics_scene_provider.dart';
import '../../../lyrics/state/lyrics_settings.dart';
import '../../../lyrics/state/resolved_lyrics_style_provider.dart';
import '../../../lyrics/ui/style/scene_layer.dart' show LyricsSceneScope;
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../../plugins/domain/skins/skin_manifest.dart';
import '../../../plugins/state/skins/installed_skin_lyrics_source.dart';
import '../../../plugins/state/skins/skin_views_provider.dart';
import '../../settings/settings_routes.dart';
import '../../settings/ui/lyrics/lyrics_style_page.dart' show lyricsStyleName;
import '../../settings/ui/appearance/seek_bar_preview_clock.dart';
import '../preview/lyrics_preview_frame.dart';
import '../preview/lyrics_preview_sample.dart';
import '../preview/lyrics_preview_stage.dart';
import '../preview/skin_preview_capture.dart';
import 'skin_part_preview.dart';
import 'skin_part_screen.dart';

/// The lyrics part: choosing a skin is choosing the lyrics style.
class LyricsPartScreen extends SkinPartScreen {
  const LyricsPartScreen();

  @override
  String get name => 'lyrics';

  @override
  String get settingsPath => SettingsPaths.lyricsStyle;

  @override
  String kindLabel(AppLocalizations l10n) => l10n.skinsFilterKindLyrics;

  @override
  String onlyLabel(AppLocalizations l10n) => l10n.skinsPreviewOnlyLyrics;

  @override
  String inUseLine(AppLocalizations l10n) => l10n.skinsPreviewLyricsInUse;

  @override
  String usedOfSet(
    AppLocalizations l10n,
    String name, {
    required bool randomOff,
  }) => l10n.skinsUsingLyricsOfSet(name);

  @override
  bool watchInUse(Ref ref, String installId) =>
      ref.watch(lyricsStyleChoiceProvider) == SkinLyricsStyle(installId);

  @override
  SkinPartPreview? previewOf(SkinManifest manifest, LyricsSceneFiles? files) =>
      switch (manifest.specOf<LyricsSpec>()) {
        null => null,
        final spec => _LyricsPartPreview(spec, files),
      };

  Future<void> _write(ProviderContainer container, LyricsStyleChoice next) =>
      container.read(lyricsStyleChoiceProvider.notifier).set(next);

  @override
  SkinUsed? use(ProviderContainer container, String installId) {
    final before = container.read(lyricsStyleChoiceProvider);
    final next = SkinLyricsStyle(installId);
    if (before == next) return null;
    logSkinWrite('choosing lyrics skin', _write(container, next));
    return SkinUsed(
      message: (l10n, name) => l10n.lyricsStyleUsing(name),
      undo: () {
        // A later choice stays.
        if (container.read(lyricsStyleChoiceProvider) != next) return;
        logSkinWrite('undoing lyrics skin choice', _write(container, before));
      },
    );
  }

  @override
  SkinUsed? Function(String installId) beforeInstall(
    ProviderContainer container,
  ) {
    final atStart = container.read(lyricsStyleChoiceProvider);
    return (installId) => container.read(lyricsStyleChoiceProvider) == atStart
        ? use(container, installId)
        : null;
  }

  @override
  SkinRemovalPlan planRemoval(ProviderContainer container, String installId) {
    final chosen = SkinLyricsStyle(installId);
    // Now: the skin's kind is gone with it.
    final kind = container
        .read(installedSkinsProvider)
        .value
        ?.where((v) => v.installId == installId)
        .firstOrNull
        ?.manifest
        ?.specOf<LyricsSpec>()
        ?.kind;
    final base = kind == null ? LyricsStyle.list : lyricsSkinBaseStyle(kind);
    String note(AppLocalizations l10n) =>
        l10n.skinsRemoveLyrics(lyricsStyleName(l10n, base));
    final inUse = container.read(lyricsStyleChoiceProvider) == chosen;
    return SkinRemovalPlan(
      note: (l10n) => inUse ? note(l10n) : null,
      apply: () async {
        // Read again: the dialog was open for a while.
        if (container.read(lyricsStyleChoiceProvider) != chosen) {
          return (_) => null;
        }
        try {
          await _write(container, BuiltinLyricsStyle(base));
        } on Object catch (e) {
          logSkinWrite('resetting the lyrics style', Future.error(e));
          return (_) => null;
        }
        return note;
      },
    );
  }
}

class _LyricsPartPreview extends SkinPartPreview {
  const _LyricsPartPreview(this.spec, this.files);

  final LyricsSpec spec;

  /// The pictures of a scene; null for the other kinds.
  final LyricsSceneFiles? files;

  @override
  String get part => 'lyrics';

  @override
  Duration get length => lyricsPreviewLength;

  @override
  bool watchLoading(WidgetRef ref) =>
      files != null &&
      ref.watch(
        lyricsSkinSlowProvider.select((slow) => slow.contains(files!.id)),
      );

  @override
  Widget stage({
    required bool translated,
    required SeekPreviewClock clock,
    required String cover,
    required String artist,
  }) {
    final stage = LyricsPreviewStage(
      spec: spec,
      translated: translated,
      clock: clock,
      cover: cover,
      artist: artist,
    );
    return files == null
        ? stage
        : LyricsSceneScope(files: files!, child: stage);
  }

  @override
  Future<SkinPreviewPngPair> capture(ui.FlutterView? view) =>
      captureLyricsPreviewPair(spec, files: files, view: view);
}
