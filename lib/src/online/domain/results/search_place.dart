/// Where the Search screen searches.
sealed class SearchPlace {
  const SearchPlace();

  /// Reads [encode]'s form. Anything unknown is the library.
  static SearchPlace decode(String raw) {
    if (raw == 'all') return const AllPlaces();
    final at = raw.indexOf(':');
    final id = at < 0 ? '' : raw.substring(at + 1);
    return switch (at < 0 ? raw : raw.substring(0, at)) {
      'plugin' when id.isNotEmpty => PluginPlace(id),
      'cloud' when id.isNotEmpty => CloudPlace(id),
      _ => const LibraryPlace(),
    };
  }

  String encode();

  @override
  bool operator ==(Object other) =>
      other is SearchPlace && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;
}

/// Every place at once.
final class AllPlaces extends SearchPlace {
  const AllPlaces();

  @override
  String encode() => 'all';
}

final class LibraryPlace extends SearchPlace {
  const LibraryPlace();

  @override
  String encode() => 'library';
}

/// One installed source that can play.
final class PluginPlace extends SearchPlace {
  const PluginPlace(this.installId);

  final String installId;

  @override
  String encode() => 'plugin:$installId';

  // Every row of a mixed list is looked up by its place: no string built.
  @override
  bool operator ==(Object other) =>
      other is PluginPlace && other.installId == installId;

  @override
  int get hashCode => installId.hashCode;
}

/// One cloud account.
final class CloudPlace extends SearchPlace {
  const CloudPlace(this.accountUid);

  final String accountUid;

  @override
  String encode() => 'cloud:$accountUid';

  @override
  bool operator ==(Object other) =>
      other is CloudPlace && other.accountUid == accountUid;

  @override
  int get hashCode => accountUid.hashCode;
}

/// The place to use for the [stored] one: a source that can play now or a
/// cloud account that can be searched is itself, and so is "every place" while
/// there is one of either. Everything else (gone, locked, broken) is the
/// library. The stored value stays.
SearchPlace usablePlace(
  SearchPlace stored,
  Iterable<String> playingIds, {
  Iterable<String> cloudUids = const [],
}) => switch (stored) {
  PluginPlace(:final installId) when playingIds.contains(installId) => stored,
  CloudPlace(:final accountUid) when cloudUids.contains(accountUid) => stored,
  AllPlaces() when playingIds.isNotEmpty || cloudUids.isNotEmpty => stored,
  _ => const LibraryPlace(),
};
