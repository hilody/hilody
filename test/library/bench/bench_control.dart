import 'package:kanaru/src/database/database.dart';

import 'bench_output.dart';
import 'query_capture.dart';
import 'thread_clock.dart';

/// A fixed, table-free workload (a recursive CTE): it costs the same on any
/// schema and after any write, so only the machine decides its time.
const _controlSql =
    'WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n '
    'WHERE i < 200000) SELECT count(*) AS c, sum(i * i % 7) AS s FROM n';

/// Times the fixed workload on [db]: one warm-up, then the median of five
/// samples. The write and the scan part time it before and after the measured
/// work (ids `write.control.before` / `.after`, `scan.control.…`), so
/// `compare_bench` can tell a slow stretch of the machine from a slow change
/// within each part.
Future<BenchRecord> timeControl(
  AppDatabase db, {
  required String id,
  required String shape,
}) async {
  final first = await db.customSelect(_controlSql).getSingle();
  final samples = [
    for (var i = 0; i < 5; i++)
      await timed(() => db.customSelect(_controlSql).get()),
  ];
  final m = medianOf(samples);
  return BenchRecord(
    stmt: id,
    shape: shape,
    warmMs: m.ms,
    warmCpuMs: m.cpuMs,
    rows: 1,
    digest: textDigest('${first.data['c']}/${first.data['s']}'),
    write: true,
  );
}

/// Whether [id] is a control statement of any part.
bool isControl(String id) => id.contains('control.');
