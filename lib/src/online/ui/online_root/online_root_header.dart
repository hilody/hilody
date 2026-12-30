import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/state/store_ops.dart' show pluginIconProvider;
import '../search/online_locations.dart';
import '../sheet/source_hold.dart';

/// The frame of the Trực tuyến root: the full content width on both shells,
/// the gutter around the header only (the body pads itself), and a header
/// that holds its own buttons instead of the shell's.
class OnlineRootFrame extends StatelessWidget {
  const OnlineRootFrame({
    super.key,
    required this.title,
    required this.actions,
    required this.child,
  });

  final String title;
  final List<Widget> actions;
  final Widget child;

  @override
  Widget build(BuildContext context) => KPageFrame(
    header: PageHeader(title: title, actions: actions, shellActions: false),
    child: child,
  );
}

/// 🔍: opens the search of the current source.
class OnlineSearchButton extends StatelessWidget {
  const OnlineSearchButton({
    super.key,
    required this.installId,
    required this.sourceName,
  });

  final String installId;
  final String sourceName;

  @override
  Widget build(BuildContext context) => KIconButton(
    icon: KIcons.search,
    tooltip: AppLocalizations.of(context).onlineSearchTooltip(sourceName),
    onPressed: () => context.push<void>(OnlineLocations.input(installId)),
  );
}

/// The icon of the current source (the puzzle piece with none): opens the
/// sources sheet through [onPressed]. [focusNode] belongs to the page, so
/// it outlives a switch of source.
class OnlineSourcesButton extends ConsumerWidget {
  const OnlineSourcesButton({
    super.key,
    required this.onPressed,
    required this.focusNode,
    this.installId,
    this.sourceName,
    this.hold,
  });

  final VoidCallback onPressed;
  final FocusNode focusNode;

  /// Both null when no source is installed.
  final String? installId;
  final String? sourceName;

  /// Null with no usable source: holding does nothing.
  final SourceHold? hold;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final id = installId;
    final name = sourceName;
    final label = name == null
        ? l10n.onlineSourcesButtonNone
        : l10n.onlineSourcesButton(name);
    return SourceHoldRegion(
      hold: hold,
      builder: (onLongPress, actions) => KIconButton(
        focusNode: focusNode,
        tooltip: label,
        semanticLabel: label,
        onPressed: onPressed,
        onLongPress: onLongPress,
        touchHoldOnly: true,
        customSemanticsActions: actions,
        icon: name == null ? KIcons.extension : null,
        child: name == null
            ? null
            : KSourceAvatar(
                label: name,
                size: 32,
                imageBytes: id == null
                    ? null
                    : ref.watch(pluginIconProvider(id)).value,
              ),
      ),
    );
  }
}
