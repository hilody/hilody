import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../plugins/state/store_ops.dart' show pluginIconProvider;
import '../search/online_locations.dart';

/// The frame of the Trực tuyến root: the readable width on desktop only, the
/// gutter around the header only (the body pads itself), and a header that
/// holds its own buttons instead of the shell's.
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
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: FormFactor.of(context) == FormFactor.desktop
            ? KLayout.readable
            : double.infinity,
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
            child: PageHeader(
              title: title,
              actions: actions,
              shellActions: false,
            ),
          ),
          Expanded(child: child),
        ],
      ),
    ),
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
  });

  final VoidCallback onPressed;
  final FocusNode focusNode;

  /// Both null when no source is installed.
  final String? installId;
  final String? sourceName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final id = installId;
    final name = sourceName;
    final label = name == null
        ? l10n.onlineSourcesButtonNone
        : l10n.onlineSourcesButton(name);
    return KIconButton(
      focusNode: focusNode,
      tooltip: label,
      semanticLabel: label,
      onPressed: onPressed,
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
    );
  }
}
