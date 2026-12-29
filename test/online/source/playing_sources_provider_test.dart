import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/source/source_list.dart';

SourceRowData _row(
  String id, {
  bool locked = false,
  bool broken = false,
  bool playsMusic = true,
  bool pinned = false,
  int? usedAt,
}) => SourceRowData(
  installId: id,
  name: id,
  capabilities: null,
  locked: locked,
  pinned: pinned,
  usedAt: usedAt == null ? null : DateTime.fromMillisecondsSinceEpoch(usedAt),
  isCurrent: false,
  broken: broken,
  playsMusic: playsMusic,
);

void main() {
  test('only sources that can play, recent then last used then oldest', () {
    final ids = playingSourceRows(
      [
        _row('pinned', pinned: true),
        _row('old-use', usedAt: 1),
        _row('view', playsMusic: false, usedAt: 9),
        _row('locked', locked: true),
        _row('broken', broken: true),
        _row('new-use', usedAt: 2),
        _row('second'),
        _row('first', usedAt: 1),
      ],
      installOrder: [
        'pinned',
        'old-use',
        'view',
        'locked',
        'broken',
        'new-use',
        'second',
        'first',
      ],
      recent: ['view', 'first', 'second'],
    ).map((r) => r.installId);
    expect(ids, ['first', 'second', 'new-use', 'old-use', 'pinned']);
  });
}
