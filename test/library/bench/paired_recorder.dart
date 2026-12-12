import 'package:drift/drift.dart';

import 'paired_format.dart';

/// Records every statement a database sends, selects included, in order
/// (a probe select an insert sends is part of the write).
class StatementRecorder extends QueryInterceptor {
  List<DumpStatement>? sink;

  void _add(bool select, String sql, List<Object?> args) =>
      sink?.add(DumpStatement(select, sql, List.of(args)));

  @override
  Future<List<Map<String, Object?>>> runSelect(e, s, a) {
    _add(true, s, a);
    return e.runSelect(s, a);
  }

  @override
  Future<int> runInsert(e, s, a) {
    _add(false, s, a);
    return e.runInsert(s, a);
  }

  @override
  Future<int> runUpdate(e, s, a) {
    _add(false, s, a);
    return e.runUpdate(s, a);
  }

  @override
  Future<int> runDelete(e, s, a) {
    _add(false, s, a);
    return e.runDelete(s, a);
  }

  @override
  Future<void> runCustom(e, s, a) {
    _add(false, s, a);
    return e.runCustom(s, a);
  }

  @override
  Future<void> runBatched(e, b) {
    for (final a in b.arguments) {
      _add(false, b.statements[a.statementIndex], a.arguments);
    }
    return e.runBatched(b);
  }
}
