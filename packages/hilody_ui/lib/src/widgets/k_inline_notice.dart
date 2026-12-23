import 'package:material_ui/material_ui.dart';

import '../icons/k_icons.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import 'k_icon_button.dart';
import 'k_inline_notice_action.dart';
import 'k_inline_notice_layout.dart';
import 'k_inline_notice_retry.dart';

/// Colour intent of a [KInlineNotice]. [normal] and [error] only change the
/// icon colour; [errorFilled], [primaryFilled] and [secondaryFilled] tint the
/// whole strip (`errorContainer` / `primaryContainer` / `secondaryContainer`) for a page-level banner.
/// [warning] is a tertiary strip that blocks something (an alert for screen
/// readers); [quiet] has no background and is a gentle note that blocks
/// nothing. Both use the compact 13 / 18 text and always put their buttons
/// under the text.
enum KInlineNoticeTone {
  normal,
  error,
  errorFilled,
  primaryFilled,
  secondaryFilled,
  warning,
  quiet,
}

/// A round icon button at the end of a [KInlineNotice] line (copy, for
/// example). [label] is its tooltip and screen-reader name.
class KInlineNoticeIconAction {
  const KInlineNoticeIconAction({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
}

/// Strip inside a page: icon, optional bold title, message that wraps, up to
/// two text actions and an optional × ([onDismiss]).
///
/// With one action and no ×, the strip of a plain tone keeps its action at the
/// end of the first line only when the message on one line plus the action fit
/// there; otherwise (message would wrap, a title, 150 % text or more) the
/// action sits on its own row under the text, at the end edge. With a second action,
/// a × or a [KInlineNoticeTone.warning] / [KInlineNoticeTone.quiet] tone, the
/// buttons sit in a row under the text (the first is the main one, they wrap
/// when narrow) and the × is at the top right. The caller removes the strip
/// when the state it describes changes, and animates that itself.
class KInlineNotice extends StatelessWidget {
  const KInlineNotice({
    super.key,
    required this.icon,
    required this.message,
    this.title,
    this.messageSemanticsLabel,
    this.emphasis,
    this.tone = KInlineNoticeTone.normal,
    this.actionLabel,
    this.onAction,
    this.actionSemanticsLabel,
    this.actionBusy = false,
    this.actionBusyLabel,
    this.prominentAction = false,
    this.secondaryActionLabel,
    this.onSecondaryAction,
    this.onDismiss,
    this.dismissLabel,
    this.iconAction,
    this.retryAt,
    this.retryLabelOf,
    this.readyAnnouncement,
    this.retryNow = DateTime.now,
  }) : assert(
         (actionLabel == null) == (onAction == null),
         'actionLabel and onAction are set together',
       ),
       assert(
         (secondaryActionLabel == null) == (onSecondaryAction == null),
         'secondaryActionLabel and onSecondaryAction are set together',
       ),
       assert(
         secondaryActionLabel == null || actionLabel != null,
         'a second action needs a first one',
       ),
       assert(
         (onDismiss == null) == (dismissLabel == null),
         'onDismiss needs dismissLabel (tooltip and screen-reader label)',
       ),
       assert(
         iconAction == null || actionLabel == null,
         'iconAction and the text action exclude each other',
       ),
       assert(
         retryAt == null ||
             (actionLabel != null &&
                 retryLabelOf != null &&
                 readyAnnouncement != null),
         'retryAt needs a text action, retryLabelOf and readyAnnouncement',
       );

  final IconData icon;
  final String message;
  final String? title;

  /// Said instead of [message], for a message that changes on its own (a
  /// countdown) and must not be read again at each change.
  final String? messageSemanticsLabel;

  /// A name inside [message] to show in bold (every whole-word occurrence: not
  /// inside a longer word). Ignored when null, empty or not found; the
  /// message is then plain.
  final String? emphasis;
  final KInlineNoticeTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Longer label for screen readers; defaults to [actionLabel].
  final String? actionSemanticsLabel;

  /// The action is running: its label becomes a small spinner and it cannot
  /// be pressed again. [actionBusyLabel] is what a screen reader says then.
  final bool actionBusy;
  final String? actionBusyLabel;

  /// The action is the main thing to do here: a filled button instead of a
  /// text button. Ignored by the error tones, whose action is always the
  /// tonal `KErrorAction`.
  final bool prominentAction;

  /// Second, always plain, action next to the first (under the text).
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;

  /// Shows a × at the top right; the caller removes the strip.
  final VoidCallback? onDismiss;

  /// Tooltip and screen-reader label of the ×; required with [onDismiss].
  final String? dismissLabel;

  /// Icon button at the end of the text row; excludes the text action.
  final KInlineNoticeIconAction? iconAction;

  /// Absolute time until which the text action is disabled and labelled by
  /// [retryLabelOf] (time left); the caller decides it, the widget never
  /// derives it. [readyAnnouncement] is said once when it passes.
  final DateTime? retryAt;
  final String Function(Duration left)? retryLabelOf;
  final String? readyAnnouncement;

  /// The clock of [retryAt]; tests pass a fake one.
  final DateTime Function() retryNow;

  /// From this text scale the action always moves under the text; below it the
  /// row measures whether message and action fit one line.
  static const double _stackScale = 1.5;

  bool get _compact =>
      tone == KInlineNoticeTone.warning || tone == KInlineNoticeTone.quiet;

  bool get _filled =>
      tone == KInlineNoticeTone.errorFilled ||
      tone == KInlineNoticeTone.primaryFilled ||
      tone == KInlineNoticeTone.secondaryFilled ||
      tone == KInlineNoticeTone.warning;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = Theme.of(context).textTheme;
    final textTheme = switch (tone) {
      KInlineNoticeTone.warning || KInlineNoticeTone.quiet => base.bodySmall,
      _ => base.bodyMedium,
    };
    final hasAction = actionLabel != null;
    final underText =
        _compact || secondaryActionLabel != null || onDismiss != null;
    final stacked =
        hasAction &&
        !underText &&
        (title != null ||
            // A countdown label changes width every second ("Thử lại sau 30
            // giây" -> "Thử lại"): measuring could flip the row from stacked
            // to inline mid-count, so it is always stacked.
            retryAt != null ||
            MediaQuery.textScalerOf(context).scale(14) / 14 >= _stackScale);

    final filled = _filled;
    final isError =
        tone == KInlineNoticeTone.error ||
        tone == KInlineNoticeTone.errorFilled;
    final background = switch (tone) {
      KInlineNoticeTone.errorFilled => scheme.errorContainer,
      KInlineNoticeTone.primaryFilled => scheme.primaryContainer,
      KInlineNoticeTone.secondaryFilled => scheme.secondaryContainer,
      KInlineNoticeTone.warning => scheme.tertiaryContainer,
      KInlineNoticeTone.quiet => null,
      _ => scheme.surfaceContainerHigh,
    };
    final foreground = switch (tone) {
      KInlineNoticeTone.errorFilled => scheme.onErrorContainer,
      KInlineNoticeTone.primaryFilled => scheme.onPrimaryContainer,
      KInlineNoticeTone.secondaryFilled => scheme.onSecondaryContainer,
      KInlineNoticeTone.warning => scheme.onTertiaryContainer,
      KInlineNoticeTone.quiet => scheme.onSurfaceVariant,
      _ => scheme.onSurface,
    };
    final iconColor = filled || tone == KInlineNoticeTone.quiet
        ? foreground
        : tone == KInlineNoticeTone.error
        ? scheme.error
        : scheme.primary;
    final iconSize = _compact
        ? (tone == KInlineNoticeTone.quiet ? KIconSize.xs : 18.0)
        : KIconSize.md;

    final iconWidget = Padding(
      padding: EdgeInsets.only(top: _compact ? KSpace.x1 : KSpace.x2),
      child: Icon(icon, size: iconSize, color: iconColor),
    );
    final text = Padding(
      padding: EdgeInsets.symmetric(vertical: _compact ? 0 : KSpace.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Text(
              title!,
              style: textTheme?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (message.isNotEmpty)
            Text.rich(
              _messageSpan(message, emphasis),
              semanticsLabel: messageSemanticsLabel,
              style: textTheme?.copyWith(color: foreground),
            ),
        ],
      ),
    );
    final retry = retryAt;
    final action = hasAction && retry != null
        ? KInlineNoticeRetryAction(
            label: actionLabel!,
            onTap: onAction,
            retryAt: retry,
            retryLabelOf: retryLabelOf!,
            readyAnnouncement: readyAnnouncement!,
            now: retryNow,
            foreground: foreground,
            filled: filled,
            prominent: prominentAction,
            busy: actionBusy,
            busyLabel: actionBusyLabel,
            semanticsLabel: actionSemanticsLabel,
            error: isError,
          )
        : hasAction
        ? KInlineNoticeAction(
            label: actionLabel!,
            onTap: onAction,
            foreground: foreground,
            filled: filled,
            primary: true,
            prominent: prominentAction,
            busy: actionBusy,
            busyLabel: actionBusyLabel,
            semanticsLabel: actionSemanticsLabel,
            error: isError,
          )
        : null;
    final second = secondaryActionLabel == null
        ? null
        : KInlineNoticeAction(
            label: secondaryActionLabel!,
            onTap: onSecondaryAction,
            foreground: foreground,
            filled: filled,
            primary: false,
          );
    final dismiss = onDismiss == null
        ? null
        : KIconButton(
            icon: KIcons.close,
            size: KIconSize.xs,
            tooltip: dismissLabel!,
            color: foreground,
            padding: const EdgeInsets.all(KSpace.x2),
            onPressed: onDismiss,
          );
    final trailing = iconAction == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: KSpace.x1),
            child: KIconButton(
              icon: iconAction!.icon,
              size: KIconSize.sm,
              tooltip: iconAction!.label,
              color: foreground,
              padding: const EdgeInsets.all(KSpace.x2),
              onPressed: iconAction!.onPressed,
            ),
          );
    final content = KInlineNoticeLayout(
      icon: iconWidget,
      text: text,
      action: action,
      second: second,
      dismiss: dismiss,
      trailing: trailing,
      underText: underText,
      stacked: stacked,
      compact: _compact,
    );

    final EdgeInsetsGeometry padding = _compact
        ? (tone == KInlineNoticeTone.quiet
              ? const EdgeInsets.symmetric(
                  horizontal: KSpace.x2,
                  vertical: KSpace.x1,
                )
              : const EdgeInsets.all(KSpace.x3))
        : EdgeInsetsDirectional.fromSTEB(
            KSpace.x4,
            KSpace.x1,
            hasAction || onDismiss != null || iconAction != null
                ? KSpace.x2
                : KSpace.x4,
            KSpace.x1,
          );
    return Semantics(
      container: true,
      // A quiet note is read in order but never interrupts.
      liveRegion: tone != KInlineNoticeTone.quiet,
      child: DecoratedBox(
        decoration: BoxDecoration(color: background, borderRadius: KRadius.md),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: _compact ? 0 : KSpace.x9 + KSpace.x1,
          ),
          child: Padding(padding: padding, child: content),
        ),
      ),
    );
  }
}

final RegExp _wordChar = RegExp(r'[\p{L}\p{N}_]', unicode: true);

/// Whether [emphasis] at [at] in [text] is a whole word: not preceded or
/// followed by a letter or digit (so "Neo" is not found inside "Neon").
bool _wholeWord(String text, int at, String emphasis) {
  final end = at + emphasis.length;
  final before = at == 0 ? null : text.substring(at - 1, at);
  final after = end >= text.length ? null : text.substring(end, end + 1);
  return (before == null || !_wordChar.hasMatch(before)) &&
      (after == null || !_wordChar.hasMatch(after));
}

/// [message] as a span; each whole-word occurrence of [emphasis] is bold.
TextSpan _messageSpan(String message, String? emphasis) {
  if (emphasis == null || emphasis.isEmpty) return TextSpan(text: message);
  final children = <TextSpan>[];
  var from = 0;
  var search = 0;
  while (true) {
    final at = message.indexOf(emphasis, search);
    if (at < 0) break;
    if (!_wholeWord(message, at, emphasis)) {
      search = at + 1;
      continue;
    }
    if (at > from) children.add(TextSpan(text: message.substring(from, at)));
    children.add(
      TextSpan(
        text: emphasis,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
    from = at + emphasis.length;
    search = from;
  }
  if (children.isEmpty) return TextSpan(text: message);
  if (from < message.length) {
    children.add(TextSpan(text: message.substring(from)));
  }
  return TextSpan(children: children);
}
