import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/handed_out_urls.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

EngineToken _t(int entry, [int handoff = 1]) =>
    EngineToken(entryId: entry, generation: 1, handoff: handoff);

LoadSlot _slot(EngineToken t, String url, {Duration start = Duration.zero}) =>
    LoadSlot(
      token: t,
      url: url,
      options: const RemoteOpenOptions('mp3'),
      start: start,
      abandoned: Completer<void>(),
    );

void main() {
  test('the same URL as current and next is two slots, taken in order', () {
    final slots = HandedOutSlots();
    final cur = _slot(_t(1), 'http://h/a', start: const Duration(seconds: 93));
    final nxt = _slot(_t(1, 2), 'http://h/a');
    slots
      ..replaceWith(cur)
      ..addNext(nxt);
    expect(slots.take('http://h/a'), same(cur));
    expect(slots.take('http://h/a'), same(nxt));
    expect(slots.take('http://h/a'), isNull, reason: 'consumed once');
  });

  test('replaceWith drops and abandons every earlier slot', () {
    final slots = HandedOutSlots();
    final old = _slot(_t(1), 'http://h/a');
    final nxt = _slot(_t(2), 'http://h/b');
    slots
      ..replaceWith(old)
      ..addNext(nxt)
      ..replaceWith(_slot(_t(3), 'http://h/c'));
    expect(old.abandoned.isCompleted, isTrue);
    expect(nxt.abandoned.isCompleted, isTrue);
    expect(slots.take('http://h/b'), isNull);
    expect(slots.length, 1);
  });

  test('addNext keeps the current slot even before its hook ran', () {
    final slots = HandedOutSlots();
    final cur = _slot(_t(1), 'http://h/a');
    slots
      ..replaceWith(cur)
      ..addNext(_slot(_t(2), 'http://h/b'));
    expect(cur.abandoned.isCompleted, isFalse);
    expect(slots.length, 2);
    expect(slots.take('http://h/a'), same(cur));
  });

  test('promoteTo keeps only the slot of the new current', () {
    final slots = HandedOutSlots();
    final cur = _slot(_t(1), 'http://h/a');
    final nxt = _slot(_t(2), 'http://h/b');
    slots
      ..replaceWith(cur)
      ..addNext(nxt)
      ..promoteTo(_t(2));
    expect(cur.abandoned.isCompleted, isTrue);
    expect(nxt.abandoned.isCompleted, isFalse);
    expect(slots.length, 1);
    // A local current (no slot) drops everything.
    slots.promoteTo(_t(9));
    expect(slots.length, 0);
  });

  test('dropToken removes one load; clear abandons all', () {
    final slots = HandedOutSlots();
    final a = _slot(_t(1), 'http://h/a');
    final b = _slot(_t(2), 'http://h/b');
    slots
      ..replaceWith(a)
      ..addNext(b)
      ..dropToken(_t(2));
    expect(b.abandoned.isCompleted, isTrue);
    slots.clear();
    expect(a.abandoned.isCompleted, isTrue);
    expect(slots.length, 0);
  });

  test('canonicalUrl normalises and is idempotent', () {
    expect(canonicalUrl('http://h/a%7eb'), 'http://h/a~b');
    expect(canonicalUrl('http://h/a%2Fb%20c'), 'http://h/a%2Fb%20c');
    final once = canonicalUrl('HTTP://H:80/x%7e');
    expect(canonicalUrl(once), once);
  });
}
