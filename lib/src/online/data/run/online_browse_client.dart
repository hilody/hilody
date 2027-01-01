import '../../../foundation/async/isolate_runner.dart';
import '../../../plugins/data/run/plugin_runner.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/contract/genre_list.dart';
import '../../domain/contract/home_answer.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_detail.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/contract/script_call.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/link/pasted_link.dart';
import '../contract/card_reader.dart';
import 'ai_run_options.dart';
import 'browse_run.dart';
import 'install_run_queue.dart';
import 'run_finish.dart';
import 'run_reads.dart';

export 'ai_run_options.dart' show AiRunOptions;

/// Runs the browse scripts of a streaming plugin (`music.home`, tabs and lazy
/// sections, `music.{genre,album,playlist,artist,related,link}`).
///
/// Every call goes through the shared per-install queue as a non-priority,
/// preemptible run (the current track's `stream` may cut it), with
/// inputs never logged. A locked install, or a lock state that cannot be
/// read, runs nothing (fail closed). Every call takes the install's
/// [DeclaredScripts] first; the install id is theirs.
class OnlineBrowseClient {
  OnlineBrowseClient(
    PluginRunner runner,
    InstallRunQueue queue,
    Future<Set<String>> Function() lockedIds, {
    IsolateRunner run = runInIsolate,
    RefreshAlbums? refreshAlbums,
  }) : _run = BrowseRunner(runner, queue, lockedIds, refreshAlbums),
       _isolate = run;

  final BrowseRunner _run;
  final IsolateRunner _isolate;

  Future<OnlineResult<HomeRead>> home(
    DeclaredScripts scripts, {
    required RunCancel cancel,
    required AiRunOptions? aiOptions,
  }) => _run<HomeRead>(
    scripts,
    'music.home',
    const {},
    (json) => readHomeIn(_isolate, json, scripts),
    cancel,
    isEmpty: homeReadIsEmpty,
    notes: (r) => r.rejectionSummary,
    aiOptions: aiOptions,
  );

  /// A tab or "see all" page: the script and input of [call].
  Future<OnlineResult<PageRead>> page(
    DeclaredScripts scripts,
    ScriptCall call, {
    String? next,
    required RunCancel cancel,
    required AiRunOptions? aiOptions,
  }) => _pageOf(
    scripts,
    _own(scripts, call),
    {'input': call.input, 'next': ?next},
    false,
    next,
    cancel,
    aiOptions: aiOptions,
  );

  /// The cards of a lazy section.
  Future<OnlineResult<PageRead>> lazy(
    DeclaredScripts scripts,
    ScriptCall call, {
    required RunCancel cancel,
    required AiRunOptions? aiOptions,
  }) => _pageOf(
    scripts,
    _own(scripts, call),
    {'input': call.input},
    true,
    null,
    cancel,
    aiOptions: aiOptions,
  );

  Future<OnlineResult<GenreListRead>> genres(
    DeclaredScripts scripts, {
    required RunCancel cancel,
    required AiRunOptions? aiOptions,
  }) => _run<GenreListRead>(
    scripts,
    'music.genre',
    const {},
    (json) => readGenreListIn(_isolate, json, scripts),
    cancel,
    isEmpty: genreReadIsEmpty,
    notes: (r) => r.rejectionSummary,
    aiOptions: aiOptions,
  );

  Future<OnlineResult<DetailRead>> album(
    DeclaredScripts scripts,
    String id, {
    String? next,
    String? albumTitle,
    required RunCancel cancel,
    required AiRunOptions? aiOptions,
  }) => _detail(
    scripts,
    'music.album',
    id,
    next,
    cancel,
    albumTitle: albumTitle,
    aiOptions: aiOptions,
  );

  Future<OnlineResult<DetailRead>> playlist(
    DeclaredScripts scripts,
    String id, {
    String? next,
    required RunCancel cancel,
    required AiRunOptions? aiOptions,
  }) => _detail(
    scripts,
    'music.playlist',
    id,
    next,
    cancel,
    aiOptions: aiOptions,
  );

  Future<OnlineResult<DetailRead>> artist(
    DeclaredScripts scripts,
    String id, {
    String? next,
    required RunCancel cancel,
    required AiRunOptions? aiOptions,
  }) =>
      _detail(scripts, 'music.artist', id, next, cancel, aiOptions: aiOptions);

  /// Tracks related to [trackId].
  Future<OnlineResult<PageRead>> related(
    DeclaredScripts scripts,
    String trackId, {
    String? next,
    required RunCancel cancel,
    required AiRunOptions? aiOptions,
  }) => _pageOf(
    scripts,
    'music.related',
    {'id': _checked(trackId), 'next': ?next},
    false,
    next,
    cancel,
    aiOptions: aiOptions,
  );

  /// The card a pasted link stands for.
  Future<OnlineResult<OnlineCard>> resolve(
    DeclaredScripts scripts,
    CheckedLink link, {
    required RunCancel cancel,
    required AiRunOptions? aiOptions,
  }) {
    if (link.installId != scripts.installId) {
      throw ArgumentError('link belongs to another install');
    }
    return _run<OnlineCard>(
      scripts,
      'music.link',
      {'url': link.normalized},
      (json) => readResolveIn(_isolate, json),
      cancel,
      aiOptions: aiOptions,
    );
  }

  /// The script of [call], which must be of this install.
  String _own(DeclaredScripts scripts, ScriptCall call) {
    if (call.installId != scripts.installId) {
      throw ArgumentError('call belongs to another install');
    }
    return call.script;
  }

  Future<OnlineResult<PageRead>> _pageOf(
    DeclaredScripts scripts,
    String script,
    Map<String, Object?> input,
    bool lazyAnswer,
    String? next,
    RunCancel cancel, {
    required AiRunOptions? aiOptions,
  }) => _run<PageRead>(
    scripts,
    script,
    input,
    (json) => readPageIn(_isolate, json, scripts, lazyAnswer, next),
    cancel,
    isEmpty: pageReadIsEmpty,
    notes: (r) => r.rejectionSummary,
    aiOptions: aiOptions,
  );

  Future<OnlineResult<DetailRead>> _detail(
    DeclaredScripts scripts,
    String script,
    String id,
    String? next,
    RunCancel cancel, {
    String? albumTitle,
    required AiRunOptions? aiOptions,
  }) => _run<DetailRead>(
    scripts,
    script,
    {'id': _checked(id), 'next': ?next},
    (json) => readDetailIn(
      _isolate,
      json,
      scripts,
      next,
      albumId: script == 'music.album' ? id : null,
      albumTitle: albumTitle,
    ),
    cancel,
    isEmpty: (r) => r.detail.isEmpty,
    notes: (r) => r.rejectionSummary,
    aiOptions: aiOptions,
  );
}

String _checked(String id) {
  final problem = idProblem(id);
  if (problem != null) throw ArgumentError(problem);
  return id;
}
