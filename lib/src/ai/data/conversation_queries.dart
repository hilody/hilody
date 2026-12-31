import 'package:drift/drift.dart';

import '../../database/database.dart';
import '../domain/conversation/parts.dart';
import '../domain/conversation/parts_codec.dart';
import 'conversation_rows.dart';

/// Count and stored bytes (JSON columns and live text, in UTF-8 bytes). Only
/// conversations with at least one message count: the empty one the chat
/// keeps open is not history. (Bytes live in messages, so they already agree.)
Future<AiChatStats> readStats(AppDatabase db) async {
  final row = await db.customSelect('''
    SELECT
      (SELECT COUNT(*) FROM ai_conversations c
       WHERE EXISTS (SELECT 1 FROM ai_messages m
                     WHERE m.conversation_id = c.id)) AS c,
      (SELECT COALESCE(SUM(
        length(CAST(parts_json AS BLOB))
        + COALESCE(length(CAST(live_text AS BLOB)), 0)
        + COALESCE(length(CAST(provider_json AS BLOB)), 0)
        + COALESCE(length(CAST(error_json AS BLOB)), 0)
        + COALESCE(length(CAST(usage_json AS BLOB)), 0)), 0)
       FROM ai_messages) AS b
    ''').getSingle();
  return AiChatStats(
    conversations: row.read<int>('c'),
    bytes: row.read<int>('b'),
  );
}

/// Ids of the conversations whose title or message text contains [needle]
/// (already lower-cased), case-insensitive. Reads message text in pages, so
/// the cost grows with the stored text.
Future<Set<int>> conversationIdsMatching(
  AppDatabase db,
  String needle, {
  required Iterable<int> alreadyMatched,
}) async {
  final found = {...alreadyMatched};
  const page = 500;
  var afterId = 0;
  final m = db.aiMessages;
  while (true) {
    // Only what is read: a whole row carries up to 256 KiB of provider blob.
    final rows =
        await (db.selectOnly(m)
              ..addColumns([m.id, m.conversationId, m.partsJson, m.liveText])
              ..where(
                m.id.isBiggerThanValue(afterId) &
                    m.role.isIn(const ['user', 'assistant']),
              )
              ..orderBy([OrderingTerm.asc(m.id)])
              ..limit(page))
            .get();
    if (rows.isEmpty) return found;
    for (final r in rows) {
      afterId = r.read(m.id)!;
      final conversationId = r.read(m.conversationId)!;
      if (found.contains(conversationId)) continue;
      final text = _textOf(r.read(m.partsJson)!, r.read(m.liveText));
      if (text.toLowerCase().contains(needle)) found.add(conversationId);
    }
  }
}

/// The text the chat shows of a message: its words and the values and names
/// drawn among them, joined as the bubble joins them, on a line of their own
/// after the live text. Parts that cannot be decoded are not searched: the raw
/// JSON holds text the user never saw.
String _textOf(String partsJson, String? liveText) {
  final b = StringBuffer('${liveText ?? ''}\n');
  try {
    for (final p in decodeParts(partsJson)) {
      if (p is TextPart) b.write(p.text);
      if (p is DataPart) b.write(p.display ?? '');
    }
  } on AiPartsException {
    // Live text only.
  }
  return b.toString();
}

/// Every column of `ai_messages` except the provider blob, which is read as
/// NULL (the blob is up to 256 KiB a row and only the model input needs it).
const _columnsNoBlob =
    'id, conversation_id, seq, role, parts_json, live_text, '
    'NULL AS provider_json, install_id, plugin_version, install_generation, '
    'model, state, error_json, usage_json, created_at';

/// Message rows without their provider blob, in `seq` order. [where] is the
/// SQL after `WHERE` and may use `?` for [variables]; [descLimit] reads the
/// newest rows first (the caller reverses them).
Future<List<AiMessageRow>> selectMessagesNoBlob(
  AppDatabase db, {
  required String where,
  List<Variable> variables = const [],
  int? descLimit,
}) async {
  final order = descLimit == null ? 'ASC' : 'DESC';
  final limit = descLimit == null ? '' : ' LIMIT $descLimit';
  final rows = await db
      .customSelect(
        'SELECT $_columnsNoBlob FROM ai_messages WHERE $where '
        'ORDER BY seq $order$limit',
        variables: variables,
        readsFrom: {db.aiMessages},
      )
      .get();
  return [for (final r in rows) db.aiMessages.map(r.data)];
}
