import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../playback/state/now_playing_panel.dart';
import '../../../../playback/ui/flight_source.dart';
import '../../../settings/state/app_color_tint.dart';
import '../queue_host.dart';
import '../queue_panel.dart';
import 'shared_flight.dart';

/// The queue owns the strip and keeps its list mounted throughout a pull.
class QueueStage extends ConsumerStatefulWidget {
  const QueueStage({
    super.key,
    required this.value,
    required this.flight,
    required this.onStart,
    required this.onClose,
    this.pageLook,
  });
  final Animation<double> value;

  /// How the page under the queue draws its cover, read along the way.
  final FlightLook? Function()? pageLook;

  /// Null while the shell flies the mini player straight to the strip.
  final FlightSource? flight;
  final KPullDrag Function() onStart;
  final VoidCallback onClose;

  @override
  ConsumerState<QueueStage> createState() => _QueueStageState();
}

class _QueueStageState extends ConsumerState<QueueStage> {
  KPullDrag _start() => widget.onStart();
  void _close() => widget.onClose();
  Widget _handle(Widget child) => KPullArea(onStart: _start, child: child);

  late final Widget _sheet = KPullScope(
    onStart: _start,
    child: _Sheet(handle: _handle, onClose: _close),
  );

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    final tint = watchNowPlayingTint(ref, Theme.of(context).colorScheme);
    final progress = value.drive(QueueProgress());
    return KFlightStage(
      builder: (context, strip, size) {
        final geometry = KPanelGeometry(
          window: size,
          topInset: strip.topInset,
          radiusOpen: 0,
          radiusCollapsed: 0,
        );
        final travel = geometry.dpPerStep(1).clamp(0.0, size.height);
        return Material(
          type: MaterialType.transparency,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The page shows beside the capped sheet: a tap there closes,
              // a pull drags, like the scrim of any other sheet.
              if (size.width > KLayout.sheet)
                AnimatedBuilder(
                  animation: value,
                  builder: (_, child) =>
                      IgnorePointer(ignoring: value.value <= 1, child: child),
                  child: _handle(
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: _close,
                    ),
                  ),
                ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: strip.height,
                child: _handle(
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _close,
                    child: FadeTransition(
                      opacity: value.drive(_StripGround(widget.pageLook)),
                      child: CoverTintBackground(
                        palette: tint.palette,
                        loading: tint.loading,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: travel,
                child: AnimatedBuilder(
                  animation: value,
                  builder: (_, child) => Transform.translate(
                    offset: Offset(
                      0,
                      geometry.sheetTopAt(value.value) - strip.height,
                    ),
                    child: child,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: KLayout.sheet,
                      ),
                      child: _sheet,
                    ),
                  ),
                ),
              ),
              if (widget.flight case final source?)
                AnimatedBuilder(
                  animation: value,
                  builder: (_, child) =>
                      value.value <= 1 ? const SizedBox.shrink() : child!,
                  child: KSharedFlight(
                    progress: progress,
                    layers: queueFlightLayers(
                      source,
                      strip,
                      onTapPiece: _close,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.handle, required this.onClose});

  final Widget Function(Widget child) handle;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final panel = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(nowPlayingPanelProvider.notifier);
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: KRadius.xl.topLeft),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          handle(
            SizedBox(
              height: KSpace.x6,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.onSurfaceVariant
                        .withValues(alpha: 0.4),
                    borderRadius: KRadius.full,
                  ),
                  child: const SizedBox(width: KSpace.x8, height: 4),
                ),
              ),
            ),
          ),
          Expanded(
            child: QueuePanel(
              host: QueueHost.sheet,
              onClose: onClose,
              onEmptied: panel.close,
              beforeNavigate: panel.close,
              headWrapper: handle,
            ),
          ),
        ],
      ),
    );
  }
}

/// Maps panel travel to the strip flight, including a direct opening from the card.
class QueueProgress extends Animatable<double> {
  @override
  double transform(double t) => (t - 1).clamp(0.0, 1.0);
}

/// The strip's ground comes in with the way to the queue; over a record or a
/// stage, only once that has gone, or its edge would cross it.
class _StripGround extends Animatable<double> {
  _StripGround(this.pageLook);

  final FlightLook? Function()? pageLook;

  @override
  double transform(double t) {
    final p = QueueProgress().transform(t);
    if (!(pageLook?.call()?.coverOnRecord ?? false)) return p;
    return ((p - recordFadeShare) / (1 - recordFadeShare)).clamp(0.0, 1.0);
  }
}
