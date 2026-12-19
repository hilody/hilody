import '../conversation/track_ref_snapshot.dart';
import 'ai_tool.dart';
import 'item_caps.dart';
import 'model_text.dart';
import 'schema_validator.dart';
import 'tool_args.dart';
import 'tool_env.dart';

/// Most ids one write call takes.
const int writeIdsMax = 200;

/// Error text [WriteTool.call] returns when `env.cancelled()` is true before
/// `execute` runs. `ToolBatch` replaces it with timeout or stop wording.
const writeCancelledText = 'not run: cancelled before the change';

/// A write that was checked against the library as it is now: the card to
/// show and the action to run, or the reason it cannot run.
class WritePlan {
  const WritePlan.ready(
    ToolPreview this.preview,
    Future<ToolOutcome> Function() this.execute,
  ) : refusal = null,
      limitReached = false;
  const WritePlan.refuse(String this.refusal, {this.limitReached = false})
    : preview = null,
      execute = null;

  final ToolPreview? preview;
  final Future<ToolOutcome> Function()? execute;
  final String? refusal;
  final bool limitReached;
}

/// A tool that changes the user's queue or playlists. [describe] and [call]
/// both go through [plan], so what runs is checked again against the library
/// at that moment, never trusted from the card.
abstract class WriteTool extends AiTool {
  const WriteTool();

  @override
  ToolRisk get risk => ToolRisk.write;

  /// Checks [args] (already schema-valid) and prepares the write.
  Future<WritePlan> plan(Map<String, Object?> args, ToolEnv env);

  @override
  Future<ToolPreview?> describe(Map<String, Object?> args, ToolEnv env) async {
    final problem = validateAgainstSchema(parameters, args);
    if (problem != null) {
      return ToolPreview.refused('invalid arguments: $problem');
    }
    final p = await plan(args, env);
    return p.preview ??
        ToolPreview.refused(p.refusal!, limitReached: p.limitReached);
  }

  @override
  Future<ToolOutcome> call(Map<String, Object?> args, ToolEnv env) async {
    final p = await plan(args, env);
    if (p.execute == null) {
      return p.limitReached
          ? ToolOutcome.limit(p.refusal!)
          : ToolOutcome.error(p.refusal!);
    }
    // shortcut: checked only between plan and execute; an execute already
    // started (PlaylistsWritePortImpl.add / removeEntries do 2–3 reads before
    // their transaction, data/tool_env_write.dart:124-184) is not interrupted.
    // Thread the flag into the port if that window matters.
    if (env.cancelled()) {
      return const ToolOutcome.error(writeCancelledText);
    }
    return p.execute!();
  }
}

/// The `trackIds` property of a write schema.
Map<String, Object?> trackIdsProperty(String description) => {
  'type': 'array',
  'items': {'type': 'integer'},
  'maxItems': writeIdsMax,
  'description': description,
};

/// Snapshot of a visible track for a card or a done part. The text comes
/// from tags, so it is cleaned like model text.
TrackRefSnapshot snapshotOf(TrackRow t) => TrackRefSnapshot(
  trackId: t.id,
  title: sanitizeModelText(t.title, maxRunes: 200),
  artist: sanitizeModelText(t.artist ?? '', maxRunes: 200),
  album: t.album == null ? null : sanitizeModelText(t.album!, maxRunes: 200),
);

/// Snapshot of a track that is no longer visible: only its id is known.
TrackRefSnapshot unknownSnapshot(int id) =>
    TrackRefSnapshot(trackId: id, title: '#$id');

/// The visible tracks among the call's `trackIds`, or the refusal.
typedef ResolvedTracks = ({
  List<TrackRow> visible,
  List<int> absent,
  List<int> notApproved,
  int newToLibrary,
  String? refusal,
});

/// Reason attached when items are dropped because they were not on the
/// confirmation card the user approved.
const notOnApprovedCardText = 'not on the approved card';

/// Looks every id up through `visibleOf` (`playableOf` with [forPlay], for the
/// tools that queue songs; `savableOf` with [forSave], for playlist / Favorites
/// saves) and checks the turn's add limit. When [ToolEnv.approvedTrackIds] is
/// set, ids outside it are filtered out before the library lookup and returned
/// in `notApproved`. Absent and unapproved ids are reported, never sent on. No
/// visible track at all is a refusal (the model most likely invented the ids)
/// unless [allowEmpty].
Future<({ResolvedTracks tracks, bool limit})> resolveTracks(
  ToolEnv env,
  List<int> ids, {
  bool allowEmpty = false,
  bool forPlay = false,
  bool forSave = false,
}) async {
  assert(!(forPlay && forSave));
  final unique = ids.toSet().toList();
  final approved = env.approvedTrackIds;
  final allowedIds = approved == null
      ? unique
      : [
          for (final id in unique)
            if (approved.contains(id)) id,
        ];
  final notApproved = approved == null
      ? const <int>[]
      : [
          for (final id in unique)
            if (!approved.contains(id)) id,
        ];
  final ({List<TrackRow> visible, List<int> absent, int newToLibrary}) found;
  if (allowedIds.isEmpty) {
    found = (visible: <TrackRow>[], absent: <int>[], newToLibrary: 0);
  } else if (forSave) {
    found = await env.library.savableOf(allowedIds);
  } else {
    final r = await (forPlay
        ? env.library.playableOf(allowedIds)
        : env.library.visibleOf(allowedIds));
    found = (visible: r.visible, absent: r.absent, newToLibrary: 0);
  }
  if (found.visible.isEmpty && !allowEmpty) {
    final String refusal;
    if (ids.isEmpty) {
      refusal = 'trackIds is empty';
    } else if (found.absent.isEmpty && notApproved.isNotEmpty) {
      refusal =
          'every id was $notOnApprovedCardText: ${notApproved.join(', ')}';
    } else if (notApproved.isNotEmpty) {
      refusal =
          'none of the ids could be used (not in library: '
          '${found.absent.join(', ')}; $notOnApprovedCardText: '
          '${notApproved.join(', ')})';
    } else {
      refusal =
          'none of the ids is a song in the library: ${found.absent.join(', ')}';
    }
    return (
      tracks: (
        visible: found.visible,
        absent: found.absent,
        notApproved: notApproved,
        newToLibrary: found.newToLibrary,
        refusal: refusal,
      ),
      limit: false,
    );
  }
  final usage = await env.turnUsage();
  if (!usage.canAdd(found.visible.length)) {
    return (
      tracks: (
        visible: found.visible,
        absent: found.absent,
        notApproved: notApproved,
        newToLibrary: found.newToLibrary,
        refusal: addLimitText(usage),
      ),
      limit: true,
    );
  }
  return (
    tracks: (
      visible: found.visible,
      absent: found.absent,
      notApproved: notApproved,
      newToLibrary: found.newToLibrary,
      refusal: null,
    ),
    limit: false,
  );
}

String addLimitText(TurnItemUsage usage) =>
    'limit reached: at most $maxAddedItemsPerTurn songs can be added in one '
    'turn and ${usage.added} already were; ask the user to send another '
    'message to continue';

String removeLimitText(TurnItemUsage usage) =>
    'limit reached: at most $maxRemovedItemsPerTurn items can be removed in '
    'one turn and ${usage.removed} already were; ask the user to send '
    'another message to continue';

extension WriteArgs on Map<String, Object?> {
  List<int> get trackIds => intList('trackIds');
}
