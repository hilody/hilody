import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// Rows kept above the current one when the list scrolls to it, so the last
/// played row shows above.
const int queueLeadRows = 1;

/// Scroll offset that puts row [index] near the top, one played row above.
double queueOffsetFor(int index, double extent) =>
    ((index - queueLeadRows) * extent).clamp(0, double.infinity);

/// The round "Go to current track" button at the bottom right of the list.
/// Shown only while the current row is out of view; the arrow points the way.
/// Rebuilds only when the side changes, not on every scroll event.
class QueueLocateButton extends StatefulWidget {
  const QueueLocateButton({
    super.key,
    required this.controller,
    required this.currentIndex,
    required this.extent,
  });

  final ScrollController controller;
  final int? currentIndex;
  final double extent;

  @override
  State<QueueLocateButton> createState() => QueueLocateButtonState();
}

class QueueLocateButtonState extends State<QueueLocateButton> {
  KLocateSide _side = KLocateSide.none;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(recompute);
    WidgetsBinding.instance.addPostFrameCallback((_) => recompute());
  }

  @override
  void didUpdateWidget(QueueLocateButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(recompute);
      widget.controller.addListener(recompute);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => recompute());
  }

  @override
  void dispose() {
    widget.controller.removeListener(recompute);
    super.dispose();
  }

  /// Works out the side from the scroll position; called on scroll, on
  /// resize and when the current row changes.
  void recompute() {
    if (!mounted) return;
    final c = widget.controller;
    final cur = widget.currentIndex;
    var side = KLocateSide.none;
    if (cur != null && c.hasClients) {
      final top = cur * widget.extent;
      final bottom = top + widget.extent;
      final p = c.position;
      if (bottom <= p.pixels) {
        side = KLocateSide.above;
      } else if (top >= p.pixels + p.viewportDimension) {
        side = KLocateSide.below;
      }
    }
    if (side != _side) setState(() => _side = side);
  }

  void _go() {
    final cur = widget.currentIndex;
    if (cur == null || !widget.controller.hasClients) return;
    final max = widget.controller.position.maxScrollExtent;
    final target = queueOffsetFor(cur, widget.extent).clamp(0.0, max);
    // `ScrollController.animateTo` asserts a duration above zero.
    if (MediaQuery.disableAnimationsOf(context)) {
      widget.controller.jumpTo(target);
      return;
    }
    widget.controller.animateTo(
      target,
      duration: KMotion.slow,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return KLocateButton(
      side: _side,
      tooltip: AppLocalizations.of(context).playbackQueueLocate,
      onPressed: _go,
    );
  }
}
