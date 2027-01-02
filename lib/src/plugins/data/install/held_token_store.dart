import 'dart:math';

/// Tokens live this long without being taken.
const heldTokenTtl = Duration(minutes: 10);

/// Most packages held at once (two screens at most; the oldest goes first),
/// kept ones and the newest aside.
const maxHeldPackages = 2;

/// The packages held in memory under their tokens. Nothing here is on disk.
/// Expiry is checked on every access, so no timer runs.
class HeldTokenStore<T> {
  HeldTokenStore({DateTime Function()? clock, Random? random})
    : _clock = clock ?? DateTime.now,
      _random = random ?? Random.secure();

  final DateTime Function() _clock;
  final Random _random;
  final _held = <String, ({T package, DateTime at, bool kept})>{};

  /// A fresh unguessable token (128 random bits, hex).
  String newToken() => [
    for (var i = 0; i < 16; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  /// Holds [package] under [token] and drops the oldest ones beyond
  /// [maxHeldPackages] that nobody [keep]s.
  void put(String token, T package) {
    _expire();
    _held[token] = (package: package, at: _clock(), kept: false);
    final droppable = [
      for (final e in _held.entries)
        if (!e.value.kept && e.key != token) e.key,
    ];
    for (final old in droppable) {
      if (_held.length <= maxHeldPackages) break;
      _held.remove(old);
    }
  }

  /// Keeps the package under [token] until [take] or [discard]: it no longer
  /// expires or makes room for another. False when it is already gone.
  bool keep(String token) {
    _expire();
    final held = _held[token];
    if (held == null) return false;
    _held[token] = (package: held.package, at: held.at, kept: true);
    return true;
  }

  /// The package under [token] without releasing it, or null when it is
  /// unknown, expired or evicted.
  T? peek(String token) {
    _expire();
    return _held[token]?.package;
  }

  /// Releases the package under [token] for installing; null as for [peek].
  T? take(String token) {
    _expire();
    return _held.remove(token)?.package;
  }

  /// Drops [token] (the screen was closed or the user declined).
  void discard(String token) => _held.remove(token);

  int get length {
    _expire();
    return _held.length;
  }

  void _expire() {
    final now = _clock();
    _held.removeWhere(
      (_, v) => !v.kept && now.difference(v.at) >= heldTokenTtl,
    );
  }
}
