/// Keeps the screen out of screenshots, screen recordings and the system's
/// app switcher while a page shows a secret. Android only; elsewhere nothing
/// happens.
abstract interface class SecureScreen {
  /// Blocks capture until the returned function is called. The screen stays
  /// blocked while any hold is open, so two pages that overlap during a
  /// transition cannot unblock each other. Releasing twice does nothing.
  void Function() hold();
}
