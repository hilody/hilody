import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/state/equalizer_sync.dart';

import '../../support/memory_settings_store.dart';
import '../support/fake_audio_engine.dart';

EqualizerState _eq(double db) => EqualizerState(enabled: true, gains: [db]);

void main() {
  late MemorySettingsStore store;
  late EqualizerSync sync;
  late FakeAudioEngine engine;

  Future<void> save(EqualizerState state) async {
    await writeSetting(store, equalizerSetting, state);
    await pumpEventQueue();
  }

  setUp(() async {
    store = MemorySettingsStore();
    await save(_eq(1));
    sync = EqualizerSync(settings: store);
    engine = FakeAudioEngine();
  });
  tearDown(() => sync.dispose());

  test('a new engine gets the stored state at once', () {
    sync.attach(engine);
    expect(engine.equalizers, [_eq(1)]);
  });

  test('a saved change reaches the engine', () async {
    sync.attach(engine);
    await save(_eq(2));
    expect(engine.equalizers.last, _eq(2));
  });

  test('another key sends nothing', () async {
    sync.attach(engine);
    await store.write(shuffleSetting.key, true);
    await pumpEventQueue();
    expect(engine.equalizers, hasLength(1));
  });

  test('a preview is heard, not saved, and can be dropped', () {
    sync.attach(engine);
    sync.preview(_eq(5));
    expect(engine.equalizers.last, _eq(5));
    expect(readSetting(store, equalizerSetting), _eq(1));
    sync.preview(null);
    expect(engine.equalizers.last, _eq(1));
  });

  test('an engine made during a preview gets the preview', () {
    sync.preview(_eq(5));
    sync.attach(engine);
    expect(engine.equalizers, [_eq(5)]);
  });

  test('saving ends the preview', () async {
    sync.preview(_eq(5));
    await save(_eq(6));
    sync.attach(engine);
    expect(engine.equalizers, [_eq(6)]);
  });

  test('after detach nothing is sent', () async {
    sync.attach(engine);
    sync.detach();
    await save(_eq(2));
    sync.preview(_eq(5));
    expect(engine.equalizers, hasLength(1));
  });

  test('after dispose nothing is sent', () async {
    sync.attach(engine);
    await sync.dispose();
    await save(_eq(2));
    sync.preview(_eq(5));
    sync.attach(engine);
    expect(engine.equalizers, hasLength(1));
  });
}
