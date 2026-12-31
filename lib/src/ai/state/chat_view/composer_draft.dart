import 'package:flutter/widgets.dart'
    show TextEditingValue, TextRange, TextSelection;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/variables/mention.dart';
import '../chat_attachments.dart';

final _space = RegExp(r'\s');

/// An `@` with nothing typed after it yet.
final _bareAt = RegExp('(?<=^|[\\s(\\[{"\'“‘«])@\$');

/// [name] written over [start]..[end] of [text], with a space after it unless
/// one follows. The caret goes behind what was written.
TextEditingValue writeMention(String text, int start, int end, String name) {
  final written = text.startsWith(_space, end) ? name : '$name ';
  return TextEditingValue(
    text: text.replaceRange(start, end, written),
    selection: TextSelection.collapsed(offset: start + written.length),
  );
}

/// What the user has typed in the composer, selection included. Lives here,
/// not in the composer's controller, so it survives the chat leaving the
/// screen (the right panel swapping to the queue, the panel and the phone
/// page handing over to each other).
class ComposerDraft extends Notifier<TextEditingValue> {
  @override
  TextEditingValue build() => TextEditingValue.empty;

  /// Stores [value] without its composing range: the IME's composition
  /// belongs to the field it happens in, and a stale range handed to another
  /// field would make it treat a finished word as still being composed.
  void set(TextEditingValue value) {
    final next = value.copyWith(composing: TextRange.empty);
    if (next != state) state = next;
  }

  /// Writes [name] at the caret (at the end without one, after a mention the
  /// caret is inside of), apart from the word before it, or over the `@` just
  /// typed there. A name the text already has is not written twice.
  void insertMention(String name) {
    final text = state.text;
    final mentions = findMentions(text, {
      ...ref.read(chatAttachmentsProvider).names,
      name,
    });
    if (mentions.any((m) => m.name == name)) return;
    var at = state.selection.isValid ? state.selection.end : text.length;
    for (final m in mentions) {
      if (m.start < at && at < m.end) at = m.end;
    }
    if (text.substring(0, at).contains(_bareAt)) {
      return set(writeMention(text, at - 1, at, name));
    }
    final gap = at > 0 && !_space.hasMatch(text[at - 1]) ? ' ' : '';
    final spaced = text.replaceRange(at, at, gap);
    set(writeMention(spaced, at + gap.length, at + gap.length, name));
  }

  /// Empties the draft when it still holds [sent] (what a finished send took):
  /// text typed meanwhile stays. Works with no field on screen, so a send that
  /// finishes after the chat left the screen does not bring its text back.
  /// `@selected` is free for another selection once no text names it.
  void clearIfSent(String sent) {
    if (state.text == sent) state = TextEditingValue.empty;
    ref.read(chatAttachmentsProvider.notifier).forgetSelected(state.text);
  }
}

final composerDraftProvider = NotifierProvider<ComposerDraft, TextEditingValue>(
  ComposerDraft.new,
);

/// A request to put the cursor in the composer ("Ask AI", a new conversation).
/// It stays pending until a composer takes it, so a request made while the
/// chat is still being built (a panel swap, a page push) is not lost, and
/// two composers alive for a moment cannot both take it.
class ComposerFocusRequest extends Notifier<bool> {
  @override
  bool build() => false;

  void request() => state = true;

  /// Takes the request; true for the one caller that finds it pending.
  bool consume() {
    if (!state) return false;
    state = false;
    return true;
  }
}

final composerFocusRequestProvider =
    NotifierProvider<ComposerFocusRequest, bool>(ComposerFocusRequest.new);
