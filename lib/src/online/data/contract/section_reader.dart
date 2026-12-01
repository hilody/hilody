import '../../../plugins/domain/package/text_clean.dart';
import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/contract/read_notes.dart';
import '../../domain/contract/script_call.dart';
import 'card_reader.dart';
import 'output_json.dart';
import 'script_ref_reader.dart';

/// Cards kept so far over the whole page.
class CardBudget {
  int kept = 0;
  int over = 0;
}

/// Reads the sections of a page. [scripts] with [nestedCalls] lets a section
/// without `items` be lazy and `more.script` be read; [searchExtras] reads
/// `more.filter`. Dropped parts go to [notes] by position and fixed reason.
List<PageSection> readSections(
  List<Object?> raw, {
  required DeclaredScripts? scripts,
  required bool nestedCalls,
  required bool searchExtras,
  required CardBudget budget,
  required ReadNotes notes,
}) {
  final sections = <PageSection>[];
  for (var i = 0; i < raw.length; i++) {
    if (i >= maxSections) {
      notes.add(
        '${raw.length - maxSections} sections over the limit of $maxSections',
      );
      break;
    }
    final section = _readSection(
      raw[i],
      i + 1,
      scripts,
      nestedCalls,
      searchExtras,
      budget,
      notes,
    );
    if (section != null) sections.add(section);
  }
  return sections;
}

PageSection? _readSection(
  Object? raw,
  int number,
  DeclaredScripts? scripts,
  bool nestedCalls,
  bool searchExtras,
  CardBudget budget,
  ReadNotes notes,
) {
  if (raw is! Map) {
    notes.add('section #$number: must be an object');
    return null;
  }
  final calls = nestedCalls && scripts != null ? scripts : null;
  final items = raw['items'];
  final lazyCall = items is List || calls == null
      ? null
      : readScriptCall(raw, calls, notes, 'section #$number');
  if (items is! List && lazyCall == null) {
    if (calls == null) {
      notes.add('section #$number: lazy sections are not read');
    }
    return null;
  }
  final SectionLayout layout =
      SectionLayout.values.where((l) => l.name == raw['layout']).firstOrNull ??
      SectionLayout.list;
  final rawTitle = raw['title'];
  String? title;
  if (rawTitle is String) {
    final cleaned = cleanText(rawTitle);
    final cut = String.fromCharCodes(cleaned.runes.take(maxSectionTitleRunes));
    title = cut.trim().isEmpty ? null : cut.trim();
  }
  final cards = items is List
      ? readCardList(
          items,
          'section #$number',
          budget,
          notes,
          bounded: scripts != null,
        )
      : const <OnlineCard>[];
  if (cards.isEmpty && lazyCall == null) return null;
  final (moreFilter, moreCall) = _readMore(
    raw['more'],
    number,
    calls,
    searchExtras,
    notes,
  );
  return PageSection(
    title: title,
    layout: layout,
    cards: List.unmodifiable(cards),
    moreFilter: moreFilter,
    lazy: lazyCall,
    moreCall: moreCall,
  );
}

/// The valid cards of [raw]; repeated ids and cards past the page budget are
/// dropped. When [bounded] (browse reads) only the first
/// `maxPageCards * maxRawWalk` entries are walked.
List<OnlineCard> readCardList(
  List<Object?> raw,
  String where,
  CardBudget budget,
  ReadNotes notes, {
  required bool bounded,
}) {
  final cards = <OnlineCard>[];
  final seen = <String>{};
  final walk = !bounded || raw.length < maxPageCards * maxRawWalk
      ? raw.length
      : maxPageCards * maxRawWalk;
  for (var j = 0; j < walk; j++) {
    final (card, problem) = readCard(raw[j]);
    if (card == null) {
      notes.add('$where item #${j + 1}: $problem');
    } else if (!seen.add(card.id)) {
      notes.add('$where item #${j + 1}: repeated id');
    } else if (budget.kept >= maxPageCards) {
      budget.over++;
    } else {
      budget.kept++;
      cards.add(card);
    }
  }
  if (walk < raw.length) {
    notes.add('$where: ${raw.length - walk} entries not read');
  }
  return cards;
}

(String?, ScriptCall?) _readMore(
  Object? more,
  int number,
  DeclaredScripts? calls,
  bool searchExtras,
  ReadNotes notes,
) {
  if (more is! Map) return (null, null);
  ScriptCall? call;
  if (more['script'] != null) {
    if (calls == null) {
      notes.add('section #$number: more.script is not read');
    } else {
      call = readScriptCall(more, calls, notes, 'section #$number more');
    }
  }
  final filter = more['filter'];
  final text =
      searchExtras &&
          filter is String &&
          filter.isNotEmpty &&
          tokenBytes(filter) <= maxTokenBytes
      ? filter
      : null;
  return (text, call);
}
