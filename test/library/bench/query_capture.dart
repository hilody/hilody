import 'package:drift/drift.dart';
import 'package:kanaru/src/database/database.dart';

/// One SELECT a production function sent to the database.
class CapturedStatement {
  const CapturedStatement(this.sql, this.args);

  final String sql;
  final List<Object?> args;

  String get key => '$sql\u0001${args.map((a) => '${a.runtimeType}:$a')}';
}

/// Records the SELECT statements (text and bound values) that pass through a
/// database while [capture] runs a production function, so the bench times
/// the real SQL without a copy of it.
class CaptureInterceptor extends QueryInterceptor {
  List<CapturedStatement>? _sink;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    _sink?.add(CapturedStatement(statement, List.of(args)));
    return executor.runSelect(statement, args);
  }

  /// Runs [body] and returns what it returned with the distinct statements it
  /// sent, in first-seen order (a watcher or a repeated read counts once).
  Future<({T result, List<CapturedStatement> statements})> capture<T>(
    Future<T> Function() body,
  ) async {
    final sink = <CapturedStatement>[];
    _sink = sink;
    try {
      final result = await body();
      final seen = <String>{};
      return (
        result: result,
        statements: [
          for (final s in sink)
            if (seen.add(s.key)) s,
        ],
      );
    } finally {
      _sink = null;
    }
  }
}

/// Bound values as drift variables, typed by what SQLite stores.
List<Variable> variablesOf(List<Object?> args) => [
  for (final a in args)
    switch (a) {
      null => const Variable<String>(null),
      int() => Variable<int>(a),
      double() => Variable<double>(a),
      String() => Variable<String>(a),
      bool() => Variable<bool>(a),
      Uint8List() => Variable<Uint8List>(a),
      _ => throw ArgumentError.value(a, 'args', 'unsupported bound value'),
    },
];

/// What one execution of a statement returned: row count and a digest.
class StatementResult {
  const StatementResult(this.rows, this.digest);

  final int rows;
  final String digest;
}

/// Runs [statement] once and summarises its rows.
///
/// The digest is FNV-1a over every value of every row (written here, since
/// `Object.hash` is seeded per process). It follows the row order when the
/// statement has an outer `ORDER BY`; without one SQLite may return the same
/// rows in a different order after a schema change, so the rows are sorted
/// first.
Future<StatementResult> runStatement(
  AppDatabase db,
  CapturedStatement statement,
) async {
  final rows = await db
      .customSelect(statement.sql, variables: variablesOf(statement.args))
      .get();
  return summarise(rows.map((r) => r.data), _hasOuterOrderBy(statement.sql));
}

/// Row count and digest of [rows]; see [runStatement].
StatementResult summarise(Iterable<Map<String, Object?>> rows, bool ordered) {
  final lines = [for (final r in rows) r.values.map(_cell).join('\u001f')];
  if (!ordered) lines.sort();
  var h = fnvOffset;
  for (final line in lines) {
    h = fnv(h, line);
    h = fnv(h, '\n');
  }
  return StatementResult(lines.length, hex64(h));
}

String _cell(Object? v) => switch (v) {
  null => '\u0000',
  Uint8List() => 'x${v.join(',')}',
  _ => '${v.runtimeType == double ? 'd' : ''}$v',
};

/// Digest of a short text (the state a write path ended in).
String textDigest(String s) => hex64(fnv(fnvOffset, s));

/// 16 hex digits of the 64 bits of [h] (the sign bit is just a bit).
String hex64(int h) =>
    '${((h >>> 32) & 0xffffffff).toRadixString(16).padLeft(8, '0')}'
    '${(h & 0xffffffff).toRadixString(16).padLeft(8, '0')}';

/// FNV-1a start value.
const int fnvOffset = 0xcbf29ce484222325;

/// FNV-1a 64 bit over the UTF-16 code units of [s]; Dart ints wrap at 64 bits
/// on the VM, which is what FNV wants (the phone is a 64-bit VM too).
/// Folds [s] into the FNV hash [h].
int fnv(int h, String s) {
  var x = h;
  for (final c in s.codeUnits) {
    x = (x ^ c) * 0x100000001b3;
  }
  return x;
}

/// True when the statement sorts its result: an `ORDER BY` outside every
/// bracket (one inside a sub-select or window says nothing about the result).
bool _hasOuterOrderBy(String sql) {
  final upper = sql.toUpperCase();
  var depth = 0;
  var quote = false;
  for (var i = 0; i < upper.length; i++) {
    final c = upper[i];
    if (c == "'") quote = !quote;
    if (quote) continue;
    if (c == '(') depth++;
    if (c == ')') depth--;
    if (depth == 0 && upper.startsWith('ORDER BY', i)) return true;
  }
  return false;
}

/// `EXPLAIN QUERY PLAN` details of [statement], one string per plan row.
Future<List<String>> planOf(AppDatabase db, CapturedStatement statement) async {
  final rows = await db
      .customSelect(
        'EXPLAIN QUERY PLAN ${statement.sql}',
        variables: variablesOf(statement.args),
      )
      .get();
  return [for (final r in rows) '${r.data['detail']}'];
}
