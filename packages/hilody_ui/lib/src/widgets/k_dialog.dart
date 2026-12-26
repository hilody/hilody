import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../icons/k_icons.dart';
import '../tokens/k_layout.dart';
import '../tokens/k_modal.dart';
import '../tokens/k_space.dart';
import 'k_busy_label.dart';
import 'k_busy_modal_scope.dart';
import 'k_destructive_button.dart';
import 'k_dialog_stack.dart';
import 'k_icon_button.dart';
import 'k_modal_esc_scope.dart';
import 'k_modal_surface.dart';
import 'k_row_edges.dart';

/// Centred dialog using the theme's soft shape with a fixed card width of
/// [maxWidth] ([KLayout.dialog]; [KLayout.dialogWide] for the wide ones),
/// clamped to the window minus the dialog's inset padding on narrow screens.
/// A `Dialog` returned by [builder] with its own `constraints` ignores
/// [maxWidth]. Esc closes and is consumed here; [returnFocus] gets focus after
/// the route closes.
Future<T?> showKDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double maxWidth = KLayout.dialog,
  FocusNode? returnFocus,
  ValueListenable<bool>? busy,
}) {
  return kShowDialogRoute<T>(
    context,
    returnFocus: returnFocus,
    busy: busy,
    builder: (context) {
      final dialogTheme = DialogTheme.of(context);
      final recedeT = KDialogRecedeScope.progressOf(context);
      final contentOpacity = KDialogRecedeScope.contentOpacityOf(context);
      final baseBg =
          dialogTheme.backgroundColor ??
          Theme.of(context).colorScheme.surfaceContainerHigh;
      final bg = recedeT <= 0
          ? dialogTheme.backgroundColor
          : Color.lerp(
              baseBg,
              KModal.dialogRecedeSurface(Theme.of(context).colorScheme),
              recedeT,
            );
      final dimColor = (bg ?? baseBg).withValues(
        alpha: recedeT <= 0 ? 0.0 : (1.0 - contentOpacity),
      );
      // Tight width inside Dialog's inset padding keeps AlertDialog from
      // shrinking to its IntrinsicWidth; Dialog clamps it on narrow screens.
      // Keep ColorFiltered in the tree unconditionally (alpha 0 at rest) so
      // opening/closing a stacked child dialog never remounts the parent's
      // stateful subtree.
      return KRowEdgesScope(
        edges: KRowEdges.inset,
        child: ColorFiltered(
          colorFilter: ColorFilter.mode(dimColor, BlendMode.srcATop),
          child: DialogTheme(
            data: dialogTheme.copyWith(
              backgroundColor: bg,
              constraints: BoxConstraints.tightFor(width: maxWidth),
            ),
            child: Builder(builder: builder),
          ),
        ),
      );
    },
  );
}

/// Asks for confirmation. True only when the user confirms; Cancel, Back and
/// a tap on the scrim all give false.
///
/// [message] is the plain body; [details] is rich content under it (a gap of
/// [KSpace.x3] between them). [cancelLabel] defaults to the platform's
/// Cancel. [destructive] makes the confirm a [KDestructiveButton]. The body
/// scrolls instead of overflowing at a large text scale.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  String? message,
  Widget? details,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
  FocusNode? returnFocus,
}) async {
  return await chooseAction(
        context,
        title: title,
        message: message,
        details: details,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        destructive: destructive,
        returnFocus: returnFocus,
      ) ??
      false;
}

/// Like [confirmAction], but Back and scrim dismissal return null so that
/// both buttons can represent explicit choices.
Future<bool?> chooseAction(
  BuildContext context, {
  required String title,
  String? message,
  Widget? details,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
  FocusNode? returnFocus,
}) {
  return showKDialog<bool>(
    context,
    returnFocus: returnFocus,
    builder: (context) {
      void confirm() => Navigator.of(context).pop(true);
      return AlertDialog(
        scrollable: true,
        title: Text(title),
        content: _question(message, details),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              cancelLabel ??
                  MaterialLocalizations.of(context).cancelButtonLabel,
            ),
          ),
          if (destructive)
            KDestructiveButton(onPressed: confirm, child: Text(confirmLabel))
          else
            FilledButton(onPressed: confirm, child: Text(confirmLabel)),
        ],
      );
    },
  );
}

Widget? _question(String? message, Widget? details) =>
    message == null && details == null
    ? null
    : Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: KSpace.x3,
        children: [if (message != null) KHeartText(message), ?details],
      );

/// Says something and closes: one button, nothing to decide.
Future<void> showNotice(
  BuildContext context, {
  required String title,
  String? message,
  Widget? details,
  FocusNode? returnFocus,
}) {
  return showKDialog<void>(
    context,
    returnFocus: returnFocus,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: _question(message, details),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    ),
  );
}

/// Text that draws each ♥ in it as the filled heart in the primary colour,
/// the same heart and colour as the favourite toggle on a song.
class KHeartText extends StatelessWidget {
  const KHeartText(this.text, {super.key});

  final String text;

  static const heart = '♥';

  @override
  Widget build(BuildContext context) {
    if (!text.contains(heart)) return Text(text);
    final style = DefaultTextStyle.of(context).style;
    final icon = Icon(
      KIcons.heartFilled,
      size: style.fontSize ?? 14,
      color: Theme.of(context).colorScheme.primary,
    );
    final parts = text.split(heart);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(
          children: [
            for (var i = 0; i < parts.length; i++) ...[
              if (i > 0)
                WidgetSpan(alignment: PlaceholderAlignment.middle, child: icon),
              TextSpan(text: parts[i]),
            ],
          ],
        ),
      ),
    );
  }
}

/// A page over the whole app, on the root navigator. Esc closes it like Back.
/// The page draws its own ground and safe area.
Future<T?> showKFullPage<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool fullscreenDialog = false,
}) => Navigator.of(context, rootNavigator: true).push<T>(
  MaterialPageRoute<T>(
    fullscreenDialog: fullscreenDialog,
    builder: (_) => KModalEscScope(child: Builder(builder: builder)),
  ),
);

/// Full-screen dialog on the root navigator, for forms on the mobile shell.
/// App bar: [closeTooltip] close button, [title], then the [actionLabel]
/// text button. The [body] scrolls and resizes with the keyboard, so the
/// action stays visible. Esc closes it like the close button.
///
/// The action is enabled by [actionEnabledListenable] when given (it is
/// listened to, so a form can enable it as it becomes valid), else by
/// [actionEnabled]. Pressing it runs [onAction]; meanwhile the action shows a
/// spinner in place of its label at the same size (the label stays in semantics),
/// the action is disabled and the close button and Back are blocked. If
/// [onAction] throws, the dialog stays open, the busy state clears and the
/// error goes to [FlutterError.reportError]: the caller shows its own message.
///
/// The dialog never pops itself on success: the caller pops it from inside
/// [onAction] (`Navigator.pop(context, result)`), and that result is what
/// this future completes with. The close button and Back complete it with
/// null.
Future<T?> showKFullScreenDialog<T>(
  BuildContext context, {
  required String title,
  required String closeTooltip,
  required String actionLabel,
  required Future<void> Function() onAction,
  bool actionEnabled = true,
  ValueListenable<bool>? actionEnabledListenable,
  required WidgetBuilder body,
}) {
  return showKFullPage<T>(
    context,
    fullscreenDialog: true,
    builder: (_) => _FullScreenDialog(
      title: title,
      closeTooltip: closeTooltip,
      actionLabel: actionLabel,
      onAction: onAction,
      actionEnabled: actionEnabled,
      actionEnabledListenable: actionEnabledListenable,
      body: body,
    ),
  );
}

class _FullScreenDialog extends StatefulWidget {
  const _FullScreenDialog({
    required this.title,
    required this.closeTooltip,
    required this.actionLabel,
    required this.onAction,
    required this.actionEnabled,
    required this.actionEnabledListenable,
    required this.body,
  });

  final String title;
  final String closeTooltip;
  final String actionLabel;
  final Future<void> Function() onAction;
  final bool actionEnabled;
  final ValueListenable<bool>? actionEnabledListenable;
  final WidgetBuilder body;

  @override
  State<_FullScreenDialog> createState() => _FullScreenDialogState();
}

class _FullScreenDialogState extends State<_FullScreenDialog> {
  /// Locks the route in the very frame the action starts ([KBusyModalScope]).
  final _busy = ValueNotifier(false);

  @override
  void dispose() {
    _busy.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    if (_busy.value) return;
    setState(() => _busy.value = true);
    try {
      await widget.onAction();
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'hilody_ui',
          context: ErrorDescription(
            'while running a full-screen dialog action',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy.value = false);
    }
  }

  Widget _action(bool enabled) {
    final active = enabled && !_busy.value;
    return TextButton(
      onPressed: active ? _run : null,
      // The colour a text button has when enabled.
      style: _busy.value
          ? TextButton.styleFrom(
              disabledForegroundColor: Theme.of(context).colorScheme.primary,
            )
          : null,
      child: KBusyLabel(busy: _busy.value, child: Text(widget.actionLabel)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final listenable = widget.actionEnabledListenable;
    return KBusyModalScope(
      busy: _busy,
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: KIconButton(
            icon: KIcons.close,
            tooltip: widget.closeTooltip,
            onPressed: _busy.value
                ? null
                : () => Navigator.of(context).maybePop(),
          ),
          title: Text(widget.title),
          actions: [
            listenable == null
                ? _action(widget.actionEnabled)
                : ValueListenableBuilder<bool>(
                    valueListenable: listenable,
                    builder: (context, enabled, _) => _action(enabled),
                  ),
          ],
        ),
        // The scaffold answers Esc with a disabled drawer action: pass it on.
        body: KEscForward(
          from: context,
          child: SafeArea(
            child: SingleChildScrollView(child: widget.body(context)),
          ),
        ),
      ),
    );
  }
}
