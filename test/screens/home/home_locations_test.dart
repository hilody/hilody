import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/home/home_windows.dart';
import 'package:kanaru/src/screens/home/home_locations.dart';

void main() {
  test('the four see-all pages sit under /home', () {
    expect(HomeLocations.added(), '/home/added');
    expect(HomeLocations.memories, '/home/memories');
    expect(HomeLocations.albums, '/home/albums');
    expect(HomeLocations.artists, '/home/artists');
  });

  test('a preset or a range travels as the window query', () {
    expect(
      HomeLocations.added(const HomeAddedPreset(HomeAddedWindow.day7)),
      '/home/added?window=7d',
    );
    expect(
      HomeLocations.added(
        HomeAddedRange(DateTime(2026, 10, 20), DateTime(2026, 11, 10)),
      ),
      '/home/added?window=20261020-20261110',
    );
  });

  test('the window of a location parses back, bad ones give none', () {
    final range = HomeAddedRange(
      DateTime(2026, 10, 20),
      DateTime(2026, 11, 10),
    );
    final uri = Uri.parse(HomeLocations.added(range));
    expect(HomeLocations.addedChoiceOf(uri.queryParameters['window']), range);
    for (final bad in [
      null,
      '',
      'x',
      '20261110-20261020',
      '20260230-20260301',
    ]) {
      expect(HomeLocations.addedChoiceOf(bad), isNull, reason: '$bad');
    }
  });
}
