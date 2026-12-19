import 'dart:convert';

import '../conversation/parts.dart';
import 'tool_env.dart';

/// Standard refusal wording when a `ref` or `next` handle cannot be resolved.
const String refNotFromResultText = 'ref not from a result; search again';

/// Issues app-owned handles for one source tool call row (`a<rowId>.<n>` for
/// collections, `g<rowId>.<n>` for genres, `t<rowId>.<n>` for tabs,
/// `n<rowId>` for next-page tokens). Every handle starts with an ASCII letter
/// so it is never all digits and never exposes raw plugin ids or tokens.
class SourceRefIssuer {
  SourceRefIssuer(this.rowId);

  final int rowId;
  final Map<String, SentHandle> _handles = {};
  var _collectionIndex = 0;
  var _genreIndex = 0;
  var _tabIndex = 0;

  Map<String, SentHandle> get handles => Map.unmodifiable(_handles);

  String issueCollection({
    required String kind,
    required String value,
    required String title,
  }) {
    final handle = 'a$rowId.${_collectionIndex++}';
    _handles[handle] = SentHandle(kind: kind, value: value, title: title);
    return handle;
  }

  String issueGenre({required String value, required String title}) {
    final handle = 'g$rowId.${_genreIndex++}';
    _handles[handle] = SentHandle(kind: 'genre', value: value, title: title);
    return handle;
  }

  String issueTab({required String value, required String title}) {
    final handle = 't$rowId.${_tabIndex++}';
    _handles[handle] = SentHandle(kind: 'tab', value: value, title: title);
    return handle;
  }

  String issueNext(String token) {
    final handle = 'n$rowId';
    _handles[handle] = SentHandle(kind: 'next', value: token);
    return handle;
  }
}

/// Resolves an item handle (`album`, `playlist`, `artist`, `genre`, `tab`)
/// issued in this conversation for [installId] and matching [expectedKind].
/// Returns null if missing, from another install, or of a different kind.
SentHandle? resolveSourceItemHandle(
  SourceRefs refs, {
  required String installId,
  required String handle,
  required String expectedKind,
}) {
  final found = refs.resolve(installId, handle);
  if (found == null || found.kind != expectedKind) return null;
  return found;
}

/// Resolves a `next` handle issued in this conversation for [installId].
/// Returns the stored raw pagination token, or null if unknown / wrong kind /
/// wrong install.
String? resolveSourceNextHandle(
  SourceRefs refs, {
  required String installId,
  required String handle,
}) {
  final found = refs.resolve(installId, handle);
  if (found == null || found.kind != 'next') return null;
  return found.value;
}

/// Encodes a `ScriptCall`'s `(script, input)` pair into an opaque string stored
/// in [SentHandle.value] for `genre` and `tab` handles.
String encodeScriptCallHandleValue({
  required String script,
  required String input,
}) => jsonEncode({'script': script, 'input': input});

/// Decodes a value written by [encodeScriptCallHandleValue], or returns null
/// if malformed.
({String script, String input})? decodeScriptCallHandleValue(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return null;
  }
  if (decoded is! Map) return null;
  final script = decoded['script'];
  final input = decoded['input'];
  if (script is! String || script.isEmpty || input is! String) return null;
  return (script: script, input: input);
}
