import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/tools/item_caps.dart';

SentPart _sent(
  String callId, {
  String? installId = 'src.yt',
  SentState state = SentState.finished,
  int runCount = 1,
  bool rateLimited = false,
}) => SentPart(
  callId: callId,
  state: state,
  installId: installId,
  runs: [
    for (var i = 0; i < runCount; i++) const SentRun(script: 'music.search'),
  ],
  rateLimited: rateLimited,
);

void main() {
  group('TurnItemUsage source caps', () {
    test(
      '5th run on one source is over cap while another source still fits',
      () {
        final usage = TurnItemUsage.fromParts([
          for (var i = 0; i < maxSourceRunsPerSource; i++)
            _sent('c$i', installId: 'src.yt'),
        ]);
        expect(usage.sourceRuns, 4);
        expect(usage.runsForSource('src.yt'), 4);
        expect(usage.canRunSource('src.yt'), isFalse);
        expect(usage.canRunSource('src.nct'), isTrue);
      },
    );

    test('9th source run across sources is over the per-turn cap', () {
      final usage = TurnItemUsage.fromParts([
        for (var i = 0; i < 4; i++) _sent('yt$i', installId: 'src.yt'),
        for (var i = 0; i < 4; i++) _sent('nct$i', installId: 'src.nct'),
      ]);
      expect(usage.sourceRuns, maxSourceRunsPerTurn);
      expect(usage.canRunSource('src.other'), isFalse);
    });

    test('outside reads that name no source leave the source cap alone', () {
      final usage = TurnItemUsage.fromParts([
        for (var i = 0; i < maxSourceRunsPerTurn; i++)
          SentPart(callId: 'w$i', state: SentState.started),
      ]);
      // What flattening the turn keeps of them.
      final folded = SourceUsagePart(
        sourceRuns: usage.sourceRuns,
        runsByInstall: usage.sourceRunsByInstall,
      );
      for (final u in [
        usage,
        TurnItemUsage.fromParts([folded]),
      ]) {
        expect(u.sourceRuns, maxSourceRunsPerTurn);
        expect(u.namedSourceRuns, 0);
        expect(u.canRunSource('src.yt'), isTrue);
      }
      expect(turnReadSources([folded]), isTrue);
    });

    test('empty SentPart(nothing) does not consume source budget', () {
      final usage = TurnItemUsage.fromParts([
        for (var i = 0; i < 10; i++)
          const SentPart(
            callId: 'r',
            state: SentState.nothing,
            installId: 'src.yt',
          ),
      ]);
      expect(usage.sourceRuns, 0);
      expect(usage.runsForSource('src.yt'), 0);
      expect(usage.canRunSource('src.yt'), isTrue);
    });

    test('started SentPart and multi-run SentPart count toward the cap', () {
      final usage = TurnItemUsage.fromParts([
        const SentPart(
          callId: 'c0',
          state: SentState.started,
          installId: 'src.yt',
        ),
        _sent('c1', installId: 'src.yt', runCount: 3),
      ]);
      expect(usage.sourceRuns, 4);
      expect(usage.runsForSource('src.yt'), 4);
      expect(usage.canRunSource('src.yt'), isFalse);
    });

    test('rate-limited install is collected and reported', () {
      final usage = TurnItemUsage.fromParts([
        _sent('c0', installId: 'src.yt', rateLimited: true),
        _sent('c1', installId: 'src.nct'),
      ]);
      expect(usage.rateLimitedInstalls, {'src.yt'});
      expect(usage.isSourceRateLimited('src.yt'), isTrue);
      expect(usage.isSourceRateLimited('src.nct'), isFalse);
    });

    test('SourceUsagePart combines with SentPart across flattened retries', () {
      final usage = TurnItemUsage.fromParts([
        const SourceUsagePart(
          sourceRuns: 3,
          runsByInstall: {'src.yt': 3},
          rateLimitedInstalls: {'src.yt'},
        ),
        _sent('c1', installId: 'src.yt', runCount: 1),
        _sent('c2', installId: 'src.nct', runCount: 2),
      ]);
      expect(usage.sourceRuns, 6);
      expect(usage.runsForSource('src.yt'), 4);
      expect(usage.runsForSource('src.nct'), 2);
      expect(usage.canRunSource('src.yt'), isFalse);
      expect(usage.canRunSource('src.nct'), isTrue);
      expect(usage.isSourceRateLimited('src.yt'), isTrue);
      expect(usage.isSourceRateLimited('src.nct'), isFalse);
    });
  });

  group('turnReadSources', () {
    test('false for empty, non-source parts, and SentPart(nothing)', () {
      expect(turnReadSources(const []), isFalse);
      expect(turnReadSources(const [TextPart('hi')]), isFalse);
      expect(
        turnReadSources(const [
          SentPart(
            callId: 'c0',
            state: SentState.nothing,
            installId: 'src.yt',
            rateLimited: true,
          ),
        ]),
        isFalse,
      );
      expect(
        turnReadSources(const [
          SourceUsagePart(
            sourceRuns: 0,
            runsByInstall: {},
            rateLimitedInstalls: {'src.yt'},
          ),
        ]),
        isFalse,
      );
    });

    test('true for any SentPart whose state is not nothing', () {
      for (final state in SentState.values) {
        if (state == SentState.nothing) continue;
        expect(
          turnReadSources([
            SentPart(callId: 'c1', state: state, installId: 'src.yt'),
          ]),
          isTrue,
          reason: state.name,
        );
      }
    });

    test('true for a flattened SourceUsagePart with recorded runs', () {
      expect(
        turnReadSources(const [
          SourceUsagePart(sourceRuns: 1, runsByInstall: {'src.yt': 1}),
        ]),
        isTrue,
      );
      expect(
        turnReadSources(const [
          SourceUsagePart(sourceRuns: 0, runsByInstall: {'src.yt': 2}),
        ]),
        isTrue,
      );
    });
  });

  group('web searches are counted apart', () {
    SentPart sent(String script, String install) => SentPart(
      callId: 'c',
      state: SentState.finished,
      installId: install,
      runs: [SentRun(script: script)],
    );

    test('three web searches leave the music-source caps untouched', () {
      final usage = TurnItemUsage.fromParts([
        for (var i = 0; i < 3; i++) sent('web.search', 'web'),
      ]);
      expect(usage.webRuns, 3);
      expect(usage.canRunWeb, isFalse);
      expect(usage.sourceRuns, 0);
      expect(usage.sourceRunsByInstall, isEmpty);
      expect(usage.canRunSource('web', count: 4), isTrue);
    });

    test('music-source runs leave the web cap untouched', () {
      final parts = [for (var i = 0; i < 8; i++) sent('music.search', 'src$i')];
      final usage = TurnItemUsage.fromParts(parts);
      expect(usage.webRuns, 0);
      expect(usage.canRunWeb, isTrue);
      expect(turnReadWeb(parts), isFalse);
    });

    test('a folded turn keeps the web count and counts as a read', () {
      const folded = [SourceUsagePart(webRuns: 2)];
      expect(folded.single.isEmpty, isFalse);
      expect(TurnItemUsage.fromParts(folded).webRuns, 2);
      expect(turnReadWeb(folded), isTrue);
      expect(turnReadSources(folded), isTrue);
    });
  });
}
