import 'dart:async';

import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../test/lyrics/support/fake_plugin_runner.dart';
import '../../test/online/ui/online_ui_support.dart' show sourceId;
import 'online_playlist_genre_data.dart';
import 'online_playlist_genre_data_genres.dart';

/// How the scripted source answers in one check.
enum PgVariant {
  /// Everything answers; two tabs; the genre list has six genres.
  normal,

  /// `home` is one page (no tab bar): the Thể loại icon is in the header.
  onePage,

  /// The genre list waits on [PgScript.gate]: the skeleton stays.
  genresHeld,

  /// The genre list answers with data the app cannot read.
  genresInvalid,

  /// The genre list finds no network.
  genresOffline,

  /// The first page of the `pop` genre waits on [PgScript.gate].
  genreHeld,
}

const _latency = Duration(milliseconds: 60);

RunScriptError _error(RunErrorKind kind) => RunScriptError(
  kind,
  'scripted',
  fetchFailure: kind == RunErrorKind.network
      ? const FetchFailureInfo(kind: FetchFailureKind.network)
      : null,
);

Future<RunOutcome> _after(RunOutcome o) =>
    Future<RunOutcome>.delayed(_latency, () => o);

/// The scripted plugin of one [variant]; [gate] holds what the `held`
/// variants hold until it completes.
class PgScript {
  /// [wire] false leaves the runner empty for a subclass that scripts its
  /// own plugin (the section-more self-check).
  PgScript(this.variant, {this.gate, bool wire = true}) {
    runner = FakePluginRunner();
    if (wire) _wire();
  }

  final PgVariant variant;
  final Completer<void>? gate;
  late final FakePluginRunner runner;

  /// `next` tokens of the playlist and genre pages that were asked for.
  final pagesAsked = <String>[];

  int runs(String script) => runner.callsOf(sourceId, script);

  Future<RunOutcome> _genre(Object? input) async {
    final map = (input as Map?) ?? const {};
    if (!map.containsKey('input')) {
      if (variant == PgVariant.genresHeld) await gate?.future;
      return _after(switch (variant) {
        PgVariant.genresInvalid => _error(RunErrorKind.invalidResponse),
        PgVariant.genresOffline => _error(RunErrorKind.network),
        _ => RunOk(genreListJson),
      });
    }
    final next = map['next'] as String?;
    if (next != null) pagesAsked.add(next);
    return switch (map['input']) {
      'chill' => _after(RunOk(genreMultiJson)),
      'jazz' => _after(RunOk(genreEmptyJson)),
      'offline' => _after(_error(RunErrorKind.network)),
      'bad' => _after(_error(RunErrorKind.invalidResponse)),
      _ => _flat(next),
    };
  }

  Future<RunOutcome> _flat(String? next) async {
    if (next == null && variant == PgVariant.genreHeld) await gate?.future;
    return _after(RunOk(genreFlatJson(next == null ? 0 : 1)));
  }

  void _wire() {
    runner
      ..on(
        sourceId,
        'music.home',
        (_, _) => _after(
          RunOk(variant == PgVariant.onePage ? homeOnePageJson : homeTabsJson),
        ),
      )
      ..on(sourceId, 'tab1', (_, _) => _after(RunOk(khamPhaJson)))
      ..on(sourceId, 'tab2', (_, _) => _after(RunOk(playlistGridJson)))
      ..on(sourceId, 'more', (_, _) => _after(RunOk(lazyJson)))
      ..on(sourceId, 'music.artist', (_, _) => _after(RunOk(artistJson)))
      ..on(sourceId, 'music.playlist', (req, _) {
        final next = (req.input as Map?)?['next'] as String?;
        pagesAsked.add(next ?? 'page-1');
        return _after(RunOk(playlistJson(next == null ? 0 : 1)));
      })
      ..on(sourceId, 'music.genre', (req, _) => _genre(req.input));
  }
}
