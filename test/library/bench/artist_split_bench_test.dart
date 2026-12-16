import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/scan/artist_split.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';

import 'bench_config.dart';

/// Benchmark for `ArtistSplitRules` with [maxKeepWholeEntries] (1000)
/// keep-whole entries across 100,000 tracks.
///
/// Run with:
/// ```
/// BENCH=1 flutter test test/library/bench/artist_split_bench_test.dart
/// ```
void main() {
  final config = BenchConfig.fromEnvironment();
  final skip = config.enabled ? false : BenchConfig.skipMessage;

  test(
    'splitArtists: 1000 keep-whole entries x 100k tracks',
    () {
      const prefixes = [
        'AC/DC',
        'Earth, Wind & Fire',
        'Simon & Garfunkel',
        'Hall & Oates',
        'Crosby, Stills & Nash',
        'Florence + The Machine',
        'Tyler, The Creator',
        'Mumford & Sons',
        'R&B/Soul',
        'Folk, World, & Country',
        'Singer/Songwriter',
        'Hip-Hop/Rap',
        'Drum & Bass',
        'Funk / Soul',
        'Stage & Screen',
        'Kool & The Gang',
        'Peter, Paul & Mary',
        'Emerson, Lake & Palmer',
        'Blood, Sweat & Tears',
        'Tears for Fears',
      ];
      final keepWhole = [
        for (var i = 0; i < maxKeepWholeEntries; i++)
          '${prefixes[i % prefixes.length]} #$i',
      ];
      final compileWatch = Stopwatch()..start();
      final rules = ArtistSplitRules(
        separators: defaultArtistSeparators,
        keepWhole: keepWhole,
      );
      compileWatch.stop();

      const trackCount = 100000;
      final inputs = [
        for (var i = 0; i < trackCount; i++)
          i % 10 == 0
              ? ['${keepWhole[i % maxKeepWholeEntries]}; Solo Artist $i']
              : ['Artist ${i % 5000} / Featured ${i % 3000}'],
      ];

      // Warm up JIT.
      for (var i = 0; i < 1000; i++) {
        splitArtists(inputs[i], rules: rules);
      }

      final sw = Stopwatch()..start();
      var totalNames = 0;
      for (final raw in inputs) {
        totalNames += splitArtists(raw, rules: rules).length;
      }
      sw.stop();

      final elapsedMs = sw.elapsedMilliseconds;
      final usPerTrack = sw.elapsedMicroseconds / trackCount;
      // ignore: avoid_print
      print(
        'BENCH artist_split: compile=${compileWatch.elapsedMilliseconds}ms '
        'run=${elapsedMs}ms '
        'us_per_track=${usPerTrack.toStringAsFixed(2)} '
        'total_names=$totalNames',
      );
      expect(totalNames, trackCount * 2);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
