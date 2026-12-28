import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';

import 'chat_markdown.dart';
import 'markdown/chat_markdown_model.dart';
import 'markdown/chat_markdown_stream.dart';

/// The answer text as blocks. While [streaming], only the open tail (the group
/// being written and the partial line) is parsed and rebuilt per delta: closed
/// blocks are parsed once and their widgets are reused as they are, so a long
/// answer costs the same per delta as a short one.
class AssistantBlocks extends StatefulWidget {
  const AssistantBlocks({
    super.key,
    required this.text,
    this.streaming = false,
    this.messageId = 0,
  });

  final String text;
  final bool streaming;
  final int messageId;

  @override
  State<AssistantBlocks> createState() => _AssistantBlocksState();
}

/// The place of a block in an answer. A song box stores its scroll position
/// under it, so it is kept when the finished answer is drawn row by row.
class ChatBlockSlot extends KeyedSubtree {
  ChatBlockSlot({
    required int messageId,
    required int index,
    required super.child,
  }) : super(key: PageStorageKey((messageId, index)));
}

/// Closed blocks are grouped this many to a widget, so a delta compares one
/// widget per group instead of one per block of a very long answer.
const int _groupSize = 40;

class _AssistantBlocksState extends State<AssistantBlocks> {
  late ChatMarkdownStream _stream;
  // Full groups of closed blocks (never touched again), then the views of the
  // closed blocks that do not fill a group yet.
  final _groups = <Widget>[];
  final _tailViews = <Widget>[];
  Widget? _tailGroup;
  // Views of the open blocks of the last build, reused while their block is
  // unchanged (a run of song lines or paragraphs does not rebuild per delta).
  List<({int index, ChatBlock block, Widget view})> _openViews = const [];
  // One key per block (its place in the answer), so a block that closes moves
  // from the open tail into a group with its State, a song box keeping its
  // scroll position.
  final _keys = <int, GlobalKey>{};
  int _built = 0;
  String _fed = '';

  @override
  void initState() {
    super.initState();
    _stream = ChatMarkdownStream();
    _feed(widget.text);
  }

  @override
  void didUpdateWidget(AssistantBlocks old) {
    super.didUpdateWidget(old);
    _feed(widget.text);
  }

  void _feed(String text) {
    if (text == _fed && !_isFinishing) return;
    if (_stream.isFinished || !text.startsWith(_fed)) {
      // The text was replaced, not extended: start over.
      _stream = ChatMarkdownStream();
      _groups.clear();
      _tailViews.clear();
      _tailGroup = null;
      _openViews = const [];
      _keys.clear();
      _built = 0;
      _fed = '';
    }
    _stream.add(text.substring(_fed.length));
    _fed = text;
    if (!widget.streaming) _stream.finish();
    final closed = _stream.closedBlocks;
    if (closed.length == _built) return;
    for (; _built < closed.length; _built++) {
      _tailViews.add(_view(_built, closed[_built]));
      if (_tailViews.length == _groupSize) {
        _groups.add(_BlockGroup(List.of(_tailViews)));
        _tailViews.clear();
      }
    }
    _tailGroup = _tailViews.isEmpty ? null : _BlockGroup(List.of(_tailViews));
  }

  Widget _view(int index, ChatBlock block) => RepaintBoundary(
    key: _keys.putIfAbsent(index, GlobalKey.new),
    child: ChatBlockSlot(
      messageId: widget.messageId,
      index: index,
      child: ChatBlockView(block),
    ),
  );

  bool get _isFinishing => !widget.streaming && !_stream.isFinished;

  @override
  Widget build(BuildContext context) {
    final open = widget.streaming ? _stream.openBlocks : const <ChatBlock>[];
    final previous = _openViews;
    _openViews = [
      for (var i = 0; i < open.length; i++)
        if (i < previous.length &&
            previous[i].index == _built + i &&
            previous[i].block == open[i])
          previous[i]
        else
          (index: _built + i, block: open[i], view: _view(_built + i, open[i])),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: KSpace.x2,
      children: [..._groups, ?_tailGroup, for (final v in _openViews) v.view],
    );
  }
}

class _BlockGroup extends StatelessWidget {
  const _BlockGroup(this.views);

  final List<Widget> views;

  @override
  // Its own layer: a delta repaints the open tail, not the closed groups.
  Widget build(BuildContext context) => RepaintBoundary(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: KSpace.x2,
      children: views,
    ),
  );
}
