import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/playback/domain/track_bytes.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';

void main() {
  test('by default no remote track can be opened', () async {
    const bytes = NoTrackBytes();
    expect(await bytes.supported([1, 2]), isEmpty);
    expect(
      await bytes.open(1, start: 0, cancel: CancelToken()),
      isA<TrackBytesRefused>().having(
        (r) => r.kind,
        'kind',
        TrackBytesFailure.unsupported,
      ),
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(trackBytesProvider), isA<NoTrackBytes>());
  });
}
