/// The sponsored messages of one opening of a channel, and what the app lends
/// them.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:material_ui/material_ui.dart';

import 'sponsored_row.dart';

/// Pictures past this are not read: what is shown is somebody else's.
const _maxPicture = 8 * 1024 * 1024;

/// What the sponsored messages need from the app.
abstract interface class TelegramSponsoredApp {
  /// Runs [body] on the connection account [uid] plays through. The connection
  /// stays open until [body] ends, which is as long as the messages are shown:
  /// nothing else may wait behind it. `dropped` is cancelled when the account
  /// signs out, signs in again or is removed. Throws when there is no usable
  /// account.
  Future<void> withAccount(
    String uid,
    Future<void> Function(StorageProvider provider, CancelToken dropped) body,
  );

  /// Opens a `http`, `https` or `tg` link outside the app.
  Future<void> openLink(Uri url);

  /// The player of one video, only built on the full screen page. See
  /// [SponsoredVideo].
  Widget videoPlayer(BuildContext context, SponsoredVideo video);
}

/// The video a player of the app plays.
///
/// The player loads [file] through [open], shows it without controls of its own
/// (a tap on it is the page's, and opens the link) and, with [sound], pauses the
/// music while it plays and resumes it when disposed, only if it paused it; a
/// silent one leaves the music alone. It stops while the app is in the
/// background and frees everything when disposed. Until its first frame it draws
/// nothing: the still picture lies under it. From then on it fills its box,
/// black beside a video of another shape. When it cannot play it calls
/// [failed]: the page then takes it off and keeps the link button.
final class SponsoredVideo {
  const SponsoredVideo({
    required this.file,
    required this.sound,
    required this.open,
    required this.failed,
  });

  final TgFile file;
  final bool sound;
  final Future<Result<SourceStreamResponse, SourceError>> Function({
    int start,
    int? endInclusive,
    required CancelToken cancel,
  })
  open;
  final VoidCallback failed;
}

/// One row for the app's list: [beforeSong] songs are above it.
typedef SponsoredInsert = ({int beforeSong, Key key, WidgetBuilder builder});

/// A shown message and what its row has to remember while scrolled away.
final class SponsoredEntry {
  SponsoredEntry(this.card);
  final SponsoredCard card;

  /// A click is being reported: nothing else is opened meanwhile.
  bool busy = false;
  bool reporting = false;
  bool reported = false;
}

/// Make one for each opening of the channel [folder] of account [uid], keep it
/// while the page lives and dispose it with the page.
class SponsoredFeed extends ChangeNotifier {
  SponsoredFeed(this.app, this.uid, this.folder) {
    unawaited(_run());
  }

  final TelegramSponsoredApp app;
  final String uid;
  final String folder;

  List<SponsoredEntry> entries = const [];
  SponsoredShown _shown = const SponsoredShown();
  AccountSponsored? _provider;
  bool disposed = false;
  final _cancel = CancelToken();
  final _closed = Completer<void>();
  final _pictures = <int, Future<Uint8List?>>{};

  /// Completes after [dispose], for what is shown above the page of the feed.
  Future<void> get closed => _closed.future;

  Future<void> _run() async {
    while (!disposed) {
      var again = false;
      try {
        await app.withAccount(uid, (provider, dropped) async {
          if (provider is! AccountSponsored || dropped.isCancelled) return;
          final gone = Completer<void>();
          void end() {
            if (!gone.isCompleted) gone.complete();
          }

          final forget = [dropped.listen(end), _cancel.listen(end)];
          try {
            final shown = await provider.sponsored(folder, cancel: _cancel);
            if (!gone.isCompleted) {
              _provider = provider;
              _shown = shown;
              entries = [for (final card in shown.cards) SponsoredEntry(card)];
              notifyListeners();
              await gone.future;
            }
          } finally {
            for (final stop in forget) {
              stop();
            }
          }
          // The connection goes: its cards report nothing from here on.
          again = !disposed;
          _drop();
        });
      } catch (_) {
        _drop();
      }
      if (!again) return;
    }
  }

  void _drop() {
    _provider = null;
    _pictures.clear();
    if (disposed) return;
    hide();
  }

  /// Takes every message off, as Telegram hid them.
  void hide() {
    entries = const [];
    _shown = const SponsoredShown();
    changed();
  }

  void changed() {
    if (!disposed) notifyListeners();
  }

  /// The rows with their places. [songs] is how many songs the channel has, if
  /// the app knows; without it a message past the end waits for more pages.
  List<SponsoredInsert> inserts({int songs = 1 << 30}) {
    if (entries.isEmpty) return const [];
    final places = _shown.positions(songs);
    return [
      for (var i = 0; i < places.length && i < entries.length; i++)
        _insert(places[i], entries[i]),
    ];
  }

  SponsoredInsert _insert(int beforeSong, SponsoredEntry entry) {
    final key = ValueKey('sponsored:${entry.card.post.randomId.join('.')}');
    return (
      beforeSong: beforeSong,
      key: key,
      builder: (_) => SponsoredRow(key: key, feed: this, entry: entry),
    );
  }

  /// The bytes of a picture, read once; null when it cannot be read.
  Future<Uint8List?> picture(TgFile file) =>
      _pictures[file.documentId] ??= _read(file);

  Future<Uint8List?> _read(TgFile file) async {
    final provider = _provider;
    if (provider == null || file.size <= 0 || file.size > _maxPicture) {
      return null;
    }
    try {
      final opened = await provider.openSponsored(file, cancel: _cancel);
      if (opened case Ok(:final value)) {
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in value.body) {
          bytes.add(chunk);
          if (bytes.length > _maxPicture) return null;
        }
        return bytes.takeBytes();
      }
    } catch (_) {}
    return null;
  }

  /// The still picture of a video, read once; null when there is none.
  Future<Uint8List?> still(TgFile file) =>
      _pictures[file.documentId] ??= _readStill(file);

  Future<Uint8List?> _readStill(TgFile file) async {
    final provider = _provider;
    if (provider == null) return null;
    try {
      final read = await provider.sponsoredThumbnail(file, cancel: _cancel);
      if (read case Ok(:final value?) when value.length <= _maxPicture) {
        return value;
      }
    } catch (_) {}
    return null;
  }

  /// The video of [file] for the app's player.
  SponsoredVideo video(
    TgFile file, {
    required bool sound,
    required VoidCallback failed,
  }) {
    final provider = _provider;
    return SponsoredVideo(
      file: file,
      sound: sound,
      failed: failed,
      open: ({start = 0, endInclusive, required cancel}) async =>
          provider == null
          ? const Err(SourceError(SourceErrorKind.protocol))
          : provider.openSponsored(
              file,
              start: start,
              endInclusive: endInclusive,
              cancel: cancel,
            ),
    );
  }

  @override
  void dispose() {
    disposed = true;
    _cancel.cancel();
    _closed.complete();
    super.dispose();
  }
}
