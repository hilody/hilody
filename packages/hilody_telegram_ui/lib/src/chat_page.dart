import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'flows.dart';
import 'parts.dart';
import 'strings.dart';

/// What the chat flow has to say: too long without a Start, or a failure.
Widget? _band(BotStrings s, ChatFlow flow) => switch (flow.state) {
  ChatState.slow => Padding(
    padding: const EdgeInsets.only(bottom: KSpace.x3),
    child: KInlineNotice(
      icon: KIcons.duration,
      title: s.noStartTitle,
      message: s.noStartBody,
    ),
  ),
  ChatState.failed when flow.error != null => ErrorBand.source(s, flow.error!),
  _ => null,
};

class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Row(
      spacing: KSpace.x3,
      children: [
        const KSpinner(),
        Expanded(child: Text(BotStrings.of(context).waitingStart)),
      ],
    ),
  );
}

bool _asked(ChatFlow flow) => flow.state != ChatState.idle;

Widget _openButton(BotStrings s, ChatFlow flow, {bool tonal = false}) =>
    OutButton(
      label: _asked(flow) ? s.openBotAgain : s.openBot,
      kind: tonal || _asked(flow) ? OutButtonKind.tonal : OutButtonKind.filled,
      onPressed: flow.openBot,
    );

Widget _copyButton(BotStrings s, ChatFlow flow) => TextButton.icon(
  onPressed: flow.copyLink,
  icon: const Icon(KIcons.copy, size: KIconSize.sm),
  label: Text(s.copyLink),
);

/// The chat inside the third step of adding a bot.
class ChatStep extends StatelessWidget {
  const ChatStep({super.key, required this.flow, required this.handle});

  final ChatFlow flow;
  final String handle;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: flow,
    builder: (context, _) {
      final s = BotStrings.of(context);
      final linked = flow.state == ChatState.done;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.x3,
        children: [
          ?_band(s, flow),
          Marked(linked ? s.chatStepLinked(handle) : s.chatStepHow),
          if (flow.state == ChatState.waiting || flow.state == ChatState.slow)
            const _Waiting(),
          ButtonGroup([
            _openButton(s, flow, tonal: true),
            if (s.desktop) _copyButton(s, flow),
          ]),
        ],
      );
    },
  );
}

/// Linking the chat with the bot, for an account that has none.
class BotChatPage extends StatefulWidget {
  const BotChatPage({
    super.key,
    required this.flow,
    required this.handle,
    required this.onDone,
  });

  final ChatFlow flow;

  /// `@name_of_the_bot`.
  final String handle;
  final VoidCallback onDone;

  @override
  State<BotChatPage> createState() => _BotChatPageState();
}

class _BotChatPageState extends State<BotChatPage> {
  @override
  void dispose() {
    widget.flow.leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.flow,
    builder: (context, _) {
      final s = BotStrings.of(context);
      final flow = widget.flow;
      final note = Theme.of(context).textTheme.bodySmall;
      return BotPage(
        title: s.chatTitle,
        subtitle: widget.handle,
        children: flow.state == ChatState.done
            ? [
                KEmpty(
                  icon: KIcons.check,
                  title: s.chatDone,
                  message: s.chatDoneBody(
                    widget.handle,
                    flow.app.source.ownerFolderName(),
                  ),
                  announce: true,
                  action: FilledButton(
                    onPressed: widget.onDone,
                    child: Text(s.done),
                  ),
                ),
              ]
            : [
                ?_band(s, flow),
                SetupCard(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(KSpace.x4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: KSpace.x3,
                        children: [
                          NumberedSteps(
                            s.chatSteps(
                              _asked(flow) ? s.openBotAgain : s.openBot,
                            ),
                          ),
                          if (flow.state == ChatState.waiting ||
                              flow.state == ChatState.slow)
                            const _Waiting(),
                        ],
                      ),
                    ),
                  ],
                ),
                const KGap(KSpace.x4),
                Foot(
                  main: _openButton(s, flow),
                  other: s.desktop ? _copyButton(s, flow) : null,
                ),
                const KGap(KSpace.x4),
                Text(
                  s.desktop ? '${s.chatPhoneHint} ${s.onlyYours}' : s.onlyYours,
                  style: note,
                ),
              ],
      );
    },
  );
}
