import 'dart:math';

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

/// Length of the "/name" [token] that leads [text], 0 when it does not: the
/// end of the text or a space must follow it.
int skillHeadLength(String text, String? token) {
  if (token == null || !text.startsWith(token)) return 0;
  final end = token.length;
  return end == text.length || text.startsWith(_space, end) ? end : 0;
}

/// [value] with its first [cut] characters replaced by [lead]; a caret or a
/// selection end inside them goes right behind [lead].
TextEditingValue _withLead(TextEditingValue value, int cut, String lead) {
  int moved(int at) => at < 0 ? at : max(at - cut, 0) + lead.length;
  return TextEditingValue(
    text: value.text.replaceRange(0, cut, lead),
    selection: TextSelection(
      baseOffset: moved(value.selection.baseOffset),
      extentOffset: moved(value.selection.extentOffset),
    ),
  );
}

/// [draft] without the leading [token] and the one space after it.
TextEditingValue restOf(TextEditingValue draft, String? token) {
  final head = skillHeadLength(draft.text, token);
  if (head == 0) return draft;
  return _withLead(draft, min(head + 1, draft.text.length), '');
}

/// [rest] behind [token] and a space.
TextEditingValue underSkill(TextEditingValue rest, String token) =>
    _withLead(rest, 0, '$token ');

/// The "/name" the draft was given for the chosen skill; null = none. Kept
/// outside the field: a skill deleted while the chat is off screen still says
/// which words to take back.
class ComposerSkillToken extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? token) => state = token;
}

final composerSkillTokenProvider =
    NotifierProvider<ComposerSkillToken, String?>(ComposerSkillToken.new);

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

  /// Makes [token] the leading "/name" (null = none); the words after it stay.
  void seatSkill(String? token) {
    final seated = ref.read(composerSkillTokenProvider);
    // Before the text: the field's listeners run as it is written.
    ref.read(composerSkillTokenProvider.notifier).set(token);
    final text = state.text;
    var cut = skillHeadLength(text, seated);
    var lead = token ?? '';
    if (cut == 0) {
      // Undo, a paste or typing may have put it there already.
      if (token == null || skillHeadLength(text, token) > 0) return;
      lead = '$token ';
    } else if (token == null) {
      // The space after it goes too.
      cut = min(cut + 1, text.length);
    }
    set(_withLead(state, cut, lead));
  }

  /// Replaces the user's words with [words], behind the skill's "/name" when it
  /// leads the draft now: another chat may have opened since they were read.
  void setWords(TextEditingValue words) {
    final token = ref.read(composerSkillTokenProvider);
    final led = skillHeadLength(state.text, token) > 0;
    set(led ? underSkill(words, token!) : words);
  }

  /// Writes [name] at the caret (at the end without one, after a mention the
  /// caret is inside of), apart from the word before it, or over the `@` just
  /// typed there. A name the text already has is not written twice.
  void insertMention(String name) {
    final text = state.text;
    final head = skillHeadLength(text, ref.read(composerSkillTokenProvider));
    // A name inside the skill's own is no mention of the message.
    final mentions = [
      for (final m in findMentions(text.substring(head), {
        ...ref.read(chatAttachmentsProvider).names,
        name,
      }))
        (start: m.start + head, end: m.end + head, name: m.name),
    ];
    if (mentions.any((m) => m.name == name)) return;
    var at = state.selection.isValid ? state.selection.end : text.length;
    // Never in front of the skill.
    at = max(at, head);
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

  /// Empties the draft, but for the skill, when its words are still [sent]
  /// (what a finished send took): text typed meanwhile stays. Works with no
  /// field on screen, so a send that finishes after the chat left the screen
  /// does not bring its text back. `@selected` is free for another selection
  /// once no text names it.
  void clearIfSent(String sent) {
    final token = ref.read(composerSkillTokenProvider);
    if (restOf(state, token).text == sent) {
      state = token == null
          ? TextEditingValue.empty
          : underSkill(
              const TextEditingValue(
                selection: TextSelection.collapsed(offset: 0),
              ),
              token,
            );
    }
    ref.read(chatAttachmentsProvider.notifier).forgetSelected(state.text);
  }
}

final composerDraftProvider = NotifierProvider<ComposerDraft, TextEditingValue>(
  ComposerDraft.new,
);

/// Whether the draft has no words of the user's: the skill alone is not one.
final composerBlankProvider = Provider<bool>(
  (ref) => restOf(
    ref.watch(composerDraftProvider),
    ref.watch(composerSkillTokenProvider),
  ).text.trim().isEmpty,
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
