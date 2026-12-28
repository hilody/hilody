import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../ai/ui/chat_header_title.dart';
import '../../platform/state/edge_to_edge_provider.dart';
import '../state/minimised_items.dart';
import 'dock_geometry.dart';
import 'minimised_layer.dart';
import 'minimised_look.dart';

/// Shows the minimised things as cards over the whole app, above a bar whose ✕
/// stands on the button at [context]. Does nothing while something already lies
/// over its route.
Future<void> showMinimisedCards(
  BuildContext context, {
  required FocusNode returnFocus,
}) {
  // Taken now: the cards' route is not below the host in the tree.
  final reach = minimisedReachOf(context);
  final (:end, :bottom) = minimisedPlaceOf(context);
  return showMinimisedLayer(
    context,
    returnFocus: returnFocus,
    scrim: KModalScrim.of(Theme.of(context).colorScheme, KModalScrim.deep),
    duration: KMotion.duration(context, KMotion.fast),
    pageBuilder: (_, _, _) => _Cards(reach: reach, end: end, bottom: bottom),
    transitionBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

class _Cards extends ConsumerStatefulWidget {
  const _Cards({required this.reach, required this.end, required this.bottom});

  final MinimisedReach reach;

  /// The button's distance from the end and the bottom of the screen.
  final double end;
  final double bottom;

  @override
  ConsumerState<_Cards> createState() => _CardsState();
}

class _CardsState extends ConsumerState<_Cards> with MinimisedLayer<_Cards> {
  @override
  MinimisedReach get reach => widget.reach;

  @override
  ({double end, double bottom}) get place =>
      (end: widget.end, bottom: widget.bottom);

  @override
  int get least => 1;

  /// Runs while the cards ignore touches: the one left has just dropped under
  /// the finger, and a second tap would close it too.
  Timer? _settling;

  @override
  void dispose() {
    _settling?.cancel();
    super.dispose();
  }

  /// [reach] is taken at build: a swiped card is closed a moment later, when
  /// the cards may be gone.
  void _close(MinimisedKind kind, MinimisedReach reach) {
    if (mounted && items.length > 1) {
      _settling?.cancel();
      setState(() {
        _settling = Timer(KMotion.normal, () {
          setState(() => _settling = null);
        });
      });
    }
    closeMinimised(reach, kind);
  }

  Future<void> _closeAll() async {
    if (route?.isCurrent != true) return;
    // Taken now: the cards may be gone by the answer.
    final reach = this.reach;
    final asked = {for (final item in items) (item.kind, item.id)};
    final l10n = AppLocalizations.of(context);
    final yes = await confirmAction(
      context,
      title: l10n.appMinimisedCloseAllTitle(asked.length),
      // Two things are asked about, so the web page is one of them.
      message: l10n.appMinimisedCloseAllWeb,
      confirmLabel: MaterialLocalizations.of(context).closeButtonLabel,
      destructive: true,
    );
    if (!yes) return;
    // A turn of the window takes the cards from under the question: the answer
    // still counts, for what was asked about and is still there.
    final kinds = [
      for (final item in reach.container.read(minimisedItemsProvider))
        if (asked.contains((item.kind, item.id))) item.kind,
    ];
    leave();
    for (final kind in kinds) {
      closeMinimised(reach, kind);
    }
  }

  @override
  Widget build(BuildContext context) {
    watchItems();
    final l10n = AppLocalizations.of(context);
    final title = l10n.appMinimisedOpen(items.length);
    final reach = this.reach;
    final safe = MediaQuery.paddingOf(context);
    final ltr = Directionality.of(context) == TextDirection.ltr;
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
        // The column ends where the button does, so the bar's ✕ lies on it.
        // Nothing here but the cards and the bar takes a touch: the rest is
        // the ground, which closes.
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            (ltr ? safe.left : safe.right) + KSpace.x4,
            safe.top + KSpace.x4,
            widget.end,
            widget.bottom,
          ),
          child: Align(
            alignment: AlignmentDirectional.bottomEnd,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: KLayout.dialog),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      // Too many to fit: it opens at the newest.
                      // The scroll view takes the touches between two cards
                      // too: a tap there is a tap on the ground.
                      child: GestureDetector(
                        excludeFromSemantics: true,
                        // Not while the cards ignore touches: that tap meant
                        // a card.
                        onTap: () {
                          if (_settling == null) leave();
                        },
                        child: AbsorbPointer(
                          absorbing: _settling != null,
                          child: SingleChildScrollView(
                            reverse: true,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              spacing: KSpace.x2,
                              children: [
                                for (final item in items)
                                  _Card(
                                    key: ValueKey((item.kind, item.id)),
                                    item: item,
                                    onOpen: () => open(item.kind),
                                    onClose: () => _close(item.kind, reach),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Wider than between two cards: the bar is not one of them.
                  const KGap(KSpace.x5),
                  _Foot(
                    key: const ValueKey('minimised-foot'),
                    count: title,
                    onCloseAll: items.length > 1 ? _closeAll : null,
                    onLeave: leave,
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

/// The bar under the cards: how many are open, close all, and the ✕ that only
/// leaves. It grows upwards with large text.
class _Foot extends StatelessWidget {
  const _Foot({
    super.key,
    required this.count,
    required this.onCloseAll,
    required this.onLeave,
  });

  static const double _closeIcon = 24;

  final String count;

  /// Null with one thing.
  final VoidCallback? onCloseAll;

  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: KRadius.full,
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, box) => Row(
          // The ✕ stays at the bottom, on the button's place.
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // The count gives way first, down to nothing.
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: dockButton),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  heightFactor: 1,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: KSpace.x5),
                    child: Text(
                      count,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (onCloseAll != null)
              ConstrainedBox(
                // All the line and the ✕ leave: it wraps, never cut.
                constraints: BoxConstraints(
                  maxWidth: box.maxWidth - dockButton - 1,
                ),
                child: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.primary,
                    minimumSize: const Size(dockButton, dockButton),
                    padding: const EdgeInsets.symmetric(
                      horizontal: KSpace.x3,
                      vertical: KSpace.x2,
                    ),
                    textStyle: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: onCloseAll,
                  child: Text(
                    AppLocalizations.of(context).appMinimisedCloseAll,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            SizedBox(
              width: 1,
              height: dockButton,
              child: ColoredBox(color: scheme.outlineVariant),
            ),
            KIconButton(
              icon: KIcons.close,
              size: _closeIcon,
              padding: const EdgeInsets.all((dockButton - _closeIcon) / 2),
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              onPressed: onLeave,
            ),
          ],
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
