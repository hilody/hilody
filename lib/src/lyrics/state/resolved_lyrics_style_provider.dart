import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../plugins/domain/package/lyrics_spec.dart';
import '../../plugins/state/skins/installed_skin_lyrics_source.dart';
import '../domain/lyrics_style.dart';
import '../domain/lyrics_style_choice.dart';
import 'lyrics_scene_provider.dart';
import 'lyrics_settings.dart';

/// The built-in style a lyrics skin draws over. A scrolling scene has none of
/// its own, so without it the lines are the list.
LyricsStyle lyricsSkinBaseStyle(LyricsSkinKind kind) => switch (kind) {
  LyricsSkinKind.chat => LyricsStyle.chat,
  LyricsSkinKind.route => LyricsStyle.route,
  LyricsSkinKind.scene => LyricsStyle.list,
  LyricsSkinKind.code => LyricsStyle.code,
  LyricsSkinKind.dialog => LyricsStyle.dialog,
};

/// What the chosen style draws.
class ResolvedLyricsStyle {
  const ResolvedLyricsStyle(this.style, {this.skin, this.pending = false});

  final LyricsStyle style;

  /// The skin whose colours and font go over [style]; null for a built-in.
  final LyricsSpec? skin;

  /// The chosen skin is still being listed: draw nothing yet.
  final bool pending;

  @override
  bool operator ==(Object other) =>
      other is ResolvedLyricsStyle &&
      other.style == style &&
      identical(other.skin, skin) &&
      other.pending == pending;

  @override
  int get hashCode => Object.hash(style, identityHashCode(skin), pending);
}

/// The stored choice against the installed skins. A chosen skin that cannot be
/// read, or is gone, shows the list and keeps the stored choice.
final resolvedLyricsStyleProvider = Provider<ResolvedLyricsStyle>((ref) {
  switch (ref.watch(lyricsStyleChoiceProvider)) {
    case BuiltinLyricsStyle(:final style):
      return ResolvedLyricsStyle(style);
    case SkinLyricsStyle(:final installId):
      final installed = ref.watch(installedLyricsSkinsSourceProvider);
      if (installed.isLoading && !installed.hasValue) {
        return const ResolvedLyricsStyle(LyricsStyle.list, pending: true);
      }
      final record = installed.value
          ?.where((s) => s.installId == installId)
          .firstOrNull;
      final broken = ref.watch(
        lyricsSceneFailuresProvider.select(
          (failed) => failed.contains(record?.scene?.id),
        ),
      );
      final spec = record?.spec;
      if (spec == null) return const ResolvedLyricsStyle(LyricsStyle.list);
      // A skin whose pictures are broken leaves the built-in style it drew on.
      return ResolvedLyricsStyle(
        lyricsSkinBaseStyle(spec.kind),
        skin: broken ? null : spec,
      );
  }
});
