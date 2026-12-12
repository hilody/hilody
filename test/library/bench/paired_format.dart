import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Version of `statements.json`; a replay refuses another one.
const int pairedFormatVersion = 1;

/// A statement a production function sent. [write] statements are run to
/// completion without returning rows unless they are a select or carry a
/// `RETURNING` clause (see [returnsRows]).
class DumpStatement {
  const DumpStatement(this.select, this.sql, this.args);

  /// True for a select; false for an insert, update, delete or custom one.
  final bool select;
  final String sql;
  final List<Object?> args;

  bool get returnsRows => select || sql.contains('RETURNING');

  Map<String, Object?> toJson() => {
    'k': select ? 'q' : 'x',
    'sql': sql,
    'args': [for (final a in args) _encodeArg(a)],
  };

  factory DumpStatement.fromJson(Map<String, dynamic> j) => DumpStatement(
    j['k'] == 'q',
    j['sql'] as String,
    [for (final a in j['args'] as List) _decodeArg(a)],
  );
}

/// One read of a case: id (`case#2` for the second statement), SQL, values.
class DumpRead {
  const DumpRead(this.id, this.statement);

  final String id;
  final DumpStatement statement;

  Map<String, Object?> toJson() => {'id': id, ...statement.toJson()};

  factory DumpRead.fromJson(Map<String, dynamic> j) =>
      DumpRead(j['id'] as String, DumpStatement.fromJson(j));
}

/// One step of a write chain with every statement it sent, in order. A step
/// whose id starts with `setup.` only prepares the state and is never timed.
class DumpStep {
  const DumpStep(this.id, this.statements, {this.dartMs, this.dartClock});

  final String id;
  final List<DumpStatement> statements;

  /// Median time of the whole step, Dart code included (key and id
  /// generation, not only SQL), of 3 fresh runs; null when not measured.
  final double? dartMs;

  /// `cpu` (thread CPU time) or `wall` when the platform has no such clock.
  final String? dartClock;

  bool get timed => id.startsWith('write.');

  Map<String, Object?> toJson() => {
    'id': id,
    'st': [for (final s in statements) s.toJson()],
    'dartMs': ?dartMs,
    'dartClock': ?dartClock,
  };

  factory DumpStep.fromJson(Map<String, dynamic> j) => DumpStep(
    j['id'] as String,
    [
      for (final s in j['st'] as List)
        DumpStatement.fromJson(s as Map<String, dynamic>),
    ],
    dartMs: (j['dartMs'] as num?)?.toDouble(),
    dartClock: j['dartClock'] as String?,
  );
}

/// What one commit's dump holds: the statements the production code sent on
/// the seeded database `main.db` next to it.
class PairedDump {
  const PairedDump({
    required this.shape,
    required this.counts,
    required this.sqlite,
    required this.reads,
    required this.chains,
  });

  final String shape;

  /// Row counts that do not depend on the commit (`tracks`, `local`, ...): a
  /// replay of two dumps that disagree is not a comparison.
  final Map<String, int> counts;
  final String sqlite;
  final List<DumpRead> reads;

  /// Each chain starts from a copy of the seeded file.
  final List<List<DumpStep>> chains;

  static const fileName = 'statements.json';
  static const dbName = 'main.db';

  Map<String, Object?> toJson() => {
    'version': pairedFormatVersion,
    'shape': shape,
    'counts': counts,
    'sqlite': sqlite,
    'reads': [for (final r in reads) r.toJson()],
    'chains': [
      for (final c in chains) [for (final s in c) s.toJson()],
    ],
  };

  void save(Directory dir) =>
      File('${dir.path}/$fileName').writeAsStringSync(jsonEncode(toJson()));

  /// Parses [text]; throws [FormatException] naming what is wrong.
  factory PairedDump.parse(String text) {
    final j = jsonDecode(text);
    if (j is! Map<String, dynamic>) {
      throw const FormatException('statements.json is not an object');
    }
    if (j['version'] != pairedFormatVersion) {
      throw FormatException(
        'statements.json has format ${j['version']}, this replay reads '
        '$pairedFormatVersion',
      );
    }
    return PairedDump(
      shape: j['shape'] as String,
      counts: {
        for (final e in (j['counts'] as Map<String, dynamic>).entries)
          e.key: e.value as int,
      },
      sqlite: j['sqlite'] as String,
      reads: [
        for (final r in j['reads'] as List)
          DumpRead.fromJson(r as Map<String, dynamic>),
      ],
      chains: [
        for (final c in j['chains'] as List)
          [
            for (final s in c as List)
              DumpStep.fromJson(s as Map<String, dynamic>),
          ],
      ],
    );
  }
}

Object? _encodeArg(Object? a) => a is Uint8List ? {'blob': base64Encode(a)} : a;

Object? _decodeArg(Object? a) =>
    a is Map ? base64Decode(a['blob'] as String) : a;
