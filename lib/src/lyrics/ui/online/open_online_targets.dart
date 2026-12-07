import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../media/domain/track_id.dart';
import '../lyrics_for_track_modal.dart';
import '../picker/lyrics_picker.dart';
import 'online_source_providers.dart';

/// What "Tìm lời trực tuyến…" and "Tìm thủ công…" of the lyrics area open for
/// [id]: the one place that decides it. It is the Chọn lời picker; ← goes
/// back to "Lời cho bài này". With no lyrics plugin installed the picker would
/// have nothing to search, so "Lời cho bài này" opens instead (its rows show
/// the source's own lyrics and the way to install a plugin).
void openFindOnline(BuildContext context, TrackId id) {
  final counts = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(onlineSourceCountsProvider);
  if (counts.loaded && counts.installed == 0) {
    unawaited(showLyricsForTrack(context, id, followsPlaying: true));
    return;
  }
  unawaited(
    showLyricsPicker(
      context,
      id,
      followsPlaying: true,
      onBack: () {
        if (!context.mounted) return;
        unawaited(showLyricsForTrack(context, id, followsPlaying: true));
      },
    ),
  );
}
