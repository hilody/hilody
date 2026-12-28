import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../domain/small_player.dart';
import '../state/playback_providers.dart';
import '../state/player_controller.dart';
import '../state/small_player_providers.dart';
import 'flight_source.dart';
import 'mini_card_drag.dart';
import 'mini_card_layer.dart';
import 'mini_player_body.dart';
import 'mini_player_carousel.dart';
import 'mini_player_vertical.dart';
import 'play_pause_button.dart';
import 'small_player_swap_state.dart';
import 'transport_buttons.dart';

final _log = Logger('MiniPlayer');

final ValueNotifier<bool> _alwaysVisible = ValueNotifier(false);

/// Mobile mini player: a 72 dp card, radius [KRadius.floating], with no outer
/// margin; the dock around it owns every gap and shows it only while a track
/// is current.
///
/// - Tap, Enter or Space: [onOpen].
/// - Swipe up: feeds [onPullUp] (the player panel), or calls [onOpen] when no
///   panel drag is wired.
/// - Every drag on the card is decided by [MiniCardDragRecognizer]; a drag
///   that starts in the seek band is always a seek.
/// - Long press (500 ms without moving 10 dp): haptic, then on the cover the
///   small player becomes the floating pill, anywhere else [onOpenQueue]. The
///   release after a long press does not count as a tap.
class MiniPlayer extends ConsumerStatefulWidget {
  const MiniPlayer({
    super.key,
    required this.onOpen,
    required this.onOpenQueue,
    this.flight,
    this.onPullUp,
    this.cardKey,
    this.verticalKey,
    this.hidden,
    this.tint,
  });

  /// The cover's colours on the card.
  final KFloatingTint? tint;

  static const double height = 72;
  static const double playSize = 44;

  /// Empty strip after Next that belongs to the card: a tap there opens Now
  /// Playing like the other empty areas.
  static const double endPadding = 6;

  final VoidCallback onOpen;
  final VoidCallback onOpenQueue;

  /// Where flights start from and return to; pieces are hidden while flying.
  final FlightSource? flight;

  /// Set by the panel host: a drag up on the card feeds this drag directly.
  final KPullDrag Function()? onPullUp;

  /// Placed on the card's [KFloatingBlock] so the panel host can read its rect.
  final GlobalKey? cardKey;

  /// Used instead of a private key when the panel host drives [MiniPlayerVerticalState.dip].
  final GlobalKey<MiniPlayerVerticalState>? verticalKey;

  /// While true the card paints with opacity 0 (still laid out, still holding
  /// the active finger).
  final ValueListenable<bool>? hidden;

  @override
  ConsumerState<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends ConsumerState<MiniPlayer> {
  final _carousel = GlobalKey<MiniPlayerCarouselState>();
  final _vertical = GlobalKey<MiniPlayerVerticalState>();
  KPullDrag? _pull;
  double _sent = 0;

  GlobalKey<MiniPlayerVerticalState> get _verticalKey =>
      widget.verticalKey ?? _vertical;

  void _toBubble() {
    ref.read(bubbleButtonsProvider.notifier).set(BubbleButtons.none);
    ref
        .read(smallPlayerSwapProvider.notifier)
        .start(
          SmallPlayer.bubble,
          animate: !MediaQuery.disableAnimationsOf(context),
        );
  }

  void _onLongPress(Offset at) {
    if (MiniPlayerBody.holdsCover(at, MiniPlayer.height)) {
      _toBubble();
    } else {
      widget.onOpenQueue();
    }
  }

  void _onLock(MiniDragLock lock) {
    if (lock == MiniDragLock.x) {
      _carousel.currentState?.dragStart();
    } else if (lock == MiniDragLock.up) {
      _carousel.currentState?.settleImmediately();
      final start = widget.onPullUp;
      if (start != null) {
        _pull = start();
        _sent = 0;
      }
    } else {
      _verticalKey.currentState?.lock(lock);
    }
  }

  void _onDragUpdate(MiniDragLock lock, Offset total) {
    if (lock == MiniDragLock.x) {
      _carousel.currentState?.dragUpdate(total.dx);
    } else if (lock == MiniDragLock.up) {
      final pull = _pull;
      if (pull != null) {
        final delta = -total.dy - _sent;
        pull.update(delta);
        _sent += delta;
      }
    } else {
      _verticalKey.currentState?.update(lock, total.dy);
    }
  }

  void _onDragEnd(MiniDragLock lock, Offset total, Offset velocity) {
    if (lock == MiniDragLock.x) {
      _carousel.currentState?.dragEnd(total.dx, velocity.dx);
    } else if (lock == MiniDragLock.up) {
      final pull = _pull;
      _pull = null;
      if (pull != null) {
        pull.end(-velocity.dy * 1000);
      } else if (-total.dy >= KPanelFeel.commitDistance ||
          -velocity.dy * 1000 >= KPanelFeel.commitFling) {
        widget.onOpen();
      }
    } else {
      _verticalKey.currentState?.end(lock, total.dy, velocity.dy);
    }
  }

  void _onDragCancel(MiniDragLock lock) {
    if (lock == MiniDragLock.up) {
      final pull = _pull;
      _pull = null;
      pull?.cancel();
      return;
    }
    if (!mounted) return;
    if (lock == MiniDragLock.x) {
      _carousel.currentState?.dragCancel();
    } else {
      _verticalKey.currentState?.cancel(lock);
    }
  }

  @override
  void dispose() {
    final pull = _pull;
    _pull = null;
    pull?.cancel();
    super.dispose();
  }

  /// A semantics action runs a player command; a failure is logged, not lost.
  void _command(Future<void> Function(PlayerController) run) {
    run(ref.read(playerControllerProvider))
        .catchError((Object e, StackTrace s) {
          _log.warning('mini player command failed', e, s);
        });
  }

  Widget _piece(FlightPiece piece, Widget child) => widget.flight == null
      ? child
      : FlightPieceHost(source: widget.flight!, piece: piece, child: child);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // Match the card's cover, text and controls at the start of the flight.
    widget.flight?.look = FlightLook(
      title: KMediaCardMetrics.titleStyle(text),
      artist: KMediaCardMetrics.lineStyle(text),
      coverRadius: MiniPlayerBody.coverRadius,
      prominentNext: false,
      playInset: (kMinInteractiveDimension - MiniPlayer.playSize) / 2,
      maxTextScale: MiniPlayerBody.maxTextScale(MiniPlayer.height),
      playIconSize: KIconSize.md,
      nextIconSize: KIconSize.md,
    );
    final l10n = AppLocalizations.of(context);
    final flying = ref.watch(smallPlayerSwapProvider.select((f) => f != null));
    final anchor = ref.watch(smallPlayerAnchorsProvider).card;
    return Semantics(
      container: true,
      label: l10n.playbackPlayer,
      // The long press and the swipes are not reachable by assistive tech:
      // expose their outcomes as actions.
      customSemanticsActions: {
        CustomSemanticsAction(label: l10n.playbackOpenNowPlaying):
            widget.onOpen,
        CustomSemanticsAction(label: l10n.playbackNavQueue): widget.onOpenQueue,
        CustomSemanticsAction(label: l10n.playbackSwitchToBubble): _toBubble,
        CustomSemanticsAction(label: l10n.playbackNext): () =>
            _command((c) => c.next()),
        CustomSemanticsAction(label: l10n.playbackPrevious): () =>
            _command((c) => c.previous()),
        CustomSemanticsAction(label: l10n.playbackStopAndClear): () =>
            _verticalKey.currentState?.stopPlayback(animate: false),
      },
      child: ValueListenableBuilder<bool>(
        valueListenable: widget.hidden ?? _alwaysVisible,
        builder: (_, hidden, child) =>
            Opacity(opacity: hidden || flying ? 0 : 1, child: child),
        child: MiniPlayerVertical(
          key: _verticalKey,
          travel: MiniPlayer.height + KSpace.x2,
          child: KeyedSubtree(
            key: anchor,
            child: KFloatingBlock(
              key: widget.cardKey,
              borderRadius: KRadius.floating,
              tint: widget.tint,
              child: SizedBox(
                height: MiniPlayer.height,
                child: Stack(
                  children: [
                    // The whole card takes the tap and the long press. Play and
                    // Next sit above it and take their own touches first, so
                    // holding either never reaches this layer.
                    Positioned.fill(
                      child: MiniCardLayer(
                        cardHeight: MiniPlayer.height,
                        radius: KRadius.floating,
                        onTap: widget.onOpen,
                        onLongPress: _onLongPress,
                        onLock: _onLock,
                        onUpdate: _onDragUpdate,
                        onEnd: _onDragEnd,
                        onCancel: _onDragCancel,
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: IgnorePointer(
                            child: MiniPlayerCarousel(
                              key: _carousel,
                              cardHeight: MiniPlayer.height,
                              radius: KRadius.floating,
                              flight: widget.flight,
                            ),
                          ),
                        ),
                        _piece(
                          FlightPiece.play,
                          const PlayPauseButton(
                            filled: true,
                            size: MiniPlayer.playSize,
                            iconSize: KIconSize.md,
                          ),
                        ),
                        _piece(
                          FlightPiece.next,
                          const NextButton(iconSize: KIconSize.md),
                        ),
                        const SizedBox(width: MiniPlayer.endPadding),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
