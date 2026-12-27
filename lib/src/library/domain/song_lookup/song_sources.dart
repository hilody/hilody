/// The sources a song lookup asks, in install order.
library;

class SongSource {
  const SongSource(this.id, this.name);

  /// The plugin's install id.
  final String id;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is SongSource && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}
