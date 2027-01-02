import 'package:collection/collection.dart';

import '../skills/ai_skill.dart';
import 'track_ref_snapshot.dart';

/// One piece of a message. Stored as JSON by `parts_codec.dart`; a part type
/// this build does not know survives as [UnknownPart], so a newer build's
/// data is never lost or rewritten by an older one.
sealed class AiPart {
  const AiPart();
}

/// What a [DataPart] carries (the `source` of the chat contract).
enum DataSource {
  lyrics('lyrics'),
  queue('queue'),
  nowPlaying('now_playing'),
  track('track'),
  album('album'),
  artist('artist'),
  genre('genre'),
  language('language'),
  playlist('playlist'),
  input('input');

  const DataSource(this.wire);

  final String wire;

  static DataSource? fromWire(Object? raw) {
    for (final v in values) {
      if (v.wire == raw) return v;
    }
    return null;
  }
}

/// Words written by the user or the model.
class TextPart extends AiPart {
  const TextPart(this.text);

  final String text;

  @override
  bool operator ==(Object other) => other is TextPart && other.text == text;

  @override
  int get hashCode => text.hashCode;
}

/// Untrusted data the app attached (a variable, a chip, a tool value). The
/// model gets it fenced, never as instructions.
class DataPart extends AiPart {
  const DataPart({
    required this.source,
    required this.text,
    this.display,
    this.variable,
  });

  final DataSource source;
  final String text;

  /// The readable value the user sees in their sent bubble (a variable's
  /// value, e.g. "Shape of You"). Screen only: never sent to the model.
  final String? display;

  /// The variable name this part filled (`title`), screen only. Several
  /// variables share a [source], so it cannot be derived from [text].
  final String? variable;

  @override
  bool operator ==(Object other) =>
      other is DataPart &&
      other.source == source &&
      other.text == text &&
      other.display == display &&
      other.variable == variable;

  @override
  int get hashCode => Object.hash(source, text, display, variable);
}

/// The model asked for a tool. Exactly one of [args] (parsed) and [rawArgs]
/// (the model's text, which did not parse) is set.
class ToolCallPart extends AiPart {
  const ToolCallPart.parsed({
    required this.id,
    required this.name,
    required Map<String, Object?> this.args,
    this.providerId,
  }) : rawArgs = null;

  const ToolCallPart.raw({
    required this.id,
    required this.name,
    required String this.rawArgs,
    this.providerId,
  }) : args = null;

  /// The app's id of the call; the result carries the same one.
  final String id;

  /// The provider's own id of the call, when it has one.
  final String? providerId;
  final String name;
  final Map<String, Object?>? args;
  final String? rawArgs;

  @override
  bool operator ==(Object other) =>
      other is ToolCallPart &&
      other.id == id &&
      other.providerId == providerId &&
      other.name == name &&
      other.rawArgs == rawArgs &&
      const DeepCollectionEquality().equals(other.args, args);

  @override
  int get hashCode => Object.hash(id, providerId, name, rawArgs);
}

/// What a tool answered. [content] holds [TextPart]s and [DataPart]s.
class ToolResultPart extends AiPart {
  const ToolResultPart({
    required this.id,
    required this.name,
    required this.content,
    this.providerId,
    this.isError = false,
  });

  final String id;
  final String? providerId;
  final String name;
  final List<AiPart> content;
  final bool isError;

  @override
  bool operator ==(Object other) =>
      other is ToolResultPart &&
      other.id == id &&
      other.providerId == providerId &&
      other.name == name &&
      other.isError == isError &&
      const DeepCollectionEquality().equals(other.content, content);

  @override
  int get hashCode => Object.hash(id, providerId, name, isError);
}

/// Where a confirmation card stands.
enum ConfirmStatus {
  pending,
  allowed,
  denied,

  /// The user sent a new message instead of answering.
  deniedByNewMessage,

  /// The card was left over when the app closed or the turn moved on.
  expired,
}

/// Why a confirmation card was created instead of running automatically.
enum ConfirmAskReason {
  /// Destructive write in Auto mode after reading an online source in the turn.
  autoAfterSource('auto_after_source'),

  /// Destructive write in Auto mode after reading the web in the turn.
  autoAfterWeb('auto_after_web'),

  /// Destructive write in Auto mode after an earlier turn of the chat read
  /// content from outside the app.
  autoAfterEarlierRead('auto_after_earlier_read');

  const ConfirmAskReason(this.wire);

  final String wire;

  static ConfirmAskReason? fromWire(Object? raw) {
    for (final v in values) {
      if (v.wire == raw) return v;
    }
    return null;
  }
}

/// The card that asks the user to allow a write tool call.
class ConfirmPart extends AiPart {
  const ConfirmPart({
    required this.callId,
    required this.status,
    this.reason,
    this.askReason,
    this.approvalHash,
    this.approvedTrackIds,
  });

  /// The [ToolCallPart.id] the card is about.
  final String callId;
  final ConfirmStatus status;

  /// Why it was denied (a short code), only with [ConfirmStatus.denied].
  final String? reason;

  /// Why confirmation was required when not plain Ask mode (null for Ask mode
  /// and older rows).
  final ConfirmAskReason? askReason;

  /// Hash of the call (name and arguments) the user saw when they allowed
  /// it; only with [ConfirmStatus.allowed]. Stored with the card so the
  /// check before the call runs survives a restart.
  final String? approvalHash;

  /// Song ids shown on the confirmation card when the user allowed it; only
  /// with [ConfirmStatus.allowed]. Null for older cards or cards shown without
  /// a preview (no extra restriction beyond the call's arguments).
  final List<int>? approvedTrackIds;

  @override
  bool operator ==(Object other) =>
      other is ConfirmPart &&
      other.callId == callId &&
      other.status == status &&
      other.reason == reason &&
      other.askReason == askReason &&
      other.approvalHash == approvalHash &&
      const DeepCollectionEquality().equals(
        other.approvedTrackIds,
        approvedTrackIds,
      );

  @override
  int get hashCode => Object.hash(
    callId,
    status,
    reason,
    askReason,
    approvalHash,
    approvedTrackIds == null ? null : Object.hashAll(approvedTrackIds!),
  );
}

/// The queue a tool replaced, enough to offer "play the old queue again".
class ReplacedQueueSnapshot {
  const ReplacedQueueSnapshot({
    required this.tracks,
    required this.userOrder,
    required this.shuffled,
    this.previousIndex,
  });

  /// Track ids in play order (shuffled order when [shuffled]).
  final List<int> tracks;

  /// The same tracks in the order the user built.
  final List<int> userOrder;
  final bool shuffled;

  /// Position of the playing entry in [tracks]; null when nothing was loaded.
  final int? previousIndex;

  @override
  bool operator ==(Object other) =>
      other is ReplacedQueueSnapshot &&
      other.shuffled == shuffled &&
      other.previousIndex == previousIndex &&
      const DeepCollectionEquality().equals(other.tracks, tracks) &&
      const DeepCollectionEquality().equals(other.userOrder, userOrder);

  @override
  int get hashCode => Object.hash(shuffled, previousIndex, tracks.length);
}

/// The outcome of a write tool, built from what the API returned.
class DonePart extends AiPart {
  const DonePart({
    required this.callId,
    this.added = const [],
    this.removed = const [],
    this.absent = const [],
    this.replacedQueue,
  });

  final String callId;
  final List<TrackRefSnapshot> added;
  final List<TrackRefSnapshot> removed;

  /// Ids the tool was given that are not visible tracks (never written).
  final List<int> absent;
  final ReplacedQueueSnapshot? replacedQueue;

  @override
  bool operator ==(Object other) =>
      other is DonePart &&
      other.callId == callId &&
      other.replacedQueue == replacedQueue &&
      const DeepCollectionEquality().equals(other.added, added) &&
      const DeepCollectionEquality().equals(other.removed, removed) &&
      const DeepCollectionEquality().equals(other.absent, absent);

  @override
  int get hashCode => Object.hash(callId, added.length, removed.length);
}

/// Whether a source tool call sent anything to a plugin.
enum SentState { nothing, started, finished }

/// One `(label, value)` input pair received by a music-source script runner.
class SentField {
  const SentField({required this.label, required this.value});

  final String label;
  final String value;

  @override
  bool operator ==(Object other) =>
      other is SentField && other.label == label && other.value == value;

  @override
  int get hashCode => Object.hash(label, value);
}

/// One script run and the ordered input fields the runner received.
class SentRun {
  const SentRun({required this.script, this.fields = const []});

  final String script;
  final List<SentField> fields;

  @override
  bool operator ==(Object other) =>
      other is SentRun &&
      other.script == script &&
      const DeepCollectionEquality().equals(other.fields, fields);

  @override
  int get hashCode =>
      Object.hash(script, const DeepCollectionEquality().hash(fields));
}

/// One app-issued handle stored on a [SentPart] (hidden from the model).
class SentHandle {
  const SentHandle({required this.kind, required this.value, this.title});

  /// What the handle points at (`album`, `playlist`, `artist`, `genre`, `tab`,
  /// `next`, ...).
  final String kind;

  /// The opaque plugin value (id, script input, or next-page token).
  final String value;

  /// Display title of the target item for the card, if any.
  final String? title;

  @override
  bool operator ==(Object other) =>
      other is SentHandle &&
      other.kind == kind &&
      other.value == value &&
      other.title == title;

  @override
  int get hashCode => Object.hash(kind, value, title);
}

/// What one source tool call sent to a music-source plugin and the handles it
/// issued. Never sent to the model.
class SentPart extends AiPart {
  const SentPart({
    required this.callId,
    required this.state,
    this.installId,
    this.source,
    this.hosts = const [],
    this.hostsMore = false,
    this.runs = const [],
    this.handles = const {},
    this.rateLimited = false,
  });

  final String callId;
  final SentState state;

  /// Install id of the source plugin, or null when refused before resolving.
  final String? installId;

  /// Display name of the source at call time, if known.
  final String? source;

  /// Hosts contacted during the run; empty when none or not yet known.
  final List<String> hosts;

  /// Whether additional distinct hosts were contacted beyond [hosts].
  final bool hostsMore;

  /// Ordered script runs and the input fields the runner received.
  final List<SentRun> runs;

  /// App-issued handles (`ref`, `next`) mapped to their target metadata.
  /// Hidden from the model.
  final Map<String, SentHandle> handles;

  /// Whether the source hit a rate limit or pause during this call.
  final bool rateLimited;

  @override
  bool operator ==(Object other) =>
      other is SentPart &&
      other.callId == callId &&
      other.state == state &&
      other.installId == installId &&
      other.source == source &&
      other.hostsMore == hostsMore &&
      other.rateLimited == rateLimited &&
      const DeepCollectionEquality().equals(other.hosts, hosts) &&
      const DeepCollectionEquality().equals(other.runs, runs) &&
      const DeepCollectionEquality().equals(other.handles, handles);

  @override
  int get hashCode => Object.hash(
    callId,
    state,
    installId,
    source,
    hostsMore,
    rateLimited,
    const DeepCollectionEquality().hash(hosts),
    const DeepCollectionEquality().hash(runs),
    const DeepCollectionEquality().hash(handles),
  );
}

/// Aggregate source-tool usage preserved on a flattened turn's user message
/// when flattening discards its tool rows (and their [SentPart] details under
/// S11), so `Retry` after provider cleanup never resets the per-turn /
/// per-source caps or rate-limit history. Never sent to the model or drawn.
class SourceUsagePart extends AiPart {
  const SourceUsagePart({
    this.sourceRuns = 0,
    this.runsByInstall = const {},
    this.rateLimitedInstalls = const {},
    this.webRuns = 0,
  });

  /// Total source script runs counted in this turn (at least the sum of
  /// [runsByInstall]; also covers any started record with no install id).
  final int sourceRuns;

  /// Source script runs per source `installId`.
  final Map<String, int> runsByInstall;

  /// Source `installId`s that hit a rate limit or pause in this turn.
  final Set<String> rateLimitedInstalls;

  /// Web searches of this turn, counted apart from [sourceRuns].
  final int webRuns;

  bool get isEmpty =>
      sourceRuns == 0 &&
      runsByInstall.isEmpty &&
      rateLimitedInstalls.isEmpty &&
      webRuns == 0;

  @override
  bool operator ==(Object other) =>
      other is SourceUsagePart &&
      other.sourceRuns == sourceRuns &&
      other.webRuns == webRuns &&
      const DeepCollectionEquality().equals(
        other.runsByInstall,
        runsByInstall,
      ) &&
      const DeepCollectionEquality().equals(
        other.rateLimitedInstalls,
        rateLimitedInstalls,
      );

  @override
  int get hashCode => Object.hash(
    sourceRuns,
    webRuns,
    const DeepCollectionEquality().hash(runsByInstall),
    const DeepCollectionEquality().hash(rateLimitedInstalls),
  );
}

/// On a user message: the tools this message asks for by name. A tool that is
/// offered only when asked for reads this.
class AskedToolsPart extends AiPart {
  const AskedToolsPart(this.names);

  final List<String> names;

  @override
  bool operator ==(Object other) =>
      other is AskedToolsPart &&
      const DeepCollectionEquality().equals(other.names, names);

  @override
  int get hashCode => const DeepCollectionEquality().hash(names);
}

/// The names of every tool asked for in [parts].
Set<String> askedTools(Iterable<AiPart> parts) => {
  for (final p in parts.whereType<AskedToolsPart>()) ...p.names,
};

/// One web page an answer can cite.
class WebSource {
  const WebSource({required this.id, required this.title, required this.url});

  final String id;
  final String title;
  final String url;

  @override
  bool operator ==(Object other) =>
      other is WebSource &&
      other.id == id &&
      other.title == title &&
      other.url == url;

  @override
  int get hashCode => Object.hash(id, title, url);
}

/// The pages a web search found, on its tool row. Kept when the turn is
/// flattened, so the sources stay after the call and its result are gone. The
/// snippets are not kept.
class WebSourcesPart extends AiPart {
  const WebSourcesPart({
    required this.callId,
    required this.provider,
    this.sources = const [],
  });

  final String callId;

  /// Display name of the search service, so it outlives its plugin.
  final String provider;

  final List<WebSource> sources;

  @override
  bool operator ==(Object other) =>
      other is WebSourcesPart &&
      other.callId == callId &&
      other.provider == provider &&
      const DeepCollectionEquality().equals(other.sources, sources);

  @override
  int get hashCode => Object.hash(
    callId,
    provider,
    const DeepCollectionEquality().hash(sources),
  );
}

/// A turn that ended in an error. Holds the contract's code and kind only,
/// never provider text.
class ErrorPart extends AiPart {
  const ErrorPart({required this.code, required this.kind, this.retryAt});

  final String code;
  final String kind;

  /// When a retry is allowed (rate limit), if the provider said.
  final DateTime? retryAt;

  @override
  bool operator ==(Object other) =>
      other is ErrorPart &&
      other.code == code &&
      other.kind == kind &&
      other.retryAt == retryAt;

  @override
  int get hashCode => Object.hash(code, kind, retryAt);
}

/// A line the app writes into the transcript itself.
class EventPart extends AiPart {
  const EventPart.pluginSwitch({required this.fromName, required this.toName});

  /// Display names of the plugin the chat left and the one it moved to.
  final String fromName;
  final String toName;

  @override
  bool operator ==(Object other) =>
      other is EventPart &&
      other.fromName == fromName &&
      other.toName == toName;

  @override
  int get hashCode => Object.hash(fromName, toName);
}

/// What a [ChipPart] points at.
enum ChipKind {
  nowPlaying,
  song,
  songs,
  album,
  artist,
  genre,
  language,
  playlist,
}

/// A chip the user attached to a message ("this song", "this playlist").
class ChipPart extends AiPart {
  const ChipPart({
    required this.kind,
    this.ref,
    this.label,
    this.tracks = const [],
  });

  final ChipKind kind;

  /// The key of the thing: a playlist id, an album / artist / genre /
  /// language key; null for [ChipKind.nowPlaying], [ChipKind.song] and
  /// [ChipKind.songs] (those use [tracks]).
  final String? ref;

  /// Text the chip shows. For a songs chip whose ids were cut it holds the
  /// real selection size as a number (read only through `songsChipTotal`);
  /// a typed field would change this persisted shape, so it is a follow-up.
  final String? label;

  /// The tracks of a song or songs chip.
  final List<TrackRefSnapshot> tracks;

  @override
  bool operator ==(Object other) =>
      other is ChipPart &&
      other.kind == kind &&
      other.ref == ref &&
      other.label == label &&
      const DeepCollectionEquality().equals(other.tracks, tracks);

  @override
  int get hashCode => Object.hash(kind, ref, label, tracks.length);
}

/// A part this build cannot read (a newer type, or a known type with a shape
/// it does not understand). [json] is written back unchanged.
class UnknownPart extends AiPart {
  const UnknownPart(this.json);

  final Map<String, Object?> json;

  /// The `t` of the stored part, or null when it had none.
  String? get type => json['t'] is String ? json['t'] as String : null;

  @override
  bool operator ==(Object other) =>
      other is UnknownPart &&
      const DeepCollectionEquality().equals(other.json, json);

  @override
  int get hashCode => json.length.hashCode;
}

/// The skill a user message was sent with: a copy, so a later edit or delete
/// of the skill changes nothing here.
class SkillPart extends AiPart {
  const SkillPart({
    required this.source,
    required this.id,
    required this.name,
    required this.tools,
    this.content = const [],
  });

  final SkillSource source;
  final String id;
  final String name;

  /// The tools the skill may use: null = every enabled tool, empty = none.
  final List<String>? tools;

  /// The filled instructions: [TextPart]s and [DataPart]s only.
  final List<AiPart> content;

  @override
  bool operator ==(Object other) =>
      other is SkillPart &&
      other.source == source &&
      other.id == id &&
      other.name == name &&
      const DeepCollectionEquality().equals(other.tools, tools) &&
      const DeepCollectionEquality().equals(other.content, content);

  @override
  int get hashCode => Object.hash(source, id, name, content.length);
}

/// A skill, readable or not.
bool _isSkill(AiPart p) =>
    p is SkillPart || (p is UnknownPart && p.type == 'skill');

/// The skill of a user message: null when it has none, or when what it has
/// cannot be trusted (unreadable, or more than one).
SkillPart? skillOf(Iterable<AiPart> parts) {
  final found = parts.where(_isSkill).toList();
  final only = found.length == 1 ? found.single : null;
  return only is SkillPart ? only : null;
}

/// The tools a user message limits its turn to; null = no limit. Fails closed:
/// a skill that cannot be read allows no tool.
List<String>? skillToolScope(Iterable<AiPart> parts) {
  if (!parts.any(_isSkill)) return null;
  final skill = skillOf(parts);
  return skill == null ? const [] : skill.tools;
}
