import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Version of `statements.json`; a replay refuses another one.
const int pairedFormatVersion = 2;

/// A statement a production function sent. Rows are read for a select or a
/// statement with a `RETURNING` clause (see [returnsRows]).
class DumpStatement {
  const DumpStatement(this.select, this.sql, this.args);

  /// True for a select; false for an insert, update, delete or custom one.
  final bool select;
  final String sql;
  final List<Object?> args;

  bool get returnsRows => select || sql.contains('RETURNING');
}

/// One read of a case: id (`case#2` for the second statement), SQL, values.
class DumpRead {
  const DumpRead(this.id, this.statement);

  final String id;
  final DumpStatement statement;
}

/// One step of a write chain with every statement it sent, in order. A step
/// whose id starts with `setup.` only prepares the state and is never timed.
class DumpStep {
  const DumpStep(this.id, this.statements, {this.sqlShare});

  final String id;
  final List<DumpStatement> statements;

  /// SQL time over the time of the whole step, Dart code included, measured
  /// in alternating runs on fresh copies: a ratio, so no clock speed is in
  /// it. Null when not measured (steps not judged by the whole write).
  final double? sqlShare;

  bool get timed => id.startsWith('write.');
}

/// What one commit's dump holds: the statements the production code sent on
/// the seeded database `main.db` next to it.
class PairedDump {
  const PairedDump({
    required this.shape,
    required this.counts,
    required this.sqlite,
    required this.schemaHash,
    required this.reads,
    required this.chains,
    this.commit,
  });

  final String shape;

  /// Row counts that do not depend on the commit (`tracks`, `local`, ...): a
  /// replay of two dumps that disagree is not a comparison.
  final Map<String, int> counts;
  final String sqlite;

  /// Digest of the `sqlite_master` SQL: two dumps with the same hash are the
  /// same schema.
  final String schemaHash;

  /// Label given at dump time (`BENCH_COMMIT`), for the output only.
  final String? commit;
  final List<DumpRead> reads;

  /// Each chain starts from a copy of the seeded file.
  final List<List<DumpStep>> chains;

  static const fileName = 'statements.json';
  static const dbName = 'main.db';

  /// The JSON text: every distinct SQL text once (`sqls`), statements as
  /// `[kind, sql index, args]`.
  String encode() {
    final index = <String, int>{};
    List<Object?> st(DumpStatement s) => [
      s.select ? 'q' : 'x',
      index.putIfAbsent(s.sql, () => index.length),
      [
        for (final a in s.args) a is Uint8List ? {'blob': base64Encode(a)} : a,
      ],
    ];
    final reads = [
      for (final r in this.reads) [r.id, ...st(r.statement)],
    ];
    final chains = [
      for (final c in this.chains)
        [
          for (final s in c)
            {
              'id': s.id,
              'st': [for (final x in s.statements) st(x)],
              'sqlShare': ?s.sqlShare,
            },
        ],
    ];
    return jsonEncode({
      'version': pairedFormatVersion,
      'shape': shape,
      'counts': counts,
      'sqlite': sqlite,
      'schemaHash': schemaHash,
      'commit': ?commit,
      'sqls': index.keys.toList(),
      'reads': reads,
      'chains': chains,
    });
  }

  void save(Directory dir) =>
      File('${dir.path}/$fileName').writeAsStringSync(encode());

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
    final sqls = (j['sqls'] as List).cast<String>();
    DumpStatement st(List<dynamic> l) => DumpStatement(
      l[0] == 'q',
      sqls[l[1] as int],
      [for (final a in l[2] as List) a is Map ? base64Decode(a['blob']) : a],
    );
    return PairedDump(
      shape: j['shape'] as String,
      counts: {
        for (final e in (j['counts'] as Map<String, dynamic>).entries)
          e.key: e.value as int,
      },
      sqlite: j['sqlite'] as String,
      schemaHash: j['schemaHash'] as String,
      commit: j['commit'] as String?,
      reads: [
        for (final r in j['reads'] as List)
          DumpRead((r as List)[0] as String, st(r.sublist(1))),
      ],
      chains: [
        for (final c in j['chains'] as List)
          [
            for (final s in (c as List).cast<Map<String, dynamic>>())
              DumpStep(s['id'] as String, [
                for (final x in s['st'] as List) st(x as List),
              ], sqlShare: (s['sqlShare'] as num?)?.toDouble()),
          ],
      ],
    );
  }
}
