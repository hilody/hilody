import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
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
}
