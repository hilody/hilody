import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec_read.dart';
import 'package:hilody/src/plugins/domain/package/package_problem.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/package/skin_warning.dart';

const _all = {LyricsSkinKind.chat, LyricsSkinKind.route, LyricsSkinKind.scene};

Map<String, Object?> _scene([Map<String, Object?> over = const {}]) => {
  'kind': 'scene',
  'rest': 'assets/rest.webp',
  'played': 'assets/played.webp',
  'tileHeight': 360,
  ...over,
};

(LyricsSpec?, List<String>) _read(Object? block) {
  final warnings = <SkinWarning>[];
  final spec = readLyricsSpec(block, kinds: _all, onWarning: warnings.add);
  return (spec, [for (final w in warnings) w.path]);
}

/// The path of the problem that makes [block] unreadable.
String _broken(Object? block) {
  try {
    _read(block);
  } on PackageProblemError catch (e) {
    return e.problem.detail;
  }
  fail('accepted unexpectedly');
}

void main() {
  test('defaults: app font, app colours, no scene', () {
    final (spec, warned) = _read({'kind': 'chat'});
    expect(spec!.kind, LyricsSkinKind.chat);
    expect(spec.font, LyricsSkinFont.sans);
    expect(spec.primary, isNull);
    expect(spec.secondary, isNull);
    expect(spec.scene, isNull);
    expect(warned, isEmpty);
  });

  test('every key is read', () {
    final (spec, warned) = _read(
      _scene({
        'font': 'mono',
        'colors': {'primary': '#102030', 'secondary': 'tertiary'},
        'restTint': '#405060',
      }),
    );
    expect(spec!.font, LyricsSkinFont.mono);
    expect((spec.primary! as SkinRgbColor).rgb, 0x102030);
    expect((spec.secondary! as SkinRoleColor).role, SkinRole.tertiary);
    expect(spec.scene!.rest, 'assets/rest.webp');
    expect(spec.scene!.played, 'assets/played.webp');
    expect(spec.scene!.tileHeight, 360);
    expect((spec.scene!.restTint! as SkinRgbColor).rgb, 0x405060);
    expect(warned, isEmpty);
  });

  test('tileHeight keeps 240 to 480 and clamps outside it', () {
    for (final (raw, kept, warns) in [
      (240, 240.0, false),
      (480, 480.0, false),
      (239, 240.0, true),
      (481, 480.0, true),
    ]) {
      final (spec, warned) = _read(_scene({'tileHeight': raw}));
      expect(spec!.scene!.tileHeight, kept, reason: '$raw');
      expect(warned, warns ? ['lyrics.tileHeight'] : isEmpty, reason: '$raw');
    }
  });

  test('a wrong optional value gives its default and names its path', () {
    for (final (over, path) in <(Map<String, Object?>, String)>[
      ({'font': 'comic'}, 'lyrics.font'),
      ({'font': 3}, 'lyrics.font'),
      ({'colors': 'red'}, 'lyrics.colors'),
      (
        {
          'colors': {'primary': 'red'},
        },
        'lyrics.colors.primary',
      ),
      (
        {
          'colors': {'secondary': 7},
        },
        'lyrics.colors.secondary',
      ),
      ({'restTint': 'x'}, 'lyrics.restTint'),
    ]) {
      final (spec, warned) = _read(_scene(over));
      expect(spec!.font, LyricsSkinFont.sans, reason: '$over');
      expect(spec.primary, isNull, reason: '$over');
      expect(spec.secondary, isNull, reason: '$over');
      expect(spec.scene!.restTint, isNull, reason: '$over');
      expect(warned, [path], reason: '$over');
    }
  });

  test('a required key missing or wrong breaks the block', () {
    expect(_broken('chat'), 'lyrics');
    expect(_broken(<String, Object?>{}), 'lyrics.kind');
    expect(_broken({'kind': 1}), 'lyrics.kind');
    for (final key in ['rest', 'played', 'tileHeight']) {
      expect(_broken(_scene()..remove(key)), 'lyrics.$key');
      expect(_broken(_scene({key: true})), 'lyrics.$key');
    }
    expect(_broken(_scene({'rest': '../rest.png'})), 'lyrics.rest');
    expect(_broken(_scene({'played': 'assets/p.gif'})), 'lyrics.played');
  });

  test('a kind this build cannot draw is not read', () {
    expect(_read({'kind': 'code'}).$1, isNull);
    expect(
      readLyricsSpec({'kind': 'scene'}, kinds: {LyricsSkinKind.chat}),
      isNull,
    );
    expect(readLyricsSpec('anything', kinds: const {}), isNull);
  });
}
