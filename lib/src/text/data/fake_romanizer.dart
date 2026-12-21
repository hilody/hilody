import '../../foundation/async/cancel_token.dart';
import '../domain/romanizer.dart';

/// Placeholder [Romanizer] used until the native Rust engine lands in Phase 2–4.
/// Always returns an empty batch (no readings).
class FakeRomanizer implements Romanizer {
  const FakeRomanizer();

  @override
  Future<ReadingBatch> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  }) async => ReadingBatch.empty;
}
