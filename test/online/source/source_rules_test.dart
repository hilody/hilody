import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/domain/source/source_labels.dart';
import 'package:kanaru/src/online/domain/source/source_list.dart';
import 'package:kanaru/src/online/domain/source/source_prefs.dart';

SourceEntry _e(String id, {bool broken = false}) =>
    SourceEntry(installId: id, name: id.toUpperCase(), broken: broken);

OnlineSourcesView _build(
  List<String> ids, {
  OnlineSourcePrefs prefs = const OnlineSourcePrefs(),
  bool unlocked = true,
  Set<String> missing = const {},
  List<String> recent = const [],
}) => buildSourceList(
  entries: [for (final i in ids) _e(i)],
  missing: missing,
  unlocked: unlocked,
  prefs: prefs,
  recent: recent,
);

List<String> _order(OnlineSourcesView v) => [
  for (final r in v.rows) r.installId,
];

void main() {
  group('order', () {
    test(
      'current, then pinned, then rest; used desc, never used by install',
      () {
        final v = _build(
          ['a', 'b', 'c', 'd', 'e'],
          recent: ['d'],
          prefs: OnlineSourcePrefs(
            usedAtMs: {'b': 10, 'c': 20, 'e': 5},
            pins: const ['e'],
          ),
        );
        // d current; e pinned; then c (20), b (10), a never used.
        expect(_order(v), ['d', 'e', 'c', 'b', 'a']);
        expect(v.currentId, 'd');
      },
    );

    test('never-used rows keep install order', () {
      expect(_order(_build(['a', 'b', 'c'])), ['a', 'b', 'c']);
    });

    test('locked rows keep their place', () {
      final v = _build(
        ['a', 'b', 'c'],
        unlocked: false,
        prefs: OnlineSourcePrefs(usedAtMs: {'c': 9}),
      );
      expect(v.rows.map((r) => r.locked), [false, true, false]);
      expect(_order(v), ['a', 'c', 'b']);
    });

    test('lock set is the Free rule: the oldest two with a folder hold', () {
      final v = _build(['a', 'b', 'c'], unlocked: false, missing: {'a'});
      expect(v.lockedIds, {'a'});
      expect(v.currentId, 'b');
    });

    test('a current source without its folder stays current under Free', () {
      final v = _build(
        ['a', 'b'],
        unlocked: false,
        missing: {'a'},
        recent: ['a', 'b'],
      );
      expect(v.lockedIds, isEmpty);
      expect(v.currentId, 'a');
      expect(v.rows.firstWhere((r) => r.installId == 'a').broken, isTrue);
    });

    test('two sources are never locked under Free', () {
      final v = _build(['a', 'b'], unlocked: false);
      expect(v.lockedIds, isEmpty);
      expect(v.rows.map((r) => r.locked), [false, false]);
    });
  });

  group('last-used sources hold the Free slots', () {
    test('a recent source with a folder holds a slot, the third is locked', () {
      final v = _build(['a', 'b', 'c'], unlocked: false, recent: ['b']);
      expect(v.lockedIds, {'c'});
      expect(v.currentId, 'b');
      final two = _build(['a', 'b', 'c'], unlocked: false, recent: ['c', 'b']);
      expect(two.lockedIds, {'a'});
      expect(two.currentId, 'c');
    });

    test('lapse keeps the two last used sources working', () {
      const ids = ['a', 'b', 'c', 'd', 'e'];
      final pro = _build(ids, recent: ['e', 'd']);
      expect(pro.currentId, 'e');
      expect(pro.lockedIds, isEmpty);
      final lapsed = _build(ids, unlocked: false, recent: ['e', 'd']);
      expect(lapsed.currentId, 'e');
      expect(lapsed.lockedIds, {'a', 'b', 'c'});
      final back = _build(ids, recent: ['e', 'd']);
      expect(back.lockedIds, isEmpty);
    });

    test('a recent source without a folder or not installed gives way', () {
      expect(
        _build(
          ['a', 'b', 'c'],
          unlocked: false,
          missing: {'b'},
          recent: ['b'],
        ).lockedIds,
        {'b'},
      );
      expect(
        _build(['a', 'b', 'c'], unlocked: false, recent: ['gone']).lockedIds,
        {'c'},
      );
    });
  });

  group('current', () {
    test('stored current is used when listed and unlocked', () {
      expect(_build(['a', 'b'], recent: ['b']).currentId, 'b');
    });

    test(
      'removed current falls to the first by pins then use then install',
      () {
        final v = _build(
          ['a', 'b', 'c'],
          recent: ['gone'],
          prefs: OnlineSourcePrefs(usedAtMs: {'b': 1, 'c': 2}),
        );
        expect(v.currentId, 'c');
      },
    );

    test('a pinned source wins the fallback with Pro', () {
      final v = _build([
        'a',
        'b',
      ], prefs: OnlineSourcePrefs(usedAtMs: {'a': 99}, pins: const ['b']));
      expect(v.currentId, 'b');
    });

    test('under Free the most recent source is a holder and current', () {
      final v = _build(['a', 'b', 'c'], unlocked: false, recent: ['b']);
      expect(v.currentId, 'b');
      expect(v.rows.first.isCurrent, isTrue);
    });

    test('current is the first recent id that is listed and not locked', () {
      final v = _build(['a', 'b', 'c'], recent: ['gone', 'b', 'a']);
      expect(v.currentId, 'b');
    });

    test('no sources gives no current', () {
      final v = _build([]);
      expect(v.currentId, isNull);
      expect(v.rows, isEmpty);
    });
  });

  test('pins are ignored without Pro', () {
    final v = _build(
      ['a', 'b'],
      unlocked: false,
      prefs: const OnlineSourcePrefs(pins: ['b']),
    );
    expect(v.rows.every((r) => !r.pinned), isTrue);
    final pro = _build(['a', 'b'], prefs: const OnlineSourcePrefs(pins: ['b']));
    expect(pro.rows.firstWhere((r) => r.installId == 'b').pinned, isTrue);
  });

  test('broken manifest and missing folder rows are listed with the flag', () {
    final v = buildSourceList(
      entries: [_e('a', broken: true), _e('b')],
      missing: {'b'},
      unlocked: true,
      prefs: const OnlineSourcePrefs(),
    );
    expect(v.rows.map((r) => r.broken), [true, true]);
    expect(v.rows, hasLength(2));
  });

  group('last use label', () {
    final now = DateTime(2026, 11, 29, 0, 1);

    LastUseLabel label(DateTime? used, {bool current = false}) =>
        lastUseLabel(isCurrent: current, usedAt: used, now: now);

    test('current, never, today, yesterday, n days', () {
      expect(label(null, current: true).kind, LastUseKind.inUse);
      expect(label(null).kind, LastUseKind.never);
      expect(label(DateTime(2026, 11, 29)).kind, LastUseKind.today);
      expect(label(DateTime(2026, 11, 28, 23, 59)).kind, LastUseKind.yesterday);
      expect(
        label(DateTime(2026, 11, 26, 12)),
        const LastUseLabel(LastUseKind.daysAgo, 3),
      );
    });

    test('a stamp later than now reads as today', () {
      expect(label(DateTime(2026, 11, 30)).kind, LastUseKind.today);
    });
  });

  group('capability line', () {
    test('parts when home or genre', () {
      expect(
        capabilityLine(const OnlineCapabilities(home: true, resolve: true)),
        const CapabilityLine(CapabilityKind.parts, home: true, link: true),
      );
      expect(
        capabilityLine(const OnlineCapabilities(genre: true)),
        const CapabilityLine(CapabilityKind.parts, genre: true),
      );
    });

    test('search and link, search only, unknown', () {
      expect(
        capabilityLine(const OnlineCapabilities(resolve: true)),
        const CapabilityLine(CapabilityKind.searchAndLink),
      );
      expect(
        capabilityLine(const OnlineCapabilities()),
        const CapabilityLine(CapabilityKind.searchOnly),
      );
      expect(capabilityLine(null), isNull);
    });
  });
}
