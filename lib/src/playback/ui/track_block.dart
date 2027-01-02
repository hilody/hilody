import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show ColorScheme;

import '../../../l10n/gen/app_localizations.dart';
import '../../extension/domain/cloud_source_block.dart';
import '../../extension/state/extension_providers.dart';
import '../../media/domain/cloud_account_states.dart';
import '../../media/domain/remote_sources.dart';
import '../../media/domain/remote_track_info.dart';
import '../../media/domain/track_id.dart';
import '../../media/domain/track_info.dart';
import '../../platform/state/network_cost_provider.dart';
import '../../plugins/domain/install/free_rule.dart';
import '../../plugins/state/remote_sources_provider.dart';
import '../../plugins/state/source_problems_provider.dart';

import '../domain/play_failure.dart';
import '../domain/playback_notice.dart' show RemoteFailureCause;
import '../state/cloud_account_resolver.dart';
import '../state/play_failure_providers.dart';
import '../state/playback_data_providers.dart';
import '../state/playback_providers.dart';
import '../state/stream_store_provider.dart';
import '../state/track_info_providers.dart';
export '../state/cloud_account_resolver.dart';

/// What a row knows about the source of one online song: whether it can play
/// now and the plugin's name (null when no plugin row of that id exists).
/// A record, so `select` rebuilds a row only when its own answer changes.
typedef TrackSource = ({TrackSourceState state, String? name});

/// The answer for [info]; null for a song that is not online.
TrackSource? trackSourceOf(RemoteSources sources, TrackInfo info) {
  final remote = info.remote;
  if (remote == null) return null;
  return (
    state: sources.stateOf(remote),
    name: sources.nameOf(remote.installId),
  );
}

/// Watches only the answer for [info]: nothing for a local song, so a plugin
/// change rebuilds no local row.
TrackSource? watchTrackSource(WidgetRef ref, TrackInfo? info) {
  if (info == null || info.remote == null) return null;
  return ref.watch(
    remoteSourcesProvider.select((sources) => trackSourceOf(sources, info)),
  );
}

/// How a row of an online song that cannot play looks and answers.
class TrackBlock {
  const TrackBlock({
    required this.line,
    required this.broken,
    required this.message,
    this.blocksPlayback = true,
    this.actionLabel,
    this.action,
    this.onBlockedTap,
    this.fromFailure = false,
    this.offline = false,
  });

  /// For the third line: the state with the source name when known, or the
  /// source name alone for a source past the Free limit.
  final String line;

  /// Needs the user to act (the plugin is gone): the third line is in the
  /// error colour. False for a Pro lock, which ends by itself.
  final bool broken;

  /// What a tap says, in place of playing.
  final String message;

  /// A previous connection failure is advisory. A tap can retry the stream.
  final bool blocksPlayback;

  String? get queueDisabledReason => blocksPlayback ? message : null;

  final String? actionLabel;
  final void Function(BuildContext)? action;

  /// Optional non-blocking side effect run when a blocked row is tapped (for
  /// example a throttled background check of a gone row).
  final VoidCallback? onBlockedTap;

  /// Colour of [line] outside a card (player bars, Now Playing).
  Color colorOn(ColorScheme scheme) =>
      broken ? scheme.error : scheme.onSurfaceVariant;

  /// Told by the player (or a scan), not by the source: a retry hides it.
  final bool fromFailure;

  /// Only the network is missing: a tap offers to try again, and the song
  /// that is really playing does not look blocked.
  final bool offline;
}

/// The short words an extension attached to the run of [remote] that
/// [failure] ended; null for any other failure (a lost network above all).
String? problemLineOf(
  WidgetRef ref,
  PlayFailure failure,
  RemoteTrackInfo? remote,
) {
  if (failure.kind != PlayFailureKind.busy || remote == null) return null;
  final problem = ref.watch(
    sourceProblemsProvider.select(
      (m) => m[(installId: remote.installId, songId: remote.locator)],
    ),
  );
  return problem?.shortText(ref.context);
}

/// [failureBlock] of the current song, for a place that holds no track.
TrackBlock currentFailureBlock(
  WidgetRef ref,
  AppLocalizations l,
  PlayFailure failure,
) {
  String? line;
  // Nothing attached: nothing more is read.
  if (failure.kind == PlayFailureKind.busy &&
      !ref.watch(sourceProblemsProvider.select((m) => m.isEmpty))) {
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    if (id != null) {
      line = problemLineOf(
        ref,
        failure,
        ref.watch(trackInfoProvider(id).select((a) => a.value?.remote)),
      );
    }
  }
  return failureBlock(l, failure, problemLine: line);
}

/// Why a song could not play, as a row, the player bars and Now Playing
/// say it. A tap tries again. [problemLine] replaces the words.
TrackBlock failureBlock(
  AppLocalizations l,
  PlayFailure failure, {
  String? problemLine,
}) {
  final name = failure.sourceName;
  final named = name != null && name.isNotEmpty;
  final line =
      problemLine ??
      switch (failure.kind) {
        PlayFailureKind.fileMissing => l.playbackRowFileMissing,
        PlayFailureKind.fileUnreadable => l.playbackRowFileUnreadable,
        PlayFailureKind.gone when named => l.cloudGone(name),
        PlayFailureKind.restricted when named => l.playbackRowRestricted(name),
        PlayFailureKind.live => l.playbackRowLive,
        PlayFailureKind.busy when named => l.playbackRowSourceNoAnswer(name),
        PlayFailureKind.refused
            when failure.cause == RemoteFailureCause.insecure =>
          l.playbackRowInsecure,
        PlayFailureKind.offline =>
          named ? '${l.cloudNetwork} · $name' : l.cloudNetwork,
        PlayFailureKind.removedFromLibrary => l.playbackRowRemoved,
        PlayFailureKind.noPermission => l.playbackRowNoPermission,
        PlayFailureKind.sourceRemoved => l.libraryRowPluginGone,
        // Only the source, as on a locked row: a tap names Pro.
        PlayFailureKind.sourceLocked => named ? name : l.libraryRowCannotPlay,
        // The words of the account's own block.
        PlayFailureKind.accountLocked when named =>
          '${l.onlineSourcesLockedHint} · $name',
        PlayFailureKind.accountUnsupported when named => l.cloudUnsupported(
          name,
        ),
        PlayFailureKind.accountLocked ||
        PlayFailureKind.accountUnsupported ||
        PlayFailureKind.gone ||
        PlayFailureKind.restricted ||
        PlayFailureKind.busy ||
        PlayFailureKind.format ||
        PlayFailureKind.refused => l.libraryRowCannotPlay,
      };
  return TrackBlock(
    line: line,
    // The error colour only where the user has to act.
    broken:
        failure.kind != PlayFailureKind.busy &&
        failure.cause != RemoteFailureCause.insecure &&
        failure.kind != PlayFailureKind.offline &&
        failure.kind != PlayFailureKind.sourceLocked &&
        failure.kind != PlayFailureKind.accountLocked &&
        failure.kind != PlayFailureKind.accountUnsupported,
    message: line,
    blocksPlayback: false,
    fromFailure: true,
  );
}

/// The one place that turns the state of a song's source into words. Null
/// when the song plays (or is not online, or nothing is known yet).
TrackBlock? trackBlockOf(
  AppLocalizations l10n,
  TrackInfo info,
  TrackSource? source, {
  CloudAccountState? cloud,
  CloudAccountOpener? open,
  CloudReAdd? reAdd,
  CloudGoneRetry? retryGone,
  bool offline = false,
}) {
  if (cloud != null) {
    return cloudTrackBlock(
      l10n,
      cloud,
      trackId: info.id,
      open: open,
      reAdd: reAdd,
      retryGone: retryGone,
    );
  }
  if (info.remote == null || source == null) return null;
  return pluginTrackBlock(l10n, source, offline: offline);
}

/// Shared with browsed cards that do not yet have a track row.
TrackBlock? pluginTrackBlock(
  AppLocalizations l10n,
  TrackSource source, {
  required bool offline,
}) {
  final name = _nameOf(source);
  return switch (source.state) {
    TrackSourceState.available when !offline => null,
    TrackSourceState.available => TrackBlock(
      line: name == null ? l10n.cloudNetwork : '${l10n.cloudNetwork} · $name',
      broken: false,
      message: l10n.playbackNoticePausedOffline,
      offline: true,
    ),
    TrackSourceState.removed => TrackBlock(
      line: name == null
          ? l10n.libraryRowPluginGone
          : l10n.libraryMenuPluginGone(name),
      broken: true,
      message: name == null
          ? l10n.libraryRowPluginGoneTapBare
          : l10n.libraryRowPluginGoneTap(name),
    ),
    TrackSourceState.locked => TrackBlock(
      // Only the source: a Pro text on every row would nag. A tap names Pro.
      line: name ?? l10n.libraryRowCannotPlay,
      broken: false,
      message: l10n.onlineSourcesFreeLine(freeStreamingLimit),
    ),
  };
}

/// "Source: Audius" for screen readers, on every online row; null for a
/// local song or when the plugin's name is unknown. A locked source adds that
/// the song can't play: its third line shows that only by being dimmed.
String? sourceNoteOf(
  AppLocalizations l10n,
  TrackInfo info,
  TrackSource? source,
) {
  if (info.remote == null || source == null) return null;
  final name = _nameOf(source);
  if (name == null) return null;
  return source.state == TrackSourceState.locked
      ? l10n.libraryRowSourceNoteCannotPlay(name)
      : l10n.libraryRowSourceNote(name);
}

String? _nameOf(TrackSource source) {
  final name = source.name;
  return name == null || name.isEmpty ? null : name;
}

/// Third line of a blocked row: [prefix] (a time, a count) then the state.
String blockedLine(TrackBlock block, String? prefix) =>
    prefix == null || prefix.isEmpty ? block.line : '$prefix · ${block.line}';

/// The states a local copy plays through. An allow list: a state added later
/// stays blocked until it is listed here.
const _playsFromCopy = {
  CloudAvailability.needsLogin,
  CloudAvailability.unreachable,
  CloudAvailability.offline,
  CloudAvailability.gone,
};

/// [state] as a row or menu header shows it for a track that has a local copy
/// ([hasCopy]). [lapsed]: its source is blocked only because the licence
/// lapsed (`cloudSourceLapsedProvider`).
CloudAccountState shownWithCopy(
  CloudAccountState state,
  bool hasCopy, {
  bool lapsed = false,
}) =>
    hasCopy &&
        (_playsFromCopy.contains(state.availability) ||
            lapsed && state.availability == CloudAvailability.unusable)
    ? state.copyWith(availability: CloudAvailability.available)
    : state;

/// Whether [state] is only about a server or a network that does not answer.
bool waitsForNetwork(CloudAvailability state) =>
    state == CloudAvailability.offline ||
    state == CloudAvailability.unreachable;

/// [state] as shown for a song stored whole ([cached]). Unlike a local copy
/// the store is no lasting one: a sign-in or a lost song still blocks.
CloudAccountState shownWithCache(CloudAccountState state, bool cached) =>
    cached && waitsForNetwork(state.availability)
    ? state.copyWith(availability: CloudAvailability.available)
    : state;

TrackBlock? watchTrackBlock(
  WidgetRef ref,
  AppLocalizations l,
  TrackInfo info,
  TrackSource? source,
) {
  // Asked only by a row the network holds back.
  bool cached() => ref.watch(
    cachedTrackIdsProvider.select(
      (ids) => ids.value?.contains(info.id.value) ?? false,
    ),
  );
  var cloud = info.remote == null
      ? ref.watch(cloudAccountResolverProvider)?.call(ref, info)
      : null;
  if (cloud != null) {
    final hasCopy = ref.watch(
      localCopiesReadyProvider.select((m) => m.containsKey(info.id.value)),
    );
    cloud = shownWithCopy(
      cloud,
      hasCopy,
      lapsed:
          hasCopy &&
          cloud.block == CloudSourceBlock.locked &&
          ref.watch(cloudSourceLapsedProvider(cloud.kind)),
    );
    if (waitsForNetwork(cloud.availability)) {
      cloud = shownWithCache(cloud, cached());
    }
  }
  // Watched by plugin songs only, so a network change rebuilds no local row.
  final offline =
      info.remote != null &&
      ref.watch(networkOfflineProvider) &&
      !ref.watch(
        localCopiesReadyProvider.select((m) => m.containsKey(info.id.value)),
      ) &&
      !cached();
  var shown = source;
  if (source != null &&
      source.state == TrackSourceState.locked &&
      ref.watch(playsLockedCopyProvider(info.id.value))) {
    shown = (state: TrackSourceState.available, name: source.name);
  }
  final block = trackBlockOf(
    l,
    info,
    shown,
    cloud: cloud,
    open: cloud == null ? null : ref.watch(openCloudAccountProvider),
    reAdd: cloud == null ? null : ref.watch(openCloudAccountReAddProvider),
    retryGone:
        cloud?.availability == CloudAvailability.gone && cloud!.refreshesSongs
        ? ref.watch(cloudGoneRetryProvider)
        : null,
    offline: offline,
  );
  if (block != null) return block;
  final failure = ref.watch(playFailuresProvider.select((m) => m[info.id]));
  if (failure != null) {
    return failureBlock(
      l,
      failure,
      problemLine: problemLineOf(ref, failure, info.remote),
    );
  }
  // A scan already knows the file is gone.
  return info.remote == null &&
          cloud == null &&
          info.status == TrackAvailability.missing
      ? failureBlock(l, const PlayFailure(PlayFailureKind.fileMissing))
      : null;
}

/// What a row shows. [stoppedHere]: the row is the current song and playback
/// rests on it after a failure, so it keeps its playing look (not dimmed, no
/// error colour, a bold reason, no playing mark).
({TrackBlock? block, bool stoppedHere}) watchRowBlock(
  WidgetRef ref,
  AppLocalizations l,
  TrackInfo info,
  TrackSource? source, {
  required bool current,
}) {
  var block = watchTrackBlock(ref, l, info, source);
  if (!current) return (block: block, stoppedHere: false);
  // The song that is really playing has what it needs.
  if (ref.watch(isPlayingProvider) &&
      block != null &&
      (block.fromFailure || block.offline)) {
    block = null;
  }
  // Asked, not read off the block: a source's own block wins the words while
  // the song still stopped here.
  return (block: block, stoppedHere: ref.watch(currentFailureProvider) != null);
}

/// Why the current row stopped, for a row that only knows it is the current
/// one (an online or cloud result, with no [TrackInfo]); null otherwise.
TrackBlock? watchStoppedBlock(
  WidgetRef ref,
  AppLocalizations l, {
  required bool current,
}) {
  final failure = current ? ref.watch(currentFailureProvider) : null;
  return failure == null ? null : currentFailureBlock(ref, l, failure);
}

/// The screen reader's note of a row: the source, and that it cannot play.
String? rowSemanticsNote(
  AppLocalizations l,
  TrackBlock? block,
  String? source,
) {
  if (block == null || !block.fromFailure) return source;
  return [?source, l.libraryRowCannotPlay].join('. ');
}

/// Status line and error flag for a cloud [account]; null when playable.
/// Shared by list rows, grid cards, and song menu headers.
TrackBlock? cloudTrackBlock(
  AppLocalizations l,
  CloudAccountState account, {
  TrackId? trackId,
  CloudAccountOpener? open,
  CloudReAdd? reAdd,
  CloudGoneRetry? retryGone,
}) {
  final (:uid, :kind, :name, :availability, :block, :refreshesSongs) = account;
  final unsupported = block == CloudSourceBlock.notRegistered;
  final String line;
  switch (availability) {
    case CloudAvailability.available:
      return null;
    case CloudAvailability.removed:
      line = l.cloudRemoved(name);
    case CloudAvailability.unusable:
      line = switch (block) {
        CloudSourceBlock.locked => '${l.onlineSourcesLockedHint} · $name',
        CloudSourceBlock.notRegistered || null => l.cloudUnsupported(name),
      };
    case CloudAvailability.gone:
      line = l.cloudGone(name);
    case CloudAvailability.needsLogin:
      line = '${l.cloudLogin} · $name';
    case CloudAvailability.offline:
      line = '${l.cloudNetwork} · $name';
    case CloudAvailability.unreachable:
      line = '${l.cloudOffline} · $name';
  }
  final removed = availability == CloudAvailability.removed;
  final login = availability == CloudAvailability.needsLogin;
  // A source this build cannot use cannot be added again either.
  final addAgain = removed && block == null && reAdd != null;
  final goneRefreshable =
      availability == CloudAvailability.gone && refreshesSongs;
  return TrackBlock(
    line: line,
    blocksPlayback: availability != CloudAvailability.unreachable,
    broken: login || availability == CloudAvailability.gone,
    message: switch (availability) {
      CloudAvailability.removed =>
        unsupported ? l.cloudUnsupportedKind : l.cloudRemovedTap(name),
      CloudAvailability.unusable =>
        unsupported ? l.cloudUnsupportedTap(name) : l.cloudNeedsProTap(name),
      CloudAvailability.offline => l.playbackNoticePausedOffline,
      _ => line,
    },
    offline: availability == CloudAvailability.offline,
    actionLabel: addAgain
        ? l.cloudReAdd
        : login && open != null
        ? l.cloudSignIn
        : null,
    action: addAgain
        ? (context) => reAdd(context, uid)
        : login && open != null
        ? (context) => open(context, kind, uid)
        : null,
    onBlockedTap: goneRefreshable && retryGone != null && trackId != null
        ? () => retryGone(trackId, uid)
        : null,
  );
}

/// [retry] plays the song as a plain tap would; offered for a row that only
/// lacks the network.
void showTrackBlock(
  BuildContext context,
  TrackBlock block, {
  VoidCallback? retry,
}) {
  block.onBlockedTap?.call();
  final action = block.action;
  final again = block.offline ? retry : null;
  final anchor = Navigator.of(context).context;
  showAppSnackBar(
    context,
    block.message,
    actionLabel: again != null
        ? AppLocalizations.of(context).playbackNoticeRetry
        : block.actionLabel,
    onAction:
        again ??
        (action == null
            ? null
            : () {
                if (anchor.mounted) {
                  action(anchor);
                }
              }),
  );
}
