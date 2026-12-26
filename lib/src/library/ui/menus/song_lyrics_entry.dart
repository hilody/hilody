import 'package:flutter/widgets.dart' show BuildContext, VoidCallback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../l10n/gen/app_localizations.dart';
// reuse-ok: ui-no-data: type AppDatabase, in the SongLyricsEntry interface
import '../../../database/app_database.dart';
import '../../../media/domain/track_id.dart';

/// The lyrics entry of a song menu. `library` cannot import `lyrics`, so the
/// menu owns this interface and the app (above both) supplies the
/// implementation through [songLyricsEntryProvider].
abstract interface class SongLyricsEntry {
  /// The subtitle of the "Lyrics source" row for [id]: what shows ("Lyrics in
  /// tag · Synced", "Lyrics off"), or null when it is not known without
  /// reading the file. Does no file I/O and holds no provider subscription:
  /// a menu loads once.
  Future<String?> label(
    AppDatabase db,
    ProviderContainer container,
    TrackId id,
    AppLocalizations l10n,
  );

  /// Watches the "Lyrics source" subtitle for [id] while a song menu stays
  /// open, calling [onChanged] with the latest label after stored lyrics facts
  /// or kept online copies change. Returns a cancel callback run on menu close.
  VoidCallback watchLabel(
    AppDatabase db,
    ProviderContainer container,
    TrackId id,
    AppLocalizations l10n,
    void Function(String? label) onChanged,
  );

  /// Opens "Lyrics for this song" for [id] over the open menu; it stays on
  /// that song whatever plays. Returns true when the menu underneath should
  /// also close (e.g. the user picked online lyrics or opened lyrics settings),
  /// false to return to the menu. [beforeNavigate] runs before navigating out
  /// to settings or plugins so any host overlay (such as Song Info) closes
  /// first, matching `GoAction`.
  Future<bool> open(
    BuildContext context,
    TrackId id, {
    VoidCallback? beforeNavigate,
  });
}

/// The lyrics entry of song menus; null (no row action) until the app
/// overrides it.
final songLyricsEntryProvider = Provider<SongLyricsEntry?>((_) => null);
