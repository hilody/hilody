import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/menus/online_menu_facts_loader.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';

import 'menu_fixtures.dart';

const _remote = RemoteTrackInfo(sourceId: 2, installId: 'audius', locator: 'x');

final _info = TrackInfo(
  id: TrackId(1),
  title: 'Blinding Lights',
  status: TrackAvailability.remote,
  relPath: 'x',
  artist: 'The Weeknd',
  album: 'After Hours',
  remote: _remote,
);

const _answer = OnlineSongLinks(webLink: 'https://audius.co/x');

class _Entry implements OnlineSongEntry {
  _Entry(this.read);

  final Future<OnlineSongLinks> Function(OnlineSongKey) read;
  OnlineSongKey? asked;

  @override
  ProviderListenable<OnlineSongLinks> linksOf(OnlineSongKey song) =>
      throw StateError('a menu reads once');

  @override
  Future<OnlineSongLinks> readLinks(
    ProviderContainer container,
    OnlineSongKey song,
  ) {
    asked = song;
    return read(song);
  }
}

RemoteSources _sources({bool live = true, bool locked = false}) =>
    RemoteSources({
      'audius': RemoteSourceEntry(
        name: 'Audius',
        live: live,
        account: null,
        locked: locked,
      ),
    });

ProviderContainer _container(RemoteSources sources, OnlineSongEntry? entry) {
  final c = ProviderContainer(
    overrides: [
      remoteSourcesProvider.overrideWithValue(sources),
      onlineSongEntryProvider.overrideWithValue(entry),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test(
    'state and name come from the source rows, the links from the port',
    () async {
      final entry = _Entry((_) async => _answer);
      final facts = await loadOnlineMenuFacts(
        _container(_sources(locked: true), entry),
        _info,
        trackLinks(sourceName: 'Old name'),
      );
      expect(facts!.state, TrackSourceState.locked);
      expect(facts.sourceName, 'Audius');
      expect(facts.links, _answer);
      expect(entry.asked!.id, TrackId(1));
      expect(entry.asked!.artistText, 'The Weeknd');
      expect(entry.asked!.albumName, 'After Hours');
    },
  );

  test('a removed plugin is read as removed', () async {
    final facts = await loadOnlineMenuFacts(
      _container(_sources(live: false), _Entry((_) async => _answer)),
      _info,
      trackLinks(),
    );
    expect(facts!.state, TrackSourceState.removed);
  });

  test('a port that throws leaves the links out and the menu opens', () async {
    final facts = await loadOnlineMenuFacts(
      _container(_sources(), _Entry((_) async => throw StateError('db'))),
      _info,
      trackLinks(),
    );
    expect(facts!.links, isNull);
    expect(facts.state, TrackSourceState.available);
  });

  test('a port that never answers is dropped after the limit', () async {
    final facts = await loadOnlineMenuFacts(
      _container(_sources(), _Entry((_) => Future.any(const []))),
      _info,
      trackLinks(),
    );
    expect(facts!.links, isNull);
  }, timeout: const Timeout(Duration(seconds: 10)));

  test('without a port there are no links', () async {
    final facts = await loadOnlineMenuFacts(
      _container(_sources(), null),
      _info,
      trackLinks(sourceName: 'Audius'),
    );
    expect(facts!.links, isNull);
    expect(facts.sourceName, 'Audius');
  });

  test('a local song has no online facts', () async {
    final facts = await loadOnlineMenuFacts(
      _container(_sources(), _Entry((_) async => _answer)),
      trackInfo(),
      trackLinks(),
    );
    expect(facts, isNull);
  });

  test(
    'rows that fail before their first value end the wait at once',
    () async {
      final c = ProviderContainer(
        overrides: [
          streamingPluginRowsProvider.overrideWith(
            (ref) => Stream<List<StreamingPluginRow>>.error(StateError('db')),
          ),
          pluginActivityProvider.overrideWith(
            (ref) => Stream.value(const PluginActivitySnapshot()),
          ),
          onlineSongEntryProvider.overrideWithValue(null),
        ],
      );
      addTearDown(c.dispose);
      final clock = Stopwatch()..start();
      final facts = await loadOnlineMenuFacts(c, _info, trackLinks());
      expect(clock.elapsed, lessThan(const Duration(seconds: 1)));
      expect(facts!.links, isNull);
      expect(facts.state, TrackSourceState.available);
    },
  );
}
