import 'package:collection/collection.dart';

import '../conversation/parts.dart';
import '../conversation/track_ref_snapshot.dart';
import '../settings/tool_groups.dart';
import 'schema_validator.dart';
import 'tool_env.dart';

/// Where a tool comes from. v1 offers built-in tools only.
enum ToolSource { builtin, plugin, mcp }

/// What running a tool does. The permission gate decides on this: reads run
/// freely, writes ask in Ask mode, external tools never run unasked.
enum ToolRisk { read, write, external }

/// A tool's answer. [text] is what the model reads (JSON for the built-in
/// tools). An error is sent with `isError: true` and this plain text; the
/// chat plugin adds any `Error: ` prefix its provider needs, never the app.
class ToolOutcome {
  const ToolOutcome.ok(this.text, {this.done, this.sent, this.sources})
    : isError = false,
      limitReached = false;
  const ToolOutcome.error(this.text, {this.sent})
    : isError = true,
      limitReached = false,
      done = null,
      sources = null;

  /// The call was refused because the turn's item limit is used up (the loop
  /// shows the limit card instead of a plain error).
  const ToolOutcome.limit(this.text, {this.sent})
    : isError = true,
      limitReached = true,
      done = null,
      sources = null;

  final String text;
  final bool isError;
  final bool limitReached;

  /// What a write changed, built from the API's return values; the loop adds
  /// the call id and stores it as a `DonePart`. Null for reads.
  final ToolDone? done;

  /// What a source tool sent to a plugin; the loop adds the call id and stores
  /// it as a `SentPart`. Null for non-source tools.
  final ToolSent? sent;

  /// The web pages a search found; the loop adds the call id and stores them
  /// as a `WebSourcesPart`. Null for other tools and failed calls.
  final ToolWebSources? sources;
}

/// What a web search found (a [WebSourcesPart] without its call id).
class ToolWebSources {
  const ToolWebSources({required this.provider, required this.sources});

  final String provider;
  final List<WebSource> sources;

  WebSourcesPart toPart(String callId) =>
      WebSourcesPart(callId: callId, provider: provider, sources: sources);
}

/// What a source tool sent to a plugin (a [SentPart] without its call id).
class ToolSent {
  const ToolSent({
    required this.state,
    this.installId,
    this.source,
    this.hosts = const [],
    this.hostsMore = false,
    this.runs = const [],
    this.handles = const {},
    this.rateLimited = false,
  });

  /// Refusal or validation failure before any plugin script ran.
  const ToolSent.nothing({
    this.installId,
    this.source,
    this.rateLimited = false,
  }) : state = SentState.nothing,
       hosts = const [],
       hostsMore = false,
       runs = const [],
       handles = const {};

  final SentState state;
  final String? installId;
  final String? source;
  final List<String> hosts;
  final bool hostsMore;
  final List<SentRun> runs;
  final Map<String, SentHandle> handles;
  final bool rateLimited;

  SentPart toPart(String callId) => SentPart(
    callId: callId,
    state: state,
    installId: installId,
    source: source,
    hosts: hosts,
    hostsMore: hostsMore,
    runs: runs,
    handles: handles,
    rateLimited: rateLimited,
  );

  @override
  bool operator ==(Object other) =>
      other is ToolSent &&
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

/// The effect of one write tool call (a [DonePart] without its call id).
class ToolDone {
  const ToolDone({
    this.added = const [],
    this.removed = const [],
    this.absent = const [],
    this.replacedQueue,
  });

  final List<TrackRefSnapshot> added;
  final List<TrackRefSnapshot> removed;
  final List<int> absent;
  final ReplacedQueueSnapshot? replacedQueue;

  DonePart toPart(String callId) => DonePart(
    callId: callId,
    added: added,
    removed: removed,
    absent: absent,
    replacedQueue: replacedQueue,
  );
}

/// What a confirm card shows before a write runs.
class ToolPreview {
  const ToolPreview({
    required this.summary,
    this.tracks = const [],
    this.newToLibrary = 0,
  }) : refusal = null,
       limitReached = false;

  /// The call cannot run: no card is shown and the model gets [reason] as an
  /// error ([limitReached]: the turn's item limit is used up).
  const ToolPreview.refused(String this.refusal, {this.limitReached = false})
    : summary = '',
      tracks = const [],
      newToLibrary = 0;

  final String summary;
  final List<TrackRefSnapshot> tracks;

  /// How many picked songs are online and outside the Library yet (saving them
  /// to a playlist or Favorites adds them to the Library).
  final int newToLibrary;
  final String? refusal;
  final bool limitReached;
}

/// One tool the assistant may call.
abstract class AiTool {
  const AiTool();

  /// The name the model calls (at most 64 characters).
  String get name;

  String get description;

  /// The privacy group whose Settings switch turns this tool on or off.
  AiToolGroup get group;

  ToolSource get source => ToolSource.builtin;

  ToolRisk get risk => ToolRisk.read;

  /// Whether this write replaces or removes existing user data (replacing the
  /// queue, or removing entries from the queue or a playlist). In Auto mode,
  /// destructive calls ask for confirmation after a source read in the turn.
  bool get destructive => false;

  /// Whether what this tool returns comes from outside the app. After such a
  /// call, a destructive write of the same turn asks even in Auto mode. By
  /// default true for a tool the app did not build and for the online source
  /// group: a built-in tool of another group that reads outside data has to
  /// override this. What a tool reports as sent is trusted: one that ran and
  /// answers [ToolSent.nothing] counts as having read nothing; one that
  /// reports nothing counts as having read, except a built-in source tool,
  /// which records every send itself.
  bool get readsOutside =>
      source != ToolSource.builtin || group == AiToolGroup.onlineSources;

  /// Whether the tool is offered only for a message that asks for it by name
  /// (an [AskedToolsPart]).
  bool get onlyWhenAsked => false;

  /// JSON Schema (the contract's subset) of the arguments object.
  Map<String, Object?> get parameters;

  /// Runs with arguments already checked against [parameters].
  Future<ToolOutcome> call(Map<String, Object?> args, ToolEnv env);

  /// The preview of a write for its confirm card; null for tools that need no
  /// card. Implementations validate again: the library may have changed since
  /// the model chose its arguments.
  Future<ToolPreview?> describe(Map<String, Object?> args, ToolEnv env) async =>
      null;

  /// Validates [args], then runs. A schema failure becomes an error outcome;
  /// exceptions from [call] propagate to the loop so it can report them with
  /// their stack trace.
  Future<ToolOutcome> run(Map<String, Object?> args, ToolEnv env) async {
    final problem = validateAgainstSchema(parameters, args);
    if (problem != null) {
      return ToolOutcome.error(
        'invalid arguments: $problem',
        sent: readsOutside ? const ToolSent.nothing() : null,
      );
    }
    return call(args, env);
  }

  /// The `tools[]` entry of the chat contract.
  Map<String, Object?> toWire() => {
    'name': name,
    'description': description,
    'parameters': parameters,
  };
}
