import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/handed_out_urls.dart';
import 'package:hilody/src/playback/data/mpv_options.dart';
import 'package:hilody/src/playback/data/remote_load_hook.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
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
    final sub = Logger.root.onRecord.listen((r) => logs.add(r.message));
    addTearDown(sub.cancel);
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

  group('a local path with a known format', () {
    const copy = '/data/offline/7.flac';

    Future<HookOutcome> runCopy(String format, [List<String>? accepted]) =>
        runRemoteLoadHook(
          mpv: mpv,
          slots: slots,
          onCode: (t, c) => codes.add((t, c)),
          onAccepted: (path, token) => accepted?.add(path),
          formatOf: (path) => path == copy ? format : null,
        );

    test('gets the two pins of a cloud stream, read back', () async {
      mpv.props['path'] = copy;
      final accepted = <String>[];
      expect(await runCopy('flac', accepted), HookOutcome.local);
      expect(mpv.sets, [
        ('file-local-options/demuxer-lavf-format', 'flac'),
        ('file-local-options/demuxer-lavf-o', 'protocol_whitelist=[none]'),
      ]);
      expect(mpv.gets.where((g) => g != 'path'), [
        'file-local-options/demuxer-lavf-format',
        'file-local-options/demuxer-lavf-o',
      ]);
      expect(accepted, [copy]);
    });

    test('a format outside the cloud list is refused', () async {
      mpv.props['path'] = copy;
      final accepted = <String>[];
      expect(await runCopy('matroska', accepted), HookOutcome.refused);
      expectRefused();
      expect(mpv.sets.map((s) => s.$1), ['stream-open-filename']);
      expect(accepted, isEmpty);
    });

    test('pins that do not stick are refused', () async {
      mpv = FakeMpvConsole(accepted: {'stream-open-filename'})
        ..props['path'] = copy;
      final accepted = <String>[];
      expect(await runCopy('flac', accepted), HookOutcome.refused);
      expectRefused();
      expect(accepted, isEmpty);
    });

    test('a path without a format is left alone', () async {
      mpv.props['path'] = '/music/a.flac';
      expect(await runCopy('flac'), HookOutcome.local);
      expect(mpv.sets, isEmpty);
      expect(mpv.gets, ['path']);
    });
  });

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

  group('remote demuxer cache caps', () {
    const caps = {
      'demuxer-max-bytes': 16777216,
      'demuxer-max-back-bytes': 4194304,
    };
    const fwd = 'file-local-options/demuxer-max-bytes';
    const back = 'file-local-options/demuxer-max-back-bytes';

    FakeMpvConsole capable() =>
        FakeMpvConsole(accepted: {...FakeMpvConsole.defaultAccepted, fwd, back})
          ..props['path'] = _url;

    Future<HookOutcome> runCaps(MpvProperties m, Map<String, int> c) =>
        runRemoteLoadHook(
          mpv: m,
          slots: slots,
          remoteCache: c,
          onCode: (t, x) => codes.add((t, x)),
        );

    test('both caps set as integer strings after the pins', () async {
      final m = capable();
      slots.replaceWith(slot());
      expect(await runCaps(m, caps), HookOutcome.pinned);
      expect(m.sets.skip(2), [(fwd, '16777216'), (back, '4194304')]);
      expect(logs, isEmpty);
    });

    test('another numeric form of the same value raises no warning', () async {
      final m = capable();
      slots.replaceWith(slot());
      // mpv answers a float; the fake echoes plain, so rewrite on read.
      final out = await runCaps(_Reformat(m), caps);
      expect(out, HookOutcome.pinned);
      expect(logs, isEmpty);
    });

    test('a different read-back warns and stays pinned', () async {
      final m = capable();
      slots.replaceWith(slot());
      final out = await runCaps(_Reformat(m, forced: '1'), caps);
      expect(out, HookOutcome.pinned);
      // Listeners from earlier tests repeat each line; compare distinct ones.
      expect(
        logs.where((l) => l.contains('cap did not stick')).toSet(),
        hasLength(2),
      );
      expect(codes, isEmpty);
    });

    test('a cap that throws stays pinned with a warning', () async {
      final m = capable();
      slots.replaceWith(slot());
      final out = await runCaps(_Reformat(m, throwOnCap: true), caps);
      expect(out, HookOutcome.pinned);
      expect(logs.where((l) => l.contains('cap failed')), hasLength(2));
      expect(codes, isEmpty);
    });

    test('quiet: a cap mismatch logs nothing', () async {
      final m = capable();
      slots.replaceWith(slot());
      final out = await runRemoteLoadHook(
        mpv: _Reformat(m, forced: '1'),
        slots: slots,
        remoteCache: caps,
        quiet: true,
        onCode: (t, x) => codes.add((t, x)),
      );
      expect(out, HookOutcome.pinned);
      expect(logs, isEmpty);
    });

    test('a local path sets no cap', () async {
      final m = capable()..props['path'] = '/music/a.mp3';
      expect(await runCaps(m, caps), HookOutcome.local);
      expect(m.sets, isEmpty);
    });

    test('an empty map sets no cap', () async {
      final m = capable();
      slots.replaceWith(slot());
      expect(await runCaps(m, const {}), HookOutcome.pinned);
      expect(m.sets.map((s) => s.$1).where((n) => n.contains('max')), isEmpty);
    });

    test('a wrong whitelist pin still refuses, no cap set', () async {
      final m = capable()..stripBrackets = false;
      m.props['file-local-options/demuxer-lavf-o'] = 'protocol_whitelist=all';
      final bad = _Reformat(
        m,
        ignoreSetOf: 'file-local-options/demuxer-lavf-o',
      );
      slots.replaceWith(slot());
      expect(await runCaps(bad, caps), HookOutcome.refused);
      expect(m.sets.map((s) => s.$1), isNot(contains(fwd)));
    });
  });
}

/// Wraps a fake: cap reads come back reformatted, replaced or throwing.
class _Reformat implements MpvProperties {
  _Reformat(
    this.inner, {
    this.forced,
    this.throwOnCap = false,
    this.ignoreSetOf,
  });
  final FakeMpvConsole inner;
  final String? forced;
  final bool throwOnCap;
  final String? ignoreSetOf;

  @override
  Future<void> set(String name, String value) async {
    if (throwOnCap && name.contains('demuxer-max')) throw StateError('no');
    if (name == ignoreSetOf) {
      inner.sets.add((name, value));
      return;
    }
    await inner.set(name, value);
  }

  @override
  Future<String> get(String name) async {
    final v = await inner.get(name);
    if (!name.contains('demuxer-max')) return v;
    return forced ?? '${int.parse(v)}.000000';
  }
}
