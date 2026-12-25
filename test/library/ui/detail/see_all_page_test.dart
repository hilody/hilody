import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/browse/detail_providers.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../support/library_harness.dart';
import '../support/ui_harness.dart';

void main() {
  testWidgets('a name that cannot be read is a failure, not a blank page', (
    tester,
  ) async {
    await pumpLibrary(
      tester,
      initial: '/library/artists/${ArtistKey('zed').encode()}/albums',
      overrides: [
        albumArtistNameProvider.overrideWith(
          (ref, key) => Stream.error(StateError('boom')),
        ),
      ],
    );
    expect(find.text('Could not load the list'), findsOneWidget);
    expect(find.byType(KErrorAction), findsOneWidget);
    await unmountApp(tester);
  });
}
