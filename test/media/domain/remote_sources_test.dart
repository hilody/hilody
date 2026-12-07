import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/remote_sources.dart';
import 'package:kanaru/src/media/domain/remote_track_info.dart';

RemoteTrackInfo song(String installId, {String? account}) => RemoteTrackInfo(
  sourceId: 1,
  installId: installId,
  account: account,
  locator: 'blinding-lights',
);

RemoteSourceEntry entry({
  String name = 'Audius',
  bool live = true,
  String? account,
  bool locked = false,
}) =>
    RemoteSourceEntry(name: name, live: live, account: account, locked: locked);

void main() {
  group('stateOf', () {
    test('a song without a remote is available, known or not', () {
      expect(RemoteSources.unknown.stateOf(null), TrackSourceState.available);
      expect(RemoteSources({}).stateOf(null), TrackSourceState.available);
    });

    test('unknown reads every online song as available', () {
      expect(
        RemoteSources.unknown.stateOf(song('a')),
        TrackSourceState.available,
      );
    });

    test('loaded with no rows removes every online song', () {
      expect(RemoteSources({}).stateOf(song('a')), TrackSourceState.removed);
    });

    test('a live install of the same account is available', () {
      final s = RemoteSources({'a': entry()});
      expect(s.stateOf(song('a')), TrackSourceState.available);
    });

    test('a tombstone is removed', () {
      final s = RemoteSources({'a': entry(live: false)});
      expect(s.stateOf(song('a')), TrackSourceState.removed);
    });

    test('another install id is removed', () {
      final s = RemoteSources({'a': entry()});
      expect(s.stateOf(song('b')), TrackSourceState.removed);
    });

    test('another account is removed, also when the plugin is live', () {
      final s = RemoteSources({'a': entry(account: 'install:2000')});
      expect(
        s.stateOf(song('a', account: 'install:1000')),
        TrackSourceState.removed,
      );
      expect(
        s.stateOf(song('a', account: 'install:2000')),
        TrackSourceState.available,
      );
      // A repository song (no account) against a file install.
      expect(s.stateOf(song('a')), TrackSourceState.removed);
    });

    test('a locked live install is locked', () {
      final s = RemoteSources({'a': entry(locked: true)});
      expect(s.stateOf(song('a')), TrackSourceState.locked);
    });

    test('removed wins over locked', () {
      final s = RemoteSources({
        'a': entry(live: false, locked: true),
        'b': entry(account: 'install:2', locked: true),
      });
      expect(s.stateOf(song('a')), TrackSourceState.removed);
      expect(
        s.stateOf(song('b', account: 'install:1')),
        TrackSourceState.removed,
      );
      expect(s.stateOf(song('c')), TrackSourceState.removed);
    });
  });

  test('nameOf gives a removed plugin its last name, none for no row', () {
    final s = RemoteSources({'a': entry(name: 'Audius', live: false)});
    expect(s.nameOf('a'), 'Audius');
    expect(s.nameOf('b'), isNull);
    expect(RemoteSources.unknown.nameOf('a'), isNull);
  });

  test('returnsOnReinstall: a repository song only', () {
    final s = RemoteSources({});
    expect(s.returnsOnReinstall(song('a')), isTrue);
    expect(s.returnsOnReinstall(song('a', account: 'install:5')), isFalse);
  });

  test('mayBlock is false while unknown and without a streaming row', () {
    expect(RemoteSources.unknown.mayBlock, isFalse);
    expect(RemoteSources({}).mayBlock, isFalse);
    expect(RemoteSources({'a': entry()}).mayBlock, isTrue);
    expect(RemoteSources({'a': entry(live: false)}).mayBlock, isTrue);
  });

  group('equality', () {
    test('same facts are equal with the same hash', () {
      final a = RemoteSources({'a': entry(), 'b': entry(name: 'Jamendo')});
      final b = RemoteSources({'b': entry(name: 'Jamendo'), 'a': entry()});
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('every fact of an entry counts', () {
      final base = RemoteSources({'a': entry()});
      for (final other in [
        entry(name: 'Other'),
        entry(live: false),
        entry(account: 'install:1'),
        entry(locked: true),
      ]) {
        expect(RemoteSources({'a': other}), isNot(base));
      }
      expect(RemoteSources({'b': entry()}), isNot(base));
    });

    test('unknown differs from loaded and empty', () {
      expect(RemoteSources.unknown, RemoteSources.unknown);
      expect(RemoteSources({}), RemoteSources({}));
      expect(RemoteSources.unknown, isNot(RemoteSources({})));
      expect(RemoteSources({}), isNot(RemoteSources.unknown));
    });

    test('the map given is copied', () {
      final map = {'a': entry()};
      final s = RemoteSources(map);
      map['b'] = entry();
      expect(s.nameOf('b'), isNull);
    });
  });
}
