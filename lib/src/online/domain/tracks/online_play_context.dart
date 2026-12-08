import '../../../media/domain/play_context.dart';
import '../contract/online_card.dart';

/// The album, playlist or artist page a play started on: its [kind] and the
/// [title] the plugin gave it.
typedef OnlinePlayPage = ({OnlineCardKind kind, String title});

/// The kinds whose label carries the plugin name after the page name
/// ("X · YouTube"). Taking the plugin name off a kind is one line here.
const _kindsWithPlugin = {
  PlayContextKind.artist,
  PlayContextKind.album,
  PlayContextKind.playlist,
};

/// The play context of an online play, for the saved queue line and the play
/// log.
///
/// - On an album, playlist or artist page (and the pages opened from it) with
///   a page [title]: that kind, labelled `title · plugin` ("From artist
///   X · YouTube"). The plugin is left out when it is blank or the same name
///   as the page (case aside), so the label never has a stray " · ".
/// - Anywhere else (search, source page, genre, radio), and on a page whose
///   title is blank: a plain queue named after the plugin ([sourceName])
///   ("From YouTube"). A blank title never makes "From album YouTube".
///
/// [PlayContext.ref] is always null: it is a library key, and an online page
/// is no library album, playlist or artist, so nothing can open it as one. A
/// blank plugin name leaves the queue without a source.
PlayContext onlinePlayContext(String sourceName, {OnlinePlayPage? page}) {
  final plugin = _named(sourceName);
  if (page != null) {
    final kind = switch (page.kind) {
      OnlineCardKind.album => PlayContextKind.album,
      OnlineCardKind.playlist => PlayContextKind.playlist,
      OnlineCardKind.artist => PlayContextKind.artist,
      OnlineCardKind.track => null,
    };
    final title = _named(page.title);
    if (kind != null && title != null) {
      final withPlugin =
          plugin != null &&
          _kindsWithPlugin.contains(kind) &&
          plugin.toLowerCase() != title.toLowerCase();
      return PlayContext(kind, label: withPlugin ? '$title · $plugin' : title);
    }
  }
  return PlayContext(PlayContextKind.queue, label: plugin);
}

String? _named(String name) {
  final trimmed = name.trim();
  return trimmed.isEmpty ? null : trimmed;
}
