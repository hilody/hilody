import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/handed_out_urls.dart';
import 'package:kanaru/src/playback/data/remote_load_hook.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:logging/logging.dart';

import '../support/fake_mpv_console.dart';

const _token = EngineToken(entryId: 7, generation: 1, handoff: 1);
const _url = 'http://127.0.0.1:4000/secrettoken/a.mp3';

void main() {
  late FakeMpvConsole mpv;
  late HandedOutSlots slots;
  late List<(EngineToken, String)> codes;
  late List<String> logs;

  setUp(() {
    mpv = FakeMpvConsole();
    slots = HandedOutSlots();
    codes = [];
    logs = [];
    Logger.root.level = Level.ALL;
    Logger.root.onRecord.listen((r) => logs.add(r.message));
  });

  Future<HookOutcome> run() => runRemoteLoadHook(
    mpv: mpv,
    slots: slots,
    onCode: (t, c) => codes.add((t, c)),
  );

  LoadSlot slot({
    String format = 'mp3',
    Duration start = Duration.zero,
    Completer<void>? abandoned,
  }) => LoadSlot(
    token: _token,
    url: _url,
    options: RemoteOpenOptions(format),
    start: start,
    abandoned: abandoned ?? Completer<void>(),
  );

  void expectRefused() {
    expect(mpv.props['stream-open-filename'], refusedStreamUrl);
    expect(
      mpv.sets.map((s) => s.$1),
      contains('stream-open-filename'),
      reason: 'the plain property, not file-local-options/…',
    );
    expect(mpv.commands, isEmpty, reason: 'the hook never sends a command');
  }

  for (final path in [
    '/music/a b%#[x].mp3',
    '/music/ü:odd.flac',
    'file:///music/a.mp3',
  ]) {
    test('local path $path is left alone', () async {
      mpv.props['path'] = path;
      expect(await run(), HookOutcome.local);
      expect(mpv.sets, isEmpty);
      expect(mpv.gets, ['path']);
      expect(mpv.commands, isEmpty);
    });
  }

  test('an unreadable path is refused, nothing pinned', () async {
    expect(await run(), HookOutcome.refused);
    expectRefused();
    expect(mpv.sets.map((s) => s.$1), ['stream-open-filename']);
  });

  test('a URL with no slot is refused', () async {
    mpv.props['path'] = 'http://127.0.0.1:9/x';
    expect(await run(), HookOutcome.refused);
    expectRefused();
    expect(codes, isEmpty);
  });

  test('a slot gets exactly the two pins, read back', () async {
    slots.replaceWith(slot());
    mpv.props['path'] = _url;
    expect(await run(), HookOutcome.pinned);
    expect(mpv.sets, [
      ('file-local-options/demuxer-lavf-format', 'mp3'),
      (
        'file-local-options/demuxer-lavf-o',
        'protocol_whitelist=[none],usetoc=1',
      ),
    ]);
    expect(
      mpv.props['file-local-options/demuxer-lavf-o'],
      contains('usetoc=1'),
    );
    expect(mpv.gets.where((g) => g != 'path'), [
      'file-local-options/demuxer-lavf-format',
      'file-local-options/demuxer-lavf-o',
    ]);
    expect(mpv.commands, isEmpty);
    expect(codes, isEmpty);
  });

  for (final f in ['mov', 'matroska']) {
    test('$f keeps the whitelist alone, no usetoc', () async {
      slots.replaceWith(slot(format: f));
      mpv.props['path'] = _url;
      expect(await run(), HookOutcome.pinned);
      expect(mpv.sets[1], (
        'file-local-options/demuxer-lavf-o',
        'protocol_whitelist=[none]',
      ));
    });
  }

  test('mp3 without usetoc read back is pinned with a warning', () async {
    final fixed = FakeMpvConsole(accepted: {'stream-open-filename'})
      ..props['path'] = _url
      ..props['file-local-options/demuxer-lavf-format'] = 'mp3'
      ..props['file-local-options/demuxer-lavf-o'] = 'protocol_whitelist=none';
    slots.replaceWith(slot());
    final out = await runRemoteLoadHook(
      mpv: fixed,
      slots: slots,
      onCode: (t, c) => codes.add((t, c)),
    );
    expect(out, HookOutcome.pinned);
    expect(codes, isEmpty);
    expect(logs.any((l) => l.contains('TOC')), isTrue);
  });

  test('a resume offset is a third pin with three decimals', () async {
    slots.replaceWith(
      slot(start: const Duration(seconds: 93, milliseconds: 500)),
    );
    mpv.props['path'] = _url;
    expect(await run(), HookOutcome.pinned);
    expect(mpv.sets[2], ('file-local-options/start', '93.500'));
    expect(mpv.sets, hasLength(3));
  });

  test('mpv answering with brackets still counts as pinned', () async {
    mpv.stripBrackets = false;
    slots.replaceWith(slot());
    mpv.props['path'] = _url;
    expect(await run(), HookOutcome.pinned);
  });

  for (final wrong in [
    'protocol_whitelist=file',
    '',
    'usetoc=1',
    'protocol_whitelist=none,file',
    'protocol_whitelist=none,usetoc=1,protocol_whitelist=file',
  ]) {
    test('read-back "$wrong" refuses with options-not-applied', () async {
      final fixed = FakeMpvConsole(accepted: {'stream-open-filename'})
        ..props['path'] = _url
        ..props['file-local-options/demuxer-lavf-format'] = 'mp3'
        ..props['file-local-options/demuxer-lavf-o'] = wrong;
      slots.replaceWith(slot());
      final out = await runRemoteLoadHook(
        mpv: fixed,
        slots: slots,
        onCode: (t, c) => codes.add((t, c)),
      );
      expect(out, HookOutcome.refused);
      expect(codes, [(_token, codeOptionsNotApplied)]);
      expect(fixed.props['stream-open-filename'], refusedStreamUrl);
      expect(fixed.commands, isEmpty);
    });
  }

  test('a format outside the allowed set is refused before any pin', () async {
    slots.replaceWith(slot(format: 'hls'));
    mpv.props['path'] = _url;
    expect(await run(), HookOutcome.refused);
    expect(codes, [(_token, codeOptionsNotApplied)]);
    expect(mpv.sets.map((s) => s.$1), ['stream-open-filename']);
    expectRefused();
  });

  test('a refusal that cannot be read back abandons the slot', () async {
    final abandoned = Completer<void>();
    slots.replaceWith(slot(abandoned: abandoned));
    final blind = FakeMpvConsole(accepted: {})..props['path'] = _url;
    final out = await runRemoteLoadHook(
      mpv: blind,
      slots: slots,
      onCode: (t, c) => codes.add((t, c)),
    );
    expect(out, HookOutcome.refused);
    expect(abandoned.isCompleted, isTrue);
    expect(blind.commands, isEmpty);
    expect(logs.any((l) => l.contains('did not stick')), isTrue);
  });

  test('no log line carries the proxy token', () async {
    mpv.props['path'] = 'http://127.0.0.1:9/secrettoken/x.mp3';
    await run();
    slots.replaceWith(slot(format: 'hls'));
    mpv.props['path'] = _url;
    await run();
    expect(logs, isNotEmpty);
    expect(logs.where((l) => l.contains('secrettoken')), isEmpty);
  });

  test(
    'a slot is consumed once: the second load of the URL is refused',
    () async {
      slots.replaceWith(slot());
      mpv.props['path'] = _url;
      expect(await run(), HookOutcome.pinned);
      expect(await run(), HookOutcome.refused);
    },
  );
}
