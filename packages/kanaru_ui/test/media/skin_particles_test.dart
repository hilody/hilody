import 'package:material_ui/material_ui.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/media/skin_particles.dart';

import 'support_skin_images.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late KSkinEmitter emitter;

  setUp(() async {
    emitter = KSkinEmitter(
      image: await skinTestImage(4, 4),
      size: const Size(8, 8),
      rate: 20,
      life: const (1, 1),
      velocityX: const (10, 10),
      velocityY: const (-20, -20),
    );
  });

  void run(SkinParticles p, int frames, {bool spawn = true}) {
    for (var i = 0; i < frames; i++) {
      p.step(0.05, emitter, spawn: spawn, x: 100, y: 36);
    }
  }

  test('never holds more than the cap, however long it spawns', () {
    final p = SkinParticles();
    final fast = KSkinEmitter(
      image: emitter.image,
      size: emitter.size,
      rate: 1000,
      life: const (3, 3),
    );
    for (var i = 0; i < 400; i++) {
      p.step(0.05, fast, spawn: true, x: 0, y: 0);
    }
    expect(p.count, lessThanOrEqualTo(skinMaxParticles));
    expect(p.count, greaterThan(20));
  });

  test('no particle drops while not spawning, and the live ones die out', () {
    final p = SkinParticles();
    run(p, 40);
    expect(p.count, greaterThan(0));
    run(p, 40, spawn: false); // 2 s > life 1 s
    expect(p.count, 0);
  });

  test('a long frame moves by at most the clamp', () {
    final p = SkinParticles(seed: 7);
    // dt 0.05 spawns with probability 1 at rate 20.
    p.step(0.05, emitter, spawn: true, x: 100, y: 36);
    if (p.count == 0) {
      run(p, 20);
    }
    final before = p.data[0];
    final age = p.data[4];
    p.step(5, emitter, spawn: false, x: 0, y: 0);
    expect(p.data[0] - before, closeTo(10 * skinMaxStep, 1e-3));
    expect(p.data[4] - age, closeTo(skinMaxStep, 1e-6));
  });

  test('life is capped and the same seed replays the same particles', () {
    final long = KSkinEmitter(
      image: emitter.image,
      size: emitter.size,
      rate: 20,
      life: const (50, 90),
    );
    final a = SkinParticles(seed: 3);
    final b = SkinParticles(seed: 3);
    for (var i = 0; i < 30; i++) {
      a.step(0.05, long, spawn: true, x: 5, y: 5);
      b.step(0.05, long, spawn: true, x: 5, y: 5);
    }
    expect(a.count, b.count);
    expect(a.data, b.data);
    for (var i = 0; i < a.count; i++) {
      expect(
        a.data[i * skinParticleStride + 5],
        lessThanOrEqualTo(skinMaxLife),
      );
    }
  });

  test('clear empties the pool', () {
    final p = SkinParticles();
    run(p, 30);
    p.clear();
    expect(p.count, 0);
  });
}
