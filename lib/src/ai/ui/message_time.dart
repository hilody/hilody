import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../foundation/format/time_of_day_text.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../state/chat_view/time_format.dart';

/// Tells the footer time of a message that the pointer is over the message:
/// the time then shows its date too.
class MessageHoverScope extends StatefulWidget {
  const MessageHoverScope({
    super.key,
    required this.child,
    this.shared,
    this.id,
  });

  final Widget child;

  /// For a message drawn as several rows: the [id] under the pointer, so that
  /// all of its rows count as one.
  final ValueNotifier<int?>? shared;
  final int? id;

  static bool hoveredOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_HoverState>()?.hovered ??
      false;

  @override
  State<MessageHoverScope> createState() => _MessageHoverScopeState();
}

class _MessageHoverScopeState extends State<MessageHoverScope> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final shared = widget.shared;
    if (shared == null) {
      return MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: _HoverState(hovered: _hovered, child: widget.child),
      );
    }
    return MouseRegion(
      onEnter: (_) => shared.value = widget.id,
      onExit: (_) {
        if (shared.value == widget.id) shared.value = null;
      },
      child: ValueListenableBuilder<int?>(
        valueListenable: shared,
        builder: (_, hovered, child) =>
            _HoverState(hovered: hovered == widget.id, child: child!),
        child: widget.child,
      ),
    );
  }
}

class _HoverState extends InheritedWidget {
  const _HoverState({required this.hovered, required super.child});

  final bool hovered;

  @override
  bool updateShouldNotify(_HoverState old) => old.hovered != hovered;
}

/// "14:32" under a message. A tap (or the pointer over the message, or focus
/// on the time) opens it to "14:32 · 14/11/2026"; a tap again closes it.
class MessageTime extends StatefulWidget {
  const MessageTime({super.key, required this.at, this.opensOnHover = true});

  final DateTime at;

  /// False where the wider time could wrap the footer: the chat would move
  /// under the pointer.
  final bool opensOnHover;

  @override
  State<MessageTime> createState() => _MessageTimeState();
}

class _MessageTimeState extends State<MessageTime> {
  bool _tapped = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final open =
        _tapped ||
        _focused ||
        (widget.opensOnHover && MessageHoverScope.hoveredOf(context));
    final full = chatClockWithDate(widget.at);
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Semantics(
      button: true,
      expanded: open,
      label: full,
      excludeSemantics: true,
      onTap: () => setState(() => _tapped = !_tapped),
      child: KFocusInkWell(
        borderRadius: KRadius.xxs,
        onTap: () => setState(() => _tapped = !_tapped),
        onFocusChange: (f) => setState(() => _focused = f),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: desktop ? 28 : 36),
          child: Center(
            widthFactor: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.x1 / 2),
              child: Text(open ? full : timeOfDayText(widget.at), style: style),
            ),
          ),
        ),
      ),
    );
  }
}

/// The [Sao chép] button of a message footer.
class MessageCopyButton extends StatelessWidget {
  const MessageCopyButton({super.key, this.text = '', this.textBuilder});

  final String text;

  /// Builds the text at the moment of the tap (it may need lookups); used
  /// instead of [text] when given.
  final Future<String> Function()? textBuilder;

  @override
  Widget build(BuildContext context) => KIconButton(
    icon: KIcons.copy,
    size: KIconSize.xs,
    padding: const EdgeInsets.all(KSpace.x2),
    tooltip: AppLocalizations.of(context).aiChatCopy,
    onPressed: () async {
      final build = textBuilder;
      final failed = AppLocalizations.of(context).libraryMenuCopyFailed;
      final copied = build == null ? text : await build();
      // Silent when it works; only a refusal is said. The copy happens even
      // if the row has gone meanwhile: copyText checks before it speaks.
      // ignore: use_build_context_synchronously
      await copyText(context, copied, failed: failed);
    },
  );
}
