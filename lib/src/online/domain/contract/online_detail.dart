import 'online_card.dart';
import 'online_page.dart';
import 'read_notes.dart';

/// The head of an album, playlist or artist page.
class DetailHeader {
  const DetailHeader({
    required this.title,
    this.subtitle,
    this.artists = const [],
    this.artworkUrl,
    this.webUrl,
    this.description,
    this.year,
    this.trackCount,
  });

  final String title;
  final String? subtitle;
  final List<CardRef> artists;
  final String? artworkUrl;
  final String? webUrl;
  final String? description;
  final int? year;
  final int? trackCount;
}

/// One page of an album, playlist or artist.
class OnlineDetail {
  const OnlineDetail({
    this.header,
    this.tracks = const [],
    this.sections = const [],
    this.next,
  });

  /// Null on a page read with an input `next`.
  final DetailHeader? header;
  final List<OnlineCard> tracks;
  final List<PageSection> sections;
  final String? next;

  /// No tracks and no section with cards or a lazy call.
  bool get isEmpty =>
      tracks.isEmpty &&
      !sections.any((s) => s.cards.isNotEmpty || s.lazy != null);
}

class DetailRead {
  const DetailRead(this.detail, [this.notes = const [], this.dropped = 0]);

  final OnlineDetail detail;
  final List<String> notes;
  final int dropped;

  String? get rejectionSummary => dropSummary(notes, dropped);
}
