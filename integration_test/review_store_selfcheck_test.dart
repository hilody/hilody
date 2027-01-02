import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/data/review_database.dart';
import 'package:hilody/src/ai/domain/permission.dart';

/// How long the throwaway database of a plugin review takes to be ready on a
/// device: five times, each from opening it to its first conversation. Prints
/// `REVIEWSTORE <n> <ms>`.
///
/// Run: `it-prepare.sh <ref> android review_store_selfcheck_test.dart`, then
/// `it-run.sh <artifact dir>`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('opening a review database', (tester) async {
    await tester.runAsync(() async {
      for (var run = 1; run <= 5; run++) {
        final watch = Stopwatch()..start();
        final db = openReviewDatabase();
        final store = ConversationStore(db);
        await store.create(title: '', permission: AiPermission.readOnly);
        watch.stop();
        debugPrint('REVIEWSTORE $run ${watch.elapsedMilliseconds}');
        store.dispose();
        await db.close();
      }
    });
  });
}
