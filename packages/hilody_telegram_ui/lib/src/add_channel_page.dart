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

  @override
  void initState() {
    super.initState();
    widget.flow.onAdded = _added;
  }

  @override
  void dispose() {
    // A page opened again before this one has gone took it over.
    if (widget.flow.onAdded == _added) widget.flow.onAdded = null;
    widget.flow.leave();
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
                      onPressed: () => flow.putBot(group: false),
                    ),
                    OutButton(
                      label: s.putInGroup,
                      kind: OutButtonKind.tonal,
                      onPressed: () => flow.putBot(group: true),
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
    final found = flow.found!;
    final free = flow.free;
    final n = flow.picked.length;
    // The group's name stands before each topic's.
    String short(String name) {
      final cut = name.lastIndexOf(' – ');
      return cut < 0 ? name : name.substring(cut + 3);
    }

    final group = found.topics.isEmpty
        ? widget.accountName
        : found.topics.first.name.substring(
            0,
            found.topics.first.name.length -
                short(found.topics.first.name).length -
                3,
          );
    return BotPage(
      title: s.pickTopics,
      subtitle: group,
      canPop: false,
      onBlockedPop: flow.back,
      footer: found.topics.isEmpty
          ? null
          // The count is one more thing in the row, not a note: beside a note
          // the labels would be squeezed on a phone.
          : PickerFooter(
              buttons: [
                Text(s.picked(n)),
                TextButton(onPressed: flow.back, child: Text(s.cancel)),
                FilledButton(
                  onPressed: n == 0 || flow.adding ? null : flow.addPicked,
                  child: KBusyLabel(
                    busy: flow.adding,
                    child: Text(s.addTopics(n)),
                  ),
                ),
              ],
            ),
      children: found.topics.isEmpty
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
                    for (final topic in found.topics)
                      SelectionRow(
                        key: ValueKey(topic.folderKey),
                        leading: const Icon(KIcons.topic),
                        title: Text(short(topic.name)),
                        subtitle: flow.had.contains(topic.folderKey)
                            ? Text(s.inLibrary)
                            : topic.folderKey == found.selected
                            ? Text(s.linkedTopic)
                            : null,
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
}

extension on Widget {
  Widget withNote(Widget note) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: KSpace.x3,
    children: [this, note],
  );
}
