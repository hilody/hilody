import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/contract/online_card.dart';
import '../../state/search/online_play.dart' show OnlineListKey, OnlinePlayPage;
import '../search/play_feedback.dart';

/// Plays [queue] from [index] for a page that lists loaded cards (genre,
/// Xem tất cả, more). Out of range does nothing. [mounted] says whether the
/// page is still there when the rows are written. [page] is the album,
/// playlist or artist page the list belongs to (null: none).
void playPagedAt(
  BuildContext context,
  WidgetRef ref, {
  required String installId,
  required OnlineListKey listKey,
  required OnlinePlayPage? page,
  required String sourceName,
  required List<OnlineCard> queue,
  required int? index,
  required bool Function() mounted,
  bool shuffle = false,
}) {
  final first = index ?? 0;
  if (first < 0 || first >= queue.length) return;
  playOnlineCard(
    context,
    ref,
    installId: installId,
    listKey: listKey,
    page: page,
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
  required OnlinePlayPage? page,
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
    page: page,
    sourceName: sourceName,
    queue: queue,
    index: (random ?? math.Random()).nextInt(queue.length),
    shuffle: true,
    mounted: mounted,
  );
}
