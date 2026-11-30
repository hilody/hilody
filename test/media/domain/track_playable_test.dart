import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/media/domain/track_playable.dart';

TrackInfo _t(int id, [TrackAvailability status = TrackAvailability.present]) =>
    TrackInfo(
      id: TrackId(id),
      title: 'T$id',
      status: status,
      relPath: 't$id.flac',
    );

void main() {
  group('isPlayableTrack', () {
    test('present and online songs play; missing and hidden do not', () {
      expect(isPlayableTrack(_t(1)), isTrue);
      expect(isPlayableTrack(_t(1, TrackAvailability.remote)), isTrue);
      expect(isPlayableTrack(_t(1, TrackAvailability.missing)), isFalse);
      expect(isPlayableTrack(_t(1, TrackAvailability.hidden)), isFalse);
    });
  });

  group('PlayableQueue', () {
    test('keeps each song at its first place and drops the unplayable', () {
      final q = PlayableQueue([
        _t(1),
        _t(2, TrackAvailability.hidden),
        _t(3, TrackAvailability.remote),
        _t(1),
      ]);
      expect(q.ids.map((i) => i.value), [1, 3]);
      expect(q.indexOf(const TrackId(3)), 1);
      expect(q.indexOf(const TrackId(1)), 0);
    });

    test('a song that is not in the queue is at 0', () {
      final q = PlayableQueue([_t(1), _t(2)]);
      expect(q.indexOf(const TrackId(99)), 0);
      expect(q.indexOf(const TrackId(2)), 1);
    });

    test('nothing playable gives an empty queue', () {
      final q = PlayableQueue([_t(1, TrackAvailability.missing)]);
      expect(q.ids, isEmpty);
    });
  });
}
