import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/info/k_overlay_page_frames.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

const _long = 'Bài hát tên rất dài để thử chữ tiếng Việt có dấu chồng';

Widget _bar() => KListSortFilterBar(
  leading: const Text('695 người'),
  sortLabel: 'Ngày sửa',
  ascending: true,
  onSortPressed: (_) {},
  onReverse: () {},
  reverseTooltip: 'r',
  filterOpen: false,
  onFilterToggle: () {},
  filterTooltip: 'f',
);

void main() {
  Future<void> pump(WidgetTester t, double scale, Widget child) async {
    useWindow(t, const Size(360, 800));
    await t.pumpWidget(host(child, textScale: scale));
    expect(t.takeException(), isNull);
  }

  test('the threshold is 150 %', () {
    expect(isBigText(const TextScaler.linear(1.45)), isFalse);
    expect(isBigText(const TextScaler.linear(1.5)), isTrue);
  });

  testWidgets('cards: wider and two title lines from 150 %', (t) async {
    double width(double s) =>
        KLayout.shelfCard(FormFactor.mobile, TextScaler.linear(s));
    expect(width(1.3), 128);
    expect(width(1.5), 160);
    for (final (scale, lines) in [(1.3, 1), (2.0, 2)]) {
      for (final filled in [false, true]) {
        final extent = KGridCard.footerExtent(
          TextScaler.linear(scale),
          filled: filled,
        );
        await pump(
          t,
          scale,
          Center(
            child: SizedBox(
              width: width(scale),
              height: width(scale) + extent,
              child: KGridCard(
                filled: filled,
                title: _long,
                subtitle: 'Adele',
                coverBuilder: (_, _) => const SizedBox(),
              ),
            ),
          ),
        );
        final title = t.getSize(find.text(_long)).height;
        final one = t.getSize(find.text('Adele')).height;
        expect(title > one * 1.5, lines == 2, reason: '$scale $filled');
      }
    }
  });

  testWidgets('grid: card tiles widen from 150 %', (t) async {
    for (final (scale, columns) in [(1.0, 2), (2.0, 1)]) {
      await pump(
        t,
        scale,
        CustomScrollView(
          slivers: [
            KCollectionGrid(
              itemCount: 2,
              mobileMinTileWidth: 150,
              desktopMinTileWidth: 200,
              itemBuilder: (_, i) => SizedBox(key: ValueKey(i)),
            ),
          ],
        ),
      );
      final a = t.getTopLeft(find.byKey(const ValueKey(0)));
      final b = t.getTopLeft(find.byKey(const ValueKey(1)));
      expect(a.dy == b.dy, columns == 2);
    }
  });

  testWidgets('count row: sort group takes a second line at the end', (
    t,
  ) async {
    await pump(t, 1.0, Column(children: [_bar()]));
    expect(t.getSize(find.byType(KListSortFilterBar)).height, 40);
    await pump(t, 2.0, Column(children: [_bar()]));
    final count = t.getRect(find.text('695 người'));
    final sort = t.getRect(find.text('Ngày sửa'));
    expect(sort.top, greaterThanOrEqualTo(count.bottom));
    expect(t.getRect(find.byType(KTonalToggleButton)).right, 360);
  });

  testWidgets('the sort name is whole on its own line', (t) async {
    useWindow(t, const Size(360, 800));
    await t.pumpWidget(host(Column(children: [_bar()]), textScale: 2));
    final name = t.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('Ngày sửa'),
        matching: find.byType(RichText),
      ),
    );
    expect(name.didExceedMaxLines, isFalse);
  });

  testWidgets('page title stops growing at 150 %', (t) async {
    double height(Finder f) => t.getSize(f).height;
    await pump(t, 1.5, const Column(children: [PageHeader(title: 'Ab')]));
    final capped = height(find.text('Ab'));
    await pump(t, 2.0, const Column(children: [PageHeader(title: 'Ab')]));
    expect(height(find.text('Ab')), capped);
  });

  testWidgets('a full page frame title stops growing at 150 %', (t) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    Widget frame() => KOverlayPageFrame(
      headerNode: node,
      title: 'Ab',
      actions: const [],
      closeTooltip: 'c',
      onClose: () {},
      body: const SizedBox(),
    );
    await pump(t, 1.5, frame());
    final capped = t.getSize(find.text('Ab')).height;
    await pump(t, 2.0, frame());
    expect(t.getSize(find.text('Ab')).height, capped);
  });

  testWidgets('field: whole error, counter on its own line', (t) async {
    const error = 'Tên không được để trống, hãy nhập ít nhất một ký tự nhé';
    await pump(
      t,
      2.0,
      Builder(
        builder: (context) => TextField(
          decoration: kCountedDecoration(
            context,
            const InputDecoration(labelText: 'Tên'),
            error: error,
            counter: '0 / 200',
          ),
        ),
      ),
    );
    expect(
      t.getRect(find.text('0 / 200')).top,
      greaterThanOrEqualTo(t.getRect(find.text(error)).bottom),
    );
    expect(t.getSize(find.text(error)).width, greaterThan(250));
  });

  testWidgets('text field row keeps its counter under the error', (t) async {
    final c = TextEditingController(text: 'abc');
    addTearDown(c.dispose);
    await pump(
      t,
      2.0,
      KTextFieldRow(
        controller: c,
        label: 'Tên',
        maxLength: 40,
        error: 'Trùng tên',
      ),
    );
    expect(
      t.getRect(find.text('3 / 40')).top,
      greaterThanOrEqualTo(t.getRect(find.text('Trùng tên')).bottom),
    );
    await pump(
      t,
      1.0,
      KTextFieldRow(
        controller: c,
        label: 'Tên',
        maxLength: 40,
        error: 'Trùng tên',
      ),
    );
    expect(find.text('3 / 40'), findsNothing);
  });

  testWidgets('a dimmed + menu pill keeps a solid ground', (t) async {
    final menu = KFabMenuController();
    addTearDown(menu.dispose);
    await pump(
      t,
      1.0,
      KFabMenu(
        controller: menu,
        openTooltip: 'o',
        closeTooltip: 'c',
        items: const [
          KFabMenuItem(icon: KIcons.add, label: 'Soon', enabled: false),
        ],
        child: const SizedBox.expand(),
      ),
    );
    menu.open();
    await t.pumpAndSettle();
    final scheme = Theme.of(t.element(find.text('Soon'))).colorScheme;
    final ground = t.widget<Material>(
      find
          .ancestor(of: find.text('Soon'), matching: find.byType(Material))
          .first,
    );
    expect(ground.color, scheme.surfaceContainerHighest);
    expect(
      t.widget<Text>(find.text('Soon')).style!.color,
      scheme.onSurface.withValues(alpha: 0.38),
    );
    // Nothing fades the whole pill, ground included.
    expect(
      find.ancestor(
        of: find.text('Soon'),
        matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity < 1),
      ),
      findsNothing,
    );
  });

  testWidgets('a grid narrower than its padding lays out', (t) async {
    await pump(
      t,
      1.0,
      Center(
        child: SizedBox(
          width: 10,
          child: CustomScrollView(
            slivers: [
              KCollectionGrid(
                itemCount: 1,
                maxTileWidth: 100,
                itemBuilder: (_, _) => const SizedBox(),
              ),
            ],
          ),
        ),
      ),
    );
  });
}
