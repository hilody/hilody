import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../library/ui/covers/source_mark.dart';
import '../../../media/domain/cover_files.dart' show CoverSize;
import '../../../media/domain/remote_covers.dart';
import '../../../media/state/remote_covers_provider.dart';
import '../../domain/contract/online_card.dart';

RemoteCoverKind _coverKindOf(OnlineCardKind kind) => switch (kind) {
  OnlineCardKind.track => RemoteCoverKind.track,
  OnlineCardKind.album => RemoteCoverKind.album,
  OnlineCardKind.playlist => RemoteCoverKind.playlist,
  OnlineCardKind.artist => RemoteCoverKind.artist,
};

/// The cover ref of a card in a plugin's results: the card's own id and the
/// link the plugin gave it, in memory only.
RemoteCoverRef onlineCardCoverRef(String installId, OnlineCard card) =>
    onlineItemCoverRef(installId, card.kind, card.id, card.artworkUrl);

/// The cover ref of an item by kind and id (a plugin's album or artist page):
/// the same item key as the card that opened it.
RemoteCoverRef onlineItemCoverRef(
  String installId,
  OnlineCardKind kind,
  String itemId,
  String? artworkUrl,
) => RemoteCoverRef(
  installId: installId,
  kind: _coverKindOf(kind),
  itemId: itemId,
  url: artworkUrl,
);

/// The cover of a plugin's card (a result row, a shelf card, a top result) or
/// of an album / artist page hero ([OnlineCardCover.item], full size, urgent).
/// Shows the placeholder, coloured from the card's id, until the cover is on
/// disk. Mounted covers hold their load: scrolling a row away cancels a
/// download that has not finished.
class OnlineCardCover extends ConsumerWidget {
  OnlineCardCover({
    super.key,
    required String installId,
    required OnlineCard card,
    required this.dimension,
    this.coverSize = CoverSize.thumb,
    this.radius,
    this.mark,
    this.onCard = false,
  }) : coverRef = onlineCardCoverRef(installId, card),
       placeholderSeed = card.id,
       circle = card.kind == OnlineCardKind.artist;

  /// A page's own item (album or artist hero) instead of a card.
  OnlineCardCover.item({
    super.key,
    required String installId,
    required OnlineCardKind kind,
    required String itemId,
    required String? artworkUrl,
    required this.dimension,
    this.coverSize = CoverSize.full,
    this.radius,
  }) : mark = null,
       onCard = false,
       coverRef = onlineItemCoverRef(installId, kind, itemId, artworkUrl),
       placeholderSeed = itemId,
       circle = kind == OnlineCardKind.artist;

  final RemoteCoverRef coverRef;
  final String placeholderSeed;
  final bool circle;
  final double dimension;
  final CoverSize coverSize;
  final BorderRadius? radius;

  /// The name of the source, for its picture on the bottom end corner; null
  /// marks nothing (a list of one source).
  final String? mark;

  /// A grid or shelf card: its [mark] is larger and inside the cover.
  final bool onCard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(
      remoteCoverProvider((ref: coverRef, urgent: coverSize == CoverSize.full)),
    );
    File? file;
    if (result.value case RemoteCoverFiles(:final thumbPath, :final fullPath)) {
      file = File(coverSize == CoverSize.full ? fullPath : thumbPath);
    }
    final cover = KCover(
      image: file == null ? null : FileImage(file),
      size: dimension,
      placeholderSeed: placeholderSeed,
      radius: radius,
      // Artists are round.
      circle: circle,
    );
    final name = mark;
    if (name == null) return cover;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        cover,
        SourceCornerBadge(
          size: onCard ? KIconSize.md : SourceCornerBadge.rowSize,
          // Inside a card's cover, over the corner of a row's.
          inset: onCard ? KSpace.x1 : -KSpace.x1,
          builder: (size) =>
              SourceMark.plugin(coverRef.installId, name, size: size),
        ),
      ],
    );
  }
}
