import 'dart:async';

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
  TurnNoticeKind? _derivedNotice;
  String? _derivedSkill;
  bool _hasDerived = false;

  @override
  void initState() {
    super.initState();
    final messages = widget.messages.messages;
    // A chat always opens at the newest message, following the end.
    _centerId = messages.first.id;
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
    _items = chatItemsOf(
      messages,
      turnNotice: notice,
      deriveNotice: false,
      leadingSkillName: leadingSkill,
    );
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
      ChatTurnNoticeItem() => _spaced(TurnNoticeCard(item: item)),
    };
    // Keyed by row kind too: a failed answer draws its text and its card.
    return KeyedSubtree(key: ValueKey('${item.runtimeType}-$id'), child: child);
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
    final items = _items;
    var centre = items.indexWhere((i) => i.message.id >= _centerId);
    if (centre < 0) centre = items.length;
    final older = items.sublist(0, centre);
    final newer = items.sublist(centre);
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
                      padding: side.copyWith(bottom: KSpace.x3 + cardHeight),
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
