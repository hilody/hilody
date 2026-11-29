import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/plugins/domain/install/free_rule.dart';

void main() {
  const live = ['a', 'b', 'c'];

  group('without a preference', () {
    test('the oldest with a folder holds the slot', () {
      expect(streamingSlotHolder(live, const {}), 'a');
      expect(streamingSlotHolder(live, {'a'}), 'b');
    });

    test('with no folder anywhere the oldest holds it', () {
      expect(streamingSlotHolder(live, {'a', 'b', 'c'}), 'a');
      expect(streamingSlotHolder(const [], const {}), isNull);
    });
  });

  group('preferred', () {
    test('a live preferred plugin with a folder holds the slot', () {
      expect(streamingSlotHolder(live, const {}, preferred: 'c'), 'c');
    });

    test('a preferred plugin without a folder falls to the oldest', () {
      expect(streamingSlotHolder(live, {'c'}, preferred: 'c'), 'a');
      expect(streamingSlotHolder(live, {'a', 'c'}, preferred: 'c'), 'b');
    });

    test('a preferred plugin that is not installed falls to the oldest', () {
      expect(streamingSlotHolder(live, const {}, preferred: 'gone'), 'a');
    });

    test('null equals the call without it', () {
      expect(streamingSlotHolder(live, {'a'}, preferred: null), 'b');
    });
  });

  test('locked ids and the install gate follow the preference', () {
    expect(
      lockedStreamingIds(
        unlocked: false,
        liveStreamingIds: live,
        preferred: 'b',
      ),
      {'a', 'c'},
    );
    expect(lockedStreamingIds(unlocked: false, liveStreamingIds: live), {
      'b',
      'c',
    });
    expect(
      lockedStreamingIds(
        unlocked: true,
        liveStreamingIds: live,
        preferred: 'b',
      ),
      isEmpty,
    );
    bool allowed(String id, {String? preferred}) => streamingInstallAllowed(
      unlocked: false,
      installId: id,
      liveStreamingIds: live,
      preferred: preferred,
    );
    expect(allowed('b', preferred: 'b'), isTrue);
    expect(allowed('a', preferred: 'b'), isFalse);
    expect(allowed('a'), isTrue);
    expect(allowed('b'), isFalse);
  });
}
