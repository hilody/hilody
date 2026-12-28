import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../state/minimised_items.dart';
import 'dock_geometry.dart';
import 'minimised_cards.dart';
import 'minimised_fan.dart';
import 'minimised_layer.dart';
import 'minimised_look.dart';
import 'panel_slide.dart';

/// The round button of the minimised things, and the place their pages shrink
/// into. It shows the last one; from two it wears their number and fans them
/// out; a hold opens their cards. While none is minimised it keeps its room
/// and loads its icon, but is not painted, read, focused or touched.
class MinimisedButton extends ConsumerStatefulWidget {
  const MinimisedButton({super.key});

  @override
  ConsumerState<MinimisedButton> createState() => _MinimisedButtonState();
}

class _MinimisedButtonState extends ConsumerState<MinimisedButton> {
  static const double _icon = 28;

  /// How long the name shows beside the button after the page has shrunk.
  static const _nameTime = Duration(seconds: 2);

  static const double _nameWidth = 200;

  static const double _badgeInset = 3;

  static const double _ring = 50;

  final _node = FocusNode(debugLabel: 'minimised button');
  Timer? _unname;

  /// The fan or the cards are over the button, or on their way out.
  var _covered = false;

  /// The name beside the button, and whose it is.
  ({MinimisedKind kind, String text})? _named;

  /// Shows the name of what has just shrunk into the button, and takes it
  /// away once that thing is no longer minimised.
  void _onItems(List<MinimisedItem> before, List<MinimisedItem> items) {
    final landed = items
        .where(
          (i) =>
              i.minimised &&
              !before.any(
                (b) => b.kind == i.kind && b.id == i.id && b.minimised,
              ),
        )
        .lastOrNull;
    // A chat that waits stays in front: the name is not of its icon then.
    if (landed != null && landed == items.lastWhere((i) => i.minimised)) {
      _name(landed);
    } else if (!items.any((i) => i.kind == _named?.kind && i.minimised)) {
      _name(null);
    }
  }

  /// Not with animations off, nor with a screen reader, which reads the
  /// button.
  void _name(MinimisedItem? item) {
    _unname?.cancel();
    final named =
        item == null ||
            MediaQuery.disableAnimationsOf(context) ||
            MediaQuery.accessibleNavigationOf(context)
        ? null
        : (
            kind: item.kind,
            text: minimisedName(AppLocalizations.of(context), item),
          );
    if (named != null) {
      _unname = Timer(_nameTime, () => setState(() => _named = null));
    }
    if (named != _named) setState(() => _named = named);
  }

  @override
  void dispose() {
    _unname?.cancel();
    _node.dispose();
    super.dispose();
  }

  /// Their ✕ lies on the button and lets touches through while it fades: the
  /// second tap of two would press the button.
  void _show(Future<void> Function() layer) {
    if (_covered) return;
    setState(() => _covered = true);
    unawaited(
      layer().whenComplete(() {
        if (mounted) setState(() => _covered = false);
      }),
    );
  }

  void _showCards() =>
      _show(() => showMinimisedCards(context, returnFocus: _node));

  void _showFan() {
    // The name of what has just landed would lie under the fan's names.
    _name(null);
    _show(() => showMinimisedFan(context, returnFocus: _node));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      minimisedItemsProvider,
      (before, items) => _onItems(before ?? const [], items),
    );
    final count = ref.watch(
      minimisedItemsProvider.select(
        (items) => items.where((i) => i.minimised).length,
      ),
    );
    final item = ref.watch(
      minimisedItemsProvider.select(
        (items) =>
            items.where((i) => i.minimised).lastOrNull ?? items.lastOrNull,
      ),
    );
    // The chat's own mark shows also while a web page is in front of it.
    final chat = ref.watch(
      minimisedItemsProvider.select(
        (items) => items
            .where((i) => i.kind == MinimisedKind.chat && i.minimised)
            .firstOrNull,
      ),
    );
    if (item == null) return const SizedBox.square(dimension: dockButton);
    final scheme = Theme.of(context).colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final status = chat?.status;
    // A ring around a web page would look like the page loading.
    final ring =
        !still &&
        status == MinimisedStatus.answering &&
        item.kind == MinimisedKind.chat;
    final dot = switch (status) {
      MinimisedStatus.needsUser => scheme.error,
      MinimisedStatus.answering => ring ? null : scheme.primary,
      MinimisedStatus.answered || MinimisedStatus.failed => scheme.primary,
      MinimisedStatus.idle || MinimisedStatus.gone || null => null,
    };
    final l10n = AppLocalizations.of(context);
    final many = count > 1;
    final name = minimisedName(l10n, item);
    final word = chat == null ? null : minimisedDetail(l10n, chat);
    final label = many
        ? word == null
              ? l10n.appMinimisedCount(count)
              : l10n.appMinimisedCountDetail(l10n.appAiChat, word, count)
        : minimisedLabel(l10n, item);
    final reach = minimisedReachOf(context);
    final named = _named;
    return PanelSlide(
      // The name is drawn outside the button's box, over what is beside it,
      // so it takes no touch and no room.
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          KMorphTarget(
            child: Visibility(
              visible: item.minimised,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: Stack(
                children: [
                  KContextRegion(
                    // The button's own hold opens them, with its buzz.
                    longPressOpens: false,
                    onOpen: (_) => _showCards(),
                    child: KFloatingBlock(
                      borderRadius: KRadius.full,
                      child: KIconButton(
                        focusNode: _node,
                        size: _icon,
                        padding: const EdgeInsets.all((dockButton - _icon) / 2),
                        tooltip: many ? label : name,
                        semanticLabel: label,
                        customSemanticsActions: {
                          CustomSemanticsAction(
                            label: l10n.appMinimisedShowCards,
                          ): _showCards,
                          if (!many)
                            CustomSemanticsAction(
                              label: minimisedCloseLabel(l10n, item.kind),
                            ): () =>
                                closeMinimised(reach, item.kind),
                        },
                        onPressed: many
                            ? _showFan
                            : () {
                                if (_covered) return;
                                openMinimised(
                                  reach,
                                  item.kind,
                                  from: minimisedRectOf(
                                    context,
                                    minimisedPlaceOf(context),
                                  ),
                                );
                              },
                        onLongPress: _showCards,
                        child: MinimisedIcon(item, dimension: _icon),
                      ),
                    ),
                  ),
                  // The marks would stick out around the fan's ✕.
                  if (ring && !_covered)
                    Positioned.fill(
                      key: const ValueKey('minimised-ring'),
                      child: IgnorePointer(
                        // Its frames repaint nothing else of the dock.
                        child: RepaintBoundary(
                          child: Center(
                            child: KSpinner(
                              size: _ring,
                              strokeWidth: 3,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (dot != null && !_covered)
                    PositionedDirectional(
                      key: const ValueKey('minimised-dot'),
                      top: _Dot.inset,
                      start: _Dot.inset,
                      child: IgnorePointer(
                        child: ExcludeSemantics(
                          child: RepaintBoundary(
                            child: _Dot(
                              color: dot,
                              breathing:
                                  !still && status == MinimisedStatus.answering,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (many && !_covered)
                    PositionedDirectional(
                      top: _badgeInset,
                      end: _badgeInset,
                      child: IgnorePointer(
                        child: ExcludeSemantics(
                          // The button does not grow with the text: a bigger
                          // number would cover the icon.
                          child: MediaQuery.withNoTextScaling(
                            child: KCoverNumberBadge(number: count, top: true),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          PositionedDirectional(
            end: dockButton + KSpace.x2,
            top: 0,
            bottom: 0,
            child: ExcludeSemantics(
              child: Center(
                widthFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _nameWidth),
                  child: AnimatedSwitcher(
                    duration: KMotion.fast,
                    child: named == null
                        ? const SizedBox.shrink()
                        : _Name(named.text),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The mark of what the chat's answer is doing; [breathing] while it is being
/// written and the ring cannot say so.
class _Dot extends StatefulWidget {
  const _Dot({required this.color, required this.breathing});

  static const double inset = 4;

  static const double _size = 10;

  /// Keeps it apart from the icon under it.
  static const double _gap = 2;

  final Color color;
  final bool breathing;

  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> with SingleTickerProviderStateMixin {
  // One breath is out and back.
  late final _breath = AnimationController(
    vsync: this,
    duration: KMotion.streamingDots ~/ 2,
  );
  late final _opacity = _breath.drive(Tween(begin: 1.0, end: 0.25));

  void _sync() {
    if (widget.breathing) {
      if (!_breath.isAnimating) _breath.repeat(reverse: true);
    } else {
      _breath.value = 0;
    }
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_Dot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _opacity,
    child: SizedBox.square(
      dimension: _Dot._size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: widget.color,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              spreadRadius: _Dot._gap,
            ),
          ],
        ),
      ),
    ),
  );
}

class _Name extends StatelessWidget {
  const _Name(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: KRadius.sm,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.x3,
          vertical: KSpace.x2,
        ),
        child: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelLarge,
        ),
      ),
    );
  }
}
