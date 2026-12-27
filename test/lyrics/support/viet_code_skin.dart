import 'dart:convert';

import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec_read.dart';

/// The `lyrics` block of the "Viết code" skin, word for word as its package
/// in the skins repo has it (`src/lyrics/code/skin.json`).
const _block = r'''
{
  "kind": "list",
  "align": "start",
  "reveal": "type",
  "font": "jetbrainsMono",
  "statement": "{artist}.{fn}(\"{text}\");",
  "comment": "// {text}",
  "numbers": true,
  "activeLine": "band"
}
''';

/// The block as installed.
final vietCodeSkin = readLyricsSpec(
  jsonDecode(_block),
  kinds: LyricsSkinKind.values.toSet(),
)!;

/// What a typed skin of a test puts around the words, unless it says other.
const CodeStatement codeStatement = (
  head: '{artist}.{fn}(',
  open: '"',
  close: '"',
  tail: ');',
);
const CodeComment codeComment = (before: '// ', after: '');
