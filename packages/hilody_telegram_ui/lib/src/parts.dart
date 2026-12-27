/// The pieces the pages share.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'flows.dart';
import 'strings.dart';

/// Where the code of the Telegram sources is published.
final sourceUrl = Uri.https('github.com', '/hilody/hilody-cloud');

/// The frame of an account page: back, the big title, one readable column.
class BotPage extends StatelessWidget {
  const BotPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.children,
    this.footer,
    this.canPop = true,
    this.onBlockedPop,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;

  /// Stays under the scrolled page.
  final Widget? footer;

  /// False: Back and Esc go one step back through [onBlockedPop].
  final bool canPop;
  final VoidCallback? onBlockedPop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final page = KPage(
      buildAll: true,
      children: [
        KDetailTitle(
          title,
          style: theme.textTheme.headlineMedium!.copyWith(
            fontWeight: FontWeight.w700,
          ),
          maxLines: 2,
        ),
        Text(
          subtitle,
          style: theme.textTheme.titleSmall!.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
        const KGap(KSpace.x4),
        ...children,
      ],
    );
    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onBlockedPop?.call();
      },
      child: Material(
        color: theme.colorScheme.surface,
        child: SafeArea(
          bottom: footer != null,
          child: KDetailTitleHost(
            child: KPageFrame(
              maxWidth: KLayout.readable,
              header: PageHeader(
                title: title,
                onBack: () => Navigator.of(context).maybePop(),
                titleInContent: true,
                shellActions: false,
              ),
              child: footer == null
                  ? page
                  : Column(
                      children: [
                        Expanded(child: page),
                        footer!,
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// [text] with `**bold**` and `` `code` `` drawn.
class Marked extends StatelessWidget {
  const Marked(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  static final _mark = RegExp(r'\*\*(.+?)\*\*|`(.+?)`');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final spans = <InlineSpan>[];
    var at = 0;
    for (final match in _mark.allMatches(text)) {
      spans.add(TextSpan(text: text.substring(at, match.start)));
      spans.add(
        match[1] != null
            ? TextSpan(
                text: match[1],
                style: const TextStyle(fontWeight: FontWeight.w700),
              )
            : TextSpan(
                text: match[2],
                style: TextStyle(
                  fontFamily: 'monospace',
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
      );
      at = match.end;
    }
    spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(
      TextSpan(children: spans),
      style: style ?? Theme.of(context).textTheme.bodyMedium,
    );
  }
}

/// A numbered list of what to do.
class NumberedSteps extends StatelessWidget {
  const NumberedSteps(this.steps, {super.key});

  final List<String> steps;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: KSpace.x2,
    children: [
      for (final (i, step) in steps.indexed)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: KSpace.x2,
          children: [
            Text('${i + 1}.', style: Theme.of(context).textTheme.bodyMedium),
            Expanded(child: Marked(step)),
          ],
        ),
    ],
  );
}

/// The buttons of a step, the main one first: stacked on a phone, in a row on a
/// desktop.
class ButtonGroup extends StatelessWidget {
  const ButtonGroup(this.buttons, {super.key});

  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) =>
      FormFactor.of(context) == FormFactor.desktop
      ? Wrap(spacing: KSpace.x2, runSpacing: KSpace.x2, children: buttons)
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.x2,
          children: buttons,
        );
}

/// The foot of a page: on a desktop at the end, the main button last; on a
/// phone the main button on top.
class Foot extends StatelessWidget {
  const Foot({super.key, required this.main, this.other});

  final Widget main;
  final Widget? other;

  @override
  Widget build(BuildContext context) =>
      FormFactor.of(context) == FormFactor.desktop
      ? Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: KSpace.x2,
            runSpacing: KSpace.x2,
            children: [?other, main],
          ),
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.x2,
          children: [main, ?other],
        );
}

/// A button that leaves the app.
class OutButton extends StatelessWidget {
  const OutButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.kind = OutButtonKind.filled,
    this.busy = false,
  });

  final bool busy;
  final String label;
  final VoidCallback? onPressed;
  final OutButtonKind kind;

  @override
  Widget build(BuildContext context) {
    final child = KBusyLabel(
      busy: busy,
      label: BotStrings.of(context).checking,
      child: Wrap(
        spacing: KSpace.x2,
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(label, textAlign: TextAlign.center),
          const Icon(KIcons.openInNew, size: KIconSize.sm),
        ],
      ),
    );
    return switch (kind) {
      OutButtonKind.filled => FilledButton(onPressed: onPressed, child: child),
      OutButtonKind.tonal => FilledButton.tonal(
        onPressed: onPressed,
        child: child,
      ),
      OutButtonKind.text => TextButton(onPressed: onPressed, child: child),
    };
  }
}

enum OutButtonKind { filled, tonal, text }

/// The last lines of a sign-in page.
class SourceFoot extends StatelessWidget {
  const SourceFoot({super.key, required this.openLink, this.note});

  final Future<void> Function(Uri url) openLink;

  /// Above the line on the Telegram API.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final s = BotStrings.of(context);
    final style = Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: KSpace.x1,
        children: [
          if (note case final note?) Text(note, style: style),
          Wrap(
            spacing: KSpace.x2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(s.viaApi, style: style),
              OutButton(
                label: s.viewSource,
                kind: OutButtonKind.text,
                onPressed: () => openLink(sourceUrl),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "0:24".
String waitText(Duration left) {
  final seconds = (left.inMilliseconds / 1000).ceil();
  return '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';
}

/// A full error strip.
class ErrorBand extends StatelessWidget {
  const ErrorBand({
    super.key,
    required this.title,
    required this.message,
    this.icon = KIcons.warning,
    this.actionLabel,
    this.onAction,
    this.retryAt,
    this.now = DateTime.now,
  });

  /// What a failed request to an account says; [onRetry] where retrying helps.
  factory ErrorBand.source(
    BotStrings s,
    SourceError error, {
    VoidCallback? onRetry,
    DateTime? retryAt,
    DateTime Function() now = DateTime.now,
  }) => switch (error.kind) {
    _ when error.loginStoreUnavailable => ErrorBand(
      icon: KIcons.lockClosed,
      title: s.keyringTitle,
      message: s.keyringBody,
      actionLabel: onRetry == null ? null : s.retry,
      onAction: onRetry,
    ),
    SourceErrorKind.rateLimited => ErrorBand(
      icon: KIcons.duration,
      title: s.floodTitle,
      message: s.floodBody,
      actionLabel: retryAt == null ? null : s.retry,
      onAction: retryAt == null ? null : (onRetry ?? () {}),
      retryAt: retryAt,
      now: now,
    ),
    SourceErrorKind.unreachable ||
    SourceErrorKind.offline ||
    SourceErrorKind.timeout => ErrorBand(
      icon: KIcons.serverUnreachable,
      title: s.offlineTitle,
      message: s.offlineBody,
    ),
    SourceErrorKind.authFailed => ErrorBand(
      icon: KIcons.bot,
      title: s.authTitle,
      message: s.authBody,
    ),
    _ => ErrorBand(title: s.unknownTitle, message: s.unknownBody),
  };

  final String title;
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final DateTime? retryAt;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final s = BotStrings.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.x3),
      child: KInlineNotice(
        icon: icon,
        tone: KInlineNoticeTone.errorFilled,
        title: title,
        message: message,
        actionLabel: actionLabel,
        onAction: onAction,
        retryAt: retryAt,
        retryLabelOf: retryAt == null
            ? null
            : (left) => s.retryIn(waitText(left)),
        readyAnnouncement: retryAt == null ? null : s.retry,
        retryNow: now,
      ),
    );
  }
}

/// Scrolls so that [button] is in sight, then [top], which wins when both do
/// not fit: above the keyboard, or under the mini player.
void reveal(GlobalKey button, GlobalKey top) {
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    for (final (key, policy) in [
      (button, ScrollPositionAlignmentPolicy.keepVisibleAtEnd),
      (top, ScrollPositionAlignmentPolicy.keepVisibleAtStart),
    ]) {
      final context = key.currentContext;
      if (context != null && context.mounted) {
        await Scrollable.ensureVisible(context, alignmentPolicy: policy);
      }
    }
  });
}

/// Keeps the field and the button of a form in sight: when the field takes
/// focus, when the keyboard comes and when [watch] changes (a strip above).
class RevealOnKeyboard extends StatefulWidget {
  const RevealOnKeyboard({super.key, required this.builder, this.watch});

  final Widget Function(GlobalKey field, GlobalKey button) builder;
  final Object? watch;

  @override
  State<RevealOnKeyboard> createState() => _RevealOnKeyboardState();
}

class _RevealOnKeyboardState extends State<RevealOnKeyboard>
    with WidgetsBindingObserver {
  final _field = GlobalKey();
  final _button = GlobalKey();
  final _focus = FocusNode(skipTraversal: true, canRequestFocus: false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _reveal() {
    if (_focus.hasFocus) reveal(_button, _field);
  }

  @override
  void didChangeMetrics() => _reveal();

  @override
  void didUpdateWidget(RevealOnKeyboard old) {
    super.didUpdateWidget(old);
    if (old.watch != widget.watch) _reveal();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focus,
    onFocusChange: (focused) => _reveal(),
    child: widget.builder(_field, _button),
  );
}

/// No screenshots while [child] shows a secret.
class SecureZone extends StatefulWidget {
  const SecureZone({
    super.key,
    required this.owner,
    required this.secure,
    required this.child,
  });

  /// Whose [secure] it is.
  final Object owner;
  final Future<void> Function(bool secure) secure;
  final Widget child;

  @override
  State<SecureZone> createState() => _SecureZoneState();
}

class _SecureZoneState extends State<SecureZone> {
  /// A page that slides out must not lift the block of the one that came.
  static final _showing = Expando<int>();

  @override
  void initState() {
    super.initState();
    final showing = _showing[widget.owner] ?? 0;
    _showing[widget.owner] = showing + 1;
    if (showing == 0) unawaited(widget.secure(true));
  }

  @override
  void dispose() {
    final showing = _showing[widget.owner]! - 1;
    _showing[widget.owner] = showing;
    if (showing == 0) unawaited(widget.secure(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A field that is pasted into, with the main button that says what to do
/// next. A paste starts the check by itself.
class PasteBlock extends StatefulWidget {
  const PasteBlock({
    super.key,
    required this.field,
    required this.controller,
    required this.onEdited,
    required this.onSubmit,
    required this.pasteLabel,
    required this.pasteAgainLabel,
    required this.submitLabel,
    required this.checking,
    this.pasteAgain = false,
    this.retry = false,
    this.enabled = true,
    this.main,
    this.more,
    this.above,
    this.card = false,
  });

  /// The field sits in a card and the buttons at its foot.
  final bool card;

  /// Builds the field with these handlers.
  final Widget Function(
    ValueChanged<String> onChanged,
    ValueChanged<String> onSubmitted,
  )
  field;
  final TextEditingController controller;
  final VoidCallback onEdited;
  final VoidCallback onSubmit;
  final String pasteLabel;
  final String pasteAgainLabel;
  final String submitLabel;
  final bool checking;

  /// The text was refused: the button replaces it from the clipboard.
  final bool pasteAgain;

  /// The request failed: the button sends the same text.
  final bool retry;
  final bool enabled;

  /// Replaces the main button.
  final Widget? main;
  final Widget? more;

  /// Between the field's card and nothing: what explains the field.
  final Widget? above;

  @override
  State<PasteBlock> createState() => _PasteBlockState();
}

class _PasteBlockState extends State<PasteBlock> {
  late String _last = widget.controller.text;
  bool _pasting = false;

  /// How many characters of [now] are new, also when they replace others.
  static int _inserted(String old, String now) {
    final most = min(old.length, now.length);
    var head = 0;
    while (head < most && old[head] == now[head]) {
      head++;
    }
    var tail = 0;
    while (tail < most - head &&
        old[old.length - 1 - tail] == now[now.length - 1 - tail]) {
      tail++;
    }
    return now.length - head - tail;
  }

  void _changed(String value) {
    // More than one character at once was pasted, not typed.
    final pasted = _inserted(_last, value) > 1;
    _last = value;
    widget.onEdited();
    if (pasted) widget.onSubmit();
  }

  Future<void> _paste() async {
    if (_pasting) return;
    _pasting = true;
    final String text;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      text = data?.text?.trim() ?? '';
    } on PlatformException {
      // The system refused: the field can still be pasted into.
      return;
    } finally {
      _pasting = false;
    }
    if (!mounted || text.isEmpty) return;
    _last = widget.controller.text = text;
    widget.onEdited();
    widget.onSubmit();
  }

  Widget _main(BuildContext context) {
    final empty = widget.controller.text.trim().isEmpty;
    final paste = empty || widget.pasteAgain;
    if (widget.checking) {
      return FilledButton(
        onPressed: null,
        child: KBusyLabel(
          busy: true,
          label: BotStrings.of(context).checking,
          child: Text(widget.submitLabel),
        ),
      );
    }
    if (!widget.enabled) {
      return FilledButton(onPressed: null, child: Text(widget.submitLabel));
    }
    return FilledButton(
      onPressed: paste ? _paste : widget.onSubmit,
      child: paste
          ? Wrap(
              spacing: KSpace.x2,
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Icon(KIcons.paste, size: KIconSize.sm),
                Text(empty ? widget.pasteLabel : widget.pasteAgainLabel),
              ],
            )
          : Text(
              widget.retry ? BotStrings.of(context).retry : widget.submitLabel,
            ),
    );
  }

  @override
  Widget build(BuildContext context) => RevealOnKeyboard(
    builder: (fieldKey, buttonKey) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.x3,
      children: [
        ?widget.above,
        KeyedSubtree(
          key: fieldKey,
          child: ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) {
              final field = widget.field(_changed, (_) => widget.onSubmit());
              return widget.card
                  ? SetupCard(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(KSpace.x4),
                          child: field,
                        ),
                      ],
                    )
                  : field;
            },
          ),
        ),
        KeyedSubtree(
          key: buttonKey,
          child: ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) {
              final main = widget.main ?? _main(context);
              return widget.card
                  ? Foot(main: main, other: widget.more)
                  : ButtonGroup([main, ?widget.more]);
            },
          ),
        ),
      ],
    ),
  );
}

/// The token field and its button, and no screenshots while they show.
class CodeBlock extends StatelessWidget {
  const CodeBlock({
    super.key,
    required this.flow,
    this.more,
    this.above,
    this.card = false,
  });

  final bool card;

  final CodeFlow flow;
  final Widget? more;
  final Widget? above;

  @override
  Widget build(BuildContext context) {
    final s = BotStrings.of(context);
    final problem = flow.problem;
    final block = PasteBlock(
      controller: flow.text,
      above: above,
      field: (onChanged, onSubmitted) => KTextFieldRow(
        label: s.codeField,
        controller: flow.text,
        obscure: true,
        verbatim: true,
        visibilityLabels: (show: s.show, hide: s.hide),
        enabled: !flow.checking,
        helper: s.ownBot,
        error: switch (problem) {
          CodeProblem.wrong => s.wrongCode,
          CodeProblem.expired => s.expiredCode,
          _ => null,
        },
        onChanged: onChanged,
        onSubmitted: onSubmitted,
      ),
      onEdited: flow.edited,
      onSubmit: flow.submit,
      pasteLabel: s.pasteCode,
      pasteAgainLabel: s.pasteCodeAgain,
      submitLabel: s.connect,
      checking: flow.checking,
      pasteAgain:
          problem == CodeProblem.wrong ||
          problem == CodeProblem.expired ||
          problem == CodeProblem.otherBot,
      retry: problem == CodeProblem.offline || problem == CodeProblem.unknown,
      enabled: problem != CodeProblem.tooOld && !flow.waiting,
      more: more,
      card: card,
    );
    return SecureZone(
      owner: flow.app,
      secure: flow.app.secureScreen,
      child: block,
    );
  }
}

/// A code is only asked for where its session can be kept: with the keyring
/// shut, the strip says so and [child] is out of reach.
class KeyringGate extends StatelessWidget {
  const KeyringGate({
    super.key,
    required this.keyring,
    required this.onRetry,
    required this.child,
    this.message,
  });

  /// Null while asked.
  final bool? keyring;
  final VoidCallback onRetry;

  /// Instead of what is said of a bot.
  final String? message;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = BotStrings.of(context);
    final bad = keyring == false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (bad)
          ErrorBand(
            icon: KIcons.lockClosed,
            title: s.keyringTitle,
            message: message ?? s.keyringBody,
            actionLabel: s.retry,
            onAction: onRetry,
          ),
        IgnorePointer(
          ignoring: keyring != true,
          child: ExcludeFocus(
            excluding: keyring != true,
            child: Opacity(opacity: bad ? 0.38 : 1, child: child),
          ),
        ),
      ],
    );
  }
}

/// The strip above the token field, when there is one.
Widget? codeBand(
  BuildContext context,
  CodeFlow flow, {
  ({String name, String handle})? expected,
}) {
  final s = BotStrings.of(context);
  return switch (flow.problem) {
    CodeProblem.flood => ErrorBand(
      icon: KIcons.duration,
      title: s.floodSignInTitle,
      message: s.floodSignIn,
      actionLabel: flow.retryAt == null ? null : s.retry,
      onAction: flow.retryAt == null ? null : flow.submit,
      retryAt: flow.retryAt,
      now: flow.now,
    ),
    CodeProblem.offline => ErrorBand(
      icon: KIcons.serverUnreachable,
      title: s.offlineTitle,
      message: s.offlineBody,
    ),
    CodeProblem.tooOld => ErrorBand(
      icon: KIcons.rescan,
      title: s.oldTitle,
      message: s.oldBody,
    ),
    CodeProblem.unknown => ErrorBand(
      title: s.unknownTitle,
      message: s.unknownBody,
    ),
    CodeProblem.otherBot => ErrorBand(
      icon: KIcons.bot,
      title: s.otherBotTitle,
      message: s.otherBot(expected?.name ?? '', expected?.handle ?? ''),
    ),
    CodeProblem.keyring => ErrorBand(
      icon: KIcons.lockClosed,
      title: s.keyringTitle,
      message: s.keyringBody,
    ),
    _ => null,
  };
}
