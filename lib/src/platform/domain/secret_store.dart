/// Secrets of the app in the device keyring, one entry per name. Calls can
/// hang or throw while the keyring is locked or broken.
abstract interface class SecretStore {
  /// Null when there is no entry.
  Future<String?> read(String name);
  Future<void> write(String name, String value);
  Future<void> delete(String name);
}
