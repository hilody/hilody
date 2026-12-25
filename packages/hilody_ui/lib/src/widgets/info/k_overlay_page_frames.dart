import 'package:material_ui/material_ui.dart';

import '../../layout/large_text.dart';
import '../../icons/k_icons.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_modal.dart';
import '../../tokens/k_space.dart';
import '../k_dialog_stack.dart';
import '../k_icon_button.dart';
import '../pull/k_pull_area.dart';
import '../pull/k_pull_page_route.dart';
import '../picker_frame.dart';

/// The header row: focus-transparent, so `viaKeyboard` can find its first
/// button through [node].
Widget _headerRow(FocusNode node, List<Widget> children) => Focus(
  focusNode: node,
  canRequestFocus: false,
  skipTraversal: true,
  child: Row(children: children),
);

Widget _title(
  ThemeData theme,
  String text, {
  String? subtitle,
  bool dialog = false,
  TextScaler? textScaler,
}) => Semantics(
  header: true,
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        text,
        textScaler: textScaler,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: dialog
            ? pickerTitleStyle(theme.textTheme)
            : theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      ),
      if (subtitle != null)
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
    ],
  ),
);

/// Full-screen page: `surface`, a 56 bar `[⌄] title · actions`, then [body].
class KOverlayPageFrame extends StatelessWidget {
  const KOverlayPageFrame({
    super.key,
    required this.headerNode,
    required this.title,
    this.subtitle,
    required this.actions,
    required this.closeTooltip,
    required this.onClose,
    required this.body,
  });

  final FocusNode headerNode;
  final String title;

  /// A quiet line under the title in the bar.
  final String? subtitle;
  final List<Widget> actions;
  final String closeTooltip;
  final VoidCallback onClose;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KPullArea(
              onStart: () => KPullPageRoute.startPullOf(context),
              child: SizedBox(
                height: 56,
                child: _headerRow(headerNode, [
                  const SizedBox(width: KLayout.mobileHeaderEdge),
                  KIconButton(
                    tooltip: closeTooltip,
                    icon: KIcons.collapse,
                    onPressed: onClose,
                  ),
                  const SizedBox(width: KSpace.x2),
                  Expanded(
                    child: _title(
                      theme,
                      title,
                      subtitle: subtitle,
                      textScaler: pageTitleScaler(context),
                    ),
                  ),
                  ...actions,
                  const SizedBox(width: KLayout.mobileHeaderEdge),
                ]),
              ),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

/// Centred box over a 45 % barrier: at most [maxWidth] x [maxHeight], 28
/// corners, a fixed header (the [header] or the title, [actions], ✕) with a
/// hairline, then [body]. A tap on the barrier calls [onClose].
class KOverlayBoxFrame extends StatelessWidget {
  const KOverlayBoxFrame({
    super.key,
    required this.headerNode,
    required this.title,
    this.subtitle,
    required this.header,
    required this.actions,
    required this.closeTooltip,
    required this.onClose,
    required this.maxWidth,
    required this.maxHeight,
    required this.body,
  });

  final FocusNode headerNode;
  final String title;
  final String? subtitle;
  final Widget? header;
  final List<Widget> actions;
  final String closeTooltip;
  final VoidCallback onClose;
  final double maxWidth;
  final double maxHeight;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final route = ModalRoute.of(context);
    final stackRoute = route is KDesktopDialogStackMixin<dynamic>
        ? route
        : null;

    Widget buildCard(BuildContext context) {
      final surface = KDialogRecedeScope.surfaceColorOf(
        context,
        base: theme.colorScheme.surfaceContainerHigh,
      );
      final contentOpacity = KDialogRecedeScope.contentOpacityOf(context);
      return Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
          // Swallows taps so they never reach the barrier.
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: Material(
              color: surface,
              shape: KModal.dialogShape,
              clipBehavior: Clip.antiAlias,
              child: Opacity(
                opacity: contentOpacity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        KSpace.x6,
                        KSpace.x4,
                        KSpace.x4,
                        KSpace.x3,
                      ),
                      child: _headerRow(headerNode, [
                        Expanded(
                          child:
                              header ??
                              _title(
                                theme,
                                title,
                                subtitle: subtitle,
                                dialog: true,
                              ),
                        ),
                        ...actions,
                        KIconButton(
                          tooltip: closeTooltip,
                          icon: KIcons.close,
                          onPressed: onClose,
                        ),
                      ]),
                    ),
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: theme.colorScheme.outlineVariant,
                    ),
                    Flexible(child: body),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget scrim(bool stacked) => ExcludeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onClose,
        child: ColoredBox(
          color: KModalScrim.of(
            theme.colorScheme,
            stacked ? KModalScrim.none : KModalScrim.dim,
          ),
        ),
      ),
    );

    return Stack(
      children: [
        Positioned.fill(
          child: stackRoute == null
              ? scrim(false)
              : ListenableBuilder(
                  listenable: stackRoute.dialogVisualChange,
                  builder: (_, _) => scrim(stackRoute.hasDesktopDialogBelow),
                ),
        ),
        if (stackRoute == null)
          buildCard(context)
        else
          KDesktopDialogRecedeHost(
            route: stackRoute,
            child: Builder(builder: buildCard),
          ),
      ],
    );
  }
}
