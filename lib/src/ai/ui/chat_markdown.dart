import 'dart:math';

import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import 'chat_row_extent.dart';
import 'markdown/chat_markdown_model.dart';
import 'track_row.dart';

/// Counts [ChatBlockView] builds, so a test can tell which blocks of a
/// streaming answer were rebuilt by a delta.
@visibleForTesting
int chatBlockBuilds = 0;

/// Draws one parsed block of an answer: a paragraph, a list, a table or a song
/// row.
/// Text only: nothing in a block is tappable except the song row.
class ChatBlockView extends StatelessWidget {
  const ChatBlockView(this.block, {super.key, this.item});

  final ChatBlock block;

  /// Draws this item of a list block only; null draws the whole block.
  final int? item;

  @override
  Widget build(BuildContext context) {
    assert(() {
      chatBlockBuilds++;
      return true;
    }());
    final style = Theme.of(context).textTheme.bodyLarge;
    return switch (block) {
      ChatParagraph(:final lines) => Text.rich(
        _lines(context, lines, style),
        style: style,
      ),
      ChatList() => _ListView(
        list: block as ChatList,
        item: item,
        style: style,
      ),
      ChatTable() => _TableView(table: block as ChatTable),
      ChatTrack(:final id) => ChatTrackRow(id: id, style: style),
      ChatTrackList(:final ids) => _TrackBox(ids: ids, style: style),
    };
  }
}

/// A long run of song lines: a box eight rows tall with its own scroll, rows
/// built as they come into view.
class _TrackBox extends StatelessWidget {
  const _TrackBox({required this.ids, required this.style});

  final List<String> ids;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => KCappedList(
    itemCount: ids.length,
    maxVisible: chatListMaxRows,
    gap: chatListGap,
    rowExtent: chatSongRowExtent(
      context,
      cover: chatTrackCover,
      vertical: chatTrackPadding,
    ),
    semanticLabel: AppLocalizations.of(context).aiChatCardTrackList(ids.length),
    itemBuilder: (context, i) => Align(
      alignment: AlignmentDirectional.centerStart,
      child: ChatTrackRow(id: ids[i], style: style),
    ),
  );
}

class _ListView extends StatelessWidget {
  const _ListView({required this.list, required this.style, this.item});

  final ChatList list;
  final int? item;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    // Wide enough for the longest marker ("100.") at this text size.
    final last = list.start + list.items.length - 1;
    final marker = list.ordered ? '$last.' : '•';
    final painter = TextPainter(
      text: TextSpan(text: marker, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (
          var i = item ?? 0;
          i < (item == null ? list.items.length : item! + 1);
          i++
        )
          Padding(
            padding: const EdgeInsets.only(bottom: KSpace.x1 / 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: width + KSpace.x2,
                  child: Text(
                    list.ordered ? '${list.start + i}.' : '•',
                    style: style,
                  ),
                ),
                Expanded(
                  child: Text.rich(
                    _spans(context, list.items[i]),
                    style: style,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A table as wide as the answer, its cells wrapping between words; one whose
/// words do not fit scrolls sideways on its own.
class _TableView extends StatelessWidget {
  const _TableView({required this.table});

  final ChatTable table;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium;
    final head = style?.copyWith(fontWeight: FontWeight.w700);
    TableRow row(List<List<ChatSpan>> cells, TextStyle? style) => TableRow(
      children: [
        for (final (i, cell) in cells.indexed)
          Padding(
            padding: EdgeInsetsDirectional.only(
              start: i == 0 ? 0 : KSpace.x2,
              end: i == cells.length - 1 ? 0 : KSpace.x2,
              top: KSpace.x2,
              bottom: KSpace.x2,
            ),
            child: Text.rich(_spans(context, cell), style: style),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: _FitWords(
          width: box.maxWidth,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder(
              horizontalInside: BorderSide(
                color: theme.colorScheme.outlineVariant,
              ),
            ),
            children: [
              row(table.header, head),
              for (final r in table.rows) row(r, style),
            ],
          ),
        ),
      ),
    );
  }
}

/// Gives its child [width], or the least it needs to keep its words whole.
class _FitWords extends SingleChildRenderObjectWidget {
  const _FitWords({required this.width, required super.child});

  final double width;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFitWords(width);

  @override
  void updateRenderObject(BuildContext context, _RenderFitWords renderObject) =>
      renderObject.width = width;
}

class _RenderFitWords extends RenderProxyBox {
  _RenderFitWords(this._width);

  double _width;
  set width(double value) {
    if (value == _width) return;
    _width = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final words = child!.getMinIntrinsicWidth(double.infinity);
    child!.layout(
      BoxConstraints(maxWidth: max(_width, words)),
      parentUsesSize: true,
    );
    size = child!.size;
  }
}

TextSpan _lines(
  BuildContext context,
  List<List<ChatSpan>> lines,
  TextStyle? style,
) => TextSpan(
  children: [
    for (var i = 0; i < lines.length; i++) ...[
      if (i > 0) const TextSpan(text: '\n'),
      ..._spans(context, lines[i]).children!,
    ],
  ],
);

TextSpan _spans(BuildContext context, List<ChatSpan> spans) {
  final scheme = Theme.of(context).colorScheme;
  return TextSpan(
    children: [
      for (final s in spans)
        switch (s) {
          ChatText() => TextSpan(text: s.text),
          ChatBold() => TextSpan(
            text: s.text,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          ChatCode() => TextSpan(
            text: s.text,
            style: TextStyle(
              fontFamily: KFont.mono,
              fontFamilyFallback: KFont.monoFallback,
              backgroundColor: scheme.surfaceContainerHigh,
            ),
          ),
        },
    ],
  );
}
