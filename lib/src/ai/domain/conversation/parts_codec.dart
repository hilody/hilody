import 'dart:convert';

import '../skills/ai_skill.dart';
import 'parts.dart';
import 'track_ref_snapshot.dart';

/// Version of the stored parts JSON this build reads and writes.
const int partsJsonVersion = 1;

/// Why a stored parts text could not be read at all.
sealed class AiPartsException implements Exception {
  const AiPartsException(this.message);

  final String message;

  @override
  String toString() => 'AiPartsException: $message';
}

/// The text is from a newer (or unknown) format: refused, never guessed.
class UnsupportedPartsVersion extends AiPartsException {
  UnsupportedPartsVersion(this.version)
    : super('parts version $version is not supported');

  final Object? version;
}

/// The text is not the `{"v":…,"parts":[…]}` shape.
class MalformedParts extends AiPartsException {
  const MalformedParts(super.message);
}

/// `{"v":1,"parts":[…]}` text for [parts].
String encodeParts(List<AiPart> parts) => jsonEncode({
  'v': partsJsonVersion,
  'parts': [for (final p in parts) partToJson(p)],
});

/// The parts of [text]. Throws [UnsupportedPartsVersion] for another version
/// and [MalformedParts] when the text is not the expected shape. A single
/// part that is unknown or damaged becomes an [UnknownPart] and keeps its
/// JSON.
List<AiPart> decodeParts(String text) {
  final Object? root;
  try {
    root = jsonDecode(text);
  } on FormatException catch (e) {
    throw MalformedParts('not JSON: ${e.message}');
  }
  if (root is! Map<String, Object?>) {
    throw const MalformedParts('parts text is not an object');
  }
  final version = root['v'];
  if (version != partsJsonVersion) throw UnsupportedPartsVersion(version);
  final list = root['parts'];
  if (list is! List<Object?>) {
    throw const MalformedParts('parts is not a list');
  }
  return partsFromJsonList(list);
}

/// Parts from a decoded JSON list (also the `content` of a tool result).
List<AiPart> partsFromJsonList(List<Object?> list) => [
  for (final item in list) partFromJson(item),
];

/// The JSON of one part.
Map<String, Object?> partToJson(AiPart part) => switch (part) {
  TextPart(:final text) => {'t': 'text', 'text': text},
  DataPart(:final source, :final text, :final display, :final variable) => {
    't': 'data',
    'source': source.wire,
    'text': text,
    'display': ?display,
    'variable': ?variable,
  },
  ToolCallPart() => {
    't': 'tool_call',
    'id': part.id,
    if (part.providerId != null) 'providerId': part.providerId,
    'name': part.name,
    if (part.args != null) 'args': part.args,
    if (part.rawArgs != null) 'rawArgs': part.rawArgs,
  },
  ToolResultPart() => {
    't': 'tool_result',
    'id': part.id,
    if (part.providerId != null) 'providerId': part.providerId,
    'name': part.name,
    'content': [for (final p in part.content) partToJson(p)],
    'isError': part.isError,
  },
  ConfirmPart() => {
    't': 'confirm',
    'callId': part.callId,
    'status': part.status.name,
    if (part.reason != null) 'reason': part.reason,
    if (part.askReason != null) 'askReason': part.askReason!.wire,
    if (part.approvalHash != null) 'approvalHash': part.approvalHash,
    if (part.approvedTrackIds != null)
      'approvedTrackIds': part.approvedTrackIds,
  },
  DonePart() => {
    't': 'done',
    'callId': part.callId,
    'added': [for (final t in part.added) t.toJson()],
    'removed': [for (final t in part.removed) t.toJson()],
    'absent': part.absent,
    if (part.replacedQueue case final q?)
      'replacedQueue': {
        'tracks': q.tracks,
        'userOrder': q.userOrder,
        'shuffled': q.shuffled,
        if (q.previousIndex != null) 'previousIndex': q.previousIndex,
      },
  },
  SentPart() => {
    't': 'sent',
    'callId': part.callId,
    'state': part.state.name,
    if (part.installId != null) 'installId': part.installId,
    if (part.source != null) 'source': part.source,
    if (part.hosts.isNotEmpty) 'hosts': part.hosts,
    if (part.hostsMore) 'hostsMore': true,
    if (part.runs.isNotEmpty)
      'runs': [
        for (final r in part.runs)
          {
            'script': r.script,
            if (r.fields.isNotEmpty)
              'fields': [
                for (final f in r.fields) {'label': f.label, 'value': f.value},
              ],
          },
      ],
    if (part.handles.isNotEmpty)
      'handles': {
        for (final e in part.handles.entries)
          e.key: {
            'kind': e.value.kind,
            'value': e.value.value,
            if (e.value.title != null) 'title': e.value.title,
          },
      },
    if (part.rateLimited) 'rateLimited': true,
  },
  SourceUsagePart() => {
    't': 'source_usage',
    if (part.sourceRuns > 0) 'sourceRuns': part.sourceRuns,
    if (part.webRuns > 0) 'webRuns': part.webRuns,
    if (part.runsByInstall.isNotEmpty) 'runsByInstall': part.runsByInstall,
    if (part.rateLimitedInstalls.isNotEmpty)
      'rateLimitedInstalls': (part.rateLimitedInstalls.toList()..sort()),
  },
  AskedToolsPart() => {'t': 'asked_tools', 'names': part.names},
  WebSourcesPart() => {
    't': 'web_sources',
    'callId': part.callId,
    'provider': part.provider,
    'sources': [
      for (final s in part.sources)
        {'id': s.id, 'title': s.title, 'url': s.url},
    ],
  },
  ErrorPart() => {
    't': 'error',
    'code': part.code,
    'kind': part.kind,
    if (part.retryAt != null) 'retryAt': part.retryAt!.millisecondsSinceEpoch,
  },
  EventPart() => {
    't': 'event',
    'event': 'plugin_switch',
    'from': part.fromName,
    'to': part.toName,
  },
  ChipPart() => {
    't': 'chip',
    'kind': part.kind.name,
    if (part.ref != null) 'ref': part.ref,
    if (part.label != null) 'label': part.label,
    if (part.tracks.isNotEmpty)
      'tracks': [for (final t in part.tracks) t.toJson()],
  },
  SkillPart() => {
    't': 'skill',
    'src': part.source.name,
    'id': part.id,
    'name': part.name,
    // Always written: a missing key reads as no tool, null as every tool.
    'tools': part.tools,
    'content': [for (final p in part.content) partToJson(p)],
  },
  UnknownPart(:final json) => json,
};

/// One part from decoded JSON; anything not understood is an [UnknownPart].
AiPart partFromJson(Object? json) {
  if (json is! Map<String, Object?>) {
    return UnknownPart({'t': 'invalid', 'value': json});
  }
  try {
    return _known(json) ?? UnknownPart(json);
  } on FormatException {
    return UnknownPart(json);
  }
}

AiPart? _known(Map<String, Object?> j) {
  switch (j['t']) {
    case 'text':
      return TextPart(_str(j, 'text'));
    case 'data':
      final source = DataSource.fromWire(j['source']);
      if (source == null) return null;
      return DataPart(
        source: source,
        text: _str(j, 'text'),
        display: _optStr(j, 'display'),
        variable: _optStr(j, 'variable'),
      );
    case 'tool_call':
      final args = j['args'];
      final raw = j['rawArgs'];
      final id = _str(j, 'id');
      final name = _str(j, 'name');
      final providerId = _optStr(j, 'providerId');
      if (args is Map<String, Object?> && raw == null) {
        return ToolCallPart.parsed(
          id: id,
          name: name,
          args: args,
          providerId: providerId,
        );
      }
      if (raw is String && args == null) {
        return ToolCallPart.raw(
          id: id,
          name: name,
          rawArgs: raw,
          providerId: providerId,
        );
      }
      return null;
    case 'tool_result':
      final content = j['content'];
      if (content is! List<Object?>) return null;
      return ToolResultPart(
        id: _str(j, 'id'),
        providerId: _optStr(j, 'providerId'),
        name: _str(j, 'name'),
        content: partsFromJsonList(content),
        isError: j['isError'] == true,
      );
    case 'confirm':
      final status = _byName(ConfirmStatus.values, j['status']);
      if (status == null) return null;
      // A reason this version does not know reads as none: the card keeps
      // its state and shows the general text.
      final askReason = ConfirmAskReason.fromWire(j['askReason']);
      return ConfirmPart(
        callId: _str(j, 'callId'),
        status: status,
        reason: _optStr(j, 'reason'),
        askReason: askReason,
        approvalHash: _optStr(j, 'approvalHash'),
        approvedTrackIds: _optInts(j['approvedTrackIds']),
      );
    case 'done':
      return DonePart(
        callId: _str(j, 'callId'),
        added: _snapshots(j['added']),
        removed: _snapshots(j['removed']),
        absent: _ints(j['absent']),
        replacedQueue: _replaced(j['replacedQueue']),
      );
    case 'sent':
      final state = _byName(SentState.values, j['state']);
      if (state == null) return null;
      final hostsMore = j['hostsMore'];
      if (hostsMore != null && hostsMore is! bool) return null;
      final rateLimited = j['rateLimited'];
      if (rateLimited != null && rateLimited is! bool) return null;
      return SentPart(
        callId: _str(j, 'callId'),
        state: state,
        installId: _optStr(j, 'installId'),
        source: _optStr(j, 'source'),
        hosts: _strings(j['hosts']),
        hostsMore: hostsMore == true,
        runs: _sentRuns(j['runs']),
        handles: _sentHandles(j['handles']),
        rateLimited: rateLimited == true,
      );
    case 'source_usage':
      final runs = j['sourceRuns'];
      if (runs != null && (runs is! int || runs < 0)) return null;
      final webRuns = j['webRuns'];
      if (webRuns != null && (webRuns is! int || webRuns < 0)) return null;
      return SourceUsagePart(
        sourceRuns: runs as int? ?? 0,
        webRuns: webRuns as int? ?? 0,
        runsByInstall: _stringIntMap(j['runsByInstall']),
        rateLimitedInstalls: _strings(j['rateLimitedInstalls']).toSet(),
      );
    case 'asked_tools':
      return AskedToolsPart(_strings(j['names']));
    case 'web_sources':
      return WebSourcesPart(
        callId: _str(j, 'callId'),
        provider: _str(j, 'provider'),
        sources: _webSources(j['sources']),
      );
    case 'error':
      final at = j['retryAt'];
      if (at != null && at is! int) return null;
      return ErrorPart(
        code: _str(j, 'code'),
        kind: _str(j, 'kind'),
        retryAt: at == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(at as int),
      );
    case 'event':
      if (j['event'] != 'plugin_switch') return null;
      return EventPart.pluginSwitch(
        fromName: _str(j, 'from'),
        toName: _str(j, 'to'),
      );
    case 'chip':
      final kind = _byName(ChipKind.values, j['kind']);
      if (kind == null) return null;
      return ChipPart(
        kind: kind,
        ref: _optStr(j, 'ref'),
        label: _optStr(j, 'label'),
        tracks: _snapshots(j['tracks']),
      );
    case 'skill':
      final source = _byName(SkillSource.values, j['src']);
      if (source == null) return null;
      return SkillPart(
        source: source,
        id: _str(j, 'id'),
        name: _str(j, 'name'),
        tools: _skillTools(j),
        content: _skillContent(j['content']),
      );
  }
  return null;
}

/// Anything but an explicit null or a list of strings is no tool.
List<String>? _skillTools(Map<String, Object?> j) {
  final raw = j['tools'];
  if (raw == null && j.containsKey('tools')) return null;
  return raw is List<Object?> && raw.every((e) => e is String)
      ? List<String>.from(raw)
      : const [];
}

/// Anything but a list of text and data parts is no content.
List<AiPart> _skillContent(Object? raw) {
  if (raw is! List<Object?>) return const [];
  final parts = partsFromJsonList(raw);
  return parts.every((p) => p is TextPart || p is DataPart) ? parts : const [];
}

String _str(Map<String, Object?> j, String key) {
  final v = j[key];
  if (v is String) return v;
  throw FormatException('$key is not a string');
}

String? _optStr(Map<String, Object?> j, String key) {
  final v = j[key];
  if (v == null || v is String) return v as String?;
  throw FormatException('$key is not a string');
}

T? _byName<T extends Enum>(List<T> values, Object? raw) {
  for (final v in values) {
    if (v.name == raw) return v;
  }
  return null;
}

List<TrackRefSnapshot> _snapshots(Object? raw) {
  if (raw == null) return const [];
  if (raw is! List<Object?>) throw const FormatException('not a list');
  return [for (final e in raw) TrackRefSnapshot.fromJson(e)];
}

List<int>? _optInts(Object? raw) => raw == null ? null : _ints(raw);

List<int> _ints(Object? raw) {
  if (raw == null) return const [];
  if (raw is! List<Object?>) throw const FormatException('not a list');
  return [
    for (final e in raw)
      if (e is int) e else throw const FormatException('not an int'),
  ];
}

ReplacedQueueSnapshot? _replaced(Object? raw) {
  if (raw == null) return null;
  if (raw is! Map<String, Object?>) {
    throw const FormatException('not an object');
  }
  final index = raw['previousIndex'];
  if (index != null && index is! int) throw const FormatException('bad index');
  return ReplacedQueueSnapshot(
    tracks: _ints(raw['tracks']),
    userOrder: _ints(raw['userOrder']),
    shuffled: raw['shuffled'] == true,
    previousIndex: index as int?,
  );
}

List<String> _strings(Object? raw) {
  if (raw == null) return const [];
  if (raw is! List<Object?>) throw const FormatException('not a list');
  return [
    for (final e in raw)
      if (e is String) e else throw const FormatException('not a string'),
  ];
}

List<SentRun> _sentRuns(Object? raw) {
  if (raw == null) return const [];
  if (raw is! List<Object?>) throw const FormatException('not a list');
  return [
    for (final item in raw)
      if (item is Map<String, Object?>)
        SentRun(
          script: _str(item, 'script'),
          fields: _sentFields(item['fields']),
        )
      else
        throw const FormatException('run is not an object'),
  ];
}

List<SentField> _sentFields(Object? raw) {
  if (raw == null) return const [];
  if (raw is! List<Object?>) throw const FormatException('not a list');
  return [
    for (final item in raw)
      if (item is Map<String, Object?>)
        SentField(label: _str(item, 'label'), value: _str(item, 'value'))
      else
        throw const FormatException('field is not an object'),
  ];
}

List<WebSource> _webSources(Object? raw) {
  if (raw == null) return const [];
  if (raw is! List<Object?>) throw const FormatException('not a list');
  return [
    for (final item in raw)
      if (item is Map<String, Object?>)
        WebSource(
          id: _str(item, 'id'),
          title: _str(item, 'title'),
          url: _str(item, 'url'),
        )
      else
        throw const FormatException('source is not an object'),
  ];
}

Map<String, SentHandle> _sentHandles(Object? raw) {
  if (raw == null) return const {};
  if (raw is! Map<String, Object?>) {
    throw const FormatException('not an object');
  }
  final out = <String, SentHandle>{};
  for (final e in raw.entries) {
    final v = e.value;
    if (v is! Map<String, Object?>) {
      throw const FormatException('handle is not an object');
    }
    out[e.key] = SentHandle(
      kind: _str(v, 'kind'),
      value: _str(v, 'value'),
      title: _optStr(v, 'title'),
    );
  }
  return out;
}

Map<String, int> _stringIntMap(Object? raw) {
  if (raw == null) return const {};
  if (raw is! Map<String, Object?>) {
    throw const FormatException('not an object');
  }
  final out = <String, int>{};
  for (final e in raw.entries) {
    final v = e.value;
    if (v is! int || v < 0) {
      throw const FormatException('count is not a non-negative int');
    }
    out[e.key] = v;
  }
  return out;
}
