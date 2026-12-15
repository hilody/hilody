/// One ISO 639-3 code per title, in input order. Null means unknown.
abstract interface class TitleLanguageDetector {
  Future<List<String?>> detect(List<String> titles);
}
