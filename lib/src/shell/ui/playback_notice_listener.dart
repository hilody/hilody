import 'dart:async';

import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../../l10n/gen/app_localizations.dart';
import '../../foundation/ui/leave_root_pages.dart';
import '../../library/state/browse/song_list_providers.dart'
    show trackRowLoaderProvider;
import '../../online/state/match/list_feeder.dart';
import '../../online/state/match/other_places.dart';
import '../../online/ui/match/open_other_source.dart';
import '../../playback/domain/now_playing.dart';
import '../../playback/domain/play_intent.dart';
import '../../playback/domain/playable.dart';
import '../../playback/domain/playback_loading.dart';
import '../../playback/domain/playback_notice.dart';
import '../../playback/domain/remote_origin.dart';
import '../../playback/domain/repeat_mode.dart';
import '../../playback/state/now_playing_panel.dart';
import '../../playback/state/playback_providers.dart';
import '../../playback/ui/playback_settings_link.dart';
import '../../screens/plugins/plugin_paths.dart';
import '../../foundation/format/duration_clock.dart';
import '../../library/state/scan_providers.dart';
import '../../platform/domain/media_permissions.dart';
import '../../platform/state/media_permissions_provider.dart';
import '../../plugins/domain/install/free_rule.dart';
import '../../plugins/state/source_problems_provider.dart';
import '../../playback/domain/play_failure.dart';
import 'playback_loading_announcer.dart';
import 'repeat_notice_toast.dart';

typedef OpenCloudAccount = void Function(String kind, String uid);

final openCloudAccountProvider = Provider.autoDispose
    .family<OpenCloudAccount, GoRouter>(
      (ref, router) =>
          (kind, uid) => router.go('/online'),
    );

final _log = Logger('PlaybackNotice');

/// Turns the player's notices into snack bars. Once started it listens for
/// good, track or not, so a notice raised as the last track goes is not lost.
/// The remove/undo toast is shown by the UI action that removes; every other
/// notice, "queue is empty" included, comes from the player.
///
/// Listening creates the player, which must not happen while the first frame
/// builds: by default it starts after the first frame. A shell that creates
/// the player itself sets [autoStart] to false and calls
/// [PlaybackNoticeListenerState.start] in the same callback, so no notice
/// falls between the player's creation and the first listener.
class PlaybackNoticeListener extends ConsumerStatefulWidget {
  const PlaybackNoticeListener({
    super.key,
    required this.child,
    this.autoStart = true,
  });

  final Widget child;
  final bool autoStart;

  @override
  ConsumerState<PlaybackNoticeListener> createState() =>
      PlaybackNoticeListenerState();
}

class PlaybackNoticeListenerState
    extends ConsumerState<PlaybackNoticeListener> {
  StreamSubscription<PlaybackNotice>? _subscription;
  StreamSubscription<PlaybackLoading>? _loadingSub;
  StreamSubscription<NowPlaying>? _nowSub;

  /// The slow-source bar, from the moment it is queued until it closes or the
  /// load ends.
  _TrackedBar? _slowBar;

  /// The last "skipped" bar, closed before a newer one or the stop notice:
  /// bars that queue up behind it would otherwise show for their full time.
  _TrackedBar? _skipBar;

  /// A pausing notice bar, kept until dismissed, acted on, replaced, or
  /// playback starts again.
  _TrackedBar? _pauseBar;

  /// Counts the notices: one that waits for a check is dropped by a newer one.
  var _heard = 0;

  @override
  void initState() {
    super.initState();
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) => start());
    }
  }

  /// Starts listening (once). Safe to call from a post-frame callback.
  void start() {
    if (_subscription != null || !mounted) return;
    // The controller's own stream, not a provider: a provider drops an
    // update equal to the last one, and notices such as "end of the queue"
    // are equal every time.
    final controller = ref.read(playerControllerProvider);
    _subscription = controller.notices.listen((notice) {
      if (!mounted) return;
      // A pause while the app is away is not told when it is opened again.
      if (notice is PausedForSilence &&
          appHidden(WidgetsBinding.instance.lifecycleState)) {
        return;
      }
      if (notice is SourceSlow &&
          !slowNoticeStillUseful(
            lifecycle: WidgetsBinding.instance.lifecycleState,
            loading: controller.loadingNow,
          )) {
        return;
      }
      _heard++;
      // The list goes on: the next song is still being looked up.
      if (notice is QueueEnd && ref.read(listFeederProvider).waiting) {
        showAppSnackBarOn(
          ScaffoldMessenger.of(context),
          AppLocalizations.of(context).onlineMatchFinding,
        );
        return;
      }
      if (notice is SourceSlow) {
        _pauseBar = null;
        _showSlow(notice);
        return;
      }
      if (notice case StoppedAtFailure(
        inRow: < 3,
        failure: PlayFailure(
          kind: PlayFailureKind.restricted || PlayFailureKind.gone,
        ),
      )) {
        _closeSkip();
        unawaited(_offerOtherSource(notice));
        return;
      }
      // A silence pause times out by itself, and also closes on Play.
      if (noticeStaysUntilDismissed(notice) || notice is PausedForSilence) {
        _closeSkip();
        _showPause(notice);
        return;
      }
      _pauseBar = null;
      if (notice is TrackSkipped || notice is TrackFailed) {
        _showSkip(notice);
        return;
      }
      showPlaybackNotice(context, notice);
    });
    // The wait it tells about is over (sound came, pause, stop): hide it.
    _loadingSub = controller.loading.listen((l) {
      if (l.kind == LoadingKind.none) _closeSlow();
      _announcer.onLoading(l);
    });
    // Playback started again (Play, another song), the current entry moved
    // (Next / Previous while paused), or the queue emptied: hide any pausing
    // notice. Check live intent and live entry too: ReplayStream delivers one
    // microtask behind notices, so a stale event from before the pause must
    // not close the bar that just opened.
    _nowSub = controller.nowPlaying.listen((now) {
      final pause = _pauseBar;
      if (pause == null) return;
      final resumed = now.playing && controller.intent == PlayIntent.playing;
      final liveEntry = controller.queueState.currentItem?.entryId;
      final moved = now.entryId != pause.entryId && liveEntry != pause.entryId;
      if (resumed || moved) _closePause();
    });
  }

  /// Speaks "Loading {title}" for the load that is shown (see
  /// [PlaybackLoadingAnnouncer]). Built on first use from the shell's view.
  late final PlaybackLoadingAnnouncer _announcer = _makeAnnouncer();

  PlaybackLoadingAnnouncer _makeAnnouncer() {
    final view = View.of(context);
    final direction = Directionality.of(context);
    return PlaybackLoadingAnnouncer(
      title: () => currentTrackTitle(ref),
      say: (title) {
        if (!mounted) return;
        final text = AppLocalizations.of(context)
            .playbackAnnounceLoading(title);
        unawaited(
          SemanticsService.sendAnnouncement(view, text, direction).catchError((
            Object e,
          ) {
            _log.fine('announce failed: ${e.runtimeType}');
          }),
        );
      },
    );
  }

  void _showSlow(SourceSlow notice) {
    late final _TrackedBar slow;
    final controller = showAppSnackBarOn(
      ScaffoldMessenger.of(context),
      noticeText(AppLocalizations.of(context), notice),
      // Built only when the bar reaches the screen: another bar may still be
      // leaving, and a queued bar cannot be closed by itself.
      wrapContent: (text) => Builder(
        builder: (_) {
          slow.reachedScreen();
          return text;
        },
      ),
    );
    if (controller == null) return;
    slow = _TrackedBar(controller);
    _slowBar = slow;
    unawaited(
      controller.closed.then((_) {
        if (identical(_slowBar, slow)) _slowBar = null;
      }),
    );
  }

  void _closeSlow() {
    final bar = _slowBar;
    _slowBar = null;
    if (bar != null && mounted) bar.end();
  }

  void _showSkip(PlaybackNotice notice) {
    _closeSkip();
    late final _TrackedBar skip;
    final controller = _showStandardNotice(
      context,
      notice,
      wrapContent: (text) => Builder(
        builder: (_) {
          skip.reachedScreen();
          return text;
        },
      ),
    );
    if (controller == null) return;
    skip = _TrackedBar(controller);
    _skipBar = skip;
  }

  void _closeSkip() {
    final bar = _skipBar;
    _skipBar = null;
    if (bar != null && mounted) bar.end();
  }

  /// A refused or dropped plugin song may be heard elsewhere: the notice is
  /// shown once, after the check, and not at all when the user moved on.
  Future<void> _offerOtherSource(StoppedAtFailure notice) async {
    final heard = _heard;
    final player = ref.read(playerControllerProvider);
    final item = player.queueState.currentItem;
    final container = ProviderScope.containerOf(context, listen: false);
    OtherSong? song;
    if (item != null) {
      try {
        final info = (await container.read(trackRowLoaderProvider)([
          item.trackId,
        ])).firstOrNull;
        final found = info == null
            ? null
            : otherSongOf(info, entryId: item.entryId);
        if (found != null && await hasOtherPlace(container, found.installId)) {
          song = found;
        }
      } on Object catch (e) {
        _log.warning('looking for another source failed: ${e.runtimeType}');
      }
    }
    if (!mounted ||
        heard != _heard ||
        player.queueState.currentItem?.entryId != item?.entryId ||
        player.intent == PlayIntent.playing) {
      return;
    }
    _showPause(notice, otherSource: song);
  }

  void _showPause(PlaybackNotice notice, {OtherSong? otherSource}) {
    final player = ref.read(playerControllerProvider);
    final entryId = player.queueState.currentItem?.entryId;
    late final _TrackedBar pause;
    final controller = _showStandardNotice(
      context,
      notice,
      otherSource: otherSource,
      canRetry: entryId == null
          ? null
          : () => player.queueState.currentItem?.entryId == entryId,
      wrapContent: (text) => Builder(
        builder: (_) {
          pause.reachedScreen();
          return text;
        },
      ),
    );
    if (controller == null) return;
    pause = _TrackedBar(controller, entryId: entryId);
    _pauseBar = pause;
    unawaited(
      controller.closed.then((_) {
        if (identical(_pauseBar, pause)) _pauseBar = null;
      }),
    );
  }

  void _closePause() {
    final bar = _pauseBar;
    _pauseBar = null;
    if (bar != null && mounted) bar.end();
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    unawaited(_loadingSub?.cancel());
    unawaited(_nowSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Whether the slow-source notice is still worth showing. It tells of a
/// passing state, so it is dropped (never kept for later) when the app is
/// hidden (a window without focus is still visible) or when the load it is
/// about is over. A null [lifecycle] (no engine binding yet) counts as shown.
bool slowNoticeStillUseful({
  required AppLifecycleState? lifecycle,
  required PlaybackLoading loading,
}) {
  return !appHidden(lifecycle) && loading.kind != LoadingKind.none;
}

/// Whether nothing of the app is on screen.
bool appHidden(AppLifecycleState? lifecycle) =>
    lifecycle == AppLifecycleState.hidden ||
    lifecycle == AppLifecycleState.paused ||
    lifecycle == AppLifecycleState.detached;

/// Shows [notice] as a snack bar: its words, and its action when it has one.
/// A rate-limit pause counts down in the bar and stays until the count ends.
///
/// [now] replaces the wall clock of the countdown (tests only).
void showPlaybackNotice(
  BuildContext context,
  PlaybackNotice notice, {
  DateTime Function()? now,
}) {
  final l10n = AppLocalizations.of(context);
  if (notice case PausedRateLimited()) {
    showCountdownSnackBar(
      context,
      sentence: (remaining) => rateLimitedSentence(l10n, notice, remaining),
      remaining: notice.remaining,
      actionLabel: l10n.playbackNoticeRetry,
      onAction: notice.retry,
      now: now ?? DateTime.now,
    );
    return;
  }
  if (notice case RepeatCycled(:final undo)) {
    // Own toast: quick presses show the last mode, see [RepeatNoticeToast].
    RepeatNoticeToast.show(
      ScaffoldMessenger.of(context),
      noticeText(l10n, notice),
      actionLabel: undo == null ? null : l10n.playbackUndo,
      onAction: undo == null ? null : () => unawaited(_runUndo(undo)),
    );
    return;
  }
  _showStandardNotice(context, notice);
}

ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _showStandardNotice(
  BuildContext context,
  PlaybackNotice notice, {
  bool Function()? canRetry,
  Widget Function(Widget text)? wrapContent,
  OtherSong? otherSource,
}) {
  final l10n = AppLocalizations.of(context);
  (String, VoidCallback)? button(NoticeAction? action) {
    switch (action) {
      case NoticeAction.retry:
        final retry = switch (notice) {
          PausedOffline(:final retry) => retry,
          PausedSourceBusy(:final retry) => retry,
          StoppedAtFailure(:final retry) => retry,
          _ => null,
        };
        if (retry == null) return null;
        return (
          l10n.playbackNoticeRetry,
          canRetry == null
              ? retry
              : () {
                  if (canRetry()) retry();
                },
        );
      case NoticeAction.openSettings:
        final router = GoRouter.maybeOf(context);
        if (notice is PausedForSilence && router != null) {
          final container = ProviderScope.containerOf(context, listen: false);
          return (
            l10n.playbackNoticeSettings,
            () {
              fromShell(router, () {
                container.read(nowPlayingPanelProvider.notifier).close();
                // A settings page is a shell branch: `go`, not a push.
                router.go(playbackSilenceSettingsLocation);
              });
            },
          );
        }
        if (notice is! PausedNeedsConfig) return null;
        if (router == null) {
          // Shown without its action: there is no router to open the page with.
          _log.warning('needs-config notice without a router: no action shown');
          return null;
        }
        final container = ProviderScope.containerOf(context, listen: false);
        final VoidCallback? open = switch (notice.origin) {
          PluginOrigin(:final installId) => () => unawaited(
            router.push<void>(PluginPaths.plugin(installId)),
          ),
          CloudOrigin(kind: final kind?, :final sourceUid) =>
            () => container.read(openCloudAccountProvider(router))(
              kind,
              sourceUid,
            ),
          // A gone account has no page to open.
          CloudOrigin() => null,
        };
        if (open == null) return null;
        return (
          l10n.playbackNoticeOpenSettings,
          () {
            fromShell(router, () {
              container.read(nowPlayingPanelProvider.notifier).close();
              open();
            });
          },
        );
      case NoticeAction.repeatCurrent:
        if (notice case RepeatCountDropped(:final apply?)) {
          return (
            l10n.playbackNoticeRepeatThis,
            () => unawaited(_runUndo(apply)),
          );
        }
        return null;
      case NoticeAction.otherSource:
        if (otherSource == null) return null;
        final container = ProviderScope.containerOf(context, listen: false);
        final router = GoRouter.maybeOf(context);
        return (
          l10n.onlineOtherSource,
          () {
            final under =
                router?.routerDelegate.navigatorKey.currentContext ?? context;
            if (under.mounted) {
              unawaited(openOtherSource(container, under, otherSource));
            }
          },
        );
      case NoticeAction.next:
        final next = _nextOf(notice);
        return next == null ? null : (l10n.playbackNoticeNextSong, next);
      case NoticeAction.rescan:
        final container = ProviderScope.containerOf(context, listen: false);
        return (
          l10n.playbackNoticeRescan,
          () => unawaited(
            _runUndo(
              () async => container.read(libraryScanCommandsProvider).rescan(),
            ),
          ),
        );
      case NoticeAction.grant:
        final container = ProviderScope.containerOf(context, listen: false);
        return (
          l10n.playbackNoticeGrant,
          () => unawaited(_runUndo(() => _askForAudio(container))),
        );
      case null:
        return null;
    }
  }

  var first = button(
    otherSource == null ? noticeAction(notice) : NoticeAction.otherSource,
  );
  var second = button(
    otherSource == null ? noticeSecondAction(notice) : NoticeAction.next,
  );
  var words = noticeText(l10n, notice);
  final problem = _problemOf(context, notice);
  if (problem != null) {
    words = problem.text(context);
    // Of a busy pause, `first` is the retry and `second` the next song.
    final kept = switch (problem.only) {
      SourceProblemButton.retry => first,
      SourceProblemButton.next => second ?? first,
      null => null,
    };
    if (problem.actionLabel case final label?) {
      // The bar holds two: its own stays beside the next song, else retry.
      second = kept ?? second ?? first;
      final retry = first?.$2;
      final router = GoRouter.maybeOf(context);
      first = (
        label(context),
        () {
          final under =
              router?.routerDelegate.navigatorKey.currentContext ?? context;
          if (under.mounted) unawaited(problem.act(under, retry));
        },
      );
    } else if (kept != null) {
      first = kept;
      second = null;
    }
  }
  return showAppSnackBarOn(
    ScaffoldMessenger.of(context),
    words,
    actionLabel: first?.$1,
    actionSemanticsLabel: otherSource == null
        ? null
        : l10n.onlineOtherSourceRead,
    onAction: first?.$2,
    secondActionLabel: second?.$1,
    onSecondAction: second?.$2,
    wrapContent: wrapContent,
    persistent: noticeStaysUntilDismissed(notice),
  );
}

/// What an extension attached to the run [notice] tells of.
SourceProblem? _problemOf(BuildContext context, PlaybackNotice notice) {
  if (notice case PausedSourceBusy(:final installId?, :final songId?)) {
    return ProviderScope.containerOf(
      context,
      listen: false,
    ).read(sourceProblemsProvider)[(installId: installId, songId: songId)];
  }
  return null;
}

/// Runs a notice's undo. A player that went away meanwhile has nothing to
/// restore, so a failure is logged, never thrown into the tap handler.
Future<void> _runUndo(Future<void> Function() undo) async {
  try {
    await undo();
  } on Object catch (e) {
    _log.warning('undo of a notice failed: $e');
  }
}

/// Asks for the permission to read music; a system that no longer asks gets
/// its settings page.
Future<void> _askForAudio(ProviderContainer container) async {
  final permissions = container.read(mediaPermissionStateProvider.notifier);
  // The cached state may still say granted.
  await permissions.refresh();
  final state = await permissions.request();
  if (state.audio == MediaPermissionStatus.permanentlyDenied) {
    await permissions.openSettings();
  }
}

/// What an action button of a snack bar does.
enum NoticeAction {
  retry,
  openSettings,
  repeatCurrent,
  next,
  rescan,
  grant,

  /// Never [noticeAction]'s own: it depends on what else is installed.
  otherSource,
}

void Function()? _nextOf(PlaybackNotice notice) => switch (notice) {
  StoppedAtFailure(:final next) ||
  PausedOffline(:final next) ||
  PausedSourceBusy(:final next) => next,
  _ => null,
};

/// Whether [notice] pauses playback and stays on screen with a close icon
/// until tapped, dismissed, or playback starts again.
bool noticeStaysUntilDismissed(PlaybackNotice notice) => switch (notice) {
  PausedOffline() ||
  PausedSourceBusy() ||
  PausedNeedsConfig() ||
  StoppedAtFailure() => true,
  _ => false,
};

/// The second button of [notice]: playing on, after what fixes the song.
NoticeAction? noticeSecondAction(PlaybackNotice notice) =>
    _nextOf(notice) != null && noticeAction(notice) != NoticeAction.next
    ? NoticeAction.next
    : null;

/// The first action [notice] offers, or null (local notices have none).
NoticeAction? noticeAction(PlaybackNotice notice) => switch (notice) {
  StoppedAtFailure(failure: PlayFailure(kind: PlayFailureKind.noPermission)) =>
    NoticeAction.grant,
  StoppedAtFailure(:final retry) when retry != null => NoticeAction.retry,
  StoppedAtFailure(:final inRow, :final allMissing, :final failure)
      when inRow >= 3
          ? allMissing
          : failure.kind == PlayFailureKind.fileMissing =>
    NoticeAction.rescan,
  StoppedAtFailure(:final next) when next != null => NoticeAction.next,
  PausedOffline() ||
  PausedSourceBusy() ||
  PausedRateLimited() => NoticeAction.retry,
  PausedNeedsConfig() || PausedForSilence() => NoticeAction.openSettings,
  RepeatCountDropped(:final apply) when apply != null =>
    NoticeAction.repeatCurrent,
  _ => null,
};

/// "1 phút" / "45 giây": minutes rounded up from one minute, else seconds.
String pauseLengthText(AppLocalizations l10n, Duration length) =>
    length.inSeconds >= 60
    ? l10n.playbackNoticePauseMinutes((length.inSeconds + 59) ~/ 60)
    : l10n.playbackNoticePauseSeconds(length.inSeconds);

/// The sentence of a rate-limit pause with [remaining] left; at zero the
/// "no longer paused" sentence.
String rateLimitedSentence(
  AppLocalizations l10n,
  PausedRateLimited notice,
  Duration remaining,
) => remaining > Duration.zero
    ? l10n.playbackNoticePausedRateLimited(
        notice.sourceName,
        pauseLengthText(l10n, notice.pauseLength),
        formatClock(remaining, roundUp: true),
      )
    : l10n.playbackNoticePauseEnded(notice.sourceName);

/// Longest song title a notice shows.
const _titleLimit = 40;

/// [title] cut by whole characters, so an emoji or an accent is never split.
String _short(String title) => title.characters.length > _titleLimit
    ? '${title.characters.take(_titleLimit)}…'
    : title;

/// Words for [notice].
String noticeText(
  AppLocalizations l10n,
  PlaybackNotice notice,
) => switch (notice) {
  TrackSkipped(
    :final title,
    :final count,
    reason: UnplayableReason.sourceRemoved,
  )
      when count > 1 =>
    l10n.playbackNoticeSkippedRemovedMany(_short(title), '${count - 1}'),
  TrackSkipped(:final title, reason: UnplayableReason.sourceRemoved) =>
    l10n.playbackNoticeSkippedRemoved(_short(title)),
  TrackSkipped(:final title, :final count, reason: UnplayableReason.offline)
      when count > 1 =>
    l10n.playbackNoticeSkippedOfflineMany(_short(title), '${count - 1}'),
  TrackSkipped(:final title, reason: UnplayableReason.offline) =>
    l10n.playbackNoticeSkippedOffline(_short(title)),
  TrackSkipped(:final title, :final count, reason: UnplayableReason.proLocked)
      when count > 1 =>
    l10n.playbackNoticeSkippedLockedMany(_short(title), '${count - 1}'),
  TrackSkipped(:final title, reason: UnplayableReason.proLocked) =>
    l10n.playbackNoticeSkippedLocked(_short(title)),
  TrackSkipped(:final title, :final count, :final reason) => switch (reason) {
    UnplayableReason.missing ||
    UnplayableReason.noMount ||
    UnplayableReason.unknownTrack =>
      count > 1
          ? l10n.playbackNoticeSkippedMany(_short(title), '${count - 1}')
          : l10n.playbackNoticeSkipped(_short(title)),
    UnplayableReason.cue =>
      count > 1
          ? l10n.playbackNoticeSkippedUnreadableMany(
              _short(title),
              '${count - 1}',
            )
          : l10n.playbackNoticeSkippedUnreadable(_short(title)),
    // Different reasons, or one with no words of its own.
    _ =>
      count > 1
          ? l10n.playbackNoticeSkippedLockedMany(_short(title), '${count - 1}')
          : l10n.playbackNoticeSkippedLocked(_short(title)),
  },
  TrackFailed() => _failedText(l10n, notice),
  FirstTrack() => l10n.playbackNoticeFirstTrack,
  QueueEnd() => l10n.playbackNoticeQueueEnd,
  QueueEmpty() => l10n.playbackNoticeQueueEmpty,
  FocusDenied() => l10n.playbackNoticeFocusDenied,
  RepeatCycled(:final mode) => switch (mode) {
    RepeatMode.off => l10n.playbackNoticeRepeatOff,
    RepeatMode.one => l10n.playbackNoticeRepeatOne,
    RepeatMode.all || RepeatMode.allShuffled => l10n.playbackNoticeRepeatAll,
  },
  RepeatCountDropped() => l10n.playbackNoticeRepeatDropped,
  PausedForSilence() => l10n.playbackNoticePausedSilence,
  PausedOffline() => l10n.playbackNoticePausedOffline,
  PausedRateLimited() => rateLimitedSentence(l10n, notice, notice.remaining),
  PausedNeedsConfig(:final sourceName) => l10n.playbackNoticePausedNeedsConfig(
    sourceName,
  ),
  PausedSourceBusy(:final sourceName) => l10n.playbackNoticePausedBusy(
    sourceName,
  ),
  SourceSlow(:final sourceName) => l10n.playbackNoticeSourceSlow(sourceName),
  StoppedAtFailure() => _stoppedText(l10n, notice),
};

String _stoppedText(AppLocalizations l10n, StoppedAtFailure n) {
  if (n.inRow >= 3) {
    return n.allMissing
        ? l10n.playbackNoticeStoppedRowMissing
        : l10n.playbackNoticeStoppedRow;
  }
  final f = n.failure;
  return switch (f.kind) {
    PlayFailureKind.fileMissing => l10n.playbackNoticeStoppedMissing(
      _short(n.title),
    ),
    PlayFailureKind.fileUnreadable => l10n.playbackNoticeStoppedUnreadable(
      _short(n.title),
    ),
    PlayFailureKind.gone when f.sourceName != null =>
      l10n.playbackNoticeStoppedGone(_short(n.title), f.sourceName!),
    PlayFailureKind.restricted
        when f.sourceName != null && f.sourceName!.isNotEmpty =>
      l10n.playbackNoticeStoppedRestricted(_short(n.title), f.sourceName!),
    PlayFailureKind.live => l10n.playbackNoticeStoppedLive(_short(n.title)),
    PlayFailureKind.removedFromLibrary => l10n.playbackNoticeStoppedRemoved(
      _short(n.title),
    ),
    PlayFailureKind.sourceRemoved => l10n.libraryRowPluginGoneTapBare,
    PlayFailureKind.sourceLocked => l10n.onlineSourcesFreeLine(
      freeStreamingLimit,
    ),
    PlayFailureKind.accountLocked when f.sourceName != null =>
      l10n.cloudNeedsProTap(f.sourceName!),
    PlayFailureKind.accountUnsupported when f.sourceName != null =>
      l10n.cloudUnsupportedTap(f.sourceName!),
    PlayFailureKind.noPermission => l10n.playbackNoticeStoppedNoPermission,
    // These have no words of their own without a name to give.
    PlayFailureKind.gone ||
    PlayFailureKind.restricted ||
    PlayFailureKind.accountLocked ||
    PlayFailureKind.accountUnsupported => l10n.playbackNoticeFailed(
      _short(n.title),
    ),
    PlayFailureKind.format ||
    PlayFailureKind.refused ||
    PlayFailureKind.busy ||
    PlayFailureKind.offline => _failedText(
      l10n,
      TrackFailed(
        n.title,
        sourceName: f.sourceName,
        cause: f.cause ?? RemoteFailureCause.other,
        code: f.code,
      ),
    ),
  };
}

String _failedText(AppLocalizations l10n, TrackFailed n) {
  final source = n.sourceName;
  final code = n.code;
  final title = _short(n.title);
  return switch (n.cause) {
    null when n.count > 1 => l10n.playbackNoticeSkippedUnreadableMany(
      title,
      '${n.count - 1}',
    ),
    null => l10n.playbackNoticeSkippedUnreadable(title),
    RemoteFailureCause.linkRefused ||
    RemoteFailureCause.formatUnsupported ||
    RemoteFailureCause.insecure ||
    RemoteFailureCause.other when n.count > 1 =>
      l10n.playbackNoticeSkippedLockedMany(title, '${n.count - 1}'),
    RemoteFailureCause.restricted
        when source != null && source.isNotEmpty && n.count > 1 =>
      l10n.playbackNoticeFailedRestrictedMany(title, '${n.count - 1}', source),
    RemoteFailureCause.restricted when source != null && source.isNotEmpty =>
      l10n.playbackNoticeFailedRestricted(title, source),
    // No name to give.
    RemoteFailureCause.restricted when n.count > 1 =>
      l10n.playbackNoticeSkippedLockedMany(title, '${n.count - 1}'),
    RemoteFailureCause.live when n.count > 1 =>
      l10n.playbackNoticeFailedLiveMany(title, '${n.count - 1}'),
    RemoteFailureCause.live => l10n.playbackNoticeFailedLive(title),
    RemoteFailureCause.linkRefused when source != null && code != null =>
      l10n.playbackNoticeFailedLink(title, source, code),
    RemoteFailureCause.insecure when source != null =>
      l10n.playbackNoticeFailedSecure(title, source),
    RemoteFailureCause.formatUnsupported when source != null =>
      l10n.playbackNoticeFailedFormat(title, source),
    RemoteFailureCause.gone when source != null && n.count > 1 =>
      l10n.playbackNoticeFailedGoneMany(title, '${n.count - 1}', source),
    RemoteFailureCause.gone when source != null =>
      l10n.playbackNoticeFailedGone(title, source),
    RemoteFailureCause.linkRefused || RemoteFailureCause.other
        when code != null =>
      l10n.playbackNoticeFailedCode(title, code),
    _ => l10n.playbackNoticeFailed(title),
  };
}

/// A snack bar tracked from queuing until it closes. If the state it tells
/// about ends while the bar still waits behind another one, it closes as it
/// arrives on screen.
class _TrackedBar {
  _TrackedBar(this._controller, {this.entryId}) {
    unawaited(_controller.closed.then((_) => _gone = true));
  }

  final ScaffoldFeatureController<SnackBar, SnackBarClosedReason> _controller;
  final int? entryId;
  bool _onScreen = false;
  bool _ended = false;
  bool _closing = false;
  bool _gone = false;

  /// The bar is built: it is the one on screen now.
  void reachedScreen() {
    _onScreen = true;
    if (_ended && !_closing) {
      _closing = true;
      // Closing is invalid while building; this frame will run the callback.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_gone) _controller.close();
      });
    }
  }

  /// The state it tells about is over.
  void end() {
    _ended = true;
    if (_onScreen && !_gone && !_closing) {
      _closing = true;
      _controller.close();
    }
  }
}
