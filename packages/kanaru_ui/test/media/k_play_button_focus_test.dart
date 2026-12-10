import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

/// Tabbing through [KIconButton, KPlayButton, KIconButton]: the play button is
/// one traversal stop, takes focus, and shows its ring while loading.
void main() {
  for (final filled in [true, false]) {
    for (final loading in [true, false]) {
      testWidgets('${filled ? 'filled' : 'plain'}, loading $loading: '
          'one Tab stop, focused, ring', (tester) async {
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        addTearDown(
          () => FocusManager.instance.highlightStrategy =
              FocusHighlightStrategy.automatic,
        );
        await tester.pumpWidget(
          host(
            FocusTraversalGroup(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  KIconButton(
                    icon: Icons.shuffle,
                    tooltip: 'a',
                    onPressed: () {},
                  ),
                  KPlayButton(
                    playing: true,
                    loading: loading,
                    filled: filled,
                    iconSize: 32,
                    tooltip: 'Tạm dừng',
                    onPressed: () {},
                  ),
                  KIconButton(
                    icon: Icons.skip_next,
                    tooltip: 'b',
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
        );
        bool onPlay() {
          final ctx = FocusManager.instance.primaryFocus?.context;
          if (ctx == null) return false;
          return find
              .ancestor(
                of: find.byElementPredicate((e) => e == ctx),
                matching: find.byType(KPlayButton),
              )
              .evaluate()
              .isNotEmpty;
        }

        var laps = 0;
        var seen = 0;
        for (var i = 0; i < 3; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          if (onPlay()) {
            seen++;
            if (loading) {
              final scheme = Theme.of(tester.element(find.byType(KPlayButton)))
                  .colorScheme;
              final rings = find
                  .descendant(
                    of: find.byType(KPlayButton),
                    matching: find.byWidgetPredicate(
                      (w) =>
                          w is DecoratedBox &&
                          w.decoration is BoxDecoration &&
                          (w.decoration as BoxDecoration).shape ==
                              BoxShape.circle &&
                          (w.decoration as BoxDecoration).border?.top.color ==
                              scheme.onSurface,
                    ),
                  )
                  .evaluate();
              expect(rings, hasLength(1), reason: 'ring while focused');
            }
          }
          laps++;
        }
        expect(seen, 1, reason: 'one stop on the play button in $laps tabs');
      });
    }
  }
}
