import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_art.dart';
import '../../state/custom_cover_providers.dart';
import '../../state/shown_cover_provider.dart';
import '../detail/detail_tint.dart';

/// The tint of the first automatic picture of a page with no custom cover
/// (Yêu thích, a saved queue): the colours of its local cover, else of its
/// plugin cover when the song is an online one; none when it has neither.
DetailTint watchFirstPictureTint(WidgetRef ref, TrackArt? first) {
  if (first == null) return DetailTint.none;
  if (first.coverKey != null) return watchCoverTint(ref, first.coverKey);
  return watchRemoteCoverTint(ref, first.remote);
}

/// The tint of playlist [item]: a custom cover wins, else the first automatic
/// picture, which may be a plugin cover.
DetailTint watchPlaylistTint(
  WidgetRef ref,
  CustomCoverItem item,
  TrackArt? first,
) {
  final tint = watchDetailTint(ref, item, first?.coverKey);
  if (first == null || first.coverKey != null || first.remote == null) {
    return tint;
  }
  final shown = ref.watch(
    shownCoverProvider((item: item, automaticCoverKey: null)),
  );
  return shown is ShownAutomaticCover
      ? watchRemoteCoverTint(ref, first.remote)
      : tint;
}
