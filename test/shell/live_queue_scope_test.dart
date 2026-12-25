import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/saved_queues/live_queue_row.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/shell/state/right_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';

/// Records the call: with no song the panel closes again at once.
class _SpyPanel extends NowPlayingPanel {
  var queueOpens = 0;

  @override
  void openQueue() => queueOpens++;
}

void main() {
  for (final mobile in [true, false]) {
    testWidgets(
      'what the Queue page row opens, ${mobile ? 'mobile' : 'desktop'}',
      (t) async {
        final panel = _SpyPanel();
        final c = await pumpHilodyApp(
          t,
          width: mobile ? 400 : 1280,
          overrides: [nowPlayingPanelProvider.overrideWith(() => panel)],
        );
        LiveQueueScope.of(t.element(find.byType(Scaffold).last))!();
        expect(panel.queueOpens, mobile ? 1 : 0);
        expect(
          c.read(rightPanelProvider),
          mobile ? RightPanelKind.closed : RightPanelKind.queue,
        );
        await t.pumpAndSettle();
        // Unmount, so no query timer is left.
        await t.pumpWidget(const SizedBox());
        c.dispose();
        await t.pump(const Duration(milliseconds: 1));
      },
    );
  }
}
