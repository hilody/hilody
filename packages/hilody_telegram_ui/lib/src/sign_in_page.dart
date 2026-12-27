import 'dart:async';

import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'account_app.dart';
import 'account_strings.dart';
import 'code_boxes.dart';
import 'flows.dart';
import 'parts.dart';
import 'sign_in_qr.dart';

final _telegramUrl = Uri.https('t.me', '/');

/// Signing in to an account, or in again, every step on one page: the number,
/// the QR code, the code, the two-step password.
class TelegramSignInPage extends StatefulWidget {
  const TelegramSignInPage({
    super.key,
    required this.flow,
    required this.onDone,
  });

  final AccountFlow flow;

  /// Closes the page on the account.
  final void Function(SavedTelegramAccount account) onDone;

  @override
  State<TelegramSignInPage> createState() => _TelegramSignInPageState();
}

class _TelegramSignInPageState extends State<TelegramSignInPage> {
  bool _started = false;

  @override
  void initState() {
    super.initState();
    widget.flow.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    // Not during this build: an older page may still listen.
    unawaited(
      Future.microtask(() {
        if (mounted) widget.flow.start(this, desktop: desktop);
      }),
    );
  }

  void _changed() {
    final saved = widget.flow.saved;
    if (saved == null) return;
    widget.flow.removeListener(_changed);
    widget.onDone(saved);
  }

  @override
  void dispose() {
    widget.flow.removeListener(_changed);
    widget.flow.leave(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.flow,
    builder: (context, _) {
      final s = TelegramStrings.of(context);
      final flow = widget.flow;
      final again = flow.again;
      return BotPage(
        title: again == null ? s.addAccount : s.signInAgain,
        subtitle: again == null ? s.telegram : '${s.telegram} · ${again.name}',
        canPop: flow.canPop,
        onBlockedPop: flow.back,
        children: switch (flow.step) {
          AccountStep.pay => [_stop(s, s.payTitle, s.payBody)],
          AccountStep.email => [_stop(s, s.emailTitle, s.emailBody)],
          final step => _form(context, s, step),
        },
      );
    },
  );

  /// What only the Telegram app can do.
  Widget _stop(TelegramStrings s, String title, String message) => KEmpty(
    icon: KIcons.info,
    title: title,
    message: message,
    announce: true,
    actions: [
      FilledButton.tonal(
        onPressed: () => widget.flow.openLink(_telegramUrl),
        child: Text(s.openTelegram),
      ),
      TextButton(onPressed: widget.flow.useQr, child: Text(s.useQr)),
    ],
  );

  List<Widget> _form(
    BuildContext context,
    TelegramStrings s,
    AccountStep step,
  ) {
    final flow = widget.flow;
    final first = step == AccountStep.phone || step == AccountStep.qr;
    // A shut keyring is the one thing to say.
    final band = flow.keyring == false ? null : _band(s);
    final form = switch (step) {
      AccountStep.qr => _qr(context, s),
      AccountStep.code => _code(context, s),
      AccountStep.password => _password(context, s),
      _ => _phone(context, s),
    };
    return [
      if (flow.again != null) ...[
        KInlineNotice(
          icon: KIcons.info,
          title: s.oldSessionTitle,
          message: s.oldSessionBody,
        ),
        const KGap(KSpace.x3),
      ],
      if (first) ...[
        Text(s.about, style: Theme.of(context).textTheme.bodyMedium),
        const KGap(KSpace.x3),
      ],
      ?band,
      KeyringGate(
        keyring: flow.keyring,
        onRetry: flow.checkKeyring,
        message: s.keyringBody,
        child: IgnorePointer(
          ignoring: flow.stuck,
          child: ExcludeFocus(
            excluding: flow.stuck,
            child: Opacity(
              opacity: flow.stuck ? 0.38 : 1,
              // The number is no secret; a code, a password and a QR are.
              child: step == AccountStep.phone
                  ? form
                  : SecureZone(
                      owner: flow.app,
                      secure: flow.app.secureScreen,
                      child: form,
                    ),
            ),
          ),
        ),
      ),
      if (first) SourceFoot(openLink: flow.openLink, note: s.sessionKept),
    ];
  }

  /// The strip above the form; which step can meet which is in the flow.
  Widget? _band(TelegramStrings s) {
    final flow = widget.flow;
    ErrorBand strip(
      IconData icon,
      String title,
      String message, {
      String? action,
      VoidCallback? onAction,
    }) => ErrorBand(
      icon: icon,
      title: title,
      message: message,
      actionLabel: action,
      onAction: onAction,
    );
    final inAttempt =
        flow.step == AccountStep.code || flow.step == AccountStep.password;
    return switch (flow.problem) {
      AccountProblem.flood => ErrorBand(
        icon: KIcons.duration,
        title: s.floodSignInTitle,
        message: s.floodSignIn,
        actionLabel: flow.retryAt == null ? null : s.retry,
        onAction: flow.retryAt == null ? null : flow.retry,
        retryAt: flow.retryAt,
        now: flow.now,
      ),
      AccountProblem.offline => strip(
        KIcons.serverUnreachable,
        s.offlineTitle,
        s.offlineBody,
      ),
      AccountProblem.tooOld => strip(KIcons.rescan, s.oldTitle, s.oldBody),
      AccountProblem.frozen => strip(
        KIcons.warning,
        s.frozenTitle,
        s.frozenBody,
        action: s.openTelegram,
        onAction: () => flow.openLink(_telegramUrl),
      ),
      AccountProblem.otherAccount => strip(
        KIcons.warning,
        s.otherAccountTitle,
        flow.sessionRemains
            ? s.notKeptBody
            : s.otherAccountBody(flow.again?.name ?? ''),
        action: inAttempt ? s.changeNumber : null,
        onAction: inAttempt ? flow.usePhone : null,
      ),
      // At the number it stands under the field.
      AccountProblem.noAccount when inAttempt => strip(
        KIcons.warning,
        s.noAccountTitle,
        s.noAccountBody,
        action: s.changeNumber,
        onAction: flow.usePhone,
      ),
      AccountProblem.tooManyPasswords => strip(
        KIcons.lockClosed,
        s.tooManyTitle,
        s.tooManyBody,
      ),
      AccountProblem.keyring => strip(
        KIcons.lockClosed,
        s.keyringTitle,
        '${s.keyringBody} '
        '${flow.sessionRemains ? s.notKeptBody : s.newCodeNeeded}',
      ),
      AccountProblem.notSaved => strip(
        KIcons.warning,
        s.notSavedTitle,
        flow.sessionRemains ? s.notKeptBody : s.notSavedBody,
      ),
      AccountProblem.sessionLeft => strip(
        KIcons.warning,
        s.notSavedTitle,
        s.notKeptBody,
      ),
      AccountProblem.unknown => strip(
        KIcons.warning,
        s.unknownTitle,
        switch (flow.step) {
          AccountStep.qr => s.unknownThen(s.orPhone),
          AccountStep.password => s.unknownBody,
          _ => s.unknownThen(s.orQr),
        },
      ),
      _ => null,
    };
  }

  /// The card of a step and its buttons, kept above the keyboard.
  Widget _step({required List<Widget> card, required Widget foot}) =>
      RevealOnKeyboard(
        watch: widget.flow.problem,
        builder: (fieldKey, buttonKey) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.x3,
          children: [
            SetupCard(
              key: fieldKey,
              children: [
                Padding(
                  padding: const EdgeInsets.all(KSpace.x4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: KSpace.x3,
                    children: card,
                  ),
                ),
              ],
            ),
            KeyedSubtree(key: buttonKey, child: foot),
          ],
        ),
      );

  Widget _main(String label, VoidCallback? onPressed, {String? busyLabel}) {
    final busy = widget.flow.busy;
    return FilledButton(
      onPressed: busy ? null : onPressed,
      child: KBusyLabel(
        busy: busy,
        label: busyLabel ?? TelegramStrings.of(context).checking,
        child: Text(label),
      ),
    );
  }

  Widget _phone(BuildContext context, TelegramStrings s) {
    final flow = widget.flow;
    final problem = flow.problem;
    final can =
        flow.phone.text.trim().isNotEmpty &&
        !flow.waiting &&
        problem != AccountProblem.phoneBanned;
    return _step(
      card: [
        KTextFieldRow(
          label: s.phoneField,
          controller: flow.phone,
          latin: KLatinInput.phone,
          helper: s.phoneHelp,
          error: switch (problem) {
            AccountProblem.phoneInvalid => s.phoneInvalid,
            AccountProblem.phoneBanned => s.phoneBanned,
            AccountProblem.noAccount =>
              '${s.noAccountTitle}. ${s.noAccountBody}',
            _ => null,
          },
          enabled: !flow.busy,
          onChanged: (_) => flow.edited(),
          onSubmitted: (_) => flow.sendCode(),
        ),
      ],
      foot: Foot(
        main: _main(
          s.sendCode,
          can ? flow.sendCode : null,
          busyLabel: s.sending,
        ),
        other: TextButton.icon(
          onPressed: flow.busy ? null : flow.useQr,
          icon: const Icon(KIcons.qrCode, size: KIconSize.sm),
          label: Text(s.useQr),
        ),
      ),
    );
  }

  Widget _code(BuildContext context, TelegramStrings s) {
    final flow = widget.flow;
    final sent = flow.sent;
    if (sent == null) return const SizedBox();
    final theme = Theme.of(context);
    final problem = flow.problem;
    final length = sent.kind == CodeKind.digits ? sent.length : null;
    final expired = problem == AccountProblem.codeExpired;
    final error = switch (problem) {
      AccountProblem.codeWrong => s.wrongLoginCode,
      AccountProblem.codeExpired =>
        sent.canResend ? s.expiredResend : s.expiredStartOver,
      _ => null,
    };
    final text = flow.code.text.trim();
    final can =
        !flow.waiting &&
        !flow.stuck &&
        (length == null ? text.isNotEmpty : text.length == length);
    final left = flow.resendAt?.difference(flow.now());

    void changed(String value) {
      flow.edited();
      // The last digit sends.
      if (length != null && value.length == length) {
        unawaited(flow.submitCode());
      }
    }

    final fragment = sent.via == CodeVia.fragment
        ? Uri.tryParse(sent.target ?? '')
        : null;
    return _step(
      card: [
        _sentLine(context, s, sent),
        if (fragment != null && fragment.isScheme('https'))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutButton(
              label: s.openFragment,
              kind: OutButtonKind.tonal,
              onPressed: () => flow.openLink(fragment),
            ),
          ),
        if (length != null) ...[
          CodeBoxes(
            controller: flow.code,
            length: length,
            label: s.digitsField(length),
            enabled: !flow.busy && !flow.stuck,
            bad: error != null,
            onChanged: changed,
            onSubmitted: flow.submitCode,
          ),
          if (error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
        ] else
          KTextFieldRow(
            label: switch (sent.kind) {
              CodeKind.word => s.wordField,
              CodeKind.phrase => s.phraseField,
              _ => s.plainCodeField,
            },
            controller: flow.code,
            verbatim: true,
            helper: s.anyCase,
            error: error,
            enabled: !flow.busy && !flow.stuck,
            onChanged: changed,
            onSubmitted: (_) => flow.submitCode(),
          ),
        // A code sent to the Telegram app is on a signed-in device already.
        if (sent.via != CodeVia.app)
          Text(s.noCodeHint, style: theme.textTheme.bodySmall),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: KSpace.x2,
          children: [
            TextButton(
              onPressed: flow.busy ? null : flow.usePhone,
              child: Text(s.changeNumber),
            ),
            if (sent.canResend)
              TextButton(
                onPressed:
                    flow.busy ||
                        flow.stuck ||
                        flow.waiting ||
                        (left != null && !expired)
                    ? null
                    : flow.resendCode,
                child: Text(
                  left == null || left.isNegative
                      ? s.resend
                      : s.resendIn(waitText(left)),
                ),
              ),
            TextButton(
              onPressed: flow.busy ? null : flow.useQr,
              child: Text(s.useQr),
            ),
          ],
        ),
      ],
      foot: Foot(main: _main(s.confirm, can ? flow.submitCode : null)),
    );
  }

  /// Where the code went.
  Widget _sentLine(BuildContext context, TelegramStrings s, SignInCode sent) {
    final style = Theme.of(context).textTheme.bodyLarge;
    // A masked address has stars in it, so it is not read as marks.
    Widget bold((String, String) around, String value) => Text.rich(
      TextSpan(
        children: [
          TextSpan(text: around.$1),
          TextSpan(
            text: value,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          TextSpan(text: around.$2),
        ],
      ),
      style: style,
    );
    final number = widget.flow.phone.text.trim();
    return switch ((sent.via, sent.kind)) {
      (CodeVia.app, _) => Text(s.inApp, style: style),
      (CodeVia.sms, CodeKind.word) => Text(s.smsWord, style: style),
      (CodeVia.sms, CodeKind.phrase) => Text(s.smsPhrase, style: style),
      (CodeVia.sms, CodeKind.digits) => bold(s.smsTo, number),
      (CodeVia.call, _) => bold(s.callTo, number),
      (CodeVia.email, _) => bold(s.emailTo, sent.target ?? ''),
      (CodeVia.fragment, _) => Text(s.onFragment, style: style),
      _ => Text(s.codeSent, style: style),
    };
  }

  Widget _password(BuildContext context, TelegramStrings s) {
    final flow = widget.flow;
    final problem = flow.problem;
    final closed =
        flow.waiting ||
        flow.stuck ||
        problem == AccountProblem.tooManyPasswords;
    return _step(
      card: [
        // Above the field, so that an error under it does not hide it.
        if (flow.hint case final hint? when hint.isNotEmpty)
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: s.passwordHint),
                TextSpan(
                  text: hint,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        KTextFieldRow(
          label: s.passwordField,
          controller: flow.password,
          obscure: true,
          verbatim: true,
          visibilityLabels: (show: s.show, hide: s.hide),
          helper: s.passwordHelp,
          error: switch (problem) {
            AccountProblem.passwordWrong => s.wrongPassword,
            AccountProblem.passwordAgain => s.passwordAgain,
            _ => null,
          },
          enabled: !flow.busy && !closed,
          onChanged: (_) => flow.edited(),
          onSubmitted: (_) => flow.submitPassword(),
        ),
      ],
      foot: Foot(
        main: _main(
          s.signIn,
          closed || flow.password.text.isEmpty ? null : flow.submitPassword,
        ),
        other: TextButton(
          onPressed: flow.busy ? null : () => _forgot(context, s),
          child: Text(s.forgot),
        ),
      ),
    );
  }

  Future<void> _forgot(BuildContext context, TelegramStrings s) async {
    final open = await confirmAction(
      context,
      title: s.forgotTitle,
      message: s.forgotBody,
      confirmLabel: s.openTelegram,
      cancelLabel: s.close,
    );
    if (open) await widget.flow.openLink(_telegramUrl);
  }

  Widget _qr(BuildContext context, TelegramStrings s) {
    final flow = widget.flow;
    final theme = Theme.of(context);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final limited = switch (flow.problem) {
      AccountProblem.flood ||
      AccountProblem.tooOld ||
      AccountProblem.frozen => true,
      _ => false,
    };
    final link = flow.link;
    final loading = flow.scanning || flow.keyring == null;
    final failed = !flow.saving && !loading && !limited && flow.keyring == true;
    final seconds = flow.linkSeconds;
    // The box is white in every theme, and the ring turns over the old code.
    const spinner = KSpinner(size: KIconSize.lg, color: Colors.black54);
    final (status, over) = flow.saving
        ? (s.qrScanned, const Icon(KIcons.check))
        : link != null
        ? switch (seconds) {
            null => (s.qrRenews, null),
            0 => (s.qrChanging, spinner),
            _ => (s.qrRenewsIn(seconds), null),
          }
        : loading && !limited
        ? (s.qrLoading, spinner)
        : (failed ? s.qrFailed : s.qrNone, const Icon(KIcons.qrCode));
    final code = Column(
      spacing: KSpace.x3,
      children: [
        SignInQrBox(link: link, label: s.qrLabel, over: over),
        Semantics(
          container: true,
          liveRegion: true,
          // A screen reader hears a change of state, not every second.
          label: link != null && seconds != 0 ? s.qrRenews : status,
          excludeSemantics: true,
          child: Text(
            status,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: failed ? theme.colorScheme.error : null,
            ),
          ),
        ),
        if (failed)
          FilledButton.tonal(onPressed: flow.retry, child: Text(s.retry)),
      ],
    );
    final other = TextButton.icon(
      onPressed: flow.saving ? null : flow.usePhone,
      icon: const Icon(KIcons.phone, size: KIconSize.sm),
      label: Text(s.usePhone),
    );
    // Nothing to scan: no steps on how to.
    final steps = flow.scanning || flow.saving
        ? NumberedSteps(s.qrSteps)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.x3,
      children: [
        SetupCard(
          children: [
            Padding(
              padding: const EdgeInsets.all(KSpace.x4),
              child: desktop
                  ? Row(
                      spacing: KSpace.x6,
                      children: [
                        SizedBox(width: 224, child: code),
                        if (steps != null) Expanded(child: steps),
                      ],
                    )
                  // The other way sits above the steps, seen without scrolling.
                  : Column(spacing: KSpace.x3, children: [code, other, ?steps]),
            ),
          ],
        ),
        if (desktop) Foot(main: other),
      ],
    );
  }
}
