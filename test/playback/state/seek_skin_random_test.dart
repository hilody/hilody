import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/seek_skin_loader.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/queue_state.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_skin_random.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/playback/domain/waveform.dart';
import 'package:hilody/src/playback/state/installed_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/player_ready.dart';
import 'package:hilody/src/playback/state/queue_view_provider.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/playback/state/seek_skin_random_provider.dart';
import 'package:hilody/src/playback/state/seek_style_draw_provider.dart';
import 'package:hilody/src/playback/state/waveform_providers.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_preview_draw.dart';

import '../../plugins/fixtures/image_bytes.dart';
import '../../support/async_settle.dart';
import '../../support/memory_settings_store.dart';
import '../support/fake_skin_codec.dart';

String _skinId(int n) => 'skin-${n.toRadixString(16).padLeft(32, '0')}';

InstalledSkinSeekStyle _drawnSkin(DrawnSeekStyle? drawn) =>
    (drawn! as DrawnSkin).skin;

const _spriteSpec = SeekbarSpec(
  track: WaveTrack(kind: WaveKind.bars),
  primary: SkinRgbColor(0x112233),
  thumb: SpriteThumb(
    image: 'assets/t.png',
    width: 16,
    height: 16,
    anchorX: 0.5,
    anchorY: 0.5,
  ),
);

const _flatSpec = SeekbarSpec(
  track: FlatTrack(),
  primary: SkinRgbColor(0x445566),
);

InstalledSkinSeekStyle _skin(
  int n, {
  String? name,
  int version = 1,
  int revision = 1,
  SeekbarSpec? spec = _spriteSpec,
  UnreadableReason? unreadable,
  SkinAssetReader? readAsset,
}) => InstalledSkinSeekStyle(
  installId: _skinId(n),
  name: name ?? 'Skin $n',
  version: version,
  sha256: n.toRadixString(16).padLeft(64, 'a'),
  revision: revision,
  spec: spec,
  unreadable: unreadable,
  readAsset: readAsset,
);

QueueView _queue(
  List<int> entryIds,
  int? currentIndex, {
  RepeatMode repeat = RepeatMode.off,
  int repeatTimes = 0,
  bool shuffled = false,
}) => QueueView(
  items: [
    for (var i = 0; i < entryIds.length; i++)
      QueueItem(
        entryId: entryIds[i],
        trackId: TrackId(entryIds[i]),
        sortKey: i.toString().padLeft(4, '0'),
        shuffleKey: shuffled ? i.toString().padLeft(4, '0') : null,
      ),
  ],
  current: currentIndex,
  repeat: repeat,
  repeatTimes: repeatTimes,
  shuffled: shuffled,
);

class _BoolNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

class _FakeInstalledSkins extends InstalledSkinSeekStylesNotifier {
  _FakeInstalledSkins(this._initial);

  final AsyncValue<InstalledSkinSeekStyles> _initial;

  @override
  AsyncValue<InstalledSkinSeekStyles> build() => _initial;

  void emit(Iterable<InstalledSkinSeekStyle> styles) =>
      state = AsyncData(InstalledSkinSeekStyles(styles));

  void emitLoading() => state = const AsyncLoading();

  void emitError(Object error) => state = AsyncError(error, StackTrace.current);
}

class _RecordingStore extends MemorySettingsStore {
  final List<String> writtenKeys = [];

  @override
  Future<void> write(String key, Object? value) {
    writtenKeys.add(key);
    return super.write(key, value);
  }
}

class _ThrowingWriteStore extends MemorySettingsStore {
  bool failWrites = false;
  Set<String> failKeys = const {};
  int writeCount = 0;

  @override
  Future<void> write(String key, Object? value) {
    writeCount++;
    if (failWrites || failKeys.contains(key)) {
      return Future.error(StateError('disk full on $key'));
    }
    return super.write(key, value);
  }
}

class _ThrowingLoader extends SeekSkinLoader {
  _ThrowingLoader({
    required super.codecFactory,
    this.throwAssetNames = const {},
  });

  final Set<String> throwAssetNames;

  @override
  Future<SkinImageResult> decode(
    String name,
    Uint8List bytes, {
    required double boxWidth,
    required double boxHeight,
    required double dpr,
    int frames = 1,
  }) {
    if (throwAssetNames.contains(name)) {
      return Future.error(StateError('unexpected codec crash on $name'));
    }
    return super.decode(
      name,
      bytes,
      boxWidth: boxWidth,
      boxHeight: boxHeight,
      dpr: dpr,
      frames: frames,
    );
  }
}

class _TrackingLoader extends SeekSkinLoader {
  _TrackingLoader({
    required super.codecFactory,
    this.failAssetNames = const {},
  });

  final Set<String> failAssetNames;
  final List<({String name, double dpr})> calls = [];

  @override
  Future<SkinImageResult> decode(
    String name,
    Uint8List bytes, {
    required double boxWidth,
    required double boxHeight,
    required double dpr,
    int frames = 1,
  }) {
    calls.add((name: name, dpr: dpr));
    if (failAssetNames.contains(name)) {
      return Future.value(const SkinImageRefused('decode'));
    }
    return super.decode(
      name,
      bytes,
      boxWidth: boxWidth,
      boxHeight: boxHeight,
      dpr: dpr,
      frames: frames,
    );
  }
}

class _ReplayQueue {
  QueueView? _latest;
  final _controller = StreamController<QueueView>.broadcast();

  void add(QueueView view) {
    _latest = view;
    if (!_controller.isClosed) _controller.add(view);
  }

  Stream<QueueView> get stream {
    late StreamController<QueueView> out;
    StreamSubscription<QueueView>? sub;
    out = StreamController<QueueView>(
      onListen: () {
        if (_latest != null) out.add(_latest!);
        sub = _controller.stream.listen(
          out.add,
          onError: out.addError,
          onDone: out.close,
        );
      },
      onCancel: () => sub?.cancel(),
    );
    return out.stream;
  }

  Future<void> close() => _controller.close();
}

void main() {
  group('settings codecs', () {
    test(
      'seekSkinRandomSetting defaults off, round-trips bool, refuses garbage',
      () async {
        final store = MemorySettingsStore();
        expect(readSetting(store, seekSkinRandomSetting), isFalse);

        await writeSetting(store, seekSkinRandomSetting, true);
        expect(store.read('playback.seek_skin_random'), isTrue);
        expect(readSetting(store, seekSkinRandomSetting), isTrue);

        await store.write('playback.seek_skin_random', 'yes');
        expect(readSetting(store, seekSkinRandomSetting), isFalse);
      },
    );

    test('seekSkinBeforeRandomSetting defaults null, round-trips style refs, refuses garbage', () async {
      final store = MemorySettingsStore();
      expect(readSetting(store, seekSkinBeforeRandomSetting), isNull);

      await writeSetting(
        store,
        seekSkinBeforeRandomSetting,
        const BuiltinSeekStyle(SeekBarStyle.dots),
      );
      expect(store.read('playback.seek_skin_before_random'), 'dots');
      expect(
        readSetting(store, seekSkinBeforeRandomSetting),
        const BuiltinSeekStyle(SeekBarStyle.dots),
      );

      final skinChoice = SkinSeekStyle(_skinId(1));
      await writeSetting(store, seekSkinBeforeRandomSetting, skinChoice);
      expect(readSetting(store, seekSkinBeforeRandomSetting), skinChoice);

      await store.write('playback.seek_skin_before_random', 'skin:bad-id');
      expect(readSetting(store, seekSkinBeforeRandomSetting), isNull);
    });
  });

  group('queue transitions and retention rules', () {
    test('pause/seek/repeat-one/counted-repeat keep skin; next/prev/jump/repeat-all/shuffle pick new skin without immediate repeat and without writing seek_bar_style', () async {
      final store = _RecordingStore();
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);

      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final s3 = _skin(3, name: 'Gamma');
      final fakeSkins = _FakeInstalledSkins(
        AsyncData(InstalledSkinSeekStyles([s1, s2, s3])),
      );

      var pickSeq = 0;
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(() => fakeSkins),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          seekSkinRandomPickProvider.overrideWithValue(
            (max) => (pickSeq++) % max,
          ),
        ],
      );
      addTearDown(container.dispose);

      // Start on entry 10 of [10, 20, 30].
      container.listen(seekRandomStyleProvider, (_, _) {});
      queueController.add(_queue([10, 20, 30], 0));
      await pumpEventQueue();

      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      await pumpEventQueue();
      store.writtenKeys.clear();

      final on10 = _drawnSkin(container.read(seekRandomStyleProvider));
      expect({
        s1.installId,
        s2.installId,
        s3.installId,
      }, contains(on10.installId));
      final preloadedFor20 = _drawnSkin(
        container.read(seekRandomStateProvider).next,
      );
      expect(preloadedFor20.installId, isNot(on10.installId));

      // Pause / seek: queue emits same current entry -> keeps exact skin.
      queueController.add(_queue([10, 20, 30], 0));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), DrawnSkin(on10));

      // Repeat-one: same current entry, no next preload, repeating keeps skin.
      queueController.add(_queue([10, 20, 30], 0, repeat: RepeatMode.one));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), DrawnSkin(on10));
      expect(container.read(seekRandomStateProvider).next, isNull);

      // Counted repeat (repeatTimes > 0): keeps skin, no next preload.
      queueController.add(_queue([10, 20, 30], 0, repeatTimes: 2));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), DrawnSkin(on10));
      expect(container.read(seekRandomStateProvider).next, isNull);

      // Back to normal repeat off -> next entry 20 gets pre-picked.
      queueController.add(_queue([10, 20, 30], 0));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), DrawnSkin(on10));
      final expected20 = _drawnSkin(
        container.read(seekRandomStateProvider).next,
      );
      expect(expected20.installId, isNot(on10.installId));

      // Next (10 -> 20): promotes preloaded skin, never repeats on10.
      queueController.add(_queue([10, 20, 30], 1));
      await pumpEventQueue();
      final on20 = _drawnSkin(container.read(seekRandomStyleProvider));
      expect(on20, expected20);
      expect(on20.installId, isNot(on10.installId));

      // Previous (20 -> 10): picks a new skin, never repeats on20.
      queueController.add(_queue([10, 20, 30], 0));
      await pumpEventQueue();
      final backOn10 = _drawnSkin(container.read(seekRandomStyleProvider));
      expect(backOn10.installId, isNot(on20.installId));

      // Jump (10 -> 30): picks a new skin, never repeats backOn10.
      queueController.add(_queue([10, 20, 30], 2, repeat: RepeatMode.all));
      await pumpEventQueue();
      final on30 = _drawnSkin(container.read(seekRandomStyleProvider));
      expect(on30.installId, isNot(backOn10.installId));
      // Repeat-all at last item preloads wrap-around entry 10.
      final preloadedWrap = _drawnSkin(
        container.read(seekRandomStateProvider).next,
      );
      expect(container.read(seekRandomStateProvider).nextEntryId, 10);
      expect(preloadedWrap.installId, isNot(on30.installId));

      // Repeat-all wrap (30 -> 10): promotes preloadedWrap, never repeats on30.
      queueController.add(_queue([10, 20, 30], 0, repeat: RepeatMode.all));
      await pumpEventQueue();
      final wrapped10 = _drawnSkin(container.read(seekRandomStyleProvider));
      expect(wrapped10, preloadedWrap);
      expect(wrapped10.installId, isNot(on30.installId));

      // Shuffle toggled on while staying on entry 10: keeps wrapped10, updates next to 30.
      queueController.add(_queue([10, 30, 20], 0, shuffled: true));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), DrawnSkin(wrapped10));
      expect(container.read(seekRandomStateProvider).nextEntryId, 30);

      // Advance in shuffled order (10 -> 30 -> 20 with RepeatMode.allShuffled):
      queueController.add(
        _queue([10, 30, 20], 2, shuffled: true, repeat: RepeatMode.allShuffled),
      );
      await pumpEventQueue();
      final endOfPass = _drawnSkin(container.read(seekRandomStyleProvider));
      expect(endOfPass.installId, isNot(wrapped10.installId));
      // End of allShuffled pass preloads a standby skin (nextEntryId == null).
      final standbyNext = _drawnSkin(
        container.read(seekRandomStateProvider).next,
      );
      expect(container.read(seekRandomStateProvider).nextEntryId, isNull);
      expect(standbyNext.installId, isNot(endOfPass.installId));

      // New shuffled pass starts on entry 30 -> promotes standbyNext!
      queueController.add(
        _queue([30, 10, 20], 0, shuffled: true, repeat: RepeatMode.allShuffled),
      );
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), DrawnSkin(standbyNext));

      // Zero per-song writes to playback.seek_bar_style.
      expect(store.writtenKeys, isNot(contains('playback.seek_bar_style')));
    });

    test('never repeats the skin just shown across 20 track switches with 2 skins even with constant picker', () async {
      final store = MemorySettingsStore();
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);

      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([s1, s2])),
            ),
          ),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          // Constant picker always returns 0; exclusion must force alternation.
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStyleProvider, (_, _) {});
      final ids = [for (var i = 1; i <= 25; i++) i];
      queueController.add(_queue(ids, 0));
      await pumpEventQueue();
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);

      var prev = _drawnSkin(container.read(seekRandomStyleProvider)).installId;
      for (var i = 1; i <= 20; i++) {
        queueController.add(_queue(ids, i));
        await pumpEventQueue();
        final cur = _drawnSkin(container.read(seekRandomStyleProvider))
            .installId;
        expect(cur, isNot(prev), reason: 'repeated at step $i');
        prev = cur;
      }
    });

    test('skips package-unreadable and runtime decode-failed skins; never picks built-ins', () async {
      final store = MemorySettingsStore();
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);

      final ok1 = _skin(1, name: 'Alpha');
      final ok2 = _skin(2, name: 'Beta');
      final pkgBroken = _skin(
        3,
        name: 'BrokenPkg',
        spec: null,
        unreadable: UnreadableReason.broken,
      );
      final decodeBroken = _skin(4, name: 'FailDecode');

      final observedMax = <int>[];
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(
                InstalledSkinSeekStyles([ok1, ok2, pkgBroken, decodeBroken]),
              ),
            ),
          ),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          // Take the last candidate (where BrokenPkg / FailDecode sort) and
          // record candidate set sizes so removing either filter fails fast.
          seekSkinRandomPickProvider.overrideWithValue((max) {
            observedMax.add(max);
            return max - 1;
          }),
        ],
      );
      addTearDown(container.dispose);

      container
          .read(skinDecodeFailuresProvider.notifier)
          .markFailed(decodeBroken);
      container.listen(seekRandomStyleProvider, (_, _) {});
      queueController.add(_queue([1, 2, 3, 4], 0));
      await pumpEventQueue();

      await container.read(seekRandomStateProvider.notifier).setEnabled(true);

      final seen = <String>{};
      for (var i = 0; i < 4; i++) {
        if (i > 0) {
          queueController.add(_queue([1, 2, 3, 4], i));
          await pumpEventQueue();
        }
        final picked = _drawnSkin(container.read(seekRandomStyleProvider));
        seen.add(picked.installId);
        expect(picked.isReadable, isTrue);
        expect(picked.installId, isNot(pkgBroken.installId));
        expect(picked.installId, isNot(decodeBroken.installId));
      }
      expect(seen, {ok1.installId, ok2.installId});
      expect(observedMax, isNotEmpty);
      expect(observedMax, everyElement(lessThanOrEqualTo(2)));
    });

    test('playerCreatedProvider false never constructs playerControllerProvider; first restored entry adopts idle pick without flash', () async {
      final store = MemorySettingsStore();
      var playerCreated = false;
      var queueBuilds = 0;
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);
      final phase = NotifierProvider<_BoolNotifier, bool>(_BoolNotifier.new);

      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([s1, s2])),
            ),
          ),
          playerCreatedProvider.overrideWith((ref) => ref.watch(phase)),
          playerControllerProvider.overrideWith((ref) {
            playerCreated = true;
            throw StateError('playerControllerProvider must not be created');
          }),
          queueViewProvider.overrideWith((ref) {
            queueBuilds++;
            return queueController.stream;
          }),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStyleProvider, (_, _) {});
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      final idlePick = container.read(seekRandomStyleProvider);
      expect(idlePick, DrawnSkin(s1));
      expect(playerCreated, isFalse);
      expect(queueBuilds, 0);

      // Player becomes ready and restores entry 10 -> adopts idlePick (no flash)
      // and pre-picks next entry 20.
      container.read(phase.notifier).set(true);
      await pumpEventQueue();
      expect(queueBuilds, 1);
      queueController.add(_queue([10, 20], 0));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), DrawnSkin(s1));
      expect(container.read(seekRandomStateProvider).next, DrawnSkin(s2));
    });

    test('entry change during skin list reload goes pending, promotes matching next, and never keeps old skin on multi-jump, queue replace, or removed next', () async {
      final store = MemorySettingsStore();
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);

      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final s3 = _skin(3, name: 'Gamma');
      final fakeSkins = _FakeInstalledSkins(
        AsyncData(InstalledSkinSeekStyles([s1, s2, s3])),
      );

      var pickLast = false;
      var pickCalls = 0;
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(() => fakeSkins),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          seekSkinRandomPickProvider.overrideWithValue((max) {
            pickCalls++;
            return pickLast ? max - 1 : 0;
          }),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      container.listen(seekRandomResolvedStyleProvider, (_, _) {});
      queueController.add(_queue([10, 20, 30, 40], 0));
      await pumpEventQueue();
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);

      // Entry 10 has Alpha (s1), pre-picked Beta (s2) for entry 20.
      expect(container.read(seekRandomStyleProvider), DrawnSkin(s1));
      expect(container.read(seekRandomStateProvider).next, DrawnSkin(s2));
      expect(container.read(seekRandomStateProvider).nextEntryId, 20);

      // Case 1: data -> loading (no value) -> 10 -> 20 (matches next B) -> data.
      // Flip picker to last candidate so a fresh pick excluding s1 would choose
      // s3 instead of promoting the stashed s2.
      fakeSkins.emitLoading();
      // Same entry 10 while loading still holds s1.
      expect(container.read(seekRandomStyleProvider), DrawnSkin(s1));

      queueController.add(_queue([10, 20, 30, 40], 1));
      await pumpEventQueue();
      // New entry 20 cannot be resolved yet -> pending (no old skin s1).
      expect(container.read(seekRandomStyleProvider), isNull);
      expect(container.read(seekRandomResolvedStyleProvider).shownMain, isNull);

      pickLast = true;
      final picksBeforeReturn = pickCalls;
      fakeSkins.emit([s1, s2, s3]);
      // Data back with s2 still readable -> promotes pre-picked s2 (not fresh s3!).
      expect(container.read(seekRandomStyleProvider), DrawnSkin(s2));
      expect(container.read(seekRandomStateProvider).currentEntryId, 20);
      // Only entry 30's next was picked; entry 20's current came from promotion.
      expect(pickCalls - picksBeforeReturn, 1);

      // Case 2: multi-jump during reload (20 -> 30 -> 40) -> pending -> never keeps s2.
      final on20 = _drawnSkin(container.read(seekRandomStyleProvider));
      fakeSkins.emitLoading();
      queueController.add(_queue([10, 20, 30, 40], 2));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), isNull);
      queueController.add(_queue([10, 20, 30, 40], 3));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), isNull);
      expect(container.read(seekRandomResolvedStyleProvider).shownMain, isNull);

      fakeSkins.emit([s1, s2, s3]);
      final on40 = _drawnSkin(container.read(seekRandomStyleProvider));
      expect(on40.installId, isNot(on20.installId));
      expect(container.read(seekRandomStateProvider).currentEntryId, 40);

      // Case 3: queue replaced during reload ([10..40] -> [100, 200]) -> never keeps on40.
      fakeSkins.emitLoading();
      queueController.add(_queue([100, 200], 0));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), isNull);
      expect(container.read(seekRandomResolvedStyleProvider).shownMain, isNull);

      fakeSkins.emit([s1, s2, s3]);
      final on100 = _drawnSkin(container.read(seekRandomStyleProvider));
      expect(on100.installId, isNot(on40.installId));
      final prePickedFor200 = _drawnSkin(
        container.read(seekRandomStateProvider).next,
      );
      expect(container.read(seekRandomStateProvider).nextEntryId, 200);

      // Case 4: pre-picked next B removed during reload while advancing 100 -> 200.
      fakeSkins.emitLoading();
      queueController.add(_queue([100, 200], 1));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), isNull);
      expect(container.read(seekRandomResolvedStyleProvider).shownMain, isNull);

      final remaining = [
        for (final s in [s1, s2, s3])
          if (s.installId != prePickedFor200.installId) s,
      ];
      fakeSkins.emit(remaining);
      final on200 = _drawnSkin(container.read(seekRandomStyleProvider));
      expect(on200.installId, isNot(on100.installId));
      expect(on200.installId, isNot(prePickedFor200.installId));
      expect(container.read(seekRandomStateProvider).currentEntryId, 200);
    });

    test('queue edit during skin list reload updates next entry link so advancing promotes the pre-picked skin', () async {
      final store = MemorySettingsStore();
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);

      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final s3 = _skin(3, name: 'Gamma');
      final fakeSkins = _FakeInstalledSkins(
        AsyncData(InstalledSkinSeekStyles([s1, s2, s3])),
      );

      var pickLast = false;
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(() => fakeSkins),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          seekSkinRandomPickProvider.overrideWithValue(
            (max) => pickLast ? max - 1 : 0,
          ),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      queueController.add(_queue([10, 20, 30], 0));
      await pumpEventQueue();
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      expect(container.read(seekRandomStyleProvider), DrawnSkin(s1));
      expect(container.read(seekRandomStateProvider).next, DrawnSkin(s2));
      expect(container.read(seekRandomStateProvider).nextEntryId, 20);

      // List starts reloading; user inserts entry 99 next, then advances 10 -> 99
      // before data returns.
      fakeSkins.emitLoading();
      queueController.add(_queue([10, 99, 20, 30], 0));
      await pumpEventQueue();
      expect(container.read(seekRandomStateProvider).next, DrawnSkin(s2));
      expect(container.read(seekRandomStateProvider).nextEntryId, 99);

      queueController.add(_queue([10, 99, 20, 30], 1));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), isNull);

      // Fresh pick would choose s3; promotion must keep s2 for entry 99.
      pickLast = true;
      fakeSkins.emit([s1, s2, s3]);
      expect(container.read(seekRandomStyleProvider), DrawnSkin(s2));
      expect(container.read(seekRandomStateProvider).currentEntryId, 99);
    });

    test('same entry drops to pending during reload when current skin fails decode by stamp', () async {
      final store = MemorySettingsStore();
      await store.write('playback.seek_bar_style', 'dots');
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);

      final sA = _skin(1, name: 'Alpha');
      final sB = _skin(2, name: 'Beta');
      final fakeSkins = _FakeInstalledSkins(
        AsyncData(InstalledSkinSeekStyles([sA, sB])),
      );

      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(() => fakeSkins),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      container.listen(seekRandomResolvedStyleProvider, (_, _) {});
      queueController.add(_queue([10, 20], 0));
      await pumpEventQueue();
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);

      expect(container.read(seekRandomStyleProvider), DrawnSkin(sA));
      expect(
        container.read(seekRandomResolvedStyleProvider).shownMain,
        DrawnSkin(sA),
      );

      // List reloads without a value; same entry keeps sA while healthy.
      fakeSkins.emitLoading();
      expect(container.read(seekRandomStyleProvider), DrawnSkin(sA));
      expect(
        container.read(seekRandomResolvedStyleProvider).shownMain,
        DrawnSkin(sA),
      );

      // Failure for a stale stamp is ignored.
      container
          .read(skinDecodeFailuresProvider.notifier)
          .markFailed(_skin(1, name: 'Alpha', version: 99));
      expect(container.read(seekRandomStyleProvider), DrawnSkin(sA));
      expect(
        container.read(seekRandomResolvedStyleProvider).shownMain,
        DrawnSkin(sA),
      );

      // Marking current sA failed at its active stamp immediately drops to
      // pending BEFORE data returns.
      container.read(skinDecodeFailuresProvider.notifier).markFailed(sA);
      expect(container.read(seekRandomStyleProvider), isNull);
      expect(container.read(seekRandomStateProvider).active, isFalse);
      expect(container.read(seekRandomResolvedStyleProvider).shownMain, isNull);

      // Once data returns with only 1 readable skin left, falls back to Dots.
      fakeSkins.emit([sA, sB]);
      expect(container.read(seekRandomStyleProvider), isNull);
      expect(
        container.read(seekRandomResolvedStyleProvider).shownMain,
        const DrawnBuiltin(SeekBarStyle.dots),
      );
    });

    test('queue edits (Play next / remove upcoming) keep the decoded next skin without re-decoding', () async {
      final store = MemorySettingsStore();
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);

      final validPng = pngBytes(16, 16);
      final codecFactory = FakeCodecFactory();
      final loader = _TrackingLoader(codecFactory: codecFactory.call);

      final s1 = _skin(1, name: 'Alpha', readAsset: (_) async => validPng);
      final s2 = _skin(2, name: 'Beta', readAsset: (_) async => validPng);
      final s3 = _skin(3, name: 'Gamma', readAsset: (_) async => validPng);

      var pickSeq = 0;
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([s1, s2, s3])),
            ),
          ),
          seekSkinLoaderProvider.overrideWithValue(loader),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          // Changing pick index every call ensures a re-pick would pick s3 instead of s2.
          seekSkinRandomPickProvider.overrideWithValue(
            (max) => (pickSeq++) % max,
          ),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      queueController.add(_queue([10, 20, 30], 0));
      await pumpEventQueue();
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);

      final preloadSub = container.listen(
        seekRandomSkinPreloadProvider(1.0),
        (_, _) {},
      );
      addTearDown(preloadSub.close);

      final cur = _drawnSkin(container.read(seekRandomStyleProvider));
      final initialNext = _drawnSkin(
        container.read(seekRandomStateProvider).next,
      );
      final keyCur = seekSkinStyleKey(cur, 1.0);
      final keyNext = seekSkinStyleKey(initialNext, 1.0);
      await until(
        () =>
            container.read(seekSkinStyleProvider(keyCur)).hasValue &&
            container.read(seekSkinStyleProvider(keyNext)).hasValue,
        what: 'initial current and next decoded',
      );
      final decodedNext = container
          .read(seekSkinStyleProvider(keyNext))
          .requireValue;
      final callsBeforeEdit = loader.calls.length;

      // Play next inserts entry 99 right after 10 -> nextEntryId changes 20 -> 99.
      queueController.add(_queue([10, 99, 20, 30], 0));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), DrawnSkin(cur));
      expect(
        container.read(seekRandomStateProvider).next,
        DrawnSkin(initialNext),
      );
      expect(container.read(seekRandomStateProvider).nextEntryId, 99);
      expect(loader.calls.length, callsBeforeEdit);
      expect(decodedNext.isDisposed, isFalse);

      // Remove upcoming entry 99 and 20 -> nextEntryId changes 99 -> 30.
      queueController.add(_queue([10, 30], 0));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), DrawnSkin(cur));
      expect(
        container.read(seekRandomStateProvider).next,
        DrawnSkin(initialNext),
      );
      expect(container.read(seekRandomStateProvider).nextEntryId, 30);
      expect(loader.calls.length, callsBeforeEdit);
      expect(decodedNext.isDisposed, isFalse);

      // Advancing 10 -> 30 promotes the still-decoded next skin with zero re-decode.
      queueController.add(_queue([10, 30], 1));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), DrawnSkin(initialNext));
      expect(
        identical(
          container.read(seekSkinStyleProvider(keyNext)).requireValue,
          decodedNext,
        ),
        isTrue,
      );
      expect(loader.calls.length, callsBeforeEdit);
    });
  });

  group('preload, keepAlive, dpr, and broken next replacement', () {
    test('pre-decodes next entry before switch at normalized dpr, keeps alive through switch, and disposes previous skin', () async {
      final store = MemorySettingsStore();
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);

      final validPng = pngBytes(16, 16);
      final codecFactory = FakeCodecFactory();
      final loader = _TrackingLoader(codecFactory: codecFactory.call);

      final s1 = _skin(1, name: 'Alpha', readAsset: (_) async => validPng);
      final s2 = _skin(2, name: 'Beta', readAsset: (_) async => validPng);
      final s3 = _skin(3, name: 'Gamma', readAsset: (_) async => validPng);

      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([s1, s2, s3])),
            ),
          ),
          seekSkinLoaderProvider.overrideWithValue(loader),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          // Picks index 0 from candidates: initial=s1, next=s2, next-after-s2=s1 or s3.
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      queueController.add(_queue([10, 20, 30], 0));
      await pumpEventQueue();
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);

      // Start preloading at dpr 2.1 (normalizes to 2.0).
      final preloadSub = container.listen(
        seekRandomSkinPreloadProvider(2.1),
        (_, _) {},
      );
      addTearDown(preloadSub.close);

      expect(container.read(seekRandomStyleProvider), DrawnSkin(s1));
      expect(container.read(seekRandomStateProvider).next, DrawnSkin(s2));

      final key1 = seekSkinStyleKey(s1, 2.0);
      final key2 = seekSkinStyleKey(s2, 2.0);
      expect(key2.dpr, 2.0);

      // Both s1 and s2 decode BEFORE switching to entry 20.
      await until(
        () =>
            container.read(seekSkinStyleProvider(key1)).hasValue &&
            container.read(seekSkinStyleProvider(key2)).hasValue,
        what: 'preload current and next skins',
      );
      final decoded1 = container.read(seekSkinStyleProvider(key1)).requireValue;
      final decoded2 = container.read(seekSkinStyleProvider(key2)).requireValue;
      expect(decoded1.isDisposed, isFalse);
      expect(decoded2.isDisposed, isFalse);
      expect(loader.calls.every((c) => c.dpr == 2.0), isTrue);
      final callsBeforeSwitch = loader.calls.length;

      // Now switch track 10 -> 20.
      // Pick sequence: current becomes s2 (promoted!), next becomes s1 (or another != s2).
      // Let's switch to [10, 20] where 20 is the last entry (next == null) so
      // s1 is definitely released and no third skin re-opens s1!
      queueController.add(_queue([10, 20], 1));
      await pumpEventQueue();

      expect(container.read(seekRandomStyleProvider), DrawnSkin(s2));
      // s2 is ALREADY synchronously ready with the exact same DecodedSkin
      // instance (zero re-decode, zero flash).
      final afterSwitch2 = container.read(seekSkinStyleProvider(key2));
      expect(afterSwitch2.hasValue, isTrue);
      expect(afterSwitch2.isLoading, isFalse);
      expect(identical(afterSwitch2.requireValue, decoded2), isTrue);
      expect(decoded2.isDisposed, isFalse);
      expect(loader.calls.length, callsBeforeSwitch);

      // Previous track's skin s1 was released and its GPU images disposed.
      await until(() => decoded1.isDisposed, what: 'old skin disposed');
      expect(decoded1.isDisposed, isTrue);

      // Disposing the preloader releases s2 as well.
      preloadSub.close();
      await until(() => decoded2.isDisposed, what: 'current skin disposed');
      expect(decoded2.isDisposed, isTrue);
    });

    test('a random scene skin preloads both of its pictures', () async {
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);
      final loader = _TrackingLoader(codecFactory: FakeCodecFactory().call);
      const scene = SeekbarSpec(
        track: SceneTrack(
          rest: 'assets/r.png',
          played: 'assets/p.png',
          tileWidth: 112,
        ),
      );
      Future<Uint8List?> read(String _) async => pngBytes(112, 72);
      final s1 = _skin(1, spec: scene, readAsset: read);
      final s2 = _skin(2, spec: scene, readAsset: read);
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([s1, s2])),
            ),
          ),
          seekSkinLoaderProvider.overrideWithValue(loader),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);
      container.listen(seekRandomStateProvider, (_, _) {});
      queueController.add(_queue([10, 20], 0));
      await pumpEventQueue();
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      container.listen(seekRandomSkinPreloadProvider(2), (_, _) {});
      expect(container.read(seekRandomStyleProvider), DrawnSkin(s1));

      final next = seekSkinStyleKey(s2, 2);
      await until(
        () => container.read(seekSkinStyleProvider(next)).hasValue,
        what: 'preload the next scene',
      );
      final decoded = container.read(seekSkinStyleProvider(next)).requireValue;
      expect(decoded.sceneRest, isNotNull);
      expect(decoded.scenePlayed, isNotNull);
      expect(loader.calls.map((c) => c.name).toSet(), {'r.png', 'p.png'});
    });

    test('pending switch to preloaded next during reload keeps its image alive past autoDispose and drops on further change, off, removal, failure, or stamp change', () async {
      final validPng = pngBytes(16, 16);

      Future<
        ({
          ProviderContainer container,
          _ReplayQueue queue,
          _FakeInstalledSkins fakeSkins,
          _TrackingLoader loader,
          InstalledSkinSeekStyle s1,
          InstalledSkinSeekStyle s2,
          InstalledSkinSeekStyle s3,
          SeekSkinStyleKey key2,
          DecodedSkin decoded1,
          DecodedSkin decoded2,
          int callsBeforeReload,
        })
      >
      setupPendingSwitch({List<int> entries = const [10, 20]}) async {
        final store = MemorySettingsStore();
        final queue = _ReplayQueue();
        addTearDown(queue.close);

        final codecFactory = FakeCodecFactory();
        final loader = _TrackingLoader(codecFactory: codecFactory.call);
        final s1 = _skin(1, name: 'Alpha', readAsset: (_) async => validPng);
        final s2 = _skin(2, name: 'Beta', readAsset: (_) async => validPng);
        final s3 = _skin(3, name: 'Gamma', readAsset: (_) async => validPng);
        final fakeSkins = _FakeInstalledSkins(
          AsyncData(InstalledSkinSeekStyles([s1, s2])),
        );
        final container = ProviderContainer(
          overrides: [
            settingsStoreProvider.overrideWithValue(store),
            installedSkinSeekStylesProvider.overrideWith(() => fakeSkins),
            seekSkinLoaderProvider.overrideWithValue(loader),
            playerCreatedProvider.overrideWithValue(true),
            queueViewProvider.overrideWith((ref) => queue.stream),
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );
        addTearDown(container.dispose);

        container.listen(seekRandomStateProvider, (_, _) {});
        container.listen(seekRandomResolvedStyleProvider, (_, _) {});
        queue.add(_queue(entries, 0));
        await pumpEventQueue();
        await container.read(seekRandomStateProvider.notifier).setEnabled(true);

        // Exactly one preload subscription keeps decoded skins alive.
        final preloadSub = container.listen(
          seekRandomSkinPreloadProvider(1.0),
          (_, _) {},
        );
        addTearDown(preloadSub.close);

        final key1 = seekSkinStyleKey(s1, 1.0);
        final key2 = seekSkinStyleKey(s2, 1.0);
        await until(
          () =>
              container.read(seekSkinStyleProvider(key1)).hasValue &&
              container.read(seekSkinStyleProvider(key2)).hasValue,
          what: 'initial current s1 and next s2 decoded',
        );
        final decoded1 = container
            .read(seekSkinStyleProvider(key1))
            .requireValue;
        final decoded2 = container
            .read(seekSkinStyleProvider(key2))
            .requireValue;
        final callsBeforeReload = loader.calls.length;

        // List reloads without value, then playback switches 10 -> 20.
        fakeSkins.emitLoading();
        queue.add(_queue(entries, 1));
        await pumpEventQueue();

        // Surface stays pending (null / sample) while waiting for data.
        expect(container.read(seekRandomStyleProvider), isNull);
        expect(container.read(seekRandomStateProvider).active, isFalse);
        expect(
          container.read(seekRandomResolvedStyleProvider).shownMain,
          isNull,
        );

        // Pump past autoDispose: s1 is released & disposed, proving autoDispose
        // ran, while pending s2 stays alive.
        await until(() => decoded1.isDisposed, what: 'old skin s1 disposed');
        await pumpEventQueue();
        expect(decoded1.isDisposed, isTrue);
        expect(decoded2.isDisposed, isFalse);

        return (
          container: container,
          queue: queue,
          fakeSkins: fakeSkins,
          loader: loader,
          s1: s1,
          s2: s2,
          s3: s3,
          key2: key2,
          decoded1: decoded1,
          decoded2: decoded2,
          callsBeforeReload: callsBeforeReload,
        );
      }

      // Main case: data returns with same s2 -> exact same DecodedSkin instance
      // and zero extra decodes.
      final kept = await setupPendingSwitch();
      kept.fakeSkins.emit([kept.s1, kept.s2]);
      expect(kept.container.read(seekRandomStyleProvider), DrawnSkin(kept.s2));
      expect(kept.decoded2.isDisposed, isFalse);
      expect(
        identical(
          kept.container.read(seekSkinStyleProvider(kept.key2)).requireValue,
          kept.decoded2,
        ),
        isTrue,
      );
      expect(kept.loader.calls.length, kept.callsBeforeReload);

      // Drop on further entry change (20 -> 30 while still loading).
      final jumped = await setupPendingSwitch(entries: const [10, 20, 30]);
      jumped.queue.add(_queue([10, 20, 30], 2));
      await pumpEventQueue();
      await until(
        () => jumped.decoded2.isDisposed,
        what: 'pending s2 disposed on further entry change',
      );
      expect(jumped.decoded2.isDisposed, isTrue);

      // Drop on random turned off while pending (via manual style choice, since
      // setEnabled is refused while the installed skin list is loading).
      final turnedOff = await setupPendingSwitch();
      await turnedOff.container
          .read(seekRandomStateProvider.notifier)
          .chooseStyle(const BuiltinSeekStyle(SeekBarStyle.dots))
          .persisted;
      await until(
        () => turnedOff.decoded2.isDisposed,
        what: 'pending s2 disposed on random off',
      );
      expect(turnedOff.decoded2.isDisposed, isTrue);

      // Drop on removal (data returns without s2).
      final removed = await setupPendingSwitch();
      removed.fakeSkins.emit([removed.s1, removed.s3]);
      await until(
        () => removed.decoded2.isDisposed,
        what: 'pending s2 disposed on removal',
      );
      expect(removed.decoded2.isDisposed, isTrue);

      // Drop on failure while still loading.
      final failed = await setupPendingSwitch();
      failed.container
          .read(skinDecodeFailuresProvider.notifier)
          .markFailed(failed.s2);
      await until(
        () => failed.decoded2.isDisposed,
        what: 'pending s2 disposed on failure',
      );
      expect(failed.decoded2.isDisposed, isTrue);

      // Drop on stamp change (data returns with s2 at new version).
      final stamped = await setupPendingSwitch();
      final s2v2 = _skin(
        2,
        name: 'Beta',
        version: 2,
        readAsset: (_) async => validPng,
      );
      stamped.fakeSkins.emit([stamped.s1, s2v2]);
      await until(
        () => stamped.decoded2.isDisposed,
        what: 'pending s2 disposed on stamp change',
      );
      expect(stamped.decoded2.isDisposed, isTrue);
    });

    test('broken pick for next entry fails preload decode -> immediately picks and preloads another skin', () async {
      final store = MemorySettingsStore();
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);

      final validPng = pngBytes(16, 16);
      final codecFactory = FakeCodecFactory();
      final loader = _TrackingLoader(
        codecFactory: codecFactory.call,
        failAssetNames: const {'bad.png'},
      );

      final s1 = _skin(1, name: 'Alpha', readAsset: (_) async => validPng);
      final s2BrokenNext = _skin(
        2,
        name: 'BetaBad',
        spec: const SeekbarSpec(
          track: FlatTrack(),
          thumb: SpriteThumb(
            image: 'assets/bad.png',
            width: 16,
            height: 16,
            anchorX: 0.5,
            anchorY: 0.5,
          ),
        ),
        readAsset: (_) async => validPng,
      );
      final s3 = _skin(3, name: 'GammaGood', readAsset: (_) async => validPng);

      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([s1, s2BrokenNext, s3])),
            ),
          ),
          seekSkinLoaderProvider.overrideWithValue(loader),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      queueController.add(_queue([10, 20], 0));
      await pumpEventQueue();
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);

      // Initially picked s1 as current and s2BrokenNext as next.
      expect(container.read(seekRandomStyleProvider), DrawnSkin(s1));
      expect(
        container.read(seekRandomStateProvider).next,
        DrawnSkin(s2BrokenNext),
      );

      // Preloader decodes s2BrokenNext -> decode fails -> marked failed ->
      // random state immediately picks s3 as replacement next and preloads it!
      final preloadSub = container.listen(
        seekRandomSkinPreloadProvider(1.0),
        (_, _) {},
      );
      addTearDown(preloadSub.close);

      await until(
        () => container.read(seekRandomStateProvider).next == DrawnSkin(s3),
        what: 'broken next replaced with s3',
      );
      final key3 = seekSkinStyleKey(s3, 1.0);
      await until(
        () => container.read(seekSkinStyleProvider(key3)).hasValue,
        what: 'replacement next skin s3 pre-decoded',
      );
      expect(
        container.read(skinDecodeFailuresProvider).isFailed(s2BrokenNext),
        isTrue,
      );

      // Switching to entry 20 shows s3 immediately!
      queueController.add(_queue([10, 20], 1));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), DrawnSkin(s3));
    });

    test('preload decode AsyncError logs warning and marks failed by stamp; cancelled decode error is ignored', () async {
      final store = MemorySettingsStore();
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);

      final validPng = pngBytes(16, 16);
      final codecFactory = FakeCodecFactory();
      final loader = _ThrowingLoader(
        codecFactory: codecFactory.call,
        throwAssetNames: const {'crash.png'},
      );

      final s1 = _skin(1, name: 'Alpha', readAsset: (_) async => validPng);
      final s2Crash = _skin(
        2,
        name: 'BetaCrash',
        spec: const SeekbarSpec(
          track: FlatTrack(),
          thumb: SpriteThumb(
            image: 'assets/crash.png',
            width: 16,
            height: 16,
            anchorX: 0.5,
            anchorY: 0.5,
          ),
        ),
        readAsset: (_) async => validPng,
      );
      final s3 = _skin(3, name: 'GammaGood', readAsset: (_) async => validPng);

      final logs = <LogRecord>[];
      final logSub = Logger('seek_skin_random').onRecord.listen((record) {
        if (record.loggerName == 'seek_skin_random') logs.add(record);
      });
      addTearDown(logSub.cancel);

      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([s1, s2Crash, s3])),
            ),
          ),
          seekSkinLoaderProvider.overrideWithValue(loader),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      queueController.add(_queue([10, 20], 0));
      await pumpEventQueue();
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      expect(container.read(seekRandomStateProvider).next, DrawnSkin(s2Crash));

      final preloadSub = container.listen(
        seekRandomSkinPreloadProvider(1.0),
        (_, _) {},
      );
      addTearDown(preloadSub.close);

      await until(
        () => container.read(seekRandomStateProvider).next == DrawnSkin(s3),
        what: 'crashing next replaced with s3',
      );
      expect(
        container.read(skinDecodeFailuresProvider).isFailed(s2Crash),
        isTrue,
      );
      expect(logs, isNotEmpty);

      // Cancellation check: if a failing decode is disposed before it settles,
      // the preloader ignores it (no failure recorded, no warning logged).
      logs.clear();
      final pending = Completer<Uint8List?>();
      final s4Slow = _skin(
        4,
        name: 'DeltaSlow',
        spec: const SeekbarSpec(
          track: FlatTrack(),
          thumb: SpriteThumb(
            image: 'assets/crash.png',
            width: 16,
            height: 16,
            anchorX: 0.5,
            anchorY: 0.5,
          ),
        ),
        readAsset: (_) => pending.future,
      );
      final cancelQueue = _ReplayQueue();
      addTearDown(cancelQueue.close);
      final cancelContainer = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([s1, s4Slow])),
            ),
          ),
          seekSkinLoaderProvider.overrideWithValue(loader),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => cancelQueue.stream),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(cancelContainer.dispose);
      cancelContainer.listen(seekRandomStateProvider, (_, _) {});
      cancelQueue.add(_queue([10, 20], 0));
      await pumpEventQueue();
      await cancelContainer
          .read(seekRandomStateProvider.notifier)
          .setEnabled(true);
      final cancelSub = cancelContainer.listen(
        seekRandomSkinPreloadProvider(1.0),
        (_, _) {},
      );
      addTearDown(cancelSub.close);
      await pumpEventQueue();
      // Drop next preload (repeat-one cancels s4Slow) before its read fails.
      cancelQueue.add(_queue([10, 20], 0, repeat: RepeatMode.one));
      await pumpEventQueue();
      pending.completeError(StateError('late read failure after cancel'));
      await pumpEventQueue();
      expect(
        cancelContainer.read(skinDecodeFailuresProvider).isFailed(s4Slow),
        isFalse,
      );
      expect(logs, isEmpty);

      // Preloader's own isCancelled() guard: when a subscribed key is already
      // in AsyncError (scheduling the microtask error handler) and the key is
      // dropped before that microtask executes while the preloader itself stays
      // mounted, the cancelled error must be ignored.
      final s5PreFailed = _skin(
        5,
        name: 'EchoPreFailed',
        spec: const SeekbarSpec(
          track: FlatTrack(),
          thumb: SpriteThumb(
            image: 'assets/crash.png',
            width: 16,
            height: 16,
            anchorX: 0.5,
            anchorY: 0.5,
          ),
        ),
        readAsset: (_) async => validPng,
      );
      final microQueue = _ReplayQueue();
      addTearDown(microQueue.close);
      final microContainer = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([s1, s5PreFailed])),
            ),
          ),
          seekSkinLoaderProvider.overrideWithValue(loader),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => microQueue.stream),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(microContainer.dispose);
      microContainer.listen(seekRandomStateProvider, (_, _) {});
      microQueue.add(_queue([10, 20], 0));
      await pumpEventQueue();
      await microContainer
          .read(seekRandomStateProvider.notifier)
          .setEnabled(true);
      expect(
        microContainer.read(seekRandomStateProvider).next,
        DrawnSkin(s5PreFailed),
      );

      // Settle s5PreFailed's decode provider into AsyncError before preloader
      // attaches to it.
      final key5 = seekSkinStyleKey(s5PreFailed, 1.0);
      final keepErr = microContainer.listen(
        seekSkinStyleProvider(key5),
        (_, _) {},
      );
      addTearDown(keepErr.close);
      await until(
        () => microContainer.read(seekSkinStyleProvider(key5)).hasError,
        what: 's5PreFailed decode settled to AsyncError',
      );
      expect(
        microContainer.read(skinDecodeFailuresProvider).isFailed(s5PreFailed),
        isFalse,
      );

      // Subscribing schedules the microtask error handler for key5; turning
      // random off synchronously cancels key5 before that microtask runs while
      // microPreloadSub itself remains mounted.
      final microPreloadSub = microContainer.listen(
        seekRandomSkinPreloadProvider(1.0),
        (_, _) {},
      );
      addTearDown(microPreloadSub.close);
      unawaited(
        microContainer.read(seekRandomStateProvider.notifier).setEnabled(false),
      );
      await pumpEventQueue();
      expect(
        microContainer.read(skinDecodeFailuresProvider).isFailed(s5PreFailed),
        isFalse,
      );
      expect(logs, isEmpty);
    });
  });

  group('< 2 readable, off restoration, manual pick + Undo, removal, waveform-less, D10', () {
    test('< 2 readable skins behaves as off and shows style before random without clearing setting on decode failure', () async {
      final store = MemorySettingsStore();
      await store.write('playback.seek_bar_style', 'dots');
      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final fakeSkins = _FakeInstalledSkins(
        AsyncData(InstalledSkinSeekStyles([s1, s2])),
      );

      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(() => fakeSkins),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStyleProvider, (_, _) {});
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      expect(container.read(seekRandomStyleProvider), DrawnSkin(s1));
      expect(
        container.read(seekRandomResolvedStyleProvider).shownMain,
        DrawnSkin(s1),
      );

      // s2 fails runtime decode (still installed, not removed) -> only 1 readable.
      container.read(skinDecodeFailuresProvider.notifier).markFailed(s2);
      expect(container.read(seekRandomStyleProvider), isNull);
      expect(container.read(seekSkinRandomProvider), isTrue);
      expect(
        container.read(seekRandomResolvedStyleProvider).shownMain,
        const DrawnBuiltin(SeekBarStyle.dots),
      );

      // Repairing s2 (new version) clears failure -> random resumes automatically.
      final s2Fixed = _skin(2, name: 'Beta', version: 2);
      fakeSkins.emit([s1, s2Fixed]);
      expect(container.read(seekRandomStyleProvider), isNotNull);
      expect(
        container.read(seekRandomResolvedStyleProvider).shownMain,
        isA<DrawnSkin>(),
      );
    });

    test('turning switch off restores style before random, or default Bars if that skin was removed', () async {
      final store = MemorySettingsStore();
      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final s3 = _skin(3, name: 'Gamma');
      final fakeSkins = _FakeInstalledSkins(
        AsyncData(InstalledSkinSeekStyles([s1, s2, s3])),
      );

      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(() => fakeSkins),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      // Case 1: built-in before random -> restored on off.
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.line));
      container.listen(seekRandomStyleProvider, (_, _) {});
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      expect(
        container.read(seekSkinBeforeRandomProvider),
        const BuiltinSeekStyle(SeekBarStyle.line),
      );
      await container.read(seekRandomStateProvider.notifier).setEnabled(false);
      expect(
        container.read(seekStyleChoiceProvider),
        const BuiltinSeekStyle(SeekBarStyle.line),
      );
      expect(container.read(seekSkinRandomProvider), isFalse);

      // Case 2: skin s1 before random, s1 removed while 2 skins remain ->
      // turning off falls back to default Bars.
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(SkinSeekStyle(s1.installId));
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      fakeSkins.emit([s2, s3]);
      expect(container.read(seekSkinRandomProvider), isTrue);

      await container.read(seekRandomStateProvider.notifier).setEnabled(false);
      expect(
        container.read(seekStyleChoiceProvider),
        const BuiltinSeekStyle(SeekBarStyle.bars),
      );
      expect(container.read(seekSkinRandomProvider), isFalse);
    });

    test('manual pick / Use turns random off, returns turnedOffRandom flag, and Undo restores both', () async {
      final store = MemorySettingsStore();
      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([s1, s2])),
            ),
          ),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.dots));
      container.listen(seekRandomStyleProvider, (_, _) {});
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      final pickedBefore = container.read(seekRandomStyleProvider);
      expect(pickedBefore, DrawnSkin(s1));

      // Manual pick while random is on.
      final result = container
          .read(seekRandomStateProvider.notifier)
          .chooseStyle(SkinSeekStyle(s2.installId));
      await result.persisted;
      expect(result.changed, isTrue);
      expect(result.turnedOffRandom, isTrue);
      expect(container.read(seekSkinRandomProvider), isFalse);
      expect(container.read(seekRandomStyleProvider), isNull);
      expect(
        container.read(seekStyleChoiceProvider),
        SkinSeekStyle(s2.installId),
      );

      // Undo restores both previous style (Dots) and random switch ON (and same pick s1).
      await container
          .read(seekRandomStateProvider.notifier)
          .undoChooseStyle(result, applied: SkinSeekStyle(s2.installId));
      expect(container.read(seekSkinRandomProvider), isTrue);
      expect(
        container.read(seekStyleChoiceProvider),
        const BuiltinSeekStyle(SeekBarStyle.dots),
      );
      expect(
        container.read(seekSkinBeforeRandomProvider),
        const BuiltinSeekStyle(SeekBarStyle.dots),
      );
      expect(container.read(seekRandomStyleProvider), pickedBefore);

      // Manual pick when random is already off reports turnedOffRandom == false.
      await container.read(seekRandomStateProvider.notifier).setEnabled(false);
      final plain = container
          .read(seekRandomStateProvider.notifier)
          .chooseStyle(const BuiltinSeekStyle(SeekBarStyle.mirror));
      await plain.persisted;
      expect(plain.changed, isTrue);
      expect(plain.turnedOffRandom, isFalse);
    });

    test('removing a skin down to 1 readable turns random off and restores prior style (or default if removed)', () async {
      final store = MemorySettingsStore();
      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final fakeSkins = _FakeInstalledSkins(
        AsyncData(InstalledSkinSeekStyles([s1, s2])),
      );
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(() => fakeSkins),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.squiggle));
      container.listen(seekRandomStyleProvider, (_, _) {});
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      expect(container.read(seekSkinRandomProvider), isTrue);

      // Remove s2 -> 1 readable left -> turns random off, restores Squiggle.
      fakeSkins.emit([s1]);
      expect(container.read(seekSkinRandomProvider), isFalse);
      expect(container.read(seekRandomStyleProvider), isNull);
      expect(
        container.read(seekStyleChoiceProvider),
        const BuiltinSeekStyle(SeekBarStyle.squiggle),
      );

      // Reinstall s2, choose s2, enable random, then remove s2 ->
      // before-random was s2 (removed) -> turns random off, falls back to Bars.
      fakeSkins.emit([s1, s2]);
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(SkinSeekStyle(s2.installId));
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      fakeSkins.emit([s1]);
      expect(container.read(seekSkinRandomProvider), isFalse);
      expect(
        container.read(seekStyleChoiceProvider),
        const BuiltinSeekStyle(SeekBarStyle.bars),
      );
    });

    test('waveform-less track meeting a randomly picked wave skin draws ★ fallback; flat skin draws itself; D10 keeps resolvedSeekStyleProvider untouched', () async {
      final store = MemorySettingsStore();
      await store.write('playback.seek_bar_style', 'dots');
      await store.write('playback.seek_bar_fallback', 'squiggle');

      final waveSkin = _skin(1, name: 'WaveSkin', spec: _spriteSpec);
      final flatSkin = _skin(2, name: 'FlatSkin', spec: _flatSpec);
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);

      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([waveSkin, flatSkin])),
            ),
          ),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          nowPlayingProvider.overrideWith(
            (ref) => Stream.value(const NowPlaying(entryId: 10)),
          ),
          waveformProvider.overrideWith(
            (ref) => Stream.value(
              const WaveformView(entryId: 10, status: WaveformStatus.none),
            ),
          ),
          // Alphabetically: FlatSkin (0), WaveSkin (1) -> pick 1 first (WaveSkin).
          seekSkinRandomPickProvider.overrideWithValue((max) => max - 1),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      queueController.add(_queue([10, 20], 0));
      await pumpEventQueue();
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);

      expect(container.read(seekRandomStyleProvider), DrawnSkin(waveSkin));

      // Hidden D10 check: Now Playing's resolvedSeekStyleProvider and
      // seekMainDrawProvider still draw the stored style (Dots), untouched.
      expect(
        container.read(resolvedSeekStyleProvider).shownMain,
        const DrawnBuiltin(SeekBarStyle.dots),
      );
      expect(
        container.read(seekMainDrawProvider)?.drawn,
        const DrawnBuiltin(SeekBarStyle.dots),
      );

      // Waveform-less track meeting waveSkin -> draws ★ Squiggle!
      final sub = container.listen(seekSkinsPreviewDrawProvider, (_, _) {});
      addTearDown(sub.close);
      await pumpEventQueue();
      final previewWave = container.read(seekSkinsPreviewDrawProvider);
      expect(previewWave.fallbackShown, isTrue);
      expect(
        previewWave.draw?.drawn,
        const DrawnBuiltin(SeekBarStyle.squiggle),
      );

      // Switch to entry 20 -> picks flatSkin -> does NOT fall back to ★.
      queueController.add(_queue([10, 20], 1));
      await pumpEventQueue();
      expect(container.read(seekRandomStyleProvider), DrawnSkin(flatSkin));
      final previewFlat = container.read(seekSkinsPreviewDrawProvider);
      expect(previewFlat.fallbackShown, isFalse);
      expect(previewFlat.draw?.drawn, DrawnSkin(flatSkin));
    });

    test(
      'stale Undo is a no-op after a later toggle on -> off or another change',
      () async {
        final store = MemorySettingsStore();
        final s1 = _skin(1, name: 'Alpha');
        final s2 = _skin(2, name: 'Beta');
        final container = ProviderContainer(
          overrides: [
            settingsStoreProvider.overrideWithValue(store),
            installedSkinSeekStylesProvider.overrideWith(
              () => _FakeInstalledSkins(
                AsyncData(InstalledSkinSeekStyles([s1, s2])),
              ),
            ),
            seekSkinRandomPickProvider.overrideWithValue((_) => 0),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(seekStyleChoiceProvider.notifier)
            .set(const BuiltinSeekStyle(SeekBarStyle.dots));
        container.listen(seekRandomStateProvider, (_, _) {});
        await container.read(seekRandomStateProvider.notifier).setEnabled(true);

        // Pick Line from random -> random off, style is Line.
        final firstResult = container
            .read(seekRandomStateProvider.notifier)
            .chooseStyle(const BuiltinSeekStyle(SeekBarStyle.line));
        await firstResult.persisted;
        expect(container.read(seekSkinRandomProvider), isFalse);
        expect(
          container.read(seekStyleChoiceProvider),
          const BuiltinSeekStyle(SeekBarStyle.line),
        );

        // Toggle random ON then OFF -> back to Line with random false.
        await container.read(seekRandomStateProvider.notifier).setEnabled(true);
        await container
            .read(seekRandomStateProvider.notifier)
            .setEnabled(false);
        expect(container.read(seekSkinRandomProvider), isFalse);
        expect(
          container.read(seekStyleChoiceProvider),
          const BuiltinSeekStyle(SeekBarStyle.line),
        );

        // Old Undo must be a no-op (must NOT re-enable random or restore Dots).
        await container
            .read(seekRandomStateProvider.notifier)
            .undoChooseStyle(
              firstResult,
              applied: const BuiltinSeekStyle(SeekBarStyle.line),
            );
        expect(container.read(seekSkinRandomProvider), isFalse);
        expect(
          container.read(seekStyleChoiceProvider),
          const BuiltinSeekStyle(SeekBarStyle.line),
        );
        expect(container.read(seekSkinBeforeRandomProvider), isNull);
      },
    );

    test('Undo does not write back a removed skin ref, but keeps stored ref on list error', () async {
      final store = MemorySettingsStore();
      final sA = _skin(1, name: 'Alpha');
      final sB = _skin(2, name: 'Beta');
      final fakeSkins = _FakeInstalledSkins(
        AsyncData(InstalledSkinSeekStyles([sA, sB])),
      );
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(() => fakeSkins),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      // Start with skin A -> random on -> pick Line -> remove A leaving only B -> Undo.
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(SkinSeekStyle(sA.installId));
      container.listen(seekRandomStateProvider, (_, _) {});
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);

      final pickedLine = container
          .read(seekRandomStateProvider.notifier)
          .chooseStyle(const BuiltinSeekStyle(SeekBarStyle.line));
      await pickedLine.persisted;
      expect(store.read('playback.seek_bar_style'), 'line');

      // Remove A leaving only B (< 2 skins).
      fakeSkins.emit([sB]);
      await container
          .read(seekRandomStateProvider.notifier)
          .undoChooseStyle(
            pickedLine,
            applied: const BuiltinSeekStyle(SeekBarStyle.line),
          );
      expect(
        store.read('playback.seek_bar_style'),
        isNot('skin:${sA.installId}'),
      );
      expect(store.read('playback.seek_bar_style'), 'bars');
      expect(
        container.read(seekStyleChoiceProvider),
        const BuiltinSeekStyle(SeekBarStyle.bars),
      );
      expect(container.read(seekSkinRandomProvider), isFalse);

      // Failed list read is not proof of removal: keep stored skin ref unchanged.
      fakeSkins.emit([sA, sB]);
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(SkinSeekStyle(sA.installId));
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      final pickedDots = container
          .read(seekRandomStateProvider.notifier)
          .chooseStyle(const BuiltinSeekStyle(SeekBarStyle.dots));
      await pickedDots.persisted;

      fakeSkins.emitError(StateError('storage unavailable'));
      await container
          .read(seekRandomStateProvider.notifier)
          .undoChooseStyle(
            pickedDots,
            applied: const BuiltinSeekStyle(SeekBarStyle.dots),
          );
      expect(store.read('playback.seek_bar_style'), 'skin:${sA.installId}');
      expect(
        container.read(seekStyleChoiceProvider),
        SkinSeekStyle(sA.installId),
      );
      expect(container.read(seekSkinRandomProvider), isTrue);
    });

    test('Undo restores stored random flag when random was on but acting as off (< 2 readable)', () async {
      final store = MemorySettingsStore();
      await store.write('playback.seek_bar_style', 'dots');
      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final fakeSkins = _FakeInstalledSkins(
        AsyncData(InstalledSkinSeekStyles([s1, s2])),
      );
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(() => fakeSkins),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      // s2 fails decode -> < 2 readable -> acting as off, flag stays stored true.
      container.read(skinDecodeFailuresProvider.notifier).markFailed(s2);
      expect(container.read(seekSkinRandomProvider), isTrue);
      expect(container.read(seekRandomStyleProvider), isNull);

      // Manual pick clears stored random flag, reports turnedOffRandom == false
      // (since it was acting as off) and previousRandomStored == true.
      final result = container
          .read(seekRandomStateProvider.notifier)
          .chooseStyle(const BuiltinSeekStyle(SeekBarStyle.line));
      await result.persisted;
      expect(result.changed, isTrue);
      expect(result.turnedOffRandom, isFalse);
      expect(result.previousRandomStored, isTrue);
      expect(container.read(seekSkinRandomProvider), isFalse);
      expect(store.read('playback.seek_skin_random'), isFalse);

      // Undo sets stored random flag back to true and restores previousBeforeRandom.
      await container
          .read(seekRandomStateProvider.notifier)
          .undoChooseStyle(
            result,
            applied: const BuiltinSeekStyle(SeekBarStyle.line),
          );
      expect(container.read(seekSkinRandomProvider), isTrue);
      expect(store.read('playback.seek_skin_random'), isTrue);
      expect(
        container.read(seekSkinBeforeRandomProvider),
        const BuiltinSeekStyle(SeekBarStyle.dots),
      );
      expect(
        container.read(seekStyleChoiceProvider),
        const BuiltinSeekStyle(SeekBarStyle.dots),
      );
    });

    test('random preview with wave skin before player exists shows sample without creating playerControllerProvider', () async {
      final store = MemorySettingsStore();
      await store.write('playback.seek_bar_style', 'flat');
      final waveSkin = _skin(1, name: 'WaveA', spec: _spriteSpec);
      final waveSkin2 = _skin(2, name: 'WaveB', spec: _spriteSpec);
      final phase = NotifierProvider<_BoolNotifier, bool>(_BoolNotifier.new);
      var playerCreated = false;
      var nowPlayingBuilds = 0;

      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([waveSkin, waveSkin2])),
            ),
          ),
          playerCreatedProvider.overrideWith((ref) => ref.watch(phase)),
          playerControllerProvider.overrideWith((ref) {
            playerCreated = true;
            throw StateError('playerControllerProvider must not be created');
          }),
          nowPlayingProvider.overrideWith((ref) {
            nowPlayingBuilds++;
            return Stream.value(const NowPlaying(entryId: 10));
          }),
          waveformProvider.overrideWith(
            (ref) => Stream.value(
              const WaveformView(entryId: 10, status: WaveformStatus.none),
            ),
          ),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      expect(container.read(seekRandomStyleProvider), DrawnSkin(waveSkin));

      // Read random preview before playerCreatedProvider flips true.
      final previewSub = container.listen(
        seekSkinsPreviewDrawProvider,
        (_, _) {},
      );
      addTearDown(previewSub.close);
      final beforePlayer = container.read(seekSkinsPreviewDrawProvider);
      expect(beforePlayer.draw?.drawn, DrawnSkin(waveSkin));
      expect(beforePlayer.levels, isNull);
      expect(beforePlayer.fallbackShown, isFalse);
      expect(playerCreated, isFalse);
      expect(nowPlayingBuilds, 0);

      // Once player exists, preview subscribes and follows waveform status.
      container.read(phase.notifier).set(true);
      await pumpEventQueue();
      expect(nowPlayingBuilds, 1);
      expect(
        container.read(seekSkinsPreviewDrawProvider).fallbackShown,
        isTrue,
      );
    });

    test('removal auto-turn-off logs throwing settings store instead of leaking unhandled error', () async {
      final store = _ThrowingWriteStore();
      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final fakeSkins = _FakeInstalledSkins(
        AsyncData(InstalledSkinSeekStyles([s1, s2])),
      );
      final logs = <LogRecord>[];
      final logSub = Logger('seek_skin_random').onRecord.listen((record) {
        if (record.loggerName == 'seek_skin_random') logs.add(record);
      });
      addTearDown(logSub.cancel);

      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(() => fakeSkins),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      await pumpEventQueue();
      expect(container.read(seekSkinRandomProvider), isTrue);

      store.failWrites = true;
      final zoneErrors = <Object>[];
      await runZonedGuarded(() async {
        fakeSkins.emit([s1]);
        await pumpEventQueue();
      }, (e, _) => zoneErrors.add(e));
      expect(zoneErrors, isEmpty);
      expect(logs, isNotEmpty);
      expect(container.read(seekSkinRandomProvider), isFalse);
    });

    test('preview draw rules: squiggle (music) is never replaced, no-waveform styles show no notice and skip waveform, computing/stale waveforms keep main', () async {
      var waveformSubscriptions = 0;
      final waveformCtrl = StreamController<WaveformView>.broadcast(
        onListen: () => waveformSubscriptions++,
      );
      addTearDown(waveformCtrl.close);
      final store = MemorySettingsStore();
      await store.write(seekStyleChoiceSetting.key, SeekBarStyle.flat.name);

      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          playerCreatedProvider.overrideWithValue(true),
          nowPlayingProvider.overrideWith(
            (_) => Stream.value(const NowPlaying(entryId: 7)),
          ),
          waveformProvider.overrideWith((_) => waveformCtrl.stream),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(seekSkinsPreviewDrawProvider, (_, _) {});
      addTearDown(sub.close);
      await pumpEventQueue();

      // Style that needs no waveform (Flat) shows no notice and never
      // subscribes to waveformProvider.
      final flatDraw = container.read(seekSkinsPreviewDrawProvider);
      expect(flatDraw.draw?.base, SeekBarStyle.flat);
      expect(flatDraw.fallbackShown, isFalse);
      expect(waveformSubscriptions, 0);

      // Squiggle with music motion needs waveform, but is NEVER replaced by ★
      // when the track settles with WaveformStatus.none.
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.squiggle));
      await store.write('playback.seek_bar_tuning', {
        'squiggle': {'motion': 'music'},
      });
      container.invalidate(seekStyleTuningProvider);
      await pumpEventQueue();
      expect(waveformSubscriptions, 1);

      waveformCtrl.add(
        const WaveformView(entryId: 7, status: WaveformStatus.none),
      );
      await pumpEventQueue();
      final squiggleDraw = container.read(seekSkinsPreviewDrawProvider);
      expect(squiggleDraw.draw?.base, SeekBarStyle.squiggle);
      expect(squiggleDraw.fallbackShown, isFalse);

      // Wave style (Bars): computing and stale-entry waveforms keep main
      // with no notice; only settled none for the current entry shows ★.
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.bars));
      await pumpEventQueue();

      waveformCtrl.add(
        const WaveformView(entryId: 7, status: WaveformStatus.computing),
      );
      await pumpEventQueue();
      final computingDraw = container.read(seekSkinsPreviewDrawProvider);
      expect(computingDraw.draw?.base, SeekBarStyle.bars);
      expect(computingDraw.fallbackShown, isFalse);

      waveformCtrl.add(
        const WaveformView(entryId: 99, status: WaveformStatus.none),
      );
      await pumpEventQueue();
      final staleDraw = container.read(seekSkinsPreviewDrawProvider);
      expect(staleDraw.draw?.base, SeekBarStyle.bars);
      expect(staleDraw.fallbackShown, isFalse);

      waveformCtrl.add(
        const WaveformView(entryId: 7, status: WaveformStatus.none),
      );
      await pumpEventQueue();
      final settledNone = container.read(seekSkinsPreviewDrawProvider);
      expect(settledNone.draw?.base, SeekBarStyle.flat);
      expect(settledNone.fallbackShown, isTrue);
    });
  });

  group('include built-in styles in random pool', () {
    test('seekSkinRandomBuiltinsSetting defaults off, round-trips bool, refuses garbage', () async {
      final store = MemorySettingsStore();
      expect(readSetting(store, seekSkinRandomBuiltinsSetting), isFalse);

      await writeSetting(store, seekSkinRandomBuiltinsSetting, true);
      expect(store.read('playback.seek_skin_random_builtins'), isTrue);
      expect(readSetting(store, seekSkinRandomBuiltinsSetting), isTrue);

      await store.write('playback.seek_skin_random_builtins', 'yes');
      expect(readSetting(store, seekSkinRandomBuiltinsSetting), isFalse);
    });

    test('domain pool includes all readable skins plus every SeekBarStyle in the grid (including flat) when enabled', () {
      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final pool = randomSeekStylePool([s1, s2], includeBuiltins: true);

      expect(pool, [
        SkinSeekStyle(s1.installId),
        SkinSeekStyle(s2.installId),
        for (final style in SeekBarStyle.values) BuiltinSeekStyle(style),
      ]);
      expect(pool, contains(const BuiltinSeekStyle(SeekBarStyle.flat)));
      expect(pool.length, 2 + SeekBarStyle.values.length);

      // Picking every index covers both skins and every built-in (incl. flat).
      final picked = {
        for (var i = 0; i < pool.length; i++)
          pickRandomSeekStyle(
            [s1, s2],
            includeBuiltins: true,
            nextInt: (_) => i,
          ),
      };
      expect(picked, pool.toSet());
    });

    test('domain picking with 0 skins and includeBuiltins on picks built-ins without repeating exclude', () {
      final first = pickRandomSeekStyle(
        const [],
        includeBuiltins: true,
        nextInt: (_) => 0,
      );
      expect(first, const BuiltinSeekStyle(SeekBarStyle.bars));

      final second = pickRandomSeekStyle(
        const [],
        includeBuiltins: true,
        exclude: first,
        nextInt: (_) => 0,
      );
      expect(second, const BuiltinSeekStyle(SeekBarStyle.dots));
      expect(second, isNot(first));

      // Selecting the last candidate reaches SeekBarStyle.flat.
      final last = pickRandomSeekStyle(
        const [],
        includeBuiltins: true,
        nextInt: (max) => max - 1,
      );
      expect(last, const BuiltinSeekStyle(SeekBarStyle.flat));
    });

    test(
      'domain picking with includeBuiltins off only considers readable skins',
      () {
        final s1 = _skin(1, name: 'Alpha');
        final s2 = _skin(2, name: 'Beta');

        expect(randomSeekStylePool([s1], includeBuiltins: false), [
          SkinSeekStyle(s1.installId),
        ]);
        expect(
          pickRandomSeekStyle(
            const [],
            includeBuiltins: false,
            nextInt: (_) => 0,
          ),
          isNull,
        );
        expect(
          pickRandomSeekStyle([s1], includeBuiltins: false, nextInt: (_) => 0),
          isNull,
        );

        final picked = {
          for (var i = 0; i < 4; i++)
            pickRandomSeekStyle(
              [s1, s2],
              includeBuiltins: false,
              nextInt: (_) => i,
            ),
        };
        expect(picked, {
          SkinSeekStyle(s1.installId),
          SkinSeekStyle(s2.installId),
        });
      },
    );

    test('enabling random with 1 skin and includeBuiltins on succeeds and alternates without repeats', () async {
      final store = MemorySettingsStore();
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);

      final s1 = _skin(1, name: 'Alpha');
      const scripted = [0, 0, 1];
      var pickCalls = 0;
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([s1]))),
          ),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          seekSkinRandomPickProvider.overrideWithValue((max) {
            final idx = pickCalls < scripted.length ? scripted[pickCalls] : 0;
            pickCalls++;
            return idx % max;
          }),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      queueController.add(_queue([10, 20, 30], 0));
      await pumpEventQueue();

      // With built-ins off and 1 skin, enabling fails.
      expect(
        await container.read(seekRandomStateProvider.notifier).setEnabled(true),
        isFalse,
      );
      expect(container.read(seekSkinRandomProvider), isFalse);
      expect(pickCalls, 0);

      // Turn built-ins on -> enabling random succeeds with only 1 skin!
      final builtinsResult = container
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(true);
      await builtinsResult.persisted;
      expect(builtinsResult.turnedOffRandom, isFalse);

      expect(
        await container.read(seekRandomStateProvider.notifier).setEnabled(true),
        isTrue,
      );
      expect(container.read(seekSkinRandomProvider), isTrue);
      expect(container.read(seekRandomStateProvider).active, isTrue);

      // Call 1 (current, excluding default bars): index 0 -> DrawnSkin(s1).
      // Call 2 (next for 20, excluding s1): index 0 -> DrawnBuiltin(bars).
      expect(pickCalls, 2);
      final on10 = container.read(seekRandomStyleProvider)!;
      expect(on10, DrawnSkin(s1));
      final on20Pre = container.read(seekRandomStateProvider).next;
      expect(on20Pre, const DrawnBuiltin(SeekBarStyle.bars));

      // Switch track 10 -> 20: promotes prepared DrawnBuiltin(bars) without
      // redrawing current; call 3 picks next for 30 (excluding bars, index 1
      // of [s1, dots, ...] -> DrawnBuiltin(dots)). A fresh redraw for 20
      // would have consumed call 3 for current (picking dots) and made 4
      // total calls instead of 3.
      queueController.add(_queue([10, 20, 30], 1));
      await pumpEventQueue();
      expect(
        container.read(seekRandomStyleProvider),
        const DrawnBuiltin(SeekBarStyle.bars),
      );
      expect(
        container.read(seekRandomStateProvider).next,
        const DrawnBuiltin(SeekBarStyle.dots),
      );
      expect(pickCalls, 3);

      // Switch track 20 -> 30: promotes DrawnBuiltin(dots) with no new pick.
      queueController.add(_queue([10, 20, 30], 2));
      await pumpEventQueue();
      expect(
        container.read(seekRandomStyleProvider),
        const DrawnBuiltin(SeekBarStyle.dots),
      );
      expect(pickCalls, 3);
    });

    test('disabling includeBuiltins while random is on with < 2 skins turns random off and restores prior style', () async {
      final store = MemorySettingsStore();
      await store.write('playback.seek_bar_style', 'dots');
      final s1 = _skin(1, name: 'Alpha');

      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([s1]))),
          ),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      await container
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(true)
          .persisted;
      expect(
        await container.read(seekRandomStateProvider.notifier).setEnabled(true),
        isTrue,
      );
      expect(container.read(seekRandomStateProvider).active, isTrue);

      // Disabling built-ins with only 1 readable skin turns random off!
      final offResult = container
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(false);
      await offResult.persisted;
      expect(offResult.turnedOffRandom, isTrue);
      expect(container.read(seekSkinRandomBuiltinsProvider), isFalse);
      expect(container.read(seekSkinRandomProvider), isFalse);
      expect(container.read(seekRandomStateProvider).active, isFalse);
      expect(
        container.read(seekStyleChoiceProvider),
        const BuiltinSeekStyle(SeekBarStyle.dots),
      );
      expect(container.read(seekSkinBeforeRandomProvider), isNull);
    });

    test('removing skins below 2 while includeBuiltins is on keeps random on and replaces removed active skin with built-in', () async {
      final store = MemorySettingsStore();
      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final fakeSkins = _FakeInstalledSkins(
        AsyncData(InstalledSkinSeekStyles([s1, s2])),
      );

      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(() => fakeSkins),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      await container
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(true)
          .persisted;
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);
      expect(container.read(seekRandomStyleProvider), DrawnSkin(s1));

      // Remove s2 -> 1 skin remains -> random stays ON.
      fakeSkins.emit([s1]);
      expect(container.read(seekSkinRandomProvider), isTrue);
      expect(container.read(seekRandomStateProvider).active, isTrue);
      expect(container.read(seekRandomStyleProvider), DrawnSkin(s1));

      // Remove s1 too -> 0 skins remain -> random STILL stays ON and picks a built-in!
      fakeSkins.emit(const []);
      expect(container.read(seekSkinRandomProvider), isTrue);
      expect(container.read(seekRandomStateProvider).active, isTrue);
      expect(container.read(seekRandomStyleProvider), isA<DrawnBuiltin>());
    });

    test('includeBuiltins flag persists across container restart and activates random with 0 skins on cold start', () async {
      final store = MemorySettingsStore();

      final first = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles(const [])),
            ),
          ),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      first.listen(seekRandomStateProvider, (_, _) {});
      await first
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(true)
          .persisted;
      expect(
        await first.read(seekRandomStateProvider.notifier).setEnabled(true),
        isTrue,
      );
      first.dispose();

      expect(store.read('playback.seek_skin_random_builtins'), isTrue);
      expect(store.read('playback.seek_skin_random'), isTrue);

      // Fresh container simulating app restart with the same settings store.
      final restarted = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles(const [])),
            ),
          ),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(restarted.dispose);

      restarted.listen(seekRandomStateProvider, (_, _) {});
      expect(restarted.read(seekSkinRandomBuiltinsProvider), isTrue);
      expect(restarted.read(seekSkinRandomProvider), isTrue);
      expect(restarted.read(seekRandomStateProvider).active, isTrue);
      expect(
        restarted.read(seekRandomStyleProvider),
        const DrawnBuiltin(SeekBarStyle.bars),
      );
    });

    test('preload skips skin decode when both current and next random picks are built-in styles', () async {
      final store = MemorySettingsStore();
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);

      final validPng = pngBytes(16, 16);
      final codecFactory = FakeCodecFactory();
      final loader = _TrackingLoader(codecFactory: codecFactory.call);
      var assetReads = 0;
      final s1 = _skin(
        1,
        name: 'Alpha',
        readAsset: (_) async {
          assetReads++;
          return validPng;
        },
      );

      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([s1]))),
          ),
          seekSkinLoaderProvider.overrideWithValue(loader),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          // Pick index 1 (past skin s1 at 0) so both current and next are built-ins.
          seekSkinRandomPickProvider.overrideWithValue((_) => 1),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      queueController.add(_queue([10, 20], 0));
      await pumpEventQueue();

      await container
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(true)
          .persisted;
      await container.read(seekRandomStateProvider.notifier).setEnabled(true);

      expect(container.read(seekRandomStyleProvider), isA<DrawnBuiltin>());
      expect(container.read(seekRandomStateProvider).next, isA<DrawnBuiltin>());

      final preloadSub = container.listen(
        seekRandomSkinPreloadProvider(2.0),
        (_, _) {},
      );
      addTearDown(preloadSub.close);
      await pumpEventQueue();

      expect(assetReads, 0);
      expect(loader.calls, isEmpty);
    });

    test('disabling includeBuiltins with >= 2 readable skins while showing a built-in switches to a skin and keeps random on', () async {
      final store = MemorySettingsStore();
      final queueController = _ReplayQueue();
      addTearDown(queueController.close);

      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([s1, s2])),
            ),
          ),
          playerCreatedProvider.overrideWithValue(true),
          queueViewProvider.overrideWith((ref) => queueController.stream),
          // Pool with built-ins is [s1, s2, bars, dots, ...]; index 2 picks
          // a built-in while skins-only pool [s1, s2] wraps to s1 / s2.
          seekSkinRandomPickProvider.overrideWithValue((max) => 2 % max),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      queueController.add(_queue([10, 20], 0));
      await pumpEventQueue();

      await container
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(true)
          .persisted;
      expect(
        await container.read(seekRandomStateProvider.notifier).setEnabled(true),
        isTrue,
      );
      expect(container.read(seekRandomStyleProvider), isA<DrawnBuiltin>());

      final result = container
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(false);
      await result.persisted;

      expect(result.turnedOffRandom, isFalse);
      expect(container.read(seekSkinRandomBuiltinsProvider), isFalse);
      expect(container.read(seekSkinRandomProvider), isTrue);
      expect(container.read(seekRandomStateProvider).active, isTrue);
      expect(container.read(seekRandomStyleProvider), isA<DrawnSkin>());
      expect(container.read(seekRandomStateProvider).next, isA<DrawnSkin>());
      expect(
        container.read(seekRandomStateProvider).next,
        isNot(container.read(seekRandomStyleProvider)),
      );
    });

    test('initial skin list loading refuses setEnabled and setIncludeBuiltins without changing state or writing to store', () async {
      final s1 = _skin(1, name: 'Alpha');

      // Case 1: both stored flags false while initial list is loading.
      final storeOff = _ThrowingWriteStore();
      final fakeOff = _FakeInstalledSkins(const AsyncLoading());
      final containerOff = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(storeOff),
          installedSkinSeekStylesProvider.overrideWith(() => fakeOff),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(containerOff.dispose);

      containerOff.listen(seekRandomStateProvider, (_, _) {});
      final notifierOff = containerOff.read(seekRandomStateProvider.notifier);
      final versionBeforeOff = notifierOff.changeVersion;

      expect(await notifierOff.setEnabled(true), isFalse);
      final builtinsOnRes = notifierOff.setIncludeBuiltins(true);
      expect(builtinsOnRes.changed, isFalse);
      expect(builtinsOnRes.turnedOffRandom, isFalse);
      expect(await builtinsOnRes.persisted, isFalse);

      expect(notifierOff.changeVersion, versionBeforeOff);
      expect(storeOff.writeCount, 0);
      expect(containerOff.read(seekSkinRandomProvider), isFalse);
      expect(containerOff.read(seekSkinRandomBuiltinsProvider), isFalse);
      expect(storeOff.read('playback.seek_skin_random'), isNull);
      expect(storeOff.read('playback.seek_skin_random_builtins'), isNull);

      // Case 2: both stored flags true while initial list is loading.
      final storeOn = _ThrowingWriteStore();
      await storeOn.write('playback.seek_bar_style', 'dots');
      await storeOn.write('playback.seek_skin_before_random', 'dots');
      await storeOn.write('playback.seek_skin_random', true);
      await storeOn.write('playback.seek_skin_random_builtins', true);
      storeOn.writeCount = 0;

      final fakeOn = _FakeInstalledSkins(const AsyncLoading());
      final containerOn = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(storeOn),
          installedSkinSeekStylesProvider.overrideWith(() => fakeOn),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(containerOn.dispose);

      containerOn.listen(seekRandomStateProvider, (_, _) {});
      final notifierOn = containerOn.read(seekRandomStateProvider.notifier);
      final versionBeforeOn = notifierOn.changeVersion;

      expect(await notifierOn.setEnabled(false), isFalse);
      final builtinsOffRes = notifierOn.setIncludeBuiltins(false);
      expect(builtinsOffRes.changed, isFalse);
      expect(builtinsOffRes.turnedOffRandom, isFalse);
      expect(await builtinsOffRes.persisted, isFalse);

      expect(notifierOn.changeVersion, versionBeforeOn);
      expect(storeOn.writeCount, 0);
      expect(containerOn.read(seekSkinRandomProvider), isTrue);
      expect(containerOn.read(seekSkinRandomBuiltinsProvider), isTrue);
      expect(storeOn.read('playback.seek_skin_random'), isTrue);
      expect(storeOn.read('playback.seek_skin_random_builtins'), isTrue);
      expect(storeOn.read('playback.seek_skin_before_random'), 'dots');

      // Once a confirmed list arrives (1 skin), disabling built-ins succeeds
      // and applies the normal <2 skins auto-off rule.
      fakeOn.emit([s1]);
      await pumpEventQueue();
      expect(containerOn.read(seekRandomStateProvider).active, isTrue);

      final confirmedOff = notifierOn.setIncludeBuiltins(false);
      expect(confirmedOff.changed, isTrue);
      expect(confirmedOff.turnedOffRandom, isTrue);
      expect(await confirmedOff.persisted, isTrue);
      expect(containerOn.read(seekSkinRandomBuiltinsProvider), isFalse);
      expect(containerOn.read(seekSkinRandomProvider), isFalse);
      expect(storeOn.read('playback.seek_skin_random_builtins'), isFalse);
      expect(storeOn.read('playback.seek_skin_random'), isFalse);
      expect(storeOn.read('playback.seek_skin_before_random'), isNull);
      expect(
        containerOn.read(seekStyleChoiceProvider),
        const BuiltinSeekStyle(SeekBarStyle.dots),
      );
    });

    test('initial skin read error refuses setters, unlocks on recovery, and later read error does not turn random off', () async {
      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');

      // Start in initial read error with both flags ON.
      final store = _ThrowingWriteStore();
      await store.write('playback.seek_bar_style', 'dots');
      await store.write('playback.seek_skin_before_random', 'dots');
      await store.write('playback.seek_skin_random', true);
      await store.write('playback.seek_skin_random_builtins', true);
      store.writeCount = 0;

      final fake = _FakeInstalledSkins(
        AsyncError(StateError('disk read failed'), StackTrace.current),
      );
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(() => fake),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      final notifier = container.read(seekRandomStateProvider.notifier);
      final versionBefore = notifier.changeVersion;

      // Both setters refuse changes during initial read error.
      expect(await notifier.setEnabled(false), isFalse);
      final refused = notifier.setIncludeBuiltins(false);
      expect(refused.changed, isFalse);
      expect(refused.turnedOffRandom, isFalse);
      expect(await refused.persisted, isFalse);
      expect(notifier.changeVersion, versionBefore);
      expect(store.writeCount, 0);
      expect(container.read(seekSkinRandomProvider), isTrue);
      expect(container.read(seekSkinRandomBuiltinsProvider), isTrue);
      expect(store.read('playback.seek_skin_random'), isTrue);
      expect(store.read('playback.seek_skin_random_builtins'), isTrue);

      // Recovery with 2 skins unlocks setters and keeps random ON when
      // disabling built-ins.
      fake.emit([s1, s2]);
      await pumpEventQueue();
      final resTwo = notifier.setIncludeBuiltins(false);
      expect(resTwo.changed, isTrue);
      expect(resTwo.turnedOffRandom, isFalse);
      expect(await resTwo.persisted, isFalse);
      expect(container.read(seekSkinRandomBuiltinsProvider), isFalse);
      expect(store.read('playback.seek_skin_random_builtins'), isFalse);
      expect(container.read(seekSkinRandomProvider), isTrue);
      expect(store.read('playback.seek_skin_random'), isTrue);
      expect(container.read(seekRandomStyleProvider), isA<DrawnSkin>());

      // A temporary read error AFTER random is already enabled must not turn
      // random off in storage; recovery resumes picking skins.
      fake.emitError(StateError('transient read error'));
      await pumpEventQueue();
      expect(container.read(seekSkinRandomProvider), isTrue);
      expect(store.read('playback.seek_skin_random'), isTrue);
      expect(container.read(seekRandomStateProvider).active, isFalse);

      fake.emit([s1, s2]);
      await pumpEventQueue();
      expect(container.read(seekSkinRandomProvider), isTrue);
      expect(container.read(seekRandomStyleProvider), isA<DrawnSkin>());
    });

    test('restarting container with both random flags on and 1 skin keeps random active with no stuck state', () async {
      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final store = MemorySettingsStore();
      await store.write('playback.seek_bar_style', 'dots');
      await store.write('playback.seek_skin_before_random', 'dots');
      await store.write('playback.seek_skin_random', true);
      await store.write('playback.seek_skin_random_builtins', true);

      // Session 1: initial read error -> turning built-ins off is refused, so
      // no pending decision or partial write exists to be lost across restart.
      final first = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncError(StateError('disk read failed'), StackTrace.current),
            ),
          ),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      first.listen(seekRandomStateProvider, (_, _) {});
      final refused = first
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(false);
      expect(refused.changed, isFalse);
      expect(await refused.persisted, isFalse);
      first.dispose();

      // Session 2 (restart): rebuild container with 1 confirmed skin -> both
      // flags stay on and random is active (built-ins provide >= 2 styles).
      final fakeRestart = _FakeInstalledSkins(
        AsyncData(InstalledSkinSeekStyles([s1])),
      );
      final restarted = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(() => fakeRestart),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(restarted.dispose);

      restarted.listen(seekRandomStateProvider, (_, _) {});
      expect(restarted.read(seekSkinRandomBuiltinsProvider), isTrue);
      expect(restarted.read(seekSkinRandomProvider), isTrue);
      expect(store.read('playback.seek_skin_random_builtins'), isTrue);
      expect(store.read('playback.seek_skin_random'), isTrue);
      expect(restarted.read(seekRandomStateProvider).active, isTrue);

      // Now turning built-ins off cleanly turns random off & clears
      // before_random; installing a second skin later does not re-enable random.
      final offRes = restarted
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(false);
      expect(offRes.changed, isTrue);
      expect(offRes.turnedOffRandom, isTrue);
      expect(await offRes.persisted, isTrue);
      expect(restarted.read(seekSkinRandomProvider), isFalse);
      expect(store.read('playback.seek_skin_random'), isFalse);
      expect(store.read('playback.seek_skin_before_random'), isNull);

      fakeRestart.emit([s1, s2]);
      await pumpEventQueue();
      expect(restarted.read(seekSkinRandomProvider), isFalse);
      expect(store.read('playback.seek_skin_random'), isFalse);
      expect(restarted.read(seekRandomStateProvider).active, isFalse);
    });

    test('rejected writes on includeBuiltins auto-off path reconcile state to store in both rejection orders', () async {
      final s1 = _skin(1, name: 'Alpha');

      // Order 1: built-ins write rejects -> random-off write never runs, both
      // provider and store stay true, before_random stays intact, active stays true.
      final storeOrder1 = _GatedRejectStore();
      await storeOrder1.write('playback.seek_bar_style', 'dots');
      await storeOrder1.write('playback.seek_skin_before_random', 'dots');
      await storeOrder1.write('playback.seek_skin_random', true);
      await storeOrder1.write('playback.seek_skin_random_builtins', true);

      final container1 = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(storeOrder1),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([s1]))),
          ),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container1.dispose);
      container1.listen(seekRandomStateProvider, (_, _) {});
      expect(container1.read(seekRandomStateProvider).active, isTrue);

      final builtinsGate = Completer<void>();
      storeOrder1.gateKey('playback.seek_skin_random_builtins', builtinsGate);
      final res1 = container1
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(false);
      builtinsGate.completeError(StateError('builtins write rejected'));
      await expectLater(res1.persisted, throwsStateError);
      await pumpEventQueue();

      expect(container1.read(seekSkinRandomBuiltinsProvider), isTrue);
      expect(storeOrder1.read('playback.seek_skin_random_builtins'), isTrue);
      expect(container1.read(seekSkinRandomProvider), isTrue);
      expect(storeOrder1.read('playback.seek_skin_random'), isTrue);
      expect(storeOrder1.read('playback.seek_skin_before_random'), 'dots');
      expect(container1.read(seekRandomStateProvider).active, isTrue);

      // Order 2: built-ins write succeeds, then random-off write rejects ->
      // built-ins stays false in both provider and store, random reconciles
      // back to true in both provider and store, before_random is preserved.
      final storeOrder2 = _GatedRejectStore();
      await storeOrder2.write('playback.seek_bar_style', 'dots');
      await storeOrder2.write('playback.seek_skin_before_random', 'dots');
      await storeOrder2.write('playback.seek_skin_random', true);
      await storeOrder2.write('playback.seek_skin_random_builtins', true);

      final container2 = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(storeOrder2),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([s1]))),
          ),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container2.dispose);
      container2.listen(seekRandomStateProvider, (_, _) {});

      final builtinsOkGate = Completer<void>();
      final randomFailGate = Completer<void>();
      storeOrder2.gateKey('playback.seek_skin_random_builtins', builtinsOkGate);
      storeOrder2.gateKey('playback.seek_skin_random', randomFailGate);
      final res2 = container2
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(false);
      builtinsOkGate.complete();
      await pumpEventQueue();
      randomFailGate.completeError(StateError('random off write rejected'));
      await expectLater(res2.persisted, throwsStateError);
      await pumpEventQueue();

      expect(container2.read(seekSkinRandomBuiltinsProvider), isFalse);
      expect(storeOrder2.read('playback.seek_skin_random_builtins'), isFalse);
      expect(container2.read(seekSkinRandomProvider), isTrue);
      expect(storeOrder2.read('playback.seek_skin_random'), isTrue);
      expect(storeOrder2.read('playback.seek_skin_before_random'), 'dots');
      expect(container2.read(seekRandomStateProvider).active, isFalse);
    });

    test('changing includeBuiltins increments changeVersion, invalidates stale Undo (including external store writes), and keeps no-op guard', () async {
      final store = MemorySettingsStore();
      final s1 = _skin(1, name: 'Alpha');
      final s2 = _skin(2, name: 'Beta');
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(
              AsyncData(InstalledSkinSeekStyles([s1, s2])),
            ),
          ),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      final notifier = container.read(seekRandomStateProvider.notifier);
      await notifier.setEnabled(true);

      // No-op sub-switch call does not bump changeVersion or break Undo.
      final sel1 = notifier.chooseStyle(
        const BuiltinSeekStyle(SeekBarStyle.dots),
      );
      await sel1.persisted;
      final versionAfterChoose1 = notifier.changeVersion;
      await notifier.setIncludeBuiltins(false).persisted;
      expect(notifier.changeVersion, versionAfterChoose1);

      // Undo still works after a no-op sub-switch call.
      await notifier.undoChooseStyle(
        sel1,
        applied: const BuiltinSeekStyle(SeekBarStyle.dots),
      );
      expect(container.read(seekSkinRandomProvider), isTrue);

      // Now choose Line (turns random off), then toggle includeBuiltins ON ->
      // stale Undo must NOT restore random or old style.
      final sel2 = notifier.chooseStyle(
        const BuiltinSeekStyle(SeekBarStyle.line),
      );
      await sel2.persisted;
      final versionAfterChoose2 = notifier.changeVersion;

      await notifier.setIncludeBuiltins(true).persisted;
      expect(notifier.changeVersion, greaterThan(versionAfterChoose2));

      await notifier.undoChooseStyle(
        sel2,
        applied: const BuiltinSeekStyle(SeekBarStyle.line),
      );
      expect(container.read(seekSkinRandomProvider), isFalse);
      expect(
        container.read(seekStyleChoiceProvider),
        const BuiltinSeekStyle(SeekBarStyle.line),
      );

      // Same for an external store change to playback.seek_skin_random_builtins.
      await notifier.setEnabled(true);
      final sel3 = notifier.chooseStyle(
        const BuiltinSeekStyle(SeekBarStyle.mirror),
      );
      await sel3.persisted;
      final versionAfterChoose3 = notifier.changeVersion;

      await store.write('playback.seek_skin_random_builtins', false);
      await pumpEventQueue();
      expect(notifier.changeVersion, greaterThan(versionAfterChoose3));

      await notifier.undoChooseStyle(
        sel3,
        applied: const BuiltinSeekStyle(SeekBarStyle.mirror),
      );
      expect(container.read(seekSkinRandomProvider), isFalse);
      expect(
        container.read(seekStyleChoiceProvider),
        const BuiltinSeekStyle(SeekBarStyle.mirror),
      );
    });

    test('rejected settings write reconciles includeBuiltins back to store value unless a newer change intervened', () async {
      final store = _ThrowingWriteStore();
      final s1 = _skin(1, name: 'Alpha');
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([s1]))),
          ),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container.dispose);

      container.listen(seekRandomStateProvider, (_, _) {});
      store.failWrites = true;

      final res = container
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(true);
      await expectLater(res.persisted, throwsStateError);
      await pumpEventQueue();

      expect(container.read(seekSkinRandomBuiltinsProvider), isFalse);
      expect(store.read('playback.seek_skin_random_builtins'), isNull);
      expect(
        await container.read(seekRandomStateProvider.notifier).setEnabled(true),
        isFalse,
      );

      // If a newer change intervenes before an earlier write rejects, the
      // stale rejection must not roll back the newer in-flight state.
      final gatedStore = _GatedRejectStore();
      final container2 = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(gatedStore),
          installedSkinSeekStylesProvider.overrideWith(
            () => _FakeInstalledSkins(AsyncData(InstalledSkinSeekStyles([s1]))),
          ),
          seekSkinRandomPickProvider.overrideWithValue((_) => 0),
        ],
      );
      addTearDown(container2.dispose);
      container2.listen(seekRandomStateProvider, (_, _) {});

      final firstGate = Completer<void>();
      gatedStore.nextWriteCompleter = firstGate;
      final firstRes = container2
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(true);

      // User toggles off (succeeds -> store stays false) and back on
      // (second write still in flight, so store is still false).
      await container2
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(false)
          .persisted;
      final secondGate = Completer<void>();
      gatedStore.nextWriteCompleter = secondGate;
      final secondRes = container2
          .read(seekRandomStateProvider.notifier)
          .setIncludeBuiltins(true);
      expect(container2.read(seekSkinRandomBuiltinsProvider), isTrue);

      // First write rejects while store is still false; because a newer
      // change intervened, it must not reconcile state back to false.
      firstGate.completeError(StateError('stale write failed'));
      await expectLater(firstRes.persisted, throwsStateError);
      await pumpEventQueue();
      expect(container2.read(seekSkinRandomBuiltinsProvider), isTrue);
      expect(gatedStore.read('playback.seek_skin_random_builtins'), isFalse);

      // Second write succeeds and persists to the backing store.
      secondGate.complete();
      await secondRes.persisted;
      expect(container2.read(seekSkinRandomBuiltinsProvider), isTrue);
      expect(gatedStore.read('playback.seek_skin_random_builtins'), isTrue);
    });
  });
}

class _GatedRejectStore extends MemorySettingsStore {
  Completer<void>? nextWriteCompleter;
  final Map<String, Completer<void>> _keyGates = {};

  void gateKey(String key, Completer<void> completer) {
    _keyGates[key] = completer;
  }

  @override
  Future<void> write(String key, Object? value) async {
    final keyGate = _keyGates.remove(key);
    if (keyGate != null) {
      await keyGate.future;
      await super.write(key, value);
      return;
    }
    final gate = nextWriteCompleter;
    if (gate != null) {
      nextWriteCompleter = null;
      await gate.future;
    }
    await super.write(key, value);
  }
}
