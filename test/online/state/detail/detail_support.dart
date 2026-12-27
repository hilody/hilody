import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart' show addTearDown;
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/online/data/run/ai_run_options.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_detail.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/detail/detail_key.dart';
import 'package:hilody/src/online/state/detail/detail_state.dart';
import 'package:hilody/src/online/state/detail/online_detail_controller.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/platform/state/device_id_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../../support/memory_settings_store.dart';
import '../../ui/online_ui_support.dart'
    show TestConfigStatus, audius, configStatus, sourceId, testConfigStatus;
import '../browse/browse_test_support.dart'
    show FakeBrowse, FakeCall, browseKey, settle, testScripts;

export '../browse/browse_test_support.dart' show settle, testScripts;

const albumKey = (browse: browseKey, kind: OnlineCardKind.album, id: 'alb-1');
const artistKey = (browse: browseKey, kind: OnlineCardKind.artist, id: 'art-1');

OnlineCard song(String id) => OnlineCard(
  kind: OnlineCardKind.track,
  id: id,
  title: 'Song $id',
  artist: 'The Weeknd',
);

OnlineCard albumCard(String id) =>
    OnlineCard(kind: OnlineCardKind.album, id: id, title: 'Album $id');

const header = DetailHeader(title: 'After Hours');

/// One answer of `album` / `artist`.
OnlineResult<DetailRead> detailOk({
  List<String> tracks = const [],
  List<PageSection> sections = const [],
  String? next,
  bool head = true,
}) => OnlineOk(
  DetailRead(
    OnlineDetail(
      header: head ? header : null,
      tracks: [for (final t in tracks) song(t)],
      sections: sections,
      next: next,
    ),
  ),
);

PageSection listSection(List<OnlineCard> cards) =>
    PageSection(layout: SectionLayout.list, cards: cards);

/// An `album` / `artist` call the test answers by hand.
class DetailCall extends FakeCall<DetailRead> {
  DetailCall(
    this.role,
    this.id,
    RunCancel cancel,
    String? next, {
    super.ignoreCancel,
  }) : super(role, cancel, next: next);

  final String role;
  final String id;
}

class FakeDetailBrowse extends FakeBrowse {
  final details = <DetailCall>[];

  DetailCall _add(String role, String id, String? next, RunCancel cancel) {
    final c = DetailCall(role, id, cancel, next, ignoreCancel: ignoreCancel);
    calls.add(c);
    details.add(c);
    return c;
  }

  @override
  Future<OnlineResult<DetailRead>> album(
    DeclaredScripts scripts,
    String id, {
    String? next,
    String? albumTitle,
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) => _add('album', id, next, cancel).future;

  @override
  Future<OnlineResult<DetailRead>> playlist(
    DeclaredScripts scripts,
    String id, {
    String? next,
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) => _add('playlist', id, next, cancel).future;

  @override
  Future<OnlineResult<DetailRead>> artist(
    DeclaredScripts scripts,
    String id, {
    String? next,
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) => _add('artist', id, next, cancel).future;
}

/// An album or artist page with a [FakeDetailBrowse] and no settings to fill.
class DetailRig {
  DetailRig({
    this.key = albumKey,
    bool configMissing = false,
    PluginRow? row,
    List<Override> overrides = const [],
  }) {
    container = ProviderContainer(
      overrides: [
        onlineBrowseClientProvider.overrideWithValue(client),
        settingsStoreProvider.overrideWithValue(store),
        deviceIdProvider.overrideWithValue('test-device'),
        installedPluginsProvider.overrideWith((ref) => const Stream.empty()),
        onlineSourceScriptsProvider(sourceId)
            .overrideWith((ref) => ref.watch(testScripts)),
        installedPluginProvider(sourceId)
            .overrideWithValue(AsyncData(row ?? audius())),
        pluginConfigStatusProvider.overrideWith(
          (ref, id) => ref.watch(testConfigStatus),
        ),
        if (configMissing)
          testConfigStatus.overrideWith(
            () => TestConfigStatus(configStatus(missing: ['API key'])),
          ),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
  }

  final DetailKey key;
  final client = FakeDetailBrowse();
  final store = MemorySettingsStore();
  late final ProviderContainer container;
  ProviderSubscription<DetailState>? _sub;

  OnlineDetailController get controller =>
      container.read(onlineDetailProvider(key).notifier);

  DetailState get state => container.read(onlineDetailProvider(key));

  DetailLoaded get loaded => state as DetailLoaded;

  /// Starts the page and keeps it alive like a visible widget would.
  void open() {
    _sub ??= container.listen(onlineDetailProvider(key), (_, _) {});
  }

  void close() {
    _sub?.close();
    _sub = null;
  }

  /// The page is covered: no visible listener (Riverpod pauses it).
  void hide() => _sub!.pause();

  void setConfig(AsyncValue<PluginConfigStatus?> v) =>
      container.read(testConfigStatus.notifier).set(v);

  void show() => _sub!.resume();

  /// Opens the page and answers the first run with [answer].
  Future<void> openWith(OnlineResult<DetailRead> answer) async {
    open();
    await settle();
    client.details.single.answer(answer);
    await settle();
  }
}
