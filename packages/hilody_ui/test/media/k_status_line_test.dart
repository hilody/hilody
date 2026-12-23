import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/nunito.dart';

Widget _line({
  String text = 'No lyrics found',
  String? action = 'Retry',
  double width = 364,
  double scale = 1,
  bool centered = false,
  Widget? leading,
}) => host(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: KStatusLine(
        text: text,
        action: action,
        centered: centered,
        leading: leading,
      ),
    ),
  ),
  textScale: scale,
);

void main() {
  setUpAll(loadBundledNunito);
  testWidgets('compact: the secondary button stands at the end, as high as '
      'the block', (tester) async {
    var hidden = 0;
    await tester.pumpWidget(
      host(
        Center(
          child: SizedBox(
            width: 297,
            height: 56,
            child: KStatusLine(
              text: 'Lyrics are off for this song',
              action: 'Turn on',
              compact: true,
              secondaryAction: (
                text: 'Hide',
                label: 'Hide lyrics',
                icon: KIcons.eyeOff,
                onPressed: () => hidden++,
              ),
            ),
          ),
        ),
      ),
    );
    final box = tester.getRect(find.byType(KStatusLine));
    final button = tester.getRect(find.byType(KPressDim));
    expect(button.height, 56);
    expect(button.width, greaterThanOrEqualTo(48));
    expect(button.right, box.right);
    expect(
      tester.getRect(find.text('Turn on')).top,
      greaterThanOrEqualTo(
        tester.getRect(find.text('Lyrics are off for this song')).bottom,
      ),
    );
    await tester.tapAt(Offset(button.center.dx, box.top + 1));
    expect(hidden, 1);
    expect(tester.takeException(), isNull);
  });
  testWidgets('the text takes the size of the theme role', (tester) async {
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => Theme(
            data: Theme.of(context).copyWith(
              textTheme: Theme.of(context).textTheme
                  .copyWith(bodyMedium: const TextStyle(fontSize: 17)),
            ),
            child: const KStatusLine(text: 'No lyrics', action: 'Retry'),
          ),
        ),
      ),
    );
    for (final text in ['No lyrics', 'Retry']) {
      expect(tester.widget<Text>(find.text(text)).style!.fontSize, 17);
    }
  });
  for (final (scale, height, target) in [
    (1.0, 68.0, 48.0),
    (2.0, 104.0, 64.0),
  ]) {
    testWidgets('secondary action below the sentence at scale $scale', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          Center(
            child: SizedBox(
              width: 264,
              child: KStatusLine(
                text: 'Lyrics are off for this song',
                action: 'Turn on',
                centered: true,
                secondaryAction: (
                  text: 'Hide',
                  label: 'Hide lyrics',
                  icon: KIcons.eyeOff,
                  onPressed: () {},
                ),
              ),
            ),
          ),
          textScale: scale,
        ),
      );
      expect(tester.getSize(find.byType(KStatusLine)).height, height);
      expect(tester.getSize(find.byType(KPressDim)).height, target);
    });
  }

  testWidgets('is 32 high at 100 % and grows with the text', (tester) async {
    await tester.pumpWidget(_line());
    expect(tester.getSize(find.byType(KStatusLine)).height, 32);
    await tester.pumpWidget(_line(scale: 2));
    expect(tester.getSize(find.byType(KStatusLine)).height, greaterThan(32));
  });

  testWidgets('it is named "text. action" and is not a button itself', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_line());
    expect(find.bySemanticsLabel('No lyrics found. Retry'), findsOneWidget);
    expect(
      tester.getSemantics(find.byType(KStatusLine)),
      isNot(isSemantics(isButton: true)),
    );
    handle.dispose();
  });

  for (final (width, scale) in [(364.0, 1.0), (264.0, 1.0), (264.0, 2.0)]) {
    testWidgets('long text is cut, the action stays whole '
        '($width dp, $scale x)', (tester) async {
      await tester.pumpWidget(
        _line(
          text: 'A very long state sentence that cannot fit in one row',
          width: width,
          scale: scale,
          leading: const Icon(Icons.info),
        ),
      );
      expect(tester.takeException(), isNull);
      final action = tester.getRect(find.text('Retry'));
      final row = tester.getRect(find.byType(KStatusLine));
      expect(action.right, lessThanOrEqualTo(row.right));
      expect(action.left, greaterThanOrEqualTo(row.left));
      final text = tester.widget<Text>(
        find.textContaining('A very long state'),
      );
      expect(text.overflow, TextOverflow.ellipsis);
      expect(text.maxLines, 1);
    });
  }

  testWidgets('centered content sits in the middle of a wide row', (
    tester,
  ) async {
    await tester.pumpWidget(_line(centered: true));
    final row = tester.getRect(find.byType(KStatusLine));
    final text = tester.getRect(find.text('No lyrics found'));
    final action = tester.getRect(find.text('Retry'));
    final content = text.expandToInclude(action);
    expect(content.center.dx, closeTo(row.center.dx, 12));
  });

  testWidgets('no action: only the text', (tester) async {
    await tester.pumpWidget(_line(action: null));
    expect(find.text('Retry'), findsNothing);
    expect(find.text('No lyrics found'), findsOneWidget);
  });

  testWidgets('a leading icon takes the size and colour of the row', (
    tester,
  ) async {
    await tester.pumpWidget(_line(leading: const Icon(Icons.info)));
    final icon = find.byIcon(Icons.info);
    final theme = IconTheme.of(tester.element(icon));
    expect(theme.size, 18);
    expect(
      theme.color,
      Theme.of(tester.element(icon)).colorScheme.onSurfaceVariant,
    );
  });

  testWidgets('an action wider than the row shrinks to fit, uncut', (
    tester,
  ) async {
    await tester.pumpWidget(
      _line(
        width: 240,
        scale: 2,
        action: 'Search for it online',
        leading: const Icon(Icons.info),
      ),
    );
    expect(tester.takeException(), isNull);
    final row = tester.getRect(find.byType(KStatusLine));
    expect(
      tester.getRect(find.text('Search for it online')).right,
      lessThanOrEqualTo(row.right),
    );
  });
}
