import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/source/source_list.dart';
import 'package:kanaru/src/online/state/source/online_sources_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'online_source_root_support.dart';

void main() {
  testWidgets('with a source the root has its own magnifier and not the '
      "shell's", (tester) async {
    await pumpRoot(tester);
    expect(searchButton, findsOneWidget);
    expect(shellSearchButton, findsNothing);
  });

  testWidgets('without a source the root has no magnifier at all', (
    tester,
  ) async {
    await pumpRoot(
      tester,
      extraOverrides: [
        onlineSourcesProvider.overrideWith(
          (ref) => const AsyncData(
            OnlineSourcesView(rows: [], currentId: null, unlocked: false),
          ),
        ),
      ],
    );
    expect(searchButton, findsNothing);
    expect(shellSearchButton, findsNothing);
  });
}
