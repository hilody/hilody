import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/contract/online_card.dart';
import '../../state/search/online_play.dart' show OnlineListKey;
import '../search/play_feedback.dart';

/// Plays [queue] from [index] for a page that lists loaded cards (genre,
/// Xem tất cả, more). Out of range does nothing. [mounted] says whether the
/// page is still there when the rows are written.
void playPagedAt(
  BuildContext context,
  WidgetRef ref, {
  required String installId,
  required OnlineListKey listKey,
  required String sourceName,
  required List<OnlineCard> queue,
  required int index,
  required bool Function() mounted,
  bool shuffle = false,
}) {
  if (index < 0 || index >= queue.length) return;
  playOnlineCard(
    context,
    ref,
    installId: installId,
    listKey: listKey,
    sourceName: sourceName,
    queue: queue,
    index: index,
    shuffle: shuffle,
    mounted: mounted,
  );
}

/// Plays [queue] shuffled, starting from a random row ([random] for tests).
void playPagedShuffle(
  BuildContext context,
  WidgetRef ref, {
  required String installId,
  required OnlineListKey listKey,
  required String sourceName,
  required List<OnlineCard> queue,
  required bool Function() mounted,
  math.Random? random,
}) {
  if (queue.isEmpty) return;
  playPagedAt(
    context,
    ref,
    installId: installId,
    listKey: listKey,
    sourceName: sourceName,
    queue: queue,
    index: (random ?? math.Random()).nextInt(queue.length),
    shuffle: true,
    mounted: mounted,
  );
}
