import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/platform/domain/link_opener.dart';
import 'package:hilody/src/platform/state/link_opener_provider.dart';
import 'package:hilody/src/plugins/state/store_ops.dart'
    show pluginIconProvider;

import '../../../support/blocked_source_support.dart';

export '../../../support/blocked_source_support.dart'
    show
        availableSources,
        lockedSources,
        removedSources,
        sourceEntry,
        testSourcesProvider;

/// The facts the fake online port gives, changed by a test while the page is
/// open.
class TestLinks extends Notifier<OnlineSongLinks> {
  @override
  OnlineSongLinks build() => const OnlineSongLinks();

  void set(OnlineSongLinks next) => state = next;
}

final testLinksProvider = NotifierProvider<TestLinks, OnlineSongLinks>(
  TestLinks.new,
);

/// Asks of the port, by song id: a page that runs a plugin or reads once
/// would show here.
final asked = <int>[];

class _Entry implements OnlineSongEntry {
  final _provider = Provider<OnlineSongLinks>(
    (ref) => ref.watch(testLinksProvider),
  );

  @override
  ProviderListenable<OnlineSongLinks> linksOf(OnlineSongKey song) {
    asked.add(song.id.value);
    return _provider;
  }

  @override
  Future<OnlineSongLinks> readLinks(
    ProviderContainer container,
    OnlineSongKey song,
  ) async => container.read(_provider);
}

/// Opens links by hand: records them, answers when the test says.
class FakeLinkOpener implements LinkOpener {
  final opened = <Uri>[];
  final shared = <Uri>[];
  Completer<bool> answer = Completer<bool>()..complete(true);

  /// The next [open] waits until the test completes [answer].
  void hold() => answer = Completer<bool>();

  @override
  Future<bool> open(Uri link) {
    opened.add(link);
    return answer.future;
  }

  @override
  Future<bool> share(Uri link) async {
    shared.add(link);
    return true;
  }
}

/// Overrides that make the info page of an online song work: the source state
/// (`testSourcesProvider`), the port (`testLinksProvider`), the opener and no
/// plugin icon.
List<Override> onlineInfoOverrides(FakeLinkOpener opener) {
  asked.clear();
  return [
    ...blockedSourceOverrides(),
    onlineSongEntryProvider.overrideWithValue(_Entry()),
    linkOpenerProvider.overrideWithValue(opener),
    pluginIconProvider.overrideWith((ref, id) async => null),
  ];
}

/// The usual linked facts: both artists have a page, the album too.
OnlineSongLinks linkedFacts({
  String? webLink = 'https://music.audius.co/the-weeknd/blinding-lights',
  bool artists = true,
  bool album = true,
}) => OnlineSongLinks(
  artists: [
    OnlineTextPiece(
      'The Weeknd',
      place: artists
          ? const OnlinePlace(
              location: '/online/source/inst-1/artist/a1',
              name: 'The Weeknd',
            )
          : null,
    ),
    const OnlineTextPiece(', '),
    OnlineTextPiece(
      'Doja Cat',
      place: artists
          ? const OnlinePlace(
              location: '/online/source/inst-1/artist/a2',
              name: 'Doja Cat',
            )
          : null,
    ),
  ],
  album: OnlineAlbum(
    'After Hours',
    place: album
        ? const OnlinePlace(
            location: '/online/source/inst-1/album/b1',
            name: 'After Hours',
          )
        : null,
  ),
  webLink: webLink,
);

/// Records what is put on the clipboard.
List<String> watchClipboard(WidgetTester tester) {
  final box = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        box.add((call.arguments as Map)['text'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return box;
}
