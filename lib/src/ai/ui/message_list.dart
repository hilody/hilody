import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../state/chat_messages_provider.dart';
import '../state/chat_providers.dart';
import '../state/chat_view/chat_view_state.dart';
import '../state/chat_view/message_view.dart';
import 'assistant_message.dart';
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

/// The conversation's messages, oldest at the top, the newest at the bottom.
///
/// Built around a centre: the first message loaded (or the one the list was
/// scrolled to before the chat was rebuilt) sits at offset 0, older pages are
/// added above it and new text grows below it, so neither moves what the
/// reader looks at. At the very end the list follows new text; once the reader
/// scrolls up it keeps its place, and past one screen it shows the "Xuống cuối"
/// button.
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
  final _controller = ScrollController();
  final _centerKey = GlobalKey();
  // One slot per drawn row: a message can draw two (its text and its card).
  final _slots = <Key, _SlotState>{};
  final _knownCache = <int, KnownIdsEntry>{};
  final _showJump = ValueNotifier<bool>(false);
  late int _centerId;
  // Follow the end: true only at the very end and not while a finger drives.
  bool _following = true;
  // A drag or the fling after it is running.
  bool _userScrolling = false;
  // The jump button's animation to the end is running.
  bool _jumping = false;
  bool _loadingOlder = false;
  double _lastMax = 0;

  List<ChatItem> _items = const [];
  Set<int> _known = const {};
  List<dynamic>? _derivedFrom;

  @override
  void initState() {
    super.initState();
    final messages = widget.messages.messages;
    final anchor = ref.read(chatScrollAnchorProvider);
    final restored = anchor != null && messages.any((m) => m.id == anchor);
    _centerId = restored ? anchor : messages.first.id;
    _following = !restored;
    _showJump.value = restored;
  }

  @override
  void dispose() {
    _controller.dispose();
    _showJump.dispose();
    super.dispose();
  }

  void _derive() {
    final messages = widget.messages.messages;
    if (identical(_derivedFrom, messages)) return;
    _derivedFrom = messages;
    _items = chatItemsOf(messages);
    _known = knownTrackIds(messages, cache: _knownCache);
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

  bool _onScroll(ScrollNotification n) {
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
    if (n is ScrollEndNotification) _rememberPlace();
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

  /// Saves the message at the top of the view (null at the end) so a rebuilt
  /// chat opens where the reader was.
  void _rememberPlace() {
    final anchor = ref.read(chatScrollAnchorProvider.notifier);
    if (_following) {
      anchor.set(null);
      return;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    final top = box.localToGlobal(Offset.zero).dy;
    int? best;
    double bestTop = double.infinity;
    for (final slot in _slots.values) {
      final r = slot.context.findRenderObject();
      if (r is! RenderBox || !r.attached) continue;
      final y = r.localToGlobal(Offset.zero).dy;
      // First message whose bottom edge is inside the view.
      if (y + r.size.height > top && y < bestTop) {
        bestTop = y;
        best = slot.messageId;
      }
    }
    anchor.set(best);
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

  Widget _row(ChatItem item) {
    final id = item.message.id;
    final child = switch (item) {
      ChatUserItem() => _spaced(UserMessage(item: item)),
      ChatAssistantItem() => _spaced(AssistantMessage(item: item)),
      ChatToolItem() => ToolCard(message: item.message),
      ChatSwitchItem() => _spaced(_SwitchDivider(item: item)),
      ChatCardItem() => Builder(
        builder: (context) {
          final card = ref.read(chatCardBuilderProvider)(context, item.message);
          return card == null ? const SizedBox.shrink() : _spaced(card);
        },
      ),
    };
    // Keyed by row kind too: a failed answer draws its text and its card.
    return _Slot(
      key: ValueKey('${item.runtimeType}-$id'),
      messageId: id,
      owner: this,
      child: child,
    );
  }

  Widget _spaced(Widget child) => Padding(
    padding: const EdgeInsets.only(top: KSpace.x3),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    _derive();
    final items = _items;
    var centre = items.indexWhere((i) => i.message.id >= _centerId);
    if (centre < 0) centre = items.length;
    final older = items.sublist(0, centre);
    final newer = items.sublist(centre);
    const side = EdgeInsets.symmetric(horizontal: KSpace.x4);
    return ChatKnownTracks(
      ids: _known,
      child: Stack(
        children: [
          NotificationListener<ScrollMetricsNotification>(
            onNotification: _onMetrics,
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: CustomScrollView(
                controller: _controller,
                center: _centerKey,
                slivers: [
                  // Before the centre index 0 is the message next to it.
                  SliverPadding(
                    padding: side.copyWith(top: KSpace.x3),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, i) => _row(older[older.length - 1 - i]),
                        childCount: older.length,
                      ),
                    ),
                  ),
                  SliverPadding(
                    key: _centerKey,
                    padding: side.copyWith(bottom: KSpace.x3),
                    sliver: SliverList(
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
          PositionedDirectional(
            bottom: KSpace.x3,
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

/// Registers a row with the list so it can tell which message is on top.
class _Slot extends StatefulWidget {
  const _Slot({
    super.key,
    required this.messageId,
    required this.owner,
    required this.child,
  });

  final int messageId;
  final _ChatMessageListState owner;
  final Widget child;

  @override
  State<_Slot> createState() => _SlotState();
}

class _SlotState extends State<_Slot> {
  int get messageId => widget.messageId;

  @override
  void initState() {
    super.initState();
    widget.owner._slots[widget.key!] = this;
  }

  @override
  void dispose() {
    if (widget.owner._slots[widget.key] == this) {
      widget.owner._slots.remove(widget.key);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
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
