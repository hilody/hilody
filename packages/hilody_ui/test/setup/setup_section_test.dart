import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/nunito.dart';

void main() {
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('heading, caption and rows render ($name)', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          const SetupSection(
            title: Text('Library folders'),
            subtitle: Text('Hilody scans these folders and everything below.'),
            children: [
              ListTile(title: Text('One')),
              ListTile(title: Text('Two')),
            ],
          ),
          brightness: brightness,
          textScale: scale,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Library folders'), findsOneWidget);
      expect(find.text('One'), findsOneWidget);
      expect(find.byType(Divider), findsNothing);
    });
  }

  testWidgets('the heading is a semantics header and the card is tonal', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      host(const SetupSection(title: Text('Look'), children: [Text('row')])),
    );
    expect(
      tester.getSemantics(find.text('Look')),
      matchesSemantics(label: 'Look', isHeader: true),
    );
    final scheme = Theme.of(tester.element(find.text('row'))).colorScheme;
    final card = tester.widget<Material>(
      find
          .ancestor(of: find.text('row'), matching: find.byType(Material))
          .first,
    );
    expect(card.color, scheme.surfaceContainerLow);
    handle.dispose();
  });

  testWidgets('card: false leaves the children without a card', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        const SetupSection(title: Text('A'), card: true, children: [Text('x')]),
      ),
    );
    final withCard = find
        .ancestor(of: find.text('x'), matching: find.byType(Material))
        .evaluate()
        .length;
    await tester.pumpWidget(
      host(
        const SetupSection(
          title: Text('A'),
          card: false,
          children: [Text('x')],
        ),
      ),
    );
    final bare = find
        .ancestor(of: find.text('x'), matching: find.byType(Material))
        .evaluate()
        .length;
    expect(bare, withCard - 1);
  });

  testWidgets('the hint is the heading description and shows an icon button', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        const SetupSection(
          title: Text('Look'),
          hint: 'Applies to every row below.',
          hintTooltip: 'Giải thích',
          children: [Text('row')],
        ),
      ),
    );
    expect(find.byType(KHelpIcon), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Look')),
      matchesSemantics(
        label: 'Look',
        hint: 'Applies to every row below.',
        isHeader: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('without a hint there is no help icon', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(const SetupSection(title: Text('Look'), children: [Text('row')])),
    );
    expect(find.byType(KHelpIcon), findsNothing);
  });

  testWidgets('a long title at 200 % keeps the icon without overflow', (
    tester,
  ) async {
    useWindow(tester, const Size(320, 800));
    await tester.pumpWidget(
      host(
        const SetupSection(
          title: Text('Thư mục nhạc và các thư mục con được quét'),
          hint: 'Ghi chú.',
          hintTooltip: 'Giải thích',
          children: [Text('row')],
        ),
        textScale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(KHelpIcon), findsOneWidget);
  });

  testWidgets(
    'action sits beside the title, under it when large text does not fit',
    (tester) async {
      useWindow(tester, const Size(400, 800));
      Widget section(double scale) => host(
        SetupSection(
          title: const Text('Cập nhật'),
          action: TextButton(onPressed: () {}, child: const Text('Tất cả')),
          children: const [Text('row')],
        ),
        textScale: scale,
      );
      await tester.pumpWidget(section(1));
      final title = tester.getRect(find.text('Cập nhật'));
      var button = tester.getRect(find.byType(TextButton));
      expect(button.left, greaterThan(title.right));
      expect((button.center.dy - title.center.dy).abs(), lessThan(10));
      await tester.pumpWidget(section(1.5));
      button = tester.getRect(find.byType(TextButton));
      expect(
        button.left,
        greaterThan(tester.getRect(find.text('Cập nhật')).right),
      );
      expect(button.right, closeTo(396, 1));
      await tester.pumpWidget(section(2.5));
      final bigTitle = tester.getRect(find.text('Cập nhật'));
      button = tester.getRect(find.byType(TextButton));
      expect(button.top, greaterThanOrEqualTo(bigTitle.bottom - 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a wrapped action drops under the title at 200 % when it does not fit',
    (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          SetupSection(
            title: const Text('Cập nhật'),
            action: Builder(
              builder: (_) => TextButton(
                onPressed: () {},
                child: const Text('Cập nhật tất cả'),
              ),
            ),
            children: const [Text('row')],
          ),
          textScale: 2,
        ),
      );
      final title = tester.getRect(find.text('Cập nhật'));
      final button = tester.getRect(find.byType(TextButton));
      expect(button.top, greaterThanOrEqualTo(title.bottom - 1));
    },
  );

  testWidgets('"update all" fits beside its title on a phone at 150 %', (
    tester,
  ) async {
    await tester.runAsync(loadBundledNunito);
    Future<(Rect, Rect)> rects(double width, double scale) async {
      useWindow(tester, Size(width, 800));
      await tester.pumpWidget(
        host(
          SetupSection(
            title: const Text('Cập nhật (3)'),
            hint: 'Có bản mới',
            hintTooltip: 'Về cập nhật',
            action: TextButton(
              onPressed: () {},
              child: const Text('Cập nhật tất cả (3)'),
            ),
            children: const [Text('row')],
          ),
          textScale: scale,
        ),
      );
      return (
        tester.getRect(find.text('Cập nhật (3)')),
        tester.getRect(find.text('Cập nhật tất cả (3)')),
      );
    }

    // The width a phone of 393 leaves between the page margins.
    var (title, button) = await rects(361, 1.5);
    expect(button.left, greaterThan(title.right));
    expect((button.center.dy - title.center.dy).abs(), lessThan(6));
    expect(button.right, closeTo(361 - 8, 1));
    (title, button) = await rects(280, 2);
    expect(button.top, greaterThanOrEqualTo(title.bottom - 1));
    expect(button.right, closeTo(280 - 8, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an icon action stays beside the title at 200 % text', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        SetupSection(
          title: const Text('Màu'),
          inlineAction: true,
          action: KIconButton(
            icon: KIcons.reset,
            tooltip: 'Đặt lại',
            shape: KIconButtonShape.circle,
            onPressed: () {},
          ),
          children: const [Text('row')],
        ),
        textScale: 2,
      ),
    );
    final title = tester.getRect(find.text('Màu'));
    final button = tester.getRect(find.byType(KIconButton));
    expect(button.left, greaterThan(title.right));
    expect((button.center.dy - title.center.dy).abs(), lessThan(10));
    expect(tester.takeException(), isNull);
  });

  testWidgets('SetupCard holds its children in order', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(const SetupCard(children: [Text('first'), Text('second')])),
    );
    expect(find.byType(SetupCard), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('first')).dy,
      lessThan(tester.getTopLeft(find.text('second')).dy),
    );
  });
}
