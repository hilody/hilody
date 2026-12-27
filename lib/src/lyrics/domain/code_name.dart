import 'package:characters/characters.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

import '../../foundation/text/text_fold.dart';

/// Right-to-left scripts: a name in one would turn a statement around.
final _rightToLeft = RegExp('[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]');

/// Japanese, Chinese and Korean, which have no letter case to join words by.
final _cjk = RegExp('[\u3040-\u9FFF\uAC00-\uD7AF\uFF66-\uFF9F]');

final _notNamed = RegExp(r'[^\p{L}\p{N}]', unicode: true);
final _notNamedRun = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final _latinWord = RegExp('[a-zA-Z0-9]+');

const String _unnamed = 'song';

/// [name] written as a variable: no leading "The", no marks, camelCase of
/// whole words up to 12 letters. Japanese, Chinese and Korean names keep their
/// first 6 characters; a right-to-left one, or one without a letter, is "song".
String codeName(String name) {
  final one = name.replaceFirst(
    RegExp(r'^the\s+(?=\S)', caseSensitive: false),
    '',
  );
  if (_rightToLeft.hasMatch(one)) return _unnamed;
  if (_cjk.hasMatch(one)) {
    final kept = one.replaceAll(_notNamed, '').characters.take(6).toString();
    return kept.isEmpty ? _unnamed : kept;
  }
  final plain = foldDiacritics(
    one
        .replaceAll(r'$', 's')
        .replaceAll(RegExp(r'!(?=\w)'), 'i')
        .replaceAll(RegExp("['’.]"), ''),
  );
  final words = [for (final m in _latinWord.allMatches(plain)) m[0]!];
  if (words.isEmpty) return _unnamed;
  var out = words.first.length > 12
      ? words.first.substring(0, 12)
      : words.first;
  for (final word in words.skip(1)) {
    final next = '$out${word[0].toUpperCase()}${word.substring(1)}';
    if (next.length > 12) break;
    out = next;
  }
  out = out.replaceFirst(RegExp(r'(And|Of|The|X)$'), '');
  return RegExp(r'^\d').hasMatch(out) ? '_$out' : out;
}

/// The function a line is written as a call of: the same words give the same
/// one of [names] on every run.
String codeFunction(String text, [List<String> names = codeFunctions]) =>
    names[codeHash(text) % names.length];

/// The same words give the same number on every run, whatever their case and
/// punctuation (32-bit FNV-1a; `hashCode` may differ between runs).
int codeHash(String text) {
  final words = unorm
      .nfc(text)
      .toLowerCase()
      .replaceAll(_notNamedRun, ' ')
      .trim();
  var hash = 0x811C9DC5;
  for (final rune in words.runes) {
    hash = ((hash ^ rune) * 0x01000193) & 0xFFFFFFFF;
  }
  return hash;
}

/// The calls when the skin names none.
const List<String> codeFunctions = [
  'sing',
  'play',
  'hum',
  'echo',
  'keep',
  'say',
  'recall',
  'hold',
  'call',
  'drift',
];
