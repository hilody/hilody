import 'dart:async';

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'chat_page.dart';
import 'flows.dart';
import 'parts.dart';
import 'step_line.dart';
import 'strings.dart';

/// Adding a bot: what it sees, then every step on one line.
class AddBotPage extends StatefulWidget {
  const AddBotPage({
    super.key,
    required this.flow,
    required this.onAddChannel,
    required this.onDone,
  });

  final BotAddFlow flow;

  /// Opens the add-channel page of the account.
  final void Function(BotIdentity bot) onAddChannel;

  /// Closes the page on the account.
  final void Function(BotIdentity bot) onDone;

  @override
  State<AddBotPage> createState() => _AddBotPageState();
}

class _AddBotPageState extends State<AddBotPage> {
  final _button = GlobalKey();
  final _top = GlobalKey();
  late BotStep _shown = widget.flow.step;

  @override
  void initState() {
    super.initState();
    widget.flow.addListener(_stepped);
  }

  void _stepped() {
    if (widget.flow.step == _shown) return;
    _shown = widget.flow.step;
    reveal(_button, _top);
  }

  @override
  void dispose() {
    widget.flow.removeListener(_stepped);
    widget.flow.leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.flow,
    builder: (context, _) {
      final s = BotStrings.of(context);
      final flow = widget.flow;
      final theme = Theme.of(context);
      return BotPage(
        title: s.addAccount,
        subtitle: s.bot,
        canPop:
            flow.connected ||
            flow.step != BotStep.code ||
            flow.far != BotStep.code,
        onBlockedPop: flow.back,
        children: [
          for (final fact in s.facts)
            Padding(
              padding: const EdgeInsets.only(bottom: KSpace.x2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: KSpace.x3,
                children: [
                  Icon(
                    KIcons.check,
                    size: KIconSize.sm,
                    color: theme.colorScheme.primary,
                  ),
                  Expanded(child: Text(fact, style: theme.textTheme.bodyLarge)),
                ],
              ),
            ),
          const KGap(KSpace.x2),
          KeyedSubtree(
            key: _top,
            child: KeyringGate(
              keyring: flow.code.keyring,
              onRetry: flow.code.checkKeyring,
              child: StepLine(_steps(context, s, flow)),
            ),
          ),
          if (flow.bot case final bot?) ...[
            const KGap(KSpace.x3),
            Foot(
              main: FilledButton(
                key: flow.step == BotStep.channel ? _button : null,
                onPressed: () => widget.onDone(bot),
                child: Text(s.done),
              ),
            ),
          ],
          SourceFoot(openLink: flow.app.openLink, note: s.codeKept),
        ],
      );
    },
  );

  List<StepEntry> _steps(BuildContext context, BotStrings s, BotAddFlow flow) {
    final bot = flow.bot;
    final handle = bot == null ? '' : '@${bot.username}';
    final reached = flow.far.index > 0;
    final chat = flow.chat;
    final linked = chat?.state == ChatState.done;
    LineState state(BotStep step, {required bool done, required bool open}) =>
        flow.step == step
        ? LineState.current
        : done
        ? LineState.done
        : open
        ? LineState.open
        : LineState.later;
    Widget keyed(BotStep step, Widget child) =>
        flow.step == step ? KeyedSubtree(key: _button, child: child) : child;
    return [
      (
        state: state(BotStep.make, done: reached, open: true),
        title: s.makeTitle,
        caption: s.makeAgain,
        onOpen: () => flow.open(BotStep.make),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.x3,
          children: [
            NumberedSteps(s.makeSteps),
            keyed(
              BotStep.make,
              ButtonGroup([
                OutButton(label: s.copyAndOpen, onPressed: flow.makeBot),
                TextButton(
                  onPressed: () => flow.open(BotStep.code),
                  child: Text(s.haveCode),
                ),
              ]),
            ),
            // Below the button, which stays on screen on a phone.
            _NameQuestions(flow),
          ],
        ),
      ),
      (
        state: state(BotStep.code, done: bot != null, open: reached),
        title: s.codeTitle,
        caption: bot == null ? s.codeCaption : s.connectedAs(handle),
        onOpen: () => flow.open(BotStep.code),
        body: _codeBody(context, s, flow, handle),
      ),
      (
        state: state(BotStep.chat, done: linked, open: bot != null),
        title: s.chatStepTitle,
        caption: linked ? s.chatLinked : s.chatCaption,
        onOpen: () => flow.open(BotStep.chat),
        body: chat == null || flow.step != BotStep.chat
            ? null
            : keyed(BotStep.chat, ChatStep(flow: chat, handle: handle)),
      ),
      (
        state: state(BotStep.channel, done: false, open: bot != null),
        title: s.channelStepTitle,
        caption: s.channelStepCaption,
        onOpen: () => flow.open(BotStep.channel),
        body: bot == null
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: KSpace.x3,
                children: [
                  Marked(s.channelStepBody),
                  ButtonGroup([
                    FilledButton.tonal(
                      onPressed: () => widget.onAddChannel(bot),
                      child: Text(s.addChannel),
                    ),
                  ]),
                ],
              ),
      ),
    ];
  }

  /// Built only while the step is open: the token field blocks screenshots.
  Widget? _codeBody(
    BuildContext context,
    BotStrings s,
    BotAddFlow flow,
    String handle,
  ) {
    if (flow.step != BotStep.code) return null;
    final theme = Theme.of(context);
    final code = flow.code;
    // With a strip above, the token is pasted already.
    final band = codeBand(context, code);
    return KeyedSubtree(
      key: _button,
      child: CodeBlock(
        flow: code,
        above: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.x2,
          children: [
            if (flow.asked && !flow.connected) _NameQuestions(flow),
            ?band,
            if (flow.connected)
              Marked(s.inUse(handle))
            else if (band == null) ...[
              Marked(s.codeLooks),
              Container(
                padding: const EdgeInsets.all(KSpace.x3),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: KRadius.sm,
                ),
                child: Text(
                  s.codeSample,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              Marked(s.codeTapCopies),
            ],
          ],
        ),
        more: OutButton(
          label: s.openBotFather,
          kind: OutButtonKind.text,
          onPressed: () => flow.app.openLink(botUrl('BotFather')),
        ),
      ),
    );
  }
}

/// The two names @BotFather asks for, each with its own copy button.
class _NameQuestions extends StatelessWidget {
  const _NameQuestions(this.flow);

  final BotAddFlow flow;

  @override
  Widget build(BuildContext context) {
    final s = BotStrings.of(context);
    final theme = Theme.of(context);
    Widget question(String title, String body, String copy, String name) => Row(
      spacing: KSpace.x2,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleSmall),
              Marked(body),
            ],
          ),
        ),
        KIconButton(
          icon: KIcons.copy,
          tooltip: copy,
          onPressed: () => flow.copyName(name),
        ),
      ],
    );
    const display = BotAddFlow.displayName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: KSpace.x2,
      children: [
        question(
          s.firstAskTitle,
          s.firstAsk(display),
          s.copyDisplayName,
          display,
        ),
        question(
          s.secondAskTitle,
          s.secondAsk(flow.newName),
          s.copyUsername,
          flow.newName,
        ),
        Wrap(
          spacing: KSpace.x2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(s.nameTaken, style: theme.textTheme.bodySmall),
            Tooltip(
              message: s.otherNameFull,
              child: TextButton(
                onPressed: flow.rename,
                child: Text(s.otherName),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Signing a bot account in again: the token once more.
class SignInAgainPage extends StatefulWidget {
  const SignInAgainPage({super.key, required this.flow, required this.onDone});

  /// One made with `again`.
  final CodeFlow flow;
  final VoidCallback onDone;

  @override
  State<SignInAgainPage> createState() => _SignInAgainPageState();
}

class _SignInAgainPageState extends State<SignInAgainPage> {
  @override
  void initState() {
    super.initState();
    // Left before the last sign-in ended: this is a new one.
    widget.flow.signedInAgain = false;
    widget.flow.addListener(_changed);
    // Not during this build: an older page may still listen.
    unawaited(Future.microtask(widget.flow.checkKeyring));
  }

  void _changed() {
    if (!widget.flow.signedInAgain) return;
    widget.flow.removeListener(_changed);
    widget.onDone();
  }

  @override
  void dispose() {
    widget.flow.removeListener(_changed);
    widget.flow.leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.flow,
    builder: (context, _) {
      final s = BotStrings.of(context);
      final flow = widget.flow;
      final bot = flow.again!.bot;
      return BotPage(
        title: s.signInAgain,
        subtitle: '${s.bot} · ${bot.name}',
        children: [
          Marked(s.reloginIntro),
          const KGap(KSpace.x4),
          // A shut keyring is the one thing to say.
          if (flow.keyring != false)
            ?codeBand(
              context,
              flow,
              expected: (name: bot.name, handle: '@${bot.username}'),
            ),
          KeyringGate(
            keyring: flow.keyring,
            onRetry: flow.checkKeyring,
            child: CodeBlock(
              flow: flow,
              card: true,
              more: OutButton(
                label: s.openBotFather,
                kind: OutButtonKind.text,
                onPressed: () => flow.app.openLink(botUrl('BotFather')),
              ),
            ),
          ),
          SourceFoot(openLink: flow.app.openLink, note: s.codeKept),
        ],
      );
    },
  );
}
