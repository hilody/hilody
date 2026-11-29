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
  String? preferred,
}) => buildSourceList(
  entries: [for (final i in ids) _e(i)],
  missing: missing,
  unlocked: unlocked,
  prefs: prefs,
  preferred: preferred,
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
          preferred: 'd',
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
      expect(v.rows.map((r) => r.locked), [false, true, true]);
      expect(_order(v), ['a', 'c', 'b']);
    });

    test('lock set is the Free rule: oldest with a folder holds the slot', () {
      final v = _build(['a', 'b'], unlocked: false, missing: {'a'});
      expect(v.lockedIds, {'a'});
      expect(v.currentId, 'b');
    });
  });

  group('last-used source holds the Free slot', () {
    test('preferred with a folder holds the slot, the oldest is locked', () {
      final v = _build(['a', 'b'], unlocked: false, preferred: 'b');
      expect(v.lockedIds, {'a'});
      expect(v.currentId, 'b');
    });

    test('lapse keeps the last picked source working', () {
      final pro = _build(['a', 'b', 'c'], preferred: 'c');
      expect(pro.currentId, 'c');
      final lapsed = _build(['a', 'b', 'c'], unlocked: false, preferred: 'c');
      expect(lapsed.currentId, 'c');
      expect(lapsed.lockedIds, {'a', 'b'});
    });

    test('preferred without a folder or not installed: oldest holds', () {
      expect(
        _build(
          ['a', 'b'],
          unlocked: false,
          missing: {'b'},
          preferred: 'b',
        ).lockedIds,
        {'b'},
      );
      expect(_build(['a', 'b'], unlocked: false, preferred: 'gone').lockedIds, {
        'b',
      });
    });
  });

  group('current', () {
    test('stored current is used when listed and unlocked', () {
      expect(_build(['a', 'b'], preferred: 'b').currentId, 'b');
    });

    test(
      'removed current falls to the first by pins then use then install',
      () {
        final v = _build(
          ['a', 'b', 'c'],
          preferred: 'gone',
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

    test('under Free the preferred source is the slot holder and current', () {
      final v = _build(['a', 'b'], unlocked: false, preferred: 'b');
      expect(v.currentId, 'b');
      expect(v.rows.first.isCurrent, isTrue);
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
