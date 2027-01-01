import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../library/domain/ask_ai_target.dart';
import '../domain/conversation/parts.dart';
import '../domain/variables/chip_ref.dart';
import '../domain/variables/mention.dart';
import 'chat_view/composer_draft.dart';

/// The chips the composer's text may name, each under its name, and the ones
/// the "@" list offers (the playing song, the selection, the page on screen).
class ChatAttachments {
  const ChatAttachments()
    : named = const {},
      attached = const [],
      suggestions = const [];

  const ChatAttachments._(this.named, this.attached, this.suggestions);

  /// Name -> chip, in the order added.
  final Map<String, ChipPart> named;

  /// The chips of [named]: kept as one list, so a watcher of it only rebuilds
  /// when the chips change.
  final List<ChipPart> attached;
  final List<ChipPart> suggestions;

  /// Every name the text may use.
  Iterable<String> get names => {...named.keys, nowPlayingMention};

  /// The chips [text] names, in the order it first names them.
  Map<String, ChipPart> mentionsIn(String text) => {
    for (final span in findMentions(text, names))
      span.name: span.name == nowPlayingMention
          ? _nowPlaying()
          : named[span.name]!,
  };

  /// The suggestion first: it names the song that plays now.
  ChipPart _nowPlaying() =>
      suggestions.where((c) => c.kind == ChipKind.nowPlaying).firstOrNull ??
      named[nowPlayingMention] ??
      const ChipPart(kind: ChipKind.nowPlaying);
}

/// Same thing a chip points at (kind, key and track ids), whatever its label.
bool sameChip(ChipPart a, ChipPart b) =>
    a.kind == b.kind &&
    a.ref == b.ref &&
    listEquals(
      [for (final t in a.tracks) t.trackId],
      [for (final t in b.tracks) t.trackId],
    );

/// The names the composer knows. A name stays after its text is deleted or
/// sent, so an undo or a paste is a mention again.
class ChatAttachmentsNotifier extends Notifier<ChatAttachments> {
  @override
  ChatAttachments build() => const ChatAttachments();

  /// The name [chip] has in the text, or would get from [attach].
  String nameFor(ChipPart chip) {
    final base = mentionBase(chip);
    if (chip.kind == ChipKind.nowPlaying) return base;
    // A renamed playlist gets a new name, unless the draft uses the old one:
    // one thing is not named twice in a message.
    final written = {
      for (final span in findMentions(
        ref.read(composerDraftProvider).text,
        state.names,
      ))
        span.name,
    };
    for (final e in state.named.entries) {
      if (sameChip(e.value, chip) && written.contains(e.key)) return e.key;
    }
    for (final e in state.named.entries) {
      if (sameChip(e.value, chip) && mentionBase(e.value) == base) return e.key;
    }
    if (chip.kind != ChipKind.songs) {
      return freeMention(
        base,
        (n) =>
            n == nowPlayingMention ||
            n == selectedMention ||
            state.named.containsKey(n),
      );
    }
    // A selection's name is short lived: it is taken only while the draft
    // still uses it. A song or album of that name keeps it.
    return freeMention(base, (n) {
      final held = state.named[n];
      return written.contains(n) ||
          (held != null && held.kind != ChipKind.songs);
    });
  }

  /// Keeps [chip] under its name and returns the name. A chip that points at
  /// the same thing is not added twice; the playing song takes the newest one.
  String attach(ChipPart chip) {
    final name = nameFor(chip);
    final held = state.named[name];
    final keep =
        held != null &&
        chip.kind != ChipKind.nowPlaying &&
        sameChip(held, chip);
    if (!keep) _setNamed({...state.named}..[name] = chip);
    return name;
  }

  /// Attaches what an "Ask AI" entry handed over and returns its name.
  String attachTarget(AskAiTarget target) {
    final ref = chipRefOf(target);
    return attach(
      ChipPart(
        kind: ref.kind,
        ref: ref.ref,
        label: ref.label,
        tracks: ref.tracks,
      ),
    );
  }

  /// Replaces the suggestions (the chat screen calls it when the page or the
  /// selection changes). With another selection, `@selected` typed by hand must
  /// not mean the one before; a draft that names that one keeps it.
  void setSuggestions(List<ChipPart> suggestions) {
    ChipPart? selection(List<ChipPart> of) =>
        of.where((c) => c.kind == ChipKind.songs).firstOrNull;
    final before = selection(state.suggestions);
    final after = selection(suggestions);
    if (before == null || after == null
        ? before != after
        : !sameChip(before, after)) {
      forgetSelected(ref.read(composerDraftProvider).text);
    }
    state = ChatAttachments._(
      state.named,
      state.attached,
      List.unmodifiable(suggestions),
    );
  }

  /// `@selected` was typed out by hand: it means the songs selected now, the
  /// ones the "@" list shows.
  void renewSelected() {
    final now = state.suggestions
        .where((c) => c.kind == ChipKind.songs)
        .firstOrNull;
    if (now == null || !state.named.containsKey(selectedMention)) return;
    _setNamed({...state.named}..[selectedMention] = now);
  }

  /// Called by the session once a send of every chip was accepted: drops the
  /// chips that were [sent] with the message (all of them when null). A chip
  /// attached while the send was being prepared stays.
  void clearAttached([List<ChipPart>? sent]) =>
      _removeWhere((_, c) => sent == null || sent.any((s) => sameChip(s, c)));

  /// Drops the selections [text] no longer names. Other names are kept, so an
  /// undo or a paste of one is a mention again.
  void forgetSelected(String text) {
    final written = state.mentionsIn(text);
    _removeWhere(
      (name, c) => c.kind == ChipKind.songs && !written.containsKey(name),
    );
  }

  void _removeWhere(bool Function(String name, ChipPart chip) test) {
    final keep = {...state.named}..removeWhere(test);
    if (keep.length != state.named.length) _setNamed(keep);
  }

  void _setNamed(Map<String, ChipPart> named) {
    state = ChatAttachments._(
      Map.unmodifiable(named),
      List.unmodifiable(named.values),
      state.suggestions,
    );
  }
}

final chatAttachmentsProvider =
    NotifierProvider<ChatAttachmentsNotifier, ChatAttachments>(
      ChatAttachmentsNotifier.new,
    );
