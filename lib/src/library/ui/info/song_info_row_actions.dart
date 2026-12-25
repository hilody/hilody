import 'package:flutter/foundation.dart' show ValueChanged, VoidCallback;

import '../../domain/tags/track_edits.dart';
import 'song_info_spec.dart';

/// A link or "go to folder" was chosen: the opener closes the route and opens
/// the page at [location]; [extra] is the name an online page is given.
typedef SongInfoOpenCallback = void Function(String location, {String? extra});

/// What a row can make happen, handed down by the page that owns the route.
class SongInfoRowActions {
  const SongInfoRowActions({
    required this.openLink,
    required this.copied,
    required this.copyLink,
    required this.openWeb,
    required this.copyFailed,
    required this.copyPath,
    required this.goFolder,
    required this.reveal,
    required this.toggleFavorite,
    required this.edit,
  });

  /// A link was chosen: the page closes and the library page opens.
  final ValueChanged<InfoLink> openLink;

  /// A value was copied: say so.
  final ValueChanged<String> copied;

  /// The web link of an online song: copy it / open it in the browser.
  final ValueChanged<String> copyLink;
  final ValueChanged<String> openWeb;

  /// The system refused to copy a value: say so.
  final VoidCallback copyFailed;
  final VoidCallback copyPath;
  final VoidCallback goFolder;
  final VoidCallback reveal;

  /// Sets the favorite mark to the given value.
  final ValueChanged<bool> toggleFavorite;

  /// Opens the edit screen in [TrackEditField].
  final ValueChanged<TrackEditField> edit;
}
