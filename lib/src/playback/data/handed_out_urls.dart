import 'dart:async';

import '../domain/audio_engine.dart';
import '../domain/remote_playback.dart';

/// The one spelling of a URL used for mpv and for the slot (media_kit
/// re-serialises network URIs, so the raw port string could stop matching).
String canonicalUrl(String url) => Uri.parse(url).toString();

/// One remote load mpv holds: what the `on_load` hook pins for it. Keyed by
/// load, not by URL: repeat-one and the same track queued twice share a URL.
class LoadSlot {
  LoadSlot({
    required this.token,
    required this.url,
    required this.options,
    required this.start,
    required this.abandoned,
  });

  final EngineToken token;

  /// Canonical URL, as mpv reports it in `path`.
  final String url;
  final RemoteOpenOptions options;
  final Duration start;

  /// The signal given to the port; completed when the slot is dropped.
  final Completer<void> abandoned;
  bool consumed = false;

  void abandon() {
    if (!abandoned.isCompleted) abandoned.complete();
  }
}

/// The remote loads mpv holds, in mpv order (at most current + next). Local
/// entries have no slot.
class HandedOutSlots {
  final _slots = <LoadSlot>[];

  int get length => _slots.length;

  /// The URL mpv holds for [token]; null for a local entry.
  String? urlOf(EngineToken token) {
    for (final s in _slots) {
      if (s.token == token) return s.url;
    }
    return null;
  }

  /// `loadfile replace`: every earlier slot is dropped.
  void replaceWith(LoadSlot current) {
    clear();
    _slots.add(current);
  }

  /// An appended next. The caller drops the slot of the previous next first
  /// (`promoteTo` the current's token): the current's own slot may still wait
  /// for its hook, so it is never dropped here.
  void addNext(LoadSlot next) => _slots.add(next);

  /// The next entry was removed from mpv before it opened.
  void dropToken(EngineToken token) {
    for (final s in _slots.where((s) => s.token == token).toList()) {
      _drop(s);
    }
  }

  /// mpv advanced to [token]: every slot of an earlier load is dropped.
  void promoteTo(EngineToken token) {
    for (final s in _slots.where((s) => s.token != token).toList()) {
      _drop(s);
    }
  }

  /// The first unconsumed slot whose URL is [path], marked consumed.
  LoadSlot? take(String path) {
    for (final s in _slots) {
      if (!s.consumed && s.url == path) {
        s.consumed = true;
        return s;
      }
    }
    return null;
  }

  /// Stop, reset, dispose: every slot is abandoned.
  void clear() {
    for (final s in _slots) {
      s.abandon();
    }
    _slots.clear();
  }

  void _drop(LoadSlot s) {
    s.abandon();
    _slots.remove(s);
  }
}
