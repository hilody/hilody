import 'dart:math';

import 'flac_blocks.dart';
import 'head_tail_fallback.dart';
import 'id3v2_layout.dart';
import 'mp4_boxes.dart';
import 'ogg_pages.dart';
import 'tag_budget.dart';

final class RangePlanner {
  const RangePlanner();
  ({TagRange? next, TagRange? picture, List<TagRange> pictures}) plan(
    String name,
    int size,
    List<RangeChunk> chunks,
  ) {
    if (size <= 0) throw const FormatException();
    final budget = TagBudget(size, chunks);
    try {
      budget.ensure(0, min(size, TagBudget.head));
      switch (name.split('.').last.toLowerCase()) {
        case 'mp3':
          id3v2Layout(budget);
        case 'flac':
          flacBlocks(budget);
        case 'm4a' || 'mp4' || 'alac':
          mp4Boxes(budget);
        case 'ogg' || 'oga' || 'opus':
          oggPages(budget);
        default:
          headTailFallback(budget);
      }
      return (
        next: null,
        picture: budget.picture,
        pictures: List.unmodifiable(budget.pictures),
      );
    } on NeedBytes catch (e) {
      return (next: e.range, picture: null, pictures: const []);
    }
  }
}
