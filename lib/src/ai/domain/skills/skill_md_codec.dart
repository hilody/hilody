/// Reads and writes a skill as a `SKILL.md` text: a small YAML subset between
/// two `---` lines, then the instructions. The text is untrusted, and no error
/// path may give a skill more tools than it declares.
library;

import 'dart:convert';

import '../../../foundation/text/text_fold.dart';
import '../text/text_sanitizer.dart';
import 'ai_skill.dart';
import 'skill_validation.dart';

/// Most UTF-8 bytes of the lines between the two `---`.
const int skillMdFrontmatterMaxBytes = 16 * 1024;

/// Why a text is not a skill file.
enum SkillMdErrorKind {
  missingOpening,
  missingClosing,
  frontmatterTooLarge,
  tab,

  /// A line that is not `key: value` or part of one.
  badLine,
  duplicateKey,
  blockScalar,

  /// An anchor, alias or tag.
  anchorOrTag,

  /// A quoted or listed value that does not close or has a bad escape.
  badValue,
  badToolName,
  tooManyTools,

  /// Both `allowed-tools` and `hilody-tools: none`.
  conflictingTools,
}

sealed class SkillMdParse {
  const SkillMdParse();
}

/// A read skill; the caller still has to validate it.
class SkillMdResult extends SkillMdParse {
  const SkillMdResult({
    required this.name,
    required this.description,
    required this.instructions,
    required this.tools,
    required this.declaredTools,
    required this.hasToolsLine,
    required this.removedInvisible,
    this.hasDescription = true,
  });

  /// The display name, at most [skillNameMaxChars].
  final String name;
  final String description;

  /// False when the file has no `description` key, or one with no value.
  final bool hasDescription;
  final String instructions;

  /// The tool scope, as [AiSkill.tools].
  final List<String>? tools;

  /// Every name of the `allowed-tools` line.
  final List<String> declaredTools;
  final bool hasToolsLine;

  /// The name, description or instructions held a hidden character.
  final bool removedInvisible;
}

class SkillMdError extends SkillMdParse {
  const SkillMdError(this.kind, this.line);

  final SkillMdErrorKind kind;

  /// 1-based line of the text.
  final int line;
}

const _displayNameKey = 'hilody-display-name';
const _toolsKey = 'hilody-tools';

final _keyLine = RegExp(r'^([A-Za-z0-9_.-]+)[ ]*:(?:[ ](.*))?$');

/// A scope key however it is cased or joined, also behind a quote, a dash or
/// a hidden character.
final _scopeKey = RegExp(
  r'(?:^|[^A-Za-z0-9_.-])(?:allowed|hilody)[-_.]*tools[^A-Za-z0-9_.-]*:',
  caseSensitive: false,
);

final _joiners = RegExp('[-_.]');

/// Refuses a key that carries the scope written another way, such as
/// `Allowed_Tools`: skipped as unknown, it would give the skill every tool.
void _refuseMiswrittenScope(Iterable<_Entry> entries) {
  for (final entry in entries) {
    final exact = switch (entry.key.toLowerCase().replaceAll(_joiners, '')) {
      'allowedtools' => 'allowed-tools',
      'hilodytools' => _toolsKey,
      'metadata' => 'metadata',
      _ => entry.key,
    };
    if (entry.key != exact) {
      throw _Fail(SkillMdErrorKind.badLine, entry.line);
    }
  }
}

/// `|` or `>`, without an indentation digit.
final _blockHeader = RegExp(r'^[|>][+-]?(?: +#.*)?$');
final _dashes = RegExp(r'^(?:-[ ]+)+');

/// Line breaks and tabs, which the cleaner rewrites but does not hide.
final _spacing = RegExp(r'[\t\n\r \u0085\u2028\u2029]');

/// Characters that another reader may take for a line break, or not show.
final _control = RegExp(r'[\x00-\x1F\x7F-\x9F\u2028\u2029]');
final _toolSeparator = RegExp(r'[\s,]+');
// Neighbouring parts never match the same spaces: that backtracks for minutes.
final _flowItem = RegExp(
  r'''[ ]*(?:("(?:[^"\\]|\\.)*"|'(?:[^']|'')*')[ ]*|([^ ,"'\[\]{}][^,"'\[\]{}]*)?)(,|$)''',
);

/// One `key: value` with the lines that belong to it.
class _Entry {
  _Entry(this.key, this.value, this.line, this.text);

  final String key;
  final String value;
  final int line;

  /// The text of a block scalar, else null.
  final String? text;
  final List<(int, String)> block = [];
}

class _Fail implements Exception {
  const _Fail(this.kind, this.line);

  final SkillMdErrorKind kind;
  final int line;
}

SkillMdParse parseSkillMd(String text) {
  try {
    return _parse(text);
  } on _Fail catch (e) {
    return SkillMdError(e.kind, e.line);
  }
}

SkillMdResult _parse(String text) {
  var source = text.startsWith('\uFEFF') ? text.substring(1) : text;
  source = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = source.split('\n');
  if (lines.first != '---') {
    throw const _Fail(SkillMdErrorKind.missingOpening, 1);
  }
  final end = lines.indexOf('---', 1);
  if (end < 0) throw const _Fail(SkillMdErrorKind.missingClosing, 1);
  var bytes = 0;
  for (var i = 1; i < end; i++) {
    bytes += utf8.encode(lines[i]).length + 1;
    if (bytes > skillMdFrontmatterMaxBytes) {
      throw _Fail(SkillMdErrorKind.frontmatterTooLarge, i + 1);
    }
    if (lines[i].contains('\t')) throw _Fail(SkillMdErrorKind.tab, i + 1);
    if (lines[i].contains(_control)) {
      throw _Fail(SkillMdErrorKind.badLine, i + 1);
    }
  }

  final (front, texts) = _takeBlocks([
    for (var i = 1; i < end; i++) (i + 1, lines[i]),
  ]);
  _refuseNestedScope(front);
  final entries = _entries(front, texts);
  var name = '';
  var description = '';
  var displayName = '';
  var noTools = false;
  var noToolsLine = 0;
  List<String>? declared;
  _refuseMiswrittenScope(entries.values);
  for (final entry in entries.values) {
    switch (entry.key) {
      case 'name':
        name = _singleValue(entry);
      case 'description':
        description = _singleValue(entry);
      case 'allowed-tools':
        declared = _tools(entry);
      case _toolsKey:
        throw _Fail(SkillMdErrorKind.badLine, entry.line);
      case 'metadata':
        final metadata = _metadata(entry);
        _refuseMiswrittenScope(metadata.values);
        final misplaced = metadata['allowed-tools'];
        if (misplaced != null) {
          throw _Fail(SkillMdErrorKind.badLine, misplaced.line);
        }
        final display = metadata[_displayNameKey];
        if (display != null) displayName = _singleValue(display);
        final scope = metadata[_toolsKey];
        if (scope != null) {
          if (_singleValue(scope) != 'none') {
            throw _Fail(SkillMdErrorKind.badValue, scope.line);
          }
          noTools = true;
          noToolsLine = scope.line;
        }
    }
  }
  if (noTools && declared != null) {
    throw _Fail(SkillMdErrorKind.conflictingTools, noToolsLine);
  }

  var removed = false;
  String clean(String value, String Function(String) cleaner) {
    // Not judged on the result: Dart's trim also takes a U+FEFF away.
    if (sanitizeText(value).replaceAll(_spacing, '') !=
        value.replaceAll(_spacing, '')) {
      removed = true;
    }
    return cleaner(value);
  }

  var shown = clean(displayName, cleanSkillLine);
  if (shown.isEmpty) shown = humaniseSkillSlug(clean(name, cleanSkillLine));

  // The writer puts one blank line before the body and one break after it.
  var body = lines.sublist(end + 1).join('\n');
  if (body.startsWith('\n')) body = body.substring(1);
  if (body.endsWith('\n')) body = body.substring(0, body.length - 1);

  return SkillMdResult(
    name: clipRunes(shown, skillNameMaxChars).trimRight(),
    description: clean(description, cleanSkillLine),
    instructions: clean(body, cleanSkillInstructions),
    tools: noTools ? const [] : declared,
    declaredTools: declared ?? const [],
    hasToolsLine: declared != null,
    removedInvisible: removed,
    // `description:` with nothing after it is missing; `""` is not.
    hasDescription: switch (entries['description']) {
      final e? => e.value.isNotEmpty || e.text != null,
      null => false,
    },
  );
}

/// The only place that says which lines are block scalar text: the blank and
/// indented ones after a top-level `|` or `>`. They are taken out before any
/// key is looked for. Returns the other lines, and each text joined to one
/// line, by the line number of its key.
(List<(int, String)>, Map<int, String>) _takeBlocks(List<(int, String)> lines) {
  final rest = <(int, String)>[];
  final blocks = <int, List<String>>{};
  List<String>? open;
  for (final (number, line) in lines) {
    if (open != null) {
      final text = _trimSpaces(line);
      if (text.isEmpty) continue;
      if (line.startsWith(' ')) {
        open.add(text);
        continue;
      }
      open = null;
    }
    rest.add((number, line));
    final match = _keyLine.firstMatch(line);
    if (match == null) continue;
    if (!_blockHeader.hasMatch(_trimSpaces(match[2] ?? ''))) continue;
    if (match[1] == 'allowed-tools' || match[1] == 'metadata') {
      throw _Fail(SkillMdErrorKind.blockScalar, number);
    }
    open = blocks[number] = [];
  }
  return (rest, {for (final e in blocks.entries) e.key: e.value.join(' ')});
}

/// Refuses an indented line that holds a scope key below a line that already
/// has a value: skipping it would widen the scope. Such a key under keys with
/// empty values is an unknown key's own.
void _refuseNestedScope(List<(int, String)> lines) {
  // The lines above, by growing indent, and whether each is a key alone.
  final above = <(int, bool)>[];
  for (final (number, line) in lines) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final indent = line.length - line.trimLeft().length;
    while (above.isNotEmpty && above.last.$1 >= indent) {
      above.removeLast();
    }
    if (_scopeKey.hasMatch(trimmed) && above.any((a) => !a.$2)) {
      throw _Fail(SkillMdErrorKind.badLine, number);
    }
    // The key of a list item sits after its dash, beside the keys below it.
    final item = line.trimLeft().replaceFirst(_dashes, '');
    final match = _keyLine.firstMatch(item);
    above.add((
      line.length - item.length,
      match != null && _isEmptyValue(_trimSpaces(match[2] ?? '')),
    ));
  }
}

/// Splits lines into the entries of one mapping level (indent 0). Blank and
/// comment lines are dropped; an indented line, or a `- ` line under an empty
/// value, belongs to the entry above. A `|` or `>` value needs its text in
/// [texts].
Map<String, _Entry> _entries(
  List<(int, String)> lines, [
  Map<int, String> texts = const {},
]) {
  final entries = <String, _Entry>{};
  _Entry? last;
  for (final (number, line) in lines) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    if (line.startsWith(' ') ||
        (line.startsWith('- ') && last != null && _isEmptyValue(last.value))) {
      if (last == null) throw _Fail(SkillMdErrorKind.badLine, number);
      last.block.add((number, line));
      continue;
    }
    final match = _keyLine.firstMatch(line);
    if (match == null) throw _Fail(SkillMdErrorKind.badLine, number);
    final key = match[1]!;
    final value = _trimSpaces(match[2] ?? '');
    if (entries.containsKey(key)) {
      throw _Fail(SkillMdErrorKind.duplicateKey, number);
    }
    final text = texts[number];
    if (text == null && (value.startsWith('|') || value.startsWith('>'))) {
      throw _Fail(SkillMdErrorKind.blockScalar, number);
    }
    _refuseAnchor(value, number);
    entries[key] = last = _Entry(key, value, number, text);
  }
  return entries;
}

/// Unlike [String.trim], keeps a U+FEFF, so that its removal is reported.
String _trimSpaces(String value) {
  var start = 0;
  var end = value.length;
  while (start < end && value[start] == ' ') {
    start++;
  }
  while (end > start && value[end - 1] == ' ') {
    end--;
  }
  return value.substring(start, end);
}

bool _isEmptyValue(String value) => value.isEmpty || value.startsWith('#');

void _refuseAnchor(String value, int line) {
  if (value.startsWith('&') ||
      value.startsWith('!') ||
      (value.startsWith('*') && value.length > 1)) {
    throw _Fail(SkillMdErrorKind.anchorOrTag, line);
  }
}

/// The value of a key that must be on its own line.
String _singleValue(_Entry entry) {
  if (entry.block.isNotEmpty) {
    throw _Fail(SkillMdErrorKind.badLine, entry.block.first.$1);
  }
  return entry.text ?? _scalar(entry.value, entry.line);
}

/// A plain, single-quoted or double-quoted value, always as a string. A plain
/// value is kept whole: nothing after a `#` is cut away.
String _scalar(String value, int line) {
  _refuseAnchor(value, line);
  if (value.startsWith('[') || value.startsWith('{')) {
    throw _Fail(SkillMdErrorKind.badValue, line);
  }
  if (value.startsWith('|') || value.startsWith('>')) {
    throw _Fail(SkillMdErrorKind.blockScalar, line);
  }
  if (!value.startsWith('"') && !value.startsWith("'")) return value;
  final quote = value[0];
  final out = StringBuffer();
  var i = 1;
  while (i < value.length) {
    final c = value[i++];
    if (c == quote) {
      if (quote == "'" && i < value.length && value[i] == "'") {
        out.write("'");
        i++;
        continue;
      }
      final rest = value.substring(i);
      if (rest.isNotEmpty && !RegExp(r'^ +#').hasMatch(rest)) break;
      return out.toString();
    }
    if (c != r'\' || quote == "'") {
      out.write(c);
      continue;
    }
    if (i >= value.length) break;
    final escape = value[i++];
    switch (escape) {
      case r'\' || '"' || '/':
        out.write(escape);
      case 'n':
        out.write('\n');
      case 'r':
        out.write('\r');
      case 't':
        out.write('\t');
      case 'u':
        final hex = i + 4 <= value.length ? value.substring(i, i + 4) : '';
        if (!RegExp(r'^[0-9A-Fa-f]{4}$').hasMatch(hex)) {
          throw _Fail(SkillMdErrorKind.badValue, line);
        }
        out.writeCharCode(int.parse(hex, radix: 16));
        i += 4;
      default:
        throw _Fail(SkillMdErrorKind.badValue, line);
    }
  }
  throw _Fail(SkillMdErrorKind.badValue, line);
}

/// A tool value without its ` # comment`; a `#` inside quotes stays.
String _uncomment(String value) {
  String? quote;
  for (var i = 0; i < value.length; i++) {
    final c = value[i];
    if (quote == null) {
      if (c == '"' || c == "'") quote = c;
      if (c == '#' && i > 0 && value[i - 1] == ' ') {
        return _trimSpaces(value.substring(0, i));
      }
    } else if (c == r'\' && quote == '"') {
      i++;
    } else if (c == quote) {
      quote = null;
    }
  }
  return value;
}

/// Refuses an unquoted item that is itself a list or a mapping: split on
/// spaces, its parts would pass as tool names.
void _refuseCollection(String item, int line) {
  if (item.startsWith('"') || item.startsWith("'")) return;
  if (item.startsWith('- ') || item.endsWith(':') || item.contains(': ')) {
    throw _Fail(SkillMdErrorKind.badValue, line);
  }
}

/// The names of `allowed-tools`: a string split on spaces and commas, a
/// `[flow, list]` or a `- block` list. All are kept, or the file is refused.
List<String> _tools(_Entry entry) {
  final values = <(int, String)>[];
  if (_isEmptyValue(entry.value)) {
    for (final (number, line) in entry.block) {
      final item = line.trim();
      if (!item.startsWith('- ')) {
        throw _Fail(SkillMdErrorKind.badLine, number);
      }
      final value = _uncomment(item.substring(2).trim());
      _refuseCollection(value, number);
      values.add((number, _scalar(value, number)));
    }
  } else {
    if (entry.block.isNotEmpty) {
      throw _Fail(SkillMdErrorKind.badLine, entry.block.first.$1);
    }
    final value = _uncomment(entry.value);
    if (value.startsWith('[')) {
      values.addAll(_flowList(value, entry.line));
    } else {
      values.add((entry.line, _scalar(value, entry.line)));
    }
  }

  final names = <String>[];
  for (final (number, value) in values) {
    for (final name in value.split(_toolSeparator)) {
      if (name.isEmpty) continue;
      if (!skillToolName.hasMatch(name)) {
        throw _Fail(SkillMdErrorKind.badToolName, number);
      }
      if (names.length == skillToolsMax) {
        throw _Fail(SkillMdErrorKind.tooManyTools, number);
      }
      names.add(name);
    }
  }
  return names;
}

Iterable<(int, String)> _flowList(String value, int line) sync* {
  if (!value.endsWith(']')) throw _Fail(SkillMdErrorKind.badValue, line);
  final inner = value.substring(1, value.length - 1).trim();
  var at = 0;
  while (at < inner.length) {
    final match = _flowItem.matchAsPrefix(inner, at);
    if (match == null) throw _Fail(SkillMdErrorKind.badValue, line);
    final item = (match[1] ?? match[2] ?? '').trim();
    _refuseCollection(item, line);
    yield (line, _scalar(item, line));
    at = match.end;
  }
}

/// The keys under `metadata:`. Only one level: what nests deeper is skipped,
/// except under a key of ours, which is then refused by [_singleValue].
Map<String, _Entry> _metadata(_Entry entry) {
  if (!_isEmptyValue(entry.value) && entry.value != '{}') {
    throw _Fail(SkillMdErrorKind.badValue, entry.line);
  }
  if (entry.block.isEmpty) return const {};
  final first = entry.block.first.$2;
  final indent = first.length - first.trimLeft().length;
  return _entries([
    for (final (number, line) in entry.block)
      if (line.length - line.trimLeft().length >= indent)
        (number, line.substring(indent))
      else
        throw _Fail(SkillMdErrorKind.badLine, number),
  ]);
}

/// The file name form of [name]: ASCII lowercase, digits and single hyphens,
/// at most 64; `skill-<id>` when nothing is left.
String skillSlug(String name, String id) {
  final dashed = foldDiacritics(name)
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp('^-'), '');
  final slug = clipRunes(dashed, 64).replaceAll(RegExp(r'-$'), '');
  return slug.isEmpty ? 'skill-$id' : slug;
}

/// A display name from a slug: "mix-nhac" becomes "Mix nhac".
String humaniseSkillSlug(String slug) {
  final words = slug.replaceAll(RegExp(r'[-_\s]+'), ' ').trim();
  if (words.isEmpty) return '';
  final first = String.fromCharCode(words.runes.first);
  return first.toUpperCase() + words.substring(first.length);
}

/// A double-quoted scalar that [parseSkillMd] reads back as [value].
String _quote(String value) {
  final out = StringBuffer('"');
  for (final r in value.runes) {
    switch (r) {
      case 0x22:
        out.write(r'\"');
      case 0x5C:
        out.write(r'\\');
      case 0x0A:
        out.write(r'\n');
      case 0x0D:
        out.write(r'\r');
      case 0x09:
        out.write(r'\t');
      case < 0x20 || (>= 0x7F && <= 0x9F) || 0x2028 || 0x2029:
        out.write('\\u${r.toRadixString(16).padLeft(4, '0')}');
      default:
        out.writeCharCode(r);
    }
  }
  out.write('"');
  return out.toString();
}

String writeSkillMd(AiSkill skill) {
  final tools = skill.tools;
  return [
    '---',
    'name: ${_quote(skillSlug(skill.name, skill.id))}',
    'description: ${_quote(skill.description)}',
    if (tools != null && tools.isNotEmpty)
      'allowed-tools: ${_quote(tools.join(' '))}',
    'metadata:',
    '  $_displayNameKey: ${_quote(skill.name)}',
    if (tools != null && tools.isEmpty) '  $_toolsKey: ${_quote('none')}',
    '---',
    '',
    skill.instructions,
    '',
  ].join('\n');
}
