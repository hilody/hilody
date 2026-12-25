import 'package:flutter/services.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// The address pill of the web page: the lock and the host, or, while
/// [editing] is set, a field holding the whole address.
class WebAddressBar extends StatelessWidget {
  const WebAddressBar({
    super.key,
    required this.url,
    required this.secure,
    required this.editing,
    required this.onEdit,
    required this.onSubmit,
    required this.onDone,
  });

  final Uri url;

  /// Whether the connection to [url] is encrypted and trusted.
  final bool secure;
  final TextEditingController? editing;
  final VoidCallback onEdit;
  final ValueChanged<String> onSubmit;

  /// The field lost the focus or Esc was pressed.
  final VoidCallback onDone;

  static const double _height = 40;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme.bodyMedium;
    final lock = Icon(
      secure ? KIcons.lockClosed : KIcons.insecure,
      size: KIconSize.sm,
      color: secure ? scheme.onSurfaceVariant : scheme.error,
    );
    final controller = editing;
    const shape = StadiumBorder();
    if (controller == null) {
      final label = l10n.pluginsWebAddressTap(url.toString());
      return Tooltip(
        message: url.toString(),
        excludeFromSemantics: true,
        child: Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          onTap: onEdit,
          child: Material(
            color: scheme.surfaceContainerHigh,
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: onEdit,
              child: SizedBox(
                height: _height,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      lock,
                      const KGap(KSpace.x2),
                      Flexible(child: _TailText(url.host, style: text)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onDone},
      child: Focus(
        onFocusChange: (focused) {
          if (!focused) onDone();
        },
        child: Container(
          height: _height,
          padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
          decoration: ShapeDecoration(
            color: scheme.surfaceContainerHigh,
            shape: StadiumBorder(
              side: BorderSide(color: scheme.primary, width: 2),
            ),
          ),
          child: Row(
            children: [
              lock,
              const KGap(KSpace.x2),
              Expanded(
                child: Semantics(
                  label: l10n.pluginsWebAddress,
                  child: TextField(
                    controller: controller,
                    autofocus: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    style: text,
                    decoration: const InputDecoration.collapsed(hintText: null),
                    onSubmitted: onSubmit,
                    // Enter must not drop the focus: a refused address stays.
                    onEditingComplete: () {},
                    onTapOutside: (_) => onDone(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One line that is cut at its start, so the end of a long host name (the
/// part that names the site) stays.
class _TailText extends StatelessWidget {
  const _TailText(this.value, {this.style});

  final String value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        bool fits(String text) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final width = painter.width;
          painter.dispose();
          return width <= box.maxWidth;
        }

        var shown = value;
        if (!fits(shown)) {
          var low = 1;
          var high = value.length;
          while (low < high) {
            final mid = (low + high) ~/ 2;
            if (fits('…${value.substring(mid)}')) {
              high = mid;
            } else {
              low = mid + 1;
            }
          }
          shown = '…${value.substring(low)}';
        }
        return Text(shown, style: style, maxLines: 1, softWrap: false);
      },
    );
  }
}
