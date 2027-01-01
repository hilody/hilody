import 'dart:async';

import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../test/lyrics/support/fake_plugin_runner.dart';
import '../../test/online/ui/online_ui_support.dart' show sourceId;
import 'online_detail_data.dart';

/// How the scripted source answers the album and artist pages in one check.
enum DetailVariant {
  /// Everything answers; one album of 14 tracks, one artist.
  normal,

  /// The first page call waits on [DetailScript.gate]: the skeleton stays.
  held,

  /// Every page call finds no network.
  offline,

  /// Every page call fails with a server error.
  serverDown,

  /// The source says the page is gone.
  gone,

  /// Every page call is rate limited (429).
  rateLimited,

  /// The plugin is busy with another run.
  busy,

  /// The page has a title and nothing else.
  empty,

  /// A 500-row album, 100 rows a page, total known.
  paged,

  /// A 350-row album whose later pages wait on [DetailScript.gate].
  pagedHeld,

  /// Like [pagedHeld], the plugin gives no total.
  pagedNoTotal,

  /// Like [pagedHeld], total 2400 (more than the 1000 Hilody saves).
  pagedBig,

  /// Page 2 fails with a rate limit.
  pagedRateLimited,

  /// Page 2 fails with a server error.
  pagedServerDown,
}

const _latency = Duration(milliseconds: 60);

RunScriptError _error(RunErrorKind kind, {Duration? retryAfter}) =>
    RunScriptError(
      kind,
      'scripted',
      retryAfter: retryAfter,
      fetchFailure: kind == RunErrorKind.network
          ? const FetchFailureInfo(kind: FetchFailureKind.network)
          : null,
    );

Future<RunOutcome> _after(RunOutcome o) =>
    Future<RunOutcome>.delayed(_latency, () => o);

/// The scripted plugin of one [variant]. [gate] holds every later page of
/// the `held` variants until it completes.
class DetailScript {
  DetailScript(this.variant, {this.gate}) {
    runner = FakePluginRunner();
    _wire();
  }

  final DetailVariant variant;
  final Completer<void>? gate;
  late final FakePluginRunner runner;

  /// Pages of the paged album that were asked for.
  final pagesAsked = <String>[];

  int get _pages => switch (variant) {
    DetailVariant.paged => 5,
    DetailVariant.pagedBig => 24,
    _ => 4,
  };

  int? get _total => switch (variant) {
    DetailVariant.pagedNoTotal => null,
    DetailVariant.pagedBig => 2400,
    DetailVariant.paged => 500,
    _ => 350,
  };

  bool get _isPaged => variant.name.startsWith('paged');

  Future<RunOutcome> _whole(String json) async {
    if (variant == DetailVariant.held) await gate?.future;
    final failing = switch (variant) {
      DetailVariant.offline => _error(RunErrorKind.network),
      DetailVariant.serverDown => _error(RunErrorKind.server),
      DetailVariant.gone => _error(RunErrorKind.unavailable),
      DetailVariant.rateLimited => _error(
        RunErrorKind.rateLimited,
        retryAfter: const Duration(seconds: 45),
      ),
      DetailVariant.busy => const RunBusy(),
      _ => null,
    };
    if (failing != null) return _after(failing);
    return _after(
      RunOk(variant == DetailVariant.empty ? emptyDetailJson : json),
    );
  }

  Future<RunOutcome> _album(Object? input) async {
    if (!_isPaged) return _whole(albumJson);
    final next = (input as Map?)?['next'] as String?;
    final page = next == null ? 0 : int.parse(next.split('-').last) - 1;
    pagesAsked.add(next ?? 'page-1');
    if (page > 0) {
      await gate?.future;
      if (variant == DetailVariant.pagedRateLimited) {
        return _error(
          RunErrorKind.rateLimited,
          retryAfter: const Duration(seconds: 45),
        );
      }
      if (variant == DetailVariant.pagedServerDown) {
        return _error(RunErrorKind.server);
      }
    }
    return _after(RunOk(pagedAlbumJson(page, pages: _pages, total: _total)));
  }

  void _wire() {
    runner
      ..on(sourceId, 'music.home', (_, _) => _after(RunOk(homeJson)))
      ..on(sourceId, 'music.album', (req, _) => _album(req.input))
      ..on(sourceId, 'music.artist', (_, _) => _whole(artistJson))
      ..on(sourceId, 'music.related', (_, _) => _after(RunOk(relatedJson)));
  }
}
