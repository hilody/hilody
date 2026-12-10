import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/cover_colors.dart';
import 'package:kanaru/src/media/domain/remote_cover_colors.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_cover_colors_provider.dart';
import 'package:kanaru/src/media/state/remote_covers_provider.dart';
import 'package:logging/logging.dart';

class _Failing implements RemoteCoverColors {
  _Failing(this.error);
  final Object error;

  @override
  Future<CoverColors?> colorsOf(RemoteCoverFiles files) async => throw error;
}

void main() {
  const ref = RemoteCoverRef(
    installId: 'a',
    kind: RemoteCoverKind.track,
    itemId: 'b',
  );
  const request = (ref: ref, urgent: false);
  const files = RemoteCoverFiles(thumbPath: 't', fullPath: 'f', coverKey: 'k');

  Future<List<LogRecord>> run(Object error, {bool rebuild = false}) async {
    final records = <LogRecord>[];
    final sub = Logger.root.onRecord
        .where((r) => r.loggerName == 'remote_cover_colors')
        .listen(records.add);
    final level = Logger.root.level;
    addTearDown(() => Logger.root.level = level);
    Logger.root.level = Level.ALL;
    final container = ProviderContainer(
      overrides: [
        remoteCoverProvider.overrideWith((_, _) async => files),
        remoteCoverColorsSourceProvider.overrideWithValue(_Failing(error)),
      ],
    );
    final keep = container.listen(
      remoteCoverColorsProvider(request),
      (_, _) {},
    );
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(keep.read().value, isNull);
    expect(keep.read().hasValue, isTrue);
    if (rebuild) {
      container.invalidate(remoteCoverProvider(request));
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(keep.read().hasValue, isTrue);
    }
    keep.close();
    container.dispose();
    await sub.cancel();
    return records;
  }

  test('an Exception falls back to no colours and is logged once', () async {
    final records = await run(Exception('boom'), rebuild: true);
    expect(records.where((r) => r.level == Level.WARNING), hasLength(1));
    expect(records.single.message, contains('_Exception'));
  });

  test('a bare String error does not crash the provider', () async {
    final records = await run('boom');
    expect(records, isNotEmpty);
  });
}
