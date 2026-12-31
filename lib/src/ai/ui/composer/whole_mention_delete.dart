import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

import '../../domain/variables/mention.dart';

final _wordEnd = RegExp(r'[\p{L}\p{N}\p{M}]$', unicode: true);

/// Backspace at the end of a mention takes the whole mention, and so does a
/// longer deletion (a word, a swipe) that starts behind it.
///
/// A formatter, not a key handler: an on-screen keyboard sends no key events.
class WholeMentionDelete extends TextInputFormatter {
  WholeMentionDelete(this.tokensIn);

  final List<MentionSpan> Function(String text) tokensIn;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final caret = oldValue.selection;
    if (!caret.isValid || !caret.isCollapsed) return newValue;
    final end = caret.baseOffset;
    final from = end - (oldValue.text.length - newValue.text.length);
    if (from < 0 || from >= end) return newValue;
    // The caret stays at [end] for a forward Delete: that is not a backspace.
    if (!newValue.selection.isCollapsed ||
        newValue.selection.baseOffset != from) {
      return newValue;
    }
    if (newValue.text != oldValue.text.replaceRange(from, end, '')) {
      return newValue;
    }
    // An undo comes through here too and looks like a long deletion: one that
    // stops inside a word gives back what was typed.
    final gone = oldValue.text.substring(from, end);
    if (gone.characters.length > 1 &&
        _wordEnd.hasMatch(oldValue.text.substring(0, from))) {
      return newValue;
    }
    for (final token in tokensIn(oldValue.text)) {
      if (token.end <= end && from > token.start && from < token.end) {
        return TextEditingValue(
          text: oldValue.text.replaceRange(token.start, end, ''),
          selection: TextSelection.collapsed(offset: token.start),
        );
      }
    }
    return newValue;
  }
}
