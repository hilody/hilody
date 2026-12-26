import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../plugins/domain/package/lyrics_spec.dart';
import '../../plugins/state/skins/skin_views_provider.dart';
import '../domain/lyrics_style_choice.dart';
import 'lyrics_settings.dart';
import 'resolved_lyrics_style_provider.dart';

final _log = Logger('lyrics_style');

final _following = Expando<bool>();

/// Starts [lyricsStyleFollowsSkinsProvider] for the life of [container]; call
/// before a skin is installed or updated. A provider nothing listens to is
/// paused, so reading it would not do.
void followLyricsStyle(ProviderContainer container) {
  if (_following[container] ?? false) return;
  _following[container] = true;
  container.listen(lyricsStyleFollowsSkinsProvider, (_, _) {});
}

/// While listened to, watches for a new version of the chosen lyrics skin that has no
/// lyrics part, and stores the built-in style the old one stood on. A removed
/// or unreadable skin leaves the choice alone.
final lyricsStyleFollowsSkinsProvider = Provider<void>((ref) {
  ({String installId, LyricsSkinKind kind})? had;
  void look() {
    final choice = ref.read(lyricsStyleChoiceProvider);
    if (choice is! SkinLyricsStyle) return;
    final manifest = ref
        .read(installedSkinsProvider)
        .value
        ?.where((v) => v.installId == choice.installId)
        .firstOrNull
        ?.manifest;
    if (manifest == null) return;
    final kind = manifest.specOf<LyricsSpec>()?.kind;
    if (kind != null) {
      had = (installId: choice.installId, kind: kind);
    } else if (had?.installId == choice.installId) {
      final next = BuiltinLyricsStyle(lyricsSkinBaseStyle(had!.kind));
      had = null;
      ref
          .read(lyricsStyleChoiceProvider.notifier)
          .set(next)
          .catchError(
            (Object e) => _log.warning('resetting the lyrics style: $e'),
          );
    }
  }

  ref
    ..listen(installedSkinsProvider, (_, _) => look(), fireImmediately: true)
    ..listen(lyricsStyleChoiceProvider, (_, _) => look());
});
