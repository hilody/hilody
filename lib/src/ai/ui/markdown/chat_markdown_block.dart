import 'chat_markdown_inline.dart';
import 'chat_markdown_model.dart';

enum ChatLineKind { track, bullet, ordered, cont, text }

/// One non-blank source line, classified and inline-parsed once.
class ChatLine {
  const ChatLine({
    required this.kind,
    required this.spans,
    this.number = 1,
    this.id = '',
    this.listOrdered,
    this.cells,
    this.isRule = false,
  });

  final ChatLineKind kind;
  final List<ChatSpan> spans;

  /// First number of an ordered item.
  final int number;

  /// Track token of a [ChatLineKind.track] line.
  final String id;

  /// Kind of the list this line belongs to (item or its continuation);
  /// null outside a list.
  final bool? listOrdered;

  /// The line split at its `|`; null on a line that has none. Only a header
  /// line followed by a rule makes a table, else [spans] is shown.
  final List<List<ChatSpan>>? cells;

  /// `|---|:--:|`, the line under a table's header.
  final bool isRule;

  bool get isItem =>
      kind == ChatLineKind.bullet || kind == ChatLineKind.ordered;
}

// A track line may carry a list marker (`- `, `* `, `+ `, `1. `, `1) `): a
// model often writes one citation per list item, and the row replaces the item.
final _trackRe = RegExp(
  r'^\s{0,3}(?:(?:[-*+]|\d{1,9}[.)])\s+)?\[\[t:([^\]\s]{1,64})\]\]\s*$',
);
// A citation the model put after other text: the text stays, the token goes.
final _trailingTrackRe = RegExp(r'\s+\[\[t:[^\]\s]{1,64}\]\]\s*$');
final _ruleCellRe = RegExp(r'^:?-+:?$');
final _cellTrackRe = RegExp(r'\s*\[\[t:[^\]\s]{1,64}\]\]');
final _bulletRe = RegExp(r'^\s{0,3}[-*+]\s+(.*)$');
final _orderedRe = RegExp(r'^\s{0,3}(\d{1,9})[.)]\s+(.*)$');
final _contRe = RegExp(r'^\s{2,}\S');

/// Classifies one non-blank [raw] line. [prev] is the line before it in the
/// same group; [afterBlank] says a blank line came between them (an indented
/// line then starts a paragraph instead of continuing an item).
ChatLine classifyLine(
  String raw, {
  required ChatLine? prev,
  required bool afterBlank,
}) {
  final track = _trackRe.firstMatch(raw);
  if (track != null) {
    return ChatLine(kind: ChatLineKind.track, spans: const [], id: track[1]!);
  }
  raw = raw.replaceFirst(_trailingTrackRe, '');
  final bullet = _bulletRe.firstMatch(raw);
  if (bullet != null) {
    return ChatLine(
      kind: ChatLineKind.bullet,
      spans: parseInline(bullet[1]!.trim()),
      listOrdered: false,
    );
  }
  final ordered = _orderedRe.firstMatch(raw);
  if (ordered != null) {
    return ChatLine(
      kind: ChatLineKind.ordered,
      spans: parseInline(ordered[2]!.trim()),
      number: int.parse(ordered[1]!),
      listOrdered: true,
    );
  }
  final inList = prev?.listOrdered;
  if (!afterBlank && inList != null && _contRe.hasMatch(raw)) {
    return ChatLine(
      kind: ChatLineKind.cont,
      spans: parseInline(raw.trim()),
      listOrdered: inList,
    );
  }
  final text = raw.trim();
  final cells = _cellsOf(text);
  return ChatLine(
    kind: ChatLineKind.text,
    spans: parseInline(text),
    isRule: cells != null && cells.every(_ruleCellRe.hasMatch),
    cells: cells == null
        ? null
        : [for (final c in cells) parseInline(_withoutTrack(c))],
  );
}

/// [line] cut at each `|` that is not escaped, without the outer ones; null
/// when it has none or is too long to be a table row.
List<String>? _cellsOf(String line) {
  if (!line.contains('|') || line.length > chatMarkdownMaxLine) return null;
  final cells = <String>[];
  final cell = StringBuffer();
  for (var i = 0; i < line.length; i++) {
    if (line[i] == r'\' && i + 1 < line.length && line[i + 1] == '|') {
      cell.write('|');
      i++;
    } else if (line[i] == '|') {
      cells.add(cell.toString().trim());
      cell.clear();
    } else {
      cell.write(line[i]);
    }
  }
  final last = cell.toString().trim();
  if (cells.isEmpty) return null; // Only escaped ones.
  if (last.isNotEmpty) cells.add(last);
  if (line.startsWith('|')) cells.removeAt(0);
  return cells.isEmpty ? null : cells;
}

/// A song token after other text goes, as on a line of text.
String _withoutTrack(String cell) {
  final text = cell.replaceAll(_cellTrackRe, '').trim();
  return text.isEmpty ? cell : text;
}

/// Turns the lines of one group into blocks: consecutive text lines are one
/// paragraph, consecutive items of one kind one list, a header line with its
/// rule and rows one table, a track line a block of its own. Cheap: every line is parsed already.
List<ChatBlock> assembleBlocks(List<ChatLine> lines) {
  final out = <ChatBlock>[];
  List<List<ChatSpan>>? para;
  List<List<ChatSpan>>? items;
  List<String>? run;
  List<List<List<ChatSpan>>>? rows;
  // The text line before this one, when it can be a table's header.
  List<List<ChatSpan>>? header;
  var ordered = false;
  var start = 1;

  void flush() {
    if (para != null) out.add(ChatParagraph(para!));
    if (items != null) {
      out.add(ChatList(ordered: ordered, start: start, items: items!));
    }
    if (rows != null) out.add(ChatTable(header: header!, rows: rows!));
    para = null;
    items = null;
    rows = null;
    header = null;
  }

  // A run of song lines: a long one is a single block, a short one stays a
  // block per line.
  void flushRun() {
    final ids = run;
    if (ids == null) return;
    if (ids.length > chatListMaxRows) {
      out.add(ChatTrackList(ids));
    } else {
      out.addAll(ids.map(ChatTrack.new));
    }
    run = null;
  }

  for (final line in lines) {
    if (line.kind != ChatLineKind.track) flushRun();
    switch (line.kind) {
      case ChatLineKind.track:
        flush();
        (run ??= []).add(line.id);
      case ChatLineKind.text:
        final cells = line.cells;
        if (rows != null && cells != null) {
          final width = header!.length;
          rows!.add([
            for (var i = 0; i < width; i++)
              i < cells.length ? cells[i] : const <ChatSpan>[],
          ]);
          continue;
        }
        if (items != null || rows != null) flush();
        if (line.isRule && header?.length == cells!.length) {
          // The line above is the header, not text.
          final head = header;
          para!.removeLast();
          if (para!.isEmpty) para = null;
          header = null;
          flush();
          header = head;
          rows = [];
          continue;
        }
        (para ??= []).add(line.spans);
        header = cells;
      case ChatLineKind.bullet || ChatLineKind.ordered:
        final isOrdered = line.kind == ChatLineKind.ordered;
        if (para != null ||
            rows != null ||
            (items != null && ordered != isOrdered)) {
          flush();
        }
        if (items == null) {
          items = [];
          ordered = isOrdered;
          start = line.number;
        }
        items!.add(line.spans);
      case ChatLineKind.cont:
        final list = items;
        if (list != null && list.isNotEmpty) {
          list[list.length - 1] = [
            ...list.last,
            const ChatText('\n'),
            ...line.spans,
          ];
        } else {
          if (rows != null) flush();
          (para ??= []).add(line.spans);
          header = null;
        }
    }
  }
  flush();
  flushRun();
  return out;
}
