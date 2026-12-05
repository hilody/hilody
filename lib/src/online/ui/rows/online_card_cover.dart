import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../media/domain/cover_files.dart' show CoverSize;
import '../../../media/domain/remote_covers.dart';
import '../../../media/state/remote_covers_provider.dart';
import '../../domain/contract/online_card.dart';

/// The cover ref of a card in a plugin's results: the card's own id and the
/// link the plugin gave it, in memory only.
RemoteCoverRef onlineCardCoverRef(String installId, OnlineCard card) =>
    RemoteCoverRef(
      installId: installId,
      kind: switch (card.kind) {
        OnlineCardKind.track => RemoteCoverKind.track,
        OnlineCardKind.album => RemoteCoverKind.album,
        OnlineCardKind.playlist => RemoteCoverKind.playlist,
        OnlineCardKind.artist => RemoteCoverKind.artist,
      },
      itemId: card.id,
      url: card.artworkUrl,
    );

/// The cover of a plugin's card (a result row, a shelf card, a top result).
/// Shows the placeholder, coloured from the card's id, until the cover is on
/// disk. Mounted covers hold their load: scrolling a row away cancels a
/// download that has not finished.
class OnlineCardCover extends ConsumerWidget {
  const OnlineCardCover({
    super.key,
    required this.installId,
    required this.card,
    required this.dimension,
    this.coverSize = CoverSize.thumb,
    this.radius,
  });

  final String installId;
  final OnlineCard card;
  final double dimension;
  final CoverSize coverSize;
  final BorderRadius? radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(
      remoteCoverProvider((
        ref: onlineCardCoverRef(installId, card),
        urgent: coverSize == CoverSize.full,
      )),
    );
    File? file;
    if (result.value case RemoteCoverFiles(:final thumbPath, :final fullPath)) {
      file = File(coverSize == CoverSize.full ? fullPath : thumbPath);
    }
    return KCover(
      image: file == null ? null : FileImage(file),
      size: dimension,
      placeholderSeed: card.id,
      radius: radius,
      // Artists are round.
      circle: card.kind == OnlineCardKind.artist,
    );
  }
}
