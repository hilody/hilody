import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/library/domain/membership/library_membership.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/lookup/online_library_locators.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/actions/online_favorite_locators_provider.dart';
import 'package:hilody/src/online/state/actions/online_library_state.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';

import '../../test/online/ui/menus/menu_support.dart' show CountingWriter;

/// In-memory favourites and library membership for scripted online self-check
/// rigs. Production ♥ presses and song menu actions flow through
/// [onlineTrackWriterProvider], [favoritesControllerProvider],
/// [libraryMembershipProvider], [onlineLibraryLocatorsProvider], and
/// [onlineFavoriteLocatorsProvider] together, mirroring the database trigger
/// that adds a newly-favorited online track to the library.
class OnlineRigFavorites {
  /// Each favourite mutation seen by [favoritesControllerProvider] or
  /// [libraryMembershipProvider], resolved back to the card's plugin locator.
  final calls = <({String id, bool favorite})>[];

  final _writer = CountingWriter();
  final _favorites = <String>{};
  final _inLibrary = <String>{};
  final _removedFavorites = <RemoteRemoval, Set<String>>{};
  final _changes = StreamController<Set<String>>.broadcast();

  late final _trackWriter = _RigTrackWriter(this);
  late final _controller = _RigFavoritesController(this);
  late final _libraryLocators = _RigLibraryLocators(this);
  late final _membership = _RigMembership(this);

  /// Live set of favourited card locators backing
  /// [onlineFavoriteLocatorsProvider].
  Stream<Set<String>> get stream async* {
    yield {..._favorites};
    yield* _changes.stream;
  }

  bool has(String id) => _favorites.contains(id);

  bool inLibrary(String id) => _inLibrary.contains(id);

  Future<void> close() => _changes.close();

  List<Override> get overrides => <Override>[
    onlineTrackWriterProvider.overrideWithValue(_trackWriter),
    favoritesControllerProvider.overrideWithValue(_controller),
    onlineFavoriteLocatorsProvider.overrideWith((ref, installId) => stream),
    onlineLibraryLocatorsProvider.overrideWithValue(_libraryLocators),
    libraryMembershipProvider.overrideWithValue(_membership),
  ];

  void _emit() {
    if (!_changes.isClosed) _changes.add({..._favorites});
  }

  void _setFavorite(Iterable<TrackId> tracks, bool favorite) {
    for (final id in tracks) {
      final locator = _writer.locatorOf(id);
      if (locator == null) continue;
      if (favorite) {
        _favorites.add(locator);
        _inLibrary.add(locator);
      } else {
        _favorites.remove(locator);
      }
      calls.add((id: locator, favorite: favorite));
    }
    _emit();
  }
}

class _RigTrackWriter implements OnlineTrackWriter {
  _RigTrackWriter(this._rig);

  final OnlineRigFavorites _rig;

  @override
  Future<List<TrackId>> upsertCards(String installId, List<OnlineCard> cards) =>
      _rig._writer.upsertCards(installId, cards);

  @override
  Future<bool> favorite(String installId, OnlineCard card) async {
    final ids = await upsertCards(installId, [card]);
    final outside = !_rig._inLibrary.contains(card.id);
    _rig._setFavorite(ids, true);
    return outside;
  }

  @override
  Future<RemoteAdd> addToLibrary(
    String installId,
    List<OnlineCard> cards,
  ) async {
    await _rig._writer.upsertCards(installId, cards);
    var added = 0;
    var already = 0;
    for (final card in cards) {
      if (_rig._inLibrary.add(card.id)) {
        added++;
      } else {
        already++;
      }
    }
    return (added: added, already: already, notRemote: 0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RigFavoritesController implements FavoritesController {
  _RigFavoritesController(this._rig);

  final OnlineRigFavorites _rig;

  @override
  Future<void> setFavorite(List<TrackId> tracks, bool favorite) async {
    _rig._setFavorite(tracks, favorite);
  }

  @override
  Future<List<TrackId>> removeFavorites(List<TrackId> tracks) async {
    final removed = <TrackId>[
      for (final id in tracks)
        if (_rig._writer.locatorOf(id) case final locator?
            when _rig._favorites.contains(locator))
          id,
    ];
    _rig._setFavorite(tracks, false);
    return removed;
  }

  @override
  Future<void> toggle(TrackId track) async {
    final locator = _rig._writer.locatorOf(track);
    final isFav = locator != null && _rig._favorites.contains(locator);
    _rig._setFavorite([track], !isFav);
  }
}

class _RigLibraryLocators implements OnlineLibraryLocators {
  _RigLibraryLocators(this._rig);

  final OnlineRigFavorites _rig;

  @override
  Future<Set<String>> read(String sourceUid, Iterable<String> locators) async =>
      {
        for (final locator in locators)
          if (_rig._inLibrary.contains(locator)) locator,
      };
}

class _RigMembership implements LibraryMembership {
  _RigMembership(this._rig);

  final OnlineRigFavorites _rig;

  @override
  Future<MembershipImpact> impactOf(Iterable<TrackId> ids) async {
    final idSet = ids.toSet();
    final inLib = <TrackId>{};
    final favs = <TrackId>{};
    for (final id in idSet) {
      final locator = _rig._writer.locatorOf(id);
      if (locator == null) continue;
      if (_rig._inLibrary.contains(locator)) inLib.add(id);
      if (_rig._favorites.contains(locator)) favs.add(id);
    }
    return MembershipImpact(
      localIds: const {},
      remoteIds: idSet,
      remoteInLibrary: inLib,
      favoriteRemote: favs,
      playlistsByTrack: const {},
    );
  }

  @override
  Future<ConfirmedRemoval<RemoteRemoval>> removeRemoteConfirmed(
    Iterable<TrackId> ids,
    int now, {
    required MembershipImpact confirmed,
  }) async {
    final targets = ids.toSet();
    final hadFav = <String>{};
    for (final id in targets) {
      final locator = _rig._writer.locatorOf(id);
      if (locator == null) continue;
      _rig._inLibrary.remove(locator);
      if (_rig._favorites.remove(locator)) {
        hadFav.add(locator);
        _rig.calls.add((id: locator, favorite: false));
      }
    }
    final receipt = RemoteRemoval({
      for (final id in targets) id: 1000,
    }, const []);
    if (hadFav.isNotEmpty) _rig._removedFavorites[receipt] = hadFav;
    _rig._emit();
    return RemovalApplied(receipt);
  }

  @override
  Future<void> undoRemoteRemoval(RemoteRemoval receipt, int now) async {
    final restoredFav = _rig._removedFavorites.remove(receipt) ?? const {};
    for (final id in receipt.oldAddedAt.keys) {
      final locator = _rig._writer.locatorOf(id);
      if (locator == null) continue;
      _rig._inLibrary.add(locator);
      if (restoredFav.contains(locator)) {
        _rig._favorites.add(locator);
        _rig.calls.add((id: locator, favorite: true));
      }
    }
    _rig._emit();
  }

  @override
  Future<void> commitRemoteRemoval(RemoteRemoval receipt) async {
    _rig._removedFavorites.remove(receipt);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
