/// What the tapped card tells the page it opens, passed as the route's
/// `extra`: the card's [title] (the only name a page that cannot load has to
/// show) and its [owner], the playlist owner a hero can show when the plugin's
/// answer names none.
class DetailHint {
  const DetailHint({required this.title, this.owner});

  final String title;
  final String? owner;

  /// Reads a route's `extra`: a [DetailHint], or a plain name (the artist
  /// link of an album hero); anything else gives no hint.
  static DetailHint? from(Object? extra) => switch (extra) {
    final DetailHint hint => hint,
    final String name => DetailHint(title: name),
    _ => null,
  };
}
