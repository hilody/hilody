import '../../domain/contract/online_capabilities.dart';
import '../../domain/contract/online_card.dart';

/// Every artist of [card] that has a plugin id different from [ownArtistId]
/// (deduplicated by id), or empty when the plugin has no artist page.
List<CardRef> menuArtistsOf(
  OnlineCard card,
  OnlineCapabilities capabilities, {
  String? ownArtistId,
}) => menuArtistRefs(card.artists, capabilities, ownArtistId: ownArtistId);

/// The artists of [refs] a menu can go to.
List<CardRef> menuArtistRefs(
  List<CardRef> refs,
  OnlineCapabilities capabilities, {
  String? ownArtistId,
}) {
  if (!capabilities.artist) return const [];
  final seen = <String>{};
  final out = <CardRef>[];
  for (final a in refs) {
    final id = a.id;
    if (id == null || id.isEmpty || id == ownArtistId || !seen.add(id)) {
      continue;
    }
    out.add(a);
  }
  return out;
}
