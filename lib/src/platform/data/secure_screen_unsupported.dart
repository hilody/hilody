import '../domain/secure_screen.dart';

/// Platforms where the app does not block screen capture.
class UnsupportedSecureScreen implements SecureScreen {
  const UnsupportedSecureScreen();

  @override
  void Function() hold() => () {};
}
