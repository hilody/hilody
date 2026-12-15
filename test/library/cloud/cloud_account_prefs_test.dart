import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/cloud/cloud_account_prefs.dart';

void main() {
  const initial = CloudAccountPrefs();
  test(
    'selection survives playback and removal chooses most recent live account',
    () {
      const ids = ['c', 'b', 'a'];
      expect(initial.viewing('w', []), isNull);
      expect(initial.viewing('w', ids), 'c');
      final prefs = initial
          .select('w', 'a', 1)
          .touch('b', 2)
          .select('s', 'other', 3);
      expect(prefs.viewing('w', ids), 'a');
      expect(prefs.viewing('s', ['a', 'other']), 'other');
      expect(prefs.sorted(ids), ['b', 'a', 'c']);
      expect(prefs.viewing('w', ['c', 'b']), 'b');
      final saved = CloudAccountPrefs.decode(prefs.toJson())
          .prune({'b', 'c', 'other'});
      expect(saved.view, {'s': 'other'});
      expect(saved.used, {'b': 2, 'other': 3});
      expect(saved.viewing('w', ['c', 'b']), 'b');
      expect(initial.used, isEmpty);
    },
  );
  test('bad settings reset both maps', () {
    for (final bad in [
      null,
      1,
      {
        'used': {'a': 'x'},
        'view': {'w': 'a'},
      },
      {
        'used': {'a': 1},
        'view': {'w': true},
      },
    ]) {
      expect(CloudAccountPrefs.decode(bad).toJson(), initial.toJson());
    }
  });
}
