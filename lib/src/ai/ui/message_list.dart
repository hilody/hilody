import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../domain/conversation/ai_message.dart';
import '../state/chat_view/composer_draft.dart';
import '../state/chat_view/composer_skill.dart';
import '../state/chat_messages_provider.dart';
import '../state/chat_providers.dart';
import '../state/chat_view/card_view.dart';
import '../state/chat_view/message_view.dart';
import 'assistant_message.dart';
import 'cards/turn_notice_card.dart';
import 'chat_card_slot.dart';
import 'chat_jump_button.dart';
import 'composer/chat_plugin_icon.dart';
import 'message_bubble.dart';
import 'tool_card.dart';
import 'track_row.dart';

final _log = Logger('ai.message_list');

/// How far from the oldest loaded message the next page is asked for.
const double _olderTrigger = 600;

/// How close to the end (logical px) the reader must be for the list to keep
/// following new text. Deliberately tiny: a reader who scrolled up to reread
/// something must never be pulled back by a layout change.
const double _followSlop = 8;

/// The list's padding above its first row.
const double _topPadding = KSpace.x3;

// A last turn up to this fits about two screens: cheap to build whole, and its
// cards keep opening downwards.
const int _longTurnRows = 24;

/// One row of the list: an item, or one part of a finished answer.
typedef _Row = ({ChatItem item, AnswerPart? part, Key key});

/// The conversation's messages, oldest at the top, the newest at the bottom.
///
/// Built around a centre: the last user message when the list appeared, or the
/// end of the last answer when that turn is long. Older rows are built upwards
/// from it, only as far as they show, and what follows it grows below, so
/// neither moves what the reader looks at. Once the rows above the centre fit
/// the screen, the centre moves to the first message for good: the list is
/// laid out from the top. At the very end the list follows new text; once the
/// reader scrolls up it keeps its place, and past one screen it shows the
/// "Xuống cuối" button.
class ChatMessageList extends ConsumerStatefulWidget {
  const ChatMessageList({
    super.key,
    required this.conversationId,
    required this.messages,
  });

  final int conversationId;
  final ChatMessages messages;

  @override
  ConsumerState<ChatMessageList> createState() => _ChatMessageListState();
}

class _ChatMessageListState extends ConsumerState<ChatMessageList> {
  // Always from 0: the first layout finds the end itself.
  final _controller = ScrollController(keepScrollOffset: false);
  final _centerKey = GlobalKey();
  final _knownCache = <int, KnownIdsEntry>{};
  final _showJump = ValueNotifier<bool>(false);
  final _parts = <int, ({String text, List<AnswerPart> parts})>{};
  // Answers seen streaming here.
  final _streamed = <int>{};
  final _hovered = ValueNotifier<int?>(null);
  late int _centerId;
  // The centre is the last row of that answer, not its first.
  bool _centerAtTail = false;
  // Laid out from the end; false for good once the rows above the centre fit.
  bool _fromEnd = true;
  // Follow the end: true only at the very end and not while a finger drives.
  bool _following = true;
  // A drag or the fling after it is running.
  bool _userScrolling = false;
  // The jump button's animation to the end is running.
  bool _jumping = false;
  bool _loadingOlder = false;
  double _lastMax = 0;

  List<_Row> _rows = const [];
  Set<int> _known = const {};
  List<dynamic>? _derivedFrom;
  TurnNoticeKind? _derivedNotice;
  String? _derivedSkill;
  bool _hasDerived = false;

  @override
  void initState() {
    super.initState();
    final messages = widget.messages.messages;
    // A chat always opens at the newest message, following the end.
    final turn = math.max(
      0,
      messages.lastIndexWhere((m) => m.role == AiMessageRole.user),
    );
    _centerId = messages[turn].id;
    var rows = 0;
    int? answer;
    for (final m in messages.skip(turn)) {
      // A round that only calls tools draws nothing itself.
      if (m.role == AiMessageRole.assistant && displayText(m).trim().isEmpty) {
        continue;
      }
      final split =
          m.role == AiMessageRole.assistant &&
          m.state != AiMessageState.streaming;
      rows += split ? _partsOf(m).length : 1;
      if (split) answer = m.id;
    }
    if (answer != null && rows > _longTurnRows) {
      _centerId = answer;
      _centerAtTail = true;
    }
  }

  /// Parsed once per message text.
  List<AnswerPart> _partsOf(AiMessage message) {
    final text = displayText(message);
    final cached = _parts[message.id];
    if (cached != null && cached.text == text) return cached.parts;
    final parts = answerParts(text);
    _parts[message.id] = (text: text, parts: parts);
    return parts;
  }

  List<_Row> _rowsOf(ChatItem item) {
    // Keyed by row kind too: a failed answer draws its text and its card.
    final key = '${item.runtimeType}-${item.message.id}';
    if (item is ChatAssistantItem &&
        item.message.state == AiMessageState.streaming) {
      _streamed.add(item.message.id);
    }
    // One that streamed here stays one row: splitting it when it finishes would
    // build all of it in one frame.
    if (item is! ChatAssistantItem || _streamed.contains(item.message.id)) {
      return [(item: item, part: null, key: ValueKey(key))];
    }
    // Stored under its key, a song box keeps its scroll out of view.
    return [
      for (final (i, part) in _partsOf(item.message).indexed)
        (item: item, part: part, key: PageStorageKey('$key-$i')),
    ];
  }

  /// Called during layout. The viewport already shows the rows where a list
  /// from the first message puts them, so the change is not seen.
  void _layOutFromTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_fromEnd) return;
      setState(() {
        _fromEnd = false;
        _centerId = widget.messages.messages.first.id;
        _centerAtTail = false;
      });
    });
  }

  /// The reader's own new message brings the end into view. An older page adds
  /// nothing after what was the newest row, so it moves nothing.
  @override
  void didUpdateWidget(ChatMessageList old) {
    super.didUpdateWidget(old);
    final last = old.messages.messages.lastOrNull?.id ?? 0;
    final sent = widget.messages.messages.any(
      (m) => m.role == AiMessageRole.user && m.id > last,
    );
    if (!sent) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _jumpToEnd();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _showJump.dispose();
    _hovered.dispose();
    super.dispose();
  }

  void _derive(TurnNoticeKind? notice, String? leadingSkill) {
    final messages = widget.messages.messages;
    if (_hasDerived &&
        identical(_derivedFrom, messages) &&
        _derivedNotice == notice &&
        _derivedSkill == leadingSkill) {
      return;
    }
    _hasDerived = true;
    final sameMessages = identical(_derivedFrom, messages);
    _derivedFrom = messages;
    _derivedNotice = notice;
    _derivedSkill = leadingSkill;
    _rows = [
      for (final item in chatItemsOf(
        messages,
        turnNotice: notice,
        deriveNotice: false,
        leadingSkillName: leadingSkill,
      ))
        ..._rowsOf(item),
    ];
    if (!sameMessages) {
      _known = knownTrackIds(messages, cache: _knownCache);
    }
  }

  bool _onMetrics(ScrollMetricsNotification n) {
    final max = n.metrics.maxScrollExtent;
    if (max != _lastMax) {
      _lastMax = max;
      // The newest text grew (or the first layout measured): stay at the end.
      if (_following && !_userScrolling) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_controller.hasClients) return;
          if (!_following || _userScrolling) return;
          final p = _controller.position;
          if (p.pixels != p.maxScrollExtent) p.jumpTo(p.maxScrollExtent);
        });
      }
    }
    return false;
  }

  /// On the phone a drag closes the keyboard, unless something is written.
  /// Not `keyboardDismissBehavior`: switching it rebuilds the scrollable at 0.
  void _closeKeyboard() {
    if (FormFactor.of(context) != FormFactor.mobile ||
        ref.read(composerDraftProvider).text.trim().isNotEmpty) {
      return;
    }
    final scope = FocusScope.of(context);
    if (!scope.hasPrimaryFocus && scope.hasFocus) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n is ScrollUpdateNotification && n.dragDetails != null) {
      _closeKeyboard();
    }
    if (n.depth != 0) return false;
    final m = n.metrics;
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _userScrolling = true;
      _jumping = false;
    }
    if (n is! ScrollUpdateNotification && n is! ScrollEndNotification) {
      return false;
    }
    if (n is ScrollUpdateNotification && n.dragDetails != null) {
      _userScrolling = true;
      _jumping = false;
    }
    if (n is ScrollEndNotification) _userScrolling = false;
    final fromEnd = m.maxScrollExtent - m.pixels;
    if (_jumping) {
      // The jump button animates: the button stays hidden, and a lazily laid
      // out list may have grown past the target on the way.
      if (n is ScrollEndNotification) {
        _jumping = false;
        if (fromEnd > _followSlop) {
          _jumpToEnd();
          return false;
        }
      } else {
        return false;
      }
    }
    _following = !_userScrolling && fromEnd <= _followSlop;
    // The button follows the spec: more than one screen above the end.
    _showJump.value = fromEnd > m.viewportDimension;
    if (m.pixels - m.minScrollExtent < _olderTrigger) _loadOlder();
    return false;
  }

  void _loadOlder() {
    if (!widget.messages.hasMore || _loadingOlder) return;
    _loadingOlder = true;
    final notifier = ref.read(
      chatMessagesProvider(widget.conversationId).notifier,
    );
    unawaited(
      notifier
          .loadOlder()
          .catchError((Object e, StackTrace s) => _log.warning('older', e, s))
          .whenComplete(() => _loadingOlder = false),
    );
  }

  void _jumpToEnd() {
    if (!_controller.hasClients) return;
    final p = _controller.position;
    _following = true;
    _userScrolling = false;
    _showJump.value = false;
    if (MediaQuery.disableAnimationsOf(context)) {
      p.jumpTo(p.maxScrollExtent);
    } else {
      _jumping = true;
      unawaited(
        p
            .animateTo(
              p.maxScrollExtent,
              duration: KMotion.normal,
              curve: KMotion.emphasized,
            )
            // No ScrollEnd arrives when already at the end: clear here too.
            .whenComplete(() {
              if (mounted) _jumping = false;
            }),
      );
    }
  }

  Widget _row(_Row row) {
    final item = row.item;
    final child = switch (item) {
      ChatUserItem() => _spaced(UserMessage(item: item)),
      ChatAssistantItem() => Padding(
        // The gap above the message, on its first row.
        padding: EdgeInsets.only(
          top: (row.part?.index ?? 0) == 0 && (row.part?.item ?? 0) == 0
              ? KSpace.x3
              : 0,
        ),
        child: AssistantMessage(item: item, part: row.part, hovered: _hovered),
      ),
      ChatToolItem() => ToolCard(message: item.message),
      ChatSwitchItem() => _spaced(_SwitchDivider(item: item)),
      ChatCardItem() => Builder(
        builder: (context) {
          final card = ref.read(chatCardBuilderProvider)(context, item.message);
          return card == null ? const SizedBox.shrink() : _spaced(card);
        },
      ),
      ChatTurnNoticeItem() => _spaced(TurnNoticeCard(item: item)),
    };
    return KeyedSubtree(key: row.key, child: child);
  }

  Widget _spaced(Widget child) => Padding(
    padding: const EdgeInsets.only(top: KSpace.x3),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final notice = ref.watch(chatTurnNoticeProvider(widget.conversationId));
    final first = widget.messages.messages.firstOrNull;
    // The window starts inside a turn: its skill is on a row above it.
    final leadingSkill = first == null || first.role == AiMessageRole.user
        ? null
        : ref
              .watch(
                latestUserSkillProvider((widget.conversationId, first.seq)),
              )
              .value
              ?.name;
    _derive(notice, leadingSkill);
    final rows = _rows;
    var centre = rows.indexWhere((r) {
      final id = r.item.message.id;
      // No block: the last row of an answer.
      return id > _centerId ||
          id == _centerId && (!_centerAtTail || r.part?.block == null);
    });
    if (centre < 0) centre = rows.length;
    final older = rows.sublist(0, centre);
    final newer = rows.sublist(centre);
    const side = EdgeInsets.symmetric(horizontal: KSpace.x4);
    // The height of the notice card over the end of the list.
    final cardHeight = MediaQuery.paddingOf(context).bottom;
    return ChatKnownTracks(
      ids: _known,
      child: Stack(
        children: [
          // The rows' own lists must not pad for the card.
          MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: _onMetrics,
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: _EndScrollView(
                  controller: _controller,
                  center: _centerKey,
                  fromEnd: _fromEnd,
                  rowsAbove: older.length,
                  onFits: _layOutFromTop,
                  slivers: [
                    // Before the centre index 0 is the message next to it.
                    SliverPadding(
                      padding: side.copyWith(top: _topPadding),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, i) => _row(older[older.length - 1 - i]),
                          childCount: older.length,
                        ),
                      ),
                    ),
                    SliverPadding(
                      key: _centerKey,
                      padding: side.copyWith(bottom: KSpace.x3 + cardHeight),
                      sliver: SliverList(
                        // A new list for a new centre: the old one keeps
                        // offsets counted from the old centre.
                        key: ValueKey((_centerId, _centerAtTail)),
                        delegate: SliverChildBuilderDelegate(
                          (context, i) => _row(newer[i]),
                          childCount: newer.length,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          PositionedDirectional(
            bottom: KSpace.x3 + cardHeight,
            start: 0,
            end: 0,
            child: Center(
              child: ValueListenableBuilder<bool>(
                valueListenable: _showJump,
                builder: (context, visible, _) =>
                    ChatJumpButton(visible: visible, onPressed: _jumpToEnd),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EndScrollView extends CustomScrollView {
  const _EndScrollView({
    super.controller,
    super.center,
    super.slivers,
    required this.fromEnd,
    required this.rowsAbove,
    required this.onFits,
  });

  final bool fromEnd;
  final int rowsAbove;
  final VoidCallback onFits;

  @override
  Widget buildViewport(
    BuildContext context,
    ViewportOffset offset,
    AxisDirection axisDirection,
    List<Widget> slivers,
  ) => _EndViewport(
    axisDirection: axisDirection,
    offset: offset,
    center: center,
    fromEnd: fromEnd,
    rowsAbove: rowsAbove,
    onFits: onFits,
    slivers: slivers,
  );
}

class _EndViewport extends Viewport {
  _EndViewport({
    super.axisDirection,
    required super.offset,
    super.center,
    super.slivers,
    required this.fromEnd,
    required this.rowsAbove,
    required this.onFits,
  });

  final bool fromEnd;
  final int rowsAbove;
  final VoidCallback onFits;

  @override
  RenderViewport createRenderObject(BuildContext context) => _EndRenderViewport(
    crossAxisDirection: Viewport.getDefaultCrossAxisDirection(
      context,
      axisDirection,
    ),
    offset: offset,
    fromEnd: fromEnd,
    rowsAbove: rowsAbove,
    onFits: onFits,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _EndRenderViewport renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    renderObject
      ..fromEnd = fromEnd
      ..rowsAbove = rowsAbove
      ..onFits = onFits;
  }
}

/// Opens at the end of the list within its first layout, without building the
/// rows that do not show.
///
/// While [fromEnd], the centre sits at the bottom of the viewport. When the
/// rows above it fit, it sits below them instead, so the first row is at the
/// top, and [onFits] is called. Then the list stops being [fromEnd].
class _EndRenderViewport extends RenderViewport {
  _EndRenderViewport({
    required super.crossAxisDirection,
    required super.offset,
    required this._fromEnd,
    required this.rowsAbove,
    required this.onFits,
  });

  bool _fromEnd;
  set fromEnd(bool value) {
    if (value == _fromEnd) return;
    _fromEnd = value;
    markNeedsLayout();
  }

  int rowsAbove;
  VoidCallback onFits;

  double _endAnchor = 1;
  bool _opened = false;

  @override
  double get anchor => _fromEnd ? _endAnchor : 0;

  @override
  void performLayout() {
    super.performLayout();
    if (size.height <= 0 || center == null) return;
    final opening = !_opened;
    _opened = true;
    var next = _endAnchor;
    var fits = false;
    if (_fromEnd) {
      final padding = childBefore(center!)! as RenderSliverPadding;
      final list = padding.child! as RenderSliverMultiBoxAdaptor;
      final last = list.lastChild;
      // Until its farthest row is laid out, the height is only a guess.
      final measured = (last == null ? 0 : list.indexOf(last) + 1) == rowsAbove;
      final above = padding.geometry!.scrollExtent - _topPadding;
      fits = measured && above <= size.height;
      next = fits ? above / size.height : 1;
      if (fits) onFits();
    }
    if (!opening && (!_fromEnd || next == _endAnchor)) return;
    final position = offset as ScrollPosition;
    if (!opening) {
      // Keeps the centre where it is on the screen, but no gap above the
      // first row, which stands at 0.
      position.correctBy(
        math.max(-position.pixels, size.height * (next - _endAnchor)),
      );
    }
    _endAnchor = next;
    super.performLayout();
    if (!opening) return;
    // The end is an estimate until its rows are built: a few passes.
    for (var i = 0; i < 10; i++) {
      final left = position.maxScrollExtent - position.pixels;
      if (left == 0) break;
      position.correctBy(left);
      super.performLayout();
    }
  }
}

/// "Từ đây dùng Gemini · gemini-2.5-flash", centred between two short rules.
class _SwitchDivider extends ConsumerWidget {
  const _SwitchDivider({required this.item});

  final ChatSwitchItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final model = item.model;
    // The event keeps the plugin's name only: a plugin no longer installed
    // under that name shows the "?" tile.
    String? installId;
    final plugins =
        ref.watch(chatPluginsProvider).value ?? const <ChatPluginInfo>[];
    for (final p in plugins) {
      if (p.name == item.toName) installId = p.installId;
    }
    final label = model == null || model.isEmpty
        ? l10n.aiChatPluginSwitchNoModel(item.toName)
        : l10n.aiChatPluginSwitch(item.toName, model);
    final rule = SizedBox(
      width: KSpace.x6,
      child: Divider(height: 1, color: scheme.outlineVariant),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KSpace.x2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          rule,
          const SizedBox(width: KSpace.x2),
          ChatPluginIcon(
            installId: installId,
            removed: installId == null,
            size: KIconSize.xs,
          ),
          const SizedBox(width: KSpace.x1),
          Flexible(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: KSpace.x2),
          rule,
        ],
      ),
    );
  }
}
