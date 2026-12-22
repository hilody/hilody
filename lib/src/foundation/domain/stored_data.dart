/// A category of stored data that can be measured and cleared independently.
abstract interface class StoredData {
  String get id;
  Future<int> sizeBytes();
  Future<void> clear();
}
