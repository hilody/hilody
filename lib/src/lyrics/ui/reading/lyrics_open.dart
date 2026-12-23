import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_id.dart';
import '../../state/reading/open_lyrics.dart';

/// Marks the lyrics of [id] as open while the caller is built and on screen: a
/// hidden subtree (muted tickers) opens nothing, and a popped route closes at
/// once.
void watchLyricsOpen(BuildContext context, WidgetRef ref, TrackId? id) {
  if (id != null && TickerMode.valuesOf(context).enabled) {
    ref.watch(lyricsOpenMarkProvider((id, ModalRoute.of(context))));
  }
}
