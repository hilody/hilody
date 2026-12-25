import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

void main() {
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('renders ($name)', (tester) async {
      useWindow(tester, const Size(360, 800));
      await tester.pumpWidget(
        host(
          const ProgressNoticeCard(
            icon: KIcons.rescan,
            title: Text('Scanning the library'),
            subtitle: Text('Reading tags and covers · 120 / 242 songs'),
            progress: 0.5,
          ),
          brightness: brightness,
          textScale: scale,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Scanning the library'), findsOneWidget);
    });
  }

  testWidgets('shows the progress value, clamped', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        const ProgressNoticeCard(
          icon: KIcons.rescan,
          title: Text('t'),
          progress: 1.7,
        ),
      ),
    );
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      1.0,
    );
  });

  testWidgets('null progress is indeterminate', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(const ProgressNoticeCard(icon: KIcons.rescan, title: Text('t'))),
    );
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      isNull,
    );
    // Stop the indeterminate animation before the test ends.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an unknown total stands still with animations off', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        const ProgressNoticeCard(icon: KIcons.rescan, title: Text('t')),
        reduceMotion: true,
      ),
    );
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      KProgressBar.stillFill,
    );
  });

  testWidgets('a finished notice has no bar', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        const ProgressNoticeCard(
          icon: KIcons.select,
          title: Text('Added 242 songs'),
          subtitle: Text('186 albums · 142 artists'),
          showBar: false,
        ),
      ),
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('is a live region', (tester) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        const ProgressNoticeCard(
          icon: KIcons.rescan,
          title: Text('Scanning'),
          showBar: false,
        ),
      ),
    );
    expect(
      tester.getSemantics(find.text('Scanning')),
      matchesSemantics(label: 'Scanning', isLiveRegion: true),
    );
    handle.dispose();
  });

  testWidgets('the error tone colours the icon, not the card', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        const ProgressNoticeCard(
          icon: KIcons.errorCircle,
          title: Text('Failed'),
          showBar: false,
          tone: ProgressNoticeTone.error,
        ),
      ),
    );
    final scheme = Theme.of(tester.element(find.text('Failed'))).colorScheme;
    expect(tester.widget<Icon>(find.byType(Icon)).color, scheme.error);
    expect(
      tester
          .widget<Material>(
            find
                .ancestor(
                  of: find.text('Failed'),
                  matching: find.byType(Material),
                )
                .first,
          )
          .color,
      scheme.surfaceContainerHigh,
    );
  });

  testWidgets('the alert tone is an errorContainer card with its actions '
      'under the text', (tester) async {
    useWindow(tester, const Size(400, 800));
    var later = 0;
    var grant = 0;
    await tester.pumpWidget(
      host(
        ProgressNoticeCard(
          icon: KIcons.permissionMissing,
          title: const Text('No access'),
          subtitle: const Text('Turn the permission back on'),
          showBar: false,
          tone: ProgressNoticeTone.alert,
          actions: [
            TextButton(onPressed: () => later++, child: const Text('Later')),
            FilledButton(onPressed: () => grant++, child: const Text('Grant')),
          ],
        ),
      ),
    );
    final scheme = Theme.of(tester.element(find.text('No access'))).colorScheme;
    expect(
      tester
          .widget<Material>(
            find
                .ancestor(
                  of: find.text('No access'),
                  matching: find.byType(Material),
                )
                .first,
          )
          .color,
      scheme.errorContainer,
    );
    expect(
      tester.getTopLeft(find.text('Later')).dy,
      greaterThan(
        tester.getBottomLeft(find.text('Turn the permission back on')).dy,
      ),
    );
    await tester.tap(find.text('Later'));
    await tester.tap(find.text('Grant'));
    expect((later, grant), (1, 1));
  });
}
