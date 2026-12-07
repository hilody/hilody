import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations_en.dart';
import 'package:kanaru/src/playback/ui/track_format_lines.dart';

void main() {
  final l10n = AppLocalizationsEn();
  List<String> lines({String? f, int? r, int? b}) =>
      trackFormatLines(l10n, format: f, sampleRate: r, bitrate: b);

  test('flac 44.1 with bitrate: three shrinking candidates', () {
    expect(lines(f: 'FLAC', r: 44100, b: 1114), [
      'FLAC · 44.1 kHz · 1114 kbps',
      'FLAC · 44.1 kHz',
      'FLAC',
    ]);
  });

  test('whole kHz has no decimal, others one', () {
    expect(lines(f: 'FLAC', r: 48000).first, 'FLAC · 48 kHz');
    expect(lines(f: 'FLAC', r: 96000).first, 'FLAC · 96 kHz');
    expect(khzText(44100), '44.1');
    expect(khzText(88200), '88.2');
  });

  test('no bitrate: duplicates are removed', () {
    expect(lines(f: 'FLAC', r: 44100), ['FLAC · 44.1 kHz', 'FLAC']);
  });

  test('no sample rate', () {
    expect(lines(f: 'MP3', b: 320), ['MP3 · 320 kbps', 'MP3']);
  });

  test('bitrate only', () {
    expect(lines(b: 320), ['320 kbps']);
  });

  test('format only', () {
    expect(lines(f: 'OGG'), ['OGG']);
  });

  test('nothing known', () {
    expect(lines(), isEmpty);
  });
}
