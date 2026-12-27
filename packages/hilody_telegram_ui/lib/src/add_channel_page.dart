import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'flows.dart';
import 'parts.dart';
import 'step_line.dart';
import 'strings.dart';

/// Adding a channel or a group to a bot.
class AddChannelPage extends StatefulWidget {
  const AddChannelPage({
    super.key,
    required this.flow,
    required this.accountName,
    required this.onAdded,
    required this.onOpenFolder,
    required this.onSendToBot,
  });

  final ChannelFlow flow;
  final String accountName;

  /// Closes the page: on the channel of [folderKey], or on the account's list
  /// after topics (null).
  final void Function(String? folderKey) onAdded;

  /// Opens a channel that was there already.
  final void Function(String folderKey) onOpenFolder;

  /// Opens [BotChatPage].
  final VoidCallback onSendToBot;

  @override
  State<AddChannelPage> createState() => _AddChannelPageState();
}

class _AddChannelPageState extends State<AddChannelPage> {
  final _top = GlobalKey();
  final _put = GlobalKey();

  void _added(String? folderKey) => widget.onAdded(folderKey);

  /// [Huỷ] on the topics: the page is left for good.
  bool _givenUp = false;

  void _giveUp() {
    _givenUp = true;
    // `pop`, not `maybePop`: Back on this page is one step back.
    Navigator.of(context).pop();
  }

  @override
  void initState() {
    super.initState();
    widget.flow.onAdded = _added;
  }

  @override
  void dispose() {
    // A page opened again before this one has gone took it over.
    final mine = widget.flow.onAdded == _added;
    if (mine) widget.flow.onAdded = null;
    _givenUp && mine ? widget.flow.reset() : widget.flow.leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.flow,
    builder: (context, _) {
      final s = BotStrings.of(context);
      final flow = widget.flow;
      if (flow.phase == ChannelPhase.topics) return _topics(context, s, flow);
      final atLink = flow.phase == ChannelPhase.link;
      return BotPage(
        title: s.addChannel,
        subtitle: '${s.bot} · ${widget.accountName}',
        canPop: !atLink,
        onBlockedPop: flow.back,
        children: [
          StepLine([
            (
              state: atLink ? LineState.done : LineState.current,
              title: s.putBotTitle,
              caption: s.putBotAgain,
              onOpen: flow.openPutStep,
              body: Column(
                key: _put,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: KSpace.x3,
                children: [
                  NumberedSteps(s.putBotSteps),
                  ButtonGroup([
                    OutButton(
                      label: s.putInChannel,
                      busy: flow.asking == false,
                      onPressed: flow.asking != null
                          ? null
                          : () => flow.putBot(group: false),
                    ),
                    OutButton(
                      label: s.putInGroup,
                      kind: OutButtonKind.tonal,
                      busy: flow.asking == true,
                      onPressed: flow.asking != null
                          ? null
                          : () => flow.putBot(group: true),
                    ),
                    TextButton(
                      onPressed: flow.openLinkStep,
                      child: Text(s.alreadyIn),
                    ),
                  ]),
                  Marked(s.emptyList),
                  if (flow.error case final error?)
                    ErrorBand.source(s, error, now: flow.now),
                ],
              ),
            ),
            (
              state: atLink
                  ? LineState.current
                  : flow.linkReached
                  ? LineState.open
                  : LineState.later,
              title: s.linkTitle,
              caption: s.linkCaption,
              onOpen: flow.openLinkStep,
              body: atLink ? _link(context, s, flow) : null,
            ),
          ], key: _top),
        ],
      );
    },
  );

  Widget _link(BuildContext context, BotStrings s, ChannelFlow flow) {
    final refusal = flow.refusal;
    final error = flow.error;
    final complaint = flow.duplicate != null
        ? s.duplicate
        : switch (refusal) {
            null => null,
            ChannelRefusal.notMember => s.notMember,
            ChannelRefusal.inviteLink => s.inviteLink,
            ChannelRefusal.basicGroup => s.basicGroup,
            ChannelRefusal.noSuchPost => s.noSuchPost,
            ChannelRefusal.badLink || ChannelRefusal.notAChannel => s.badLink,
          };
    final notMember = refusal == ChannelRefusal.notMember;
    return PasteBlock(
      controller: flow.text,
      above: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.x2,
        children: [
          if (error != null)
            ErrorBand.source(
              s,
              error,
              retryAt: flow.retryAt,
              onRetry: flow.submit,
              now: flow.now,
            ),
          Marked(s.linkHow),
        ],
      ),
      field: (onChanged, onSubmitted) => KTextFieldRow(
        label: s.linkField,
        controller: flow.text,
        latin: KLatinInput.url,
        enabled: !flow.checking,
        helper: s.linkHelp(s.linkSample),
        error: complaint,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
      ),
      onEdited: flow.edited,
      onSubmit: flow.submit,
      pasteLabel: s.pasteLink,
      pasteAgainLabel: s.pasteLinkAgain,
      submitLabel: s.addChannel,
      checking: flow.checking,
      pasteAgain: complaint != null && !notMember,
      retry: error != null,
      enabled: !flow.waiting,
      main: notMember && !flow.checking
          ? FilledButton(
              onPressed: flow.openPutStep,
              child: Text(s.putInChannel),
            )
          : null,
      more: switch ((refusal, flow.duplicate)) {
        (ChannelRefusal.notMember, _) => TextButton(
          onPressed: flow.checking ? null : flow.submit,
          child: Text(s.checkAgain),
        ),
        (ChannelRefusal.basicGroup, _) => TextButton(
          onPressed: widget.onSendToBot,
          child: Text(s.chatTitle),
        ),
        (_, final key?) => TextButton(
          onPressed: () => widget.onOpenFolder(key),
          child: Text(s.openChannel),
        ),
        _ => null,
      },
    ).withNote(Marked(s.noCopyLink));
  }

  Widget _topics(BuildContext context, BotStrings s, ChannelFlow flow) {
    final found = flow.found;
    final topics = found?.topics ?? const <ChannelAdded>[];
    final free = flow.free;
    final n = flow.picked.length;
    final count = Text(s.picked(n));
    final buttons = [
      TextButton(onPressed: _giveUp, child: Text(s.cancel)),
      FilledButton(
        onPressed: n == 0 || found == null || flow.adding
            ? null
            : flow.addPicked,
        child: KBusyLabel(
          busy: flow.adding,
          child: Text(s.addTopics(found == null ? 0 : n)),
        ),
      ),
    ];
    // Beside a note the labels are squeezed at big text: there the count is
    // one more thing in the row.
    final big = isBigText(MediaQuery.textScalerOf(context));
    return BotPage(
      title: s.pickTopics,
      subtitle: found?.group ?? flow.group,
      canPop: false,
      onBlockedPop: flow.back,
      footer: found != null && topics.isEmpty
          ? null
          // Beside a note the footer gives each button an equal share, which
          // breaks the longer label: the two go in as one.
          : PickerFooter(
              note: big ? null : count,
              buttons: big
                  ? [count, ...buttons]
                  : [
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: KSpace.x2,
                        children: buttons,
                      ),
                    ],
            ),
      children: found == null
          ? flow.checking
                ? [
                    Text(s.topicsIntro),
                    const KGap(KSpace.x3),
                    _reading(s, flow),
                  ]
                : _unread(s, flow)
          : topics.isEmpty
          ? [
              KEmpty(
                icon: KIcons.musicOff,
                title: s.noTopics,
                message: s.noTopicsBody,
              ),
            ]
          : [
              Text(s.topicsIntro),
              const KGap(KSpace.x3),
              Semantics(
                container: true,
                label: s.topics,
                explicitChildNodes: true,
                child: Column(
                  children: [
                    if (free.length > 1)
                      SelectionRow(
                        leading: const Icon(KIcons.selectAll),
                        title: Text(s.selectAll),
                        subtitle: Text('$n / ${free.length}'),
                        selected: n == free.length,
                        partial: n > 0 && n < free.length,
                        multi: true,
                        onTap: flow.pickAll,
                      ),
                    for (final topic in topics)
                      SelectionRow(
                        key: ValueKey(topic.folderKey),
                        leading: const Icon(KIcons.topic),
                        title: Text(topic.topic ?? topic.name),
                        subtitle: _about(s, flow, found, topic),
                        selected:
                            flow.had.contains(topic.folderKey) ||
                            flow.picked.contains(topic.folderKey),
                        enabled: !flow.had.contains(topic.folderKey),
                        multi: true,
                        onTap: () => flow.pick(topic.folderKey),
                      ),
                  ],
                ),
              ),
            ],
    );
  }

  /// The second line of a topic. No number when it is not known.
  Widget? _about(
    BotStrings s,
    ChannelFlow flow,
    ChannelTopics found,
    ChannelAdded topic,
  ) {
    if (flow.had.contains(topic.folderKey)) return Text(s.inLibrary);
    final about = [
      if (topic.songs case final songs?) s.songCount(songs),
      if (topic.folderKey == found.selected) s.linkedTopic,
    ];
    return about.isEmpty ? null : Text(about.join(' · '));
  }

  Widget _reading(BotStrings s, ChannelFlow flow) => Semantics(
    liveRegion: true,
    child: Row(
      spacing: KSpace.x3,
      children: [
        const KSpinner(),
        Expanded(
          child: Text(s.readingGroup(flow.read.messages, flow.read.songs)),
        ),
      ],
    ),
  );

  /// The group was not read to its end; trying again reads it from the start.
  List<Widget> _unread(BotStrings s, ChannelFlow flow) {
    final error = flow.error;
    final offline = switch (error?.kind) {
      SourceErrorKind.unreachable ||
      SourceErrorKind.offline ||
      SourceErrorKind.timeout => true,
      _ => false,
    };
    return [
      // Another reason than the network says what it is.
      if (error != null && !offline)
        ErrorBand.source(s, error, retryAt: flow.retryAt, now: flow.now),
      KEmpty(
        icon: KIcons.serverUnreachable,
        title: s.unread,
        message: offline ? s.unreadBody : null,
        announce: true,
        action: FilledButton.tonal(
          onPressed: flow.waiting ? null : flow.submit,
          child: Text(s.retry),
        ),
      ),
    ];
  }
}

extension on Widget {
  Widget withNote(Widget note) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: KSpace.x3,
    children: [this, note],
  );
}
