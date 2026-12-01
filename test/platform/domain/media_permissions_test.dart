import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/platform/domain/media_permissions.dart';

void main() {
  group('audioBlocked', () {
    MediaPermissionState audio(MediaPermissionStatus s) =>
        MediaPermissionState(audio: s, images: MediaPermissionStatus.granted);

    test('only granted audio is not blocked', () {
      expect(audio(MediaPermissionStatus.granted).audioBlocked, isFalse);
    });

    test('denied, limited and permanently denied block', () {
      for (final s in [
        MediaPermissionStatus.denied,
        MediaPermissionStatus.limited,
        MediaPermissionStatus.permanentlyDenied,
      ]) {
        expect(audio(s).audioBlocked, isTrue, reason: '$s');
      }
    });

    test('a platform without media permissions never blocks', () {
      expect(const MediaPermissionState.notApplicable().audioBlocked, isFalse);
    });

    test('images alone do not matter', () {
      const s = MediaPermissionState(
        audio: MediaPermissionStatus.granted,
        images: MediaPermissionStatus.denied,
      );
      expect(s.audioBlocked, isFalse);
    });
  });
}
