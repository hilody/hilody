import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../platform/state/edge_to_edge_provider.dart';
import '../../plugins/domain/package/plugin_kind.dart';
import '../../screens/plugins/common/plugin_icon.dart';
import '../../screens/plugins/web/web_page_host.dart';
import '../state/minimised_items.dart';
import 'minimised_look.dart';

/// Shows the open things as cards over the whole app. Does nothing while
/// something already lies over the route of [context].
void showMinimisedCards(
  BuildContext context, {
  required FocusNode returnFocus,
}) {
  if (ModalRoute.of(context)?.isCurrent == false) return;
  // Taken now: the cards' route is not below the host in the tree.
  final host = WebPageHost.maybeOf(context);
  if (host == null) return;
  final scheme = Theme.of(context).colorScheme;
  final route = RawDialogRoute<void>(
    barrierColor: KModalScrim.of(scheme, KModalScrim.deep),
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KMotion.fast,
    pageBuilder: (_, _, _) => KModalEscScope(child: _Cards(host)),
    transitionBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
  unawaited(
    Navigator.of(context, rootNavigator: true).push(route).whenComplete(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (returnFocus.context?.mounted == true &&
            returnFocus.canRequestFocus) {
          returnFocus.requestFocus();
        }
      });
    }),
  );
}

class _Cards extends ConsumerStatefulWidget {
  const _Cards(this.host);

  final WebPageHostState host;

  @override
  ConsumerState<_Cards> createState() => _CardsState();
}

class _CardsState extends ConsumerState<_Cards> {
  /// The last items there were: a card that is going is drawn to the end.
  var _items = const <MinimisedItem>[];

  ModalRoute<Object?>? _route;
  Size? _window;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    final window = MediaQuery.sizeOf(context);
    final before = _window;
    _window = window;
    // The button these came from moves or goes with the window.
    if (before != null && before != window) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _leave();
      });
    }
  }

  /// Takes this route away, also from under a dialog.
  void _leave() {
    final route = _route;
    if (route == null || !route.isActive) return;
    final navigator = route.navigator!;
    route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
  }

  void _open() {
    if (_route?.isCurrent != true) return;
    _leave();
    if (widget.host.mounted) widget.host.expand();
  }

  void _close() {
    if (widget.host.mounted) unawaited(widget.host.close());
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(minimisedItemsProvider, (_, next) {
      if (next.isEmpty) _leave();
    });
    final items = ref.watch(minimisedItemsProvider);
    if (items.isNotEmpty) _items = items;
    final theme = Theme.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        // The ground lies under the navigation bar only edge to edge.
        systemNavigationBarIconBrightness: ref.watch(edgeToEdgeProvider)
            ? Brightness.light
            : null,
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.x4),
          // Nothing here but the title and the cards takes a touch: the rest
          // is the ground, which closes.
          child: Column(
            children: [
              Material(
                type: MaterialType.transparency,
                child: Text(
                  AppLocalizations.of(context).appMinimisedOpen(_items.length),
                  textAlign: TextAlign.center,
                  // The ground is near black in both themes.
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                  ),
                ),
              ),
              const Spacer(),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: KLayout.dialog),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final item in _items)
                      _Card(
                        key: ValueKey(item.id),
                        item: item,
                        onOpen: _open,
                        onClose: _close,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    super.key,
    required this.item,
    required this.onOpen,
    required this.onClose,
  });

  final MinimisedItem item;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final gone = item.status == MinimisedStatus.gone;
    final close = l10n.pluginsWebClosePage;
    return KSwipeActions.remove(
      label: close,
      flingRemoves: true,
      onRemove: () async {
        onClose();
        return true;
      },
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: KRadius.floating,
        clipBehavior: Clip.antiAlias,
        child: KFocusInkWell(
          borderRadius: KRadius.floating,
          onTap: onOpen,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                start: KSpace.x4,
                end: KSpace.x1,
              ),
              child: Row(
                children: [
                  PluginIcon(
                    installId: item.id,
                    kind: PluginKind.streaming,
                    dimension: 28,
                  ),
                  const KGap(KSpace.x3),
                  Expanded(
                    child: KKeptDetailLine(
                      minimisedName(l10n, item),
                      detail: gone ? l10n.pluginsWebTapReload : item.detail,
                      // A host keeps its end, a sentence its start.
                      keepDetailEnd: !gone,
                    ),
                  ),
                  KIconButton(
                    icon: KIcons.close,
                    tooltip: close,
                    padding: const EdgeInsets.all(KSpace.x3),
                    onPressed: onClose,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
