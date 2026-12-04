import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/ai/state/chat_view/history_view.dart';

import '../../../support/async_settle.dart';

void main() {
  ProviderContainer make() {
    final container = ProviderContainer(
      overrides: [
        chatHistoryDebounceProvider.overrideWithValue(
          const Duration(milliseconds: 30),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(chatHistorySearchProvider, (_, _) {});
    return container;
  }

  test(
    'the search text settles after the debounce, the last text wins',
    () async {
      final container = make();
      final query = container.read(chatHistoryQueryProvider.notifier);
      query.set('ly');
      query.set('lyr');
      expect(container.read(chatHistorySearchProvider), '');
      await until(
        () => container.read(chatHistorySearchProvider) == 'lyr',
        what: 'search text after the debounce',
      );
      expect(container.read(chatHistorySearchProvider), 'lyr');
    },
  );

  test('clearing the search shows the whole list at once', () async {
    final container = make();
    final query = container.read(chatHistoryQueryProvider.notifier);
    query.set('lyr');
    expect(container.read(chatHistorySearchProvider), '');
    await until(
      () => container.read(chatHistorySearchProvider) == 'lyr',
      what: 'search text after the debounce',
    );
    query.set('');
    expect(container.read(chatHistorySearchProvider), '');
  });
}
