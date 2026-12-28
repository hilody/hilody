import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../ai/ui/chat_header_title.dart';
import '../../platform/state/edge_to_edge_provider.dart';
import '../state/minimised_items.dart';
import 'minimised_look.dart';

/// Shows the minimised things as cards over the whole app. Does nothing while
/// something already lies over the route of [context].
void showMinimisedCards(
  BuildContext context, {
  required FocusNode returnFocus,
}) {
  if (ModalRoute.of(context)?.isCurrent == false) return;
  // Taken now: the cards' route is not below the host in the tree.
  final reach = minimisedReachOf(context);
  final scheme = Theme.of(context).colorScheme;
  // Its result is what a card asks to have opened.
  final route = RawDialogRoute<VoidCallback>(
    barrierColor: KModalScrim.of(scheme, KModalScrim.deep),
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KMotion.fast,
    pageBuilder: (_, _, _) => KModalEscScope(child: _Cards(reach)),
    transitionBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
  unawaited(
    Navigator.of(context, rootNavigator: true).push(route).then((open) {
      // Opened after the pop, and the focus stays with what was opened: a
      // frame later the button would take it from there.
      if (open != null) {
        open();
        return;
      }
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
  const _Cards(this.reach);

  final MinimisedReach reach;

  @override
  ConsumerState<_Cards> createState() => _CardsState();
}

class _CardsState extends ConsumerState<_Cards> {
  /// What the cards show, newest last, in the order they opened with: a card
  /// that moved under the finger would have the wrong thing closed.
  var _items = const <MinimisedItem>[];

  ModalRoute<Object?>? _route;
  Size? _window;

  /// Runs while the cards ignore touches: the one left has just dropped under
  /// the finger, and a second tap would close it too.
  Timer? _settling;

  @override
  void dispose() {
    _settling?.cancel();
    super.dispose();
  }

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

  void _open(MinimisedKind kind) {
    final route = _route;
    if (route == null || !route.isCurrent) return;
    route.navigator!.pop<VoidCallback>(() => openMinimised(widget.reach, kind));
  }

  /// [reach] is taken at build: a swiped card is closed a moment later, when
  /// the cards may be gone.
  void _close(MinimisedKind kind, MinimisedReach reach) {
    if (mounted && _items.length > 1) {
      _settling?.cancel();
      setState(() {
        _settling = Timer(KMotion.normal, () {
          setState(() => _settling = null);
        });
      });
    }
    closeMinimised(reach, kind);
  }

  void _closeAll() {
    if (_route?.isCurrent != true) return;
    final kinds = [for (final item in _items) item.kind];
    _leave();
    for (final kind in kinds) {
      closeMinimised(widget.reach, kind);
    }
  }

  /// Follows the list for what the cards say and for which are gone, never
  /// for its order. The last cards are drawn to the end while the route goes.
  void _follow(List<MinimisedItem> items) {
    final now = items.where((i) => i.minimised).toList();
    if (now.isEmpty || _route?.isActive == false) return;
    _items = [
      for (final old in _items) ...now.where((i) => i.kind == old.kind),
      ...now.where((i) => !_items.any((old) => old.kind == i.kind)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(minimisedItemsProvider, (_, next) {
      if (!next.any((i) => i.minimised)) _leave();
    });
    _follow(ref.watch(minimisedItemsProvider));
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final title = l10n.appMinimisedOpen(_items.length);
    final reach = widget.reach;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        // The ground lies under the navigation bar only edge to edge.
        systemNavigationBarIconBrightness: ref.watch(edgeToEdgeProvider)
            ? Brightness.light
            : null,
      ),
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: title,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(KSpace.x4),
            // Nothing here but the title, its button and the cards takes a
            // touch: the rest is the ground, which closes.
            child: Column(
              children: [
                // The ground is near black in both themes.
                Material(
                  type: MaterialType.transparency,
                  child: Column(
                    children: [
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                      if (_items.length > 1)
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                          ),
                          onPressed: _closeAll,
                          child: Text(l10n.appMinimisedCloseAll),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: KLayout.dialog,
                      ),
                      // Too many to fit: it opens at the newest.
                      // The scroll view takes the touches between two cards
                      // too: a tap there is a tap on the ground.
                      child: GestureDetector(
                        excludeFromSemantics: true,
                        // Not while the cards ignore touches: that tap meant
                        // a card.
                        onTap: () {
                          if (_settling == null) _leave();
                        },
                        child: AbsorbPointer(
                          absorbing: _settling != null,
                          child: SingleChildScrollView(
                            reverse: true,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              spacing: KSpace.x2,
                              children: [
                                for (final item in _items)
                                  _Card(
                                    key: ValueKey((item.kind, item.id)),
                                    item: item,
                                    onOpen: () => _open(item.kind),
                                    onClose: () => _close(item.kind, reach),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Card extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    var detail = minimisedDetail(l10n, item);
    // The chat with nothing to report is told apart by its conversation.
    if (detail == null && item.kind == MinimisedKind.chat) {
      final title = chatStoredTitleOf(ref).trim();
      if (title.isNotEmpty) detail = title;
    }
    final close = minimisedCloseLabel(l10n, item.kind);
    return KSwipeActions.remove(
      label: close,
      flingRemoves: true,
      onRemove: () async {
        // The card slides out before its thing goes and takes it away.
        await Future<void>.delayed(KMotion.duration(context, KMotion.fast));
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
                  MinimisedIcon(item, dimension: 28),
                  const KGap(KSpace.x3),
                  Expanded(
                    child: KKeptDetailLine(
                      minimisedName(l10n, item),
                      detail: detail,
                      // A host keeps its end, a sentence or a title its start.
                      keepDetailEnd:
                          item.kind == MinimisedKind.web &&
                          item.status != MinimisedStatus.gone,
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
