import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/playback/domain/play_intent.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/desktop_now_playing_host.dart';

/// Space on a focused choice selects it, and never plays or pauses.
typedef _Build = Widget Function(VoidCallback onChoose);

final _choices = <String, (_Build, String)>{
  'segmented': (
    (choose) => KSegmented<int>(
      segments: const [
        KSegment(value: 1, label: 'One'),
        KSegment(value: 2, label: 'Two'),
      ],
      value: 1,
      onChanged: (_) => choose(),
    ),
    'Two',
  ),
  'chip': ((choose) => KChip(label: const Text('Chip'), onTap: choose), 'Chip'),
  'selection row': (
    (choose) =>
        SelectionRow(title: const Text('Row'), selected: false, onTap: choose),
    'Row',
  ),
};

Future<void> _space(WidgetTester tester, DesktopHost host) async {
  await tester.runAsync(() async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await host.h.settle();
  });
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  for (final e in _choices.entries) {
    testWidgets('page: Space on a focused ${e.key} chooses it, no play/pause', (
      tester,
    ) async {
      var chosen = 0;
      final host = await pumpDesktopShell(
        tester,
        routes: [
          GoRoute(
            path: '/choice',
            builder: (_, _) => Center(child: e.value.$1(() => chosen++)),
          ),
        ],
      );
      host.routerRef.go('/choice');
      await tester.pumpAndSettle();
      Focus.of(tester.element(find.text(e.value.$2))).requestFocus();
      await tester.pump();
      expect(host.h.c.intent, PlayIntent.paused);

      await _space(tester, host);
      expect(host.h.c.intent, PlayIntent.paused);
      expect(chosen, 1);
    });
  }
}
