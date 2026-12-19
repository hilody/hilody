import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/favorites.dart';
import 'package:hilody/src/media/domain/track_id.dart';

/// Strict [FavoritesController]: a member the test did not enable records
/// itself in [unexpectedCalls] and throws [StateError]. A tear-down check
/// registered by the constructor fails the test when [unexpectedCalls] is not
/// empty, even if the app caught the error and showed its failure UI. Build it
/// inside a test or `setUp`: outside one `addTearDown` is a usage error, and
/// in `setUpAll` the failure lands on `(tearDownAll)`, charged to the group.
///
/// - `FakeFavorites(set: true)` enables [setFavorite]; `toggle: true`
///   enables [toggle]; `FakeFavorites.recording()` enables both.
/// - [failure] is thrown by every enabled member before it records.
/// - [gate] holds [toggle] after it recorded; complete it to let it return.
// reuse-ok: test-fake: the shared fake
class FakeFavorites implements FavoritesController {
  FakeFavorites({bool set = false, bool toggle = false})
    : _setEnabled = set,
      _toggleEnabled = toggle {
    addTearDown(verifyNoUnexpectedCalls);
  }

  FakeFavorites.recording() : this(set: true, toggle: true);

  final bool _setEnabled;
  final bool _toggleEnabled;

  /// Each `setFavorite` call: the tracks and the flag.
  final List<(List<TrackId>, bool)> calls = [];

  /// Each `toggle` call.
  final List<TrackId> toggles = [];

  /// Members called while not enabled.
  final List<String> unexpectedCalls = [];

  Object? failure;
  Completer<void>? gate;

  /// Fails with a [TestFailure] when a strict member was called.
  void verifyNoUnexpectedCalls() {
    if (unexpectedCalls.isNotEmpty) {
      throw TestFailure(
        'FakeFavorites called while not enabled: '
        '${unexpectedCalls.join(', ')}',
      );
    }
  }

  @override
  Future<void> setFavorite(List<TrackId> tracks, bool favorite) async {
    if (!_setEnabled) {
      unexpectedCalls.add('setFavorite');
      throw StateError('setFavorite not stubbed');
    }
    if (failure != null) throw failure!;
    calls.add((List.of(tracks), favorite));
    final gate = this.gate;
    if (gate != null) await gate.future;
  }

  @override
  Future<List<TrackId>> removeFavorites(List<TrackId> tracks) async {
    await setFavorite(tracks, false);
    return List.of(tracks);
  }

  @override
  Future<void> toggle(TrackId track) async {
    if (!_toggleEnabled) {
      unexpectedCalls.add('toggle');
      throw StateError('toggle not stubbed');
    }
    if (failure != null) throw failure!;
    toggles.add(track);
    final gate = this.gate;
    if (gate != null) await gate.future;
  }
}
