import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/domain/web_view.dart';

/// The address pill of the web page: the lock and the host, or, while
/// [editing] is set, a field holding the whole address.
class WebAddressBar extends StatelessWidget {
  const WebAddressBar({
    super.key,
    required this.url,
    required this.secure,
    required this.editing,
    required this.focusNode,
    required this.onEdit,
    required this.onSubmit,
    required this.onDone,
  });

  final Uri url;

  /// Whether the connection to [url] is encrypted and trusted.
  final bool secure;
  final TextEditingController? editing;

  /// The field's focus; whoever sets [editing] asks for it.
  final FocusNode focusNode;

  /// Null while the address cannot be changed.
  final VoidCallback? onEdit;
  final ValueChanged<String> onSubmit;

  /// The field lost the focus or Esc was pressed.
  final VoidCallback onDone;

  static const double _height = 40;
  static const double _lockGap = 6;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme.bodyMedium;
    final lock = Icon(
      secure ? KIcons.lockClosed : KIcons.insecure,
      size: KIconSize.xs,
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
          enabled: onEdit != null,
          label: label,
          excludeSemantics: true,
          onTap: onEdit,
          // Drawn 40 dp high, tapped 48 dp high.
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onEdit,
            child: SizedBox(
              height: KLayout.minTarget,
              child: Center(
                child: Material(
                  color: scheme.surfaceContainerHigh,
                  shape: shape,
                  child: InkWell(
                    customBorder: shape,
                    onTap: onEdit,
                    child: SizedBox(
                      height: _height,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: KSpace.x3,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            lock,
                            const KGap(_lockGap),
                            Flexible(
                              child: KTailText(webHostLabel(url), style: text),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return KFieldEscape(
      controller: controller,
      onEscape: onDone,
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
              const KGap(_lockGap),
              Expanded(
                child: Semantics(
                  label: l10n.pluginsWebAddress,
                  // reuse-ok: raw-text-field: a borderless line inside the 40 dp address pill; both shared fields draw their own box
                  child: TextField(
                    controller: controller,
                    focusNode: focusNode,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    style: text,
                    // Every border: the theme's would show for the focus.
                    decoration: const InputDecoration(
                      isCollapsed: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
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

/// The address folded to a line: the lock and the host, no ground. A tap
/// brings the bars back.
class WebHostLine extends StatelessWidget {
  const WebHostLine({
    super.key,
    required this.url,
    required this.secure,
    required this.onTap,
  });

  final Uri url;
  final bool secure;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final host = webHostLabel(url);
    return Semantics(
      button: true,
      label: l10n.pluginsWebShowBars(host),
      excludeSemantics: true,
      onTap: onTap,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            secure ? KIcons.lockClosed : KIcons.insecure,
            size: KIconSize.xs,
            color: secure ? scheme.onSurfaceVariant : scheme.error,
          ),
          const KGap(WebAddressBar._lockGap),
          Flexible(
            child: KTailText(
              host,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
