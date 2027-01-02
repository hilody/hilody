import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/install/free_rule.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';

void main() {
  test('the limit is two', () => expect(freeStreamingLimit, 2));

  group('streamingSlotHolders by count, no recent list', () {
    test('0 sources: nobody holds', () {
      expect(streamingSlotHolders(const [], const {}), isEmpty);
    });

    test('1 and 2 sources: all hold', () {
      expect(streamingSlotHolders(['a'], const {}), {'a'});
      expect(streamingSlotHolders(['a', 'b'], const {}), {'a', 'b'});
    });

    test('3 and 5 sources: the oldest two hold', () {
      expect(streamingSlotHolders(['a', 'b', 'c'], const {}), {'a', 'b'});
      expect(streamingSlotHolders(['a', 'b', 'c', 'd', 'e'], const {}), {
        'a',
        'b',
      });
    });

    test('folders that are there come before missing ones', () {
      const live = ['a', 'b', 'c', 'd'];
      expect(streamingSlotHolders(live, {'a'}), {'b', 'c'});
      expect(streamingSlotHolders(live, {'a', 'b'}), {'c', 'd'});
      expect(streamingSlotHolders(live, {'a', 'b', 'c'}), {'d', 'a'});
    });

    test('missing folders still take the slots when nothing else does', () {
      expect(streamingSlotHolders(['a', 'b', 'c'], {'a', 'b', 'c'}), {
        'a',
        'b',
      });
      expect(streamingSlotHolders(['a', 'b', 'c'], {'a', 'b'}), {'c', 'a'});
    });
  });

  group('recent', () {
    const live = ['a', 'b', 'c', 'd', 'e'];

    test('the two newest hold, newest first', () {
      expect(streamingSlotHolders(live, const {}, recent: ['d', 'b']), {
        'd',
        'b',
      });
      expect(
        streamingSlotHolders(live, const {}, recent: ['e', 'c', 'a']).toList(),
        ['e', 'c'],
      );
    });

    test('one recent source leaves a slot to the oldest', () {
      expect(streamingSlotHolders(live, const {}, recent: ['e']), {'e', 'a'});
    });

    test('an empty list equals no list', () {
      expect(
        streamingSlotHolders(live, {'a'}, recent: const []),
        streamingSlotHolders(live, {'a'}),
      );
    });

    test('a removed id is skipped and takes no slot', () {
      expect(streamingSlotHolders(live, const {}, recent: ['gone', 'c']), {
        'c',
        'a',
      });
      expect(
        streamingSlotHolders(live, const {}, recent: ['gone', 'x', 'c', 'b']),
        {'c', 'b'},
      );
    });

    test('a recent id with its folder gone is skipped', () {
      expect(streamingSlotHolders(live, {'c'}, recent: ['c', 'd']), {'d', 'a'});
    });

    test('repeated ids do not use two slots', () {
      expect(streamingSlotHolders(live, const {}, recent: ['c', 'c', 'e']), {
        'c',
        'e',
      });
      expect(streamingSlotHolders(['a', 'a', 'b', 'c'], const {}), {'a', 'b'});
    });
  });

  group('lockedStreamingIds', () {
    const live = ['a', 'b', 'c', 'd', 'e'];

    test('every source past the holders is locked', () {
      expect(lockedStreamingIds(unlocked: false, liveStreamingIds: live), {
        'c',
        'd',
        'e',
      });
      expect(
        lockedStreamingIds(
          unlocked: false,
          liveStreamingIds: live,
          recent: ['e', 'd'],
        ),
        {'a', 'b', 'c'},
      );
    });

    test('two sources or fewer: nothing locked', () {
      expect(
        lockedStreamingIds(unlocked: false, liveStreamingIds: ['a', 'b']),
        isEmpty,
      );
    });

    test('Pro: nothing locked, whatever the list', () {
      expect(
        lockedStreamingIds(
          unlocked: true,
          liveStreamingIds: live,
          recent: ['e'],
        ),
        isEmpty,
      );
    });
  });

  group('streamingInstallAllowed', () {
    bool allowed(
      String id, {
      List<String> live = const ['a', 'b'],
      Set<String> missing = const {},
      List<String> recent = const [],
      bool unlocked = false,
    }) => streamingInstallAllowed(
      unlocked: unlocked,
      installId: id,
      liveStreamingIds: live,
      missingIds: missing,
      recent: recent,
    );

    test('a first and a second source may be installed', () {
      expect(allowed('x', live: const []), isTrue);
      expect(allowed('x', live: const ['a']), isTrue);
    });

    test('a third may not', () {
      expect(allowed('x'), isFalse);
      expect(allowed('x', live: const ['a', 'b', 'c']), isFalse);
    });

    test('a holder is never blocked, a source past the limit is', () {
      const live = ['a', 'b', 'c'];
      expect(allowed('a', live: live), isTrue);
      expect(allowed('c', live: live), isFalse);
      expect(allowed('c', live: live, recent: ['c']), isTrue);
      expect(allowed('a', live: live, recent: ['c', 'b']), isFalse);
    });

    test('missing folders still count against the limit', () {
      expect(allowed('x', missing: {'a', 'b'}), isFalse);
    });

    test('Pro may install any', () {
      expect(allowed('x', live: const ['a', 'b', 'c'], unlocked: true), isTrue);
    });
  });

  test('the slot of each kind; a view-only source and no kind take none', () {
    FreeSlot? of(PluginKind? kind) => freeSlotOf(kind, playsMusic: false);
    expect(of(PluginKind.lyrics), FreeSlot.lyrics);
    expect(of(PluginKind.translate), FreeSlot.translation);
    expect(of(PluginKind.aiTranslate), FreeSlot.translation);
    expect(of(PluginKind.metadata), FreeSlot.metadata);
    expect(of(PluginKind.aiChat), FreeSlot.aiChat);
    expect(of(PluginKind.web), isNull);
    expect(of(PluginKind.streaming), isNull);
    expect(freeSlotOf(PluginKind.streaming, playsMusic: true), FreeSlot.music);
    expect(of(null), isNull);
  });

  test('only the music source slot has a number', () {
    expect(freePluginLimits, {FreeSlot.music: freeStreamingLimit});
  });

  test('a kind is full at its limit, except with Pro or when installed', () {
    bool allowed(
      int count, {
      bool unlocked = false,
      bool installed = false,
      int? limit = 3,
    }) => kindInstallAllowed(
      unlocked: unlocked,
      installed: installed,
      installedCount: count,
      limit: limit,
    );
    expect(allowed(2), isTrue);
    expect(allowed(3), isFalse);
    expect(allowed(5), isFalse);
    expect(allowed(5, unlocked: true), isTrue);
    expect(allowed(5, installed: true), isTrue);
    expect(allowed(5, limit: null), isTrue);
  });
}
