import '../../../plugins/domain/package/text_clean.dart';
import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/contract/online_output_exception.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/contract/read_notes.dart';
import 'card_reader.dart' show namedKind;
import 'output_json.dart';
import 'section_reader.dart';

/// Reads the output of `search`: `{filters?, sections?, items?, next?}`.
/// `sections` win when non-empty; otherwise `items` become one untitled list
/// section. Dropped parts are counted in the notes by position and a fixed
/// reason, never by plugin text. A `next` equal to [inputNext] (the plugin
/// would loop), over 8 KiB or empty reads as none. Throws
/// [OnlineOutputException] for any other shape.
PageRead readSearchOutput(String json, {String? inputNext}) {
  final data = decodeOutput(json);
  if (data is! Map) {
    throw const OnlineOutputException('search output must be an object');
  }
  return readPageMap(
    data,
    scripts: null,
    nestedCalls: false,
    searchExtras: true,
    inputNext: inputNext,
  );
}

/// Reads the output of a browse script that answers with a page (home, tab,
/// genre, related, "see all"): lazy sections and `more.script` are read, a
/// lazy section's own answer ([lazyAnswer]) may hold neither, filters are
/// ignored. A flat list the plugin marked `rank: true` is ranked.
PageRead readPageOutput(
  String json, {
  required DeclaredScripts scripts,
  bool lazyAnswer = false,
  String? inputNext,
}) {
  final data = decodeOutput(json);
  if (data is! Map) {
    throw const OnlineOutputException('page output must be an object');
  }
  return readPageMap(
    data,
    scripts: scripts,
    nestedCalls: !lazyAnswer,
    searchExtras: false,
    inputNext: inputNext,
  );
}

/// Reads a decoded page object (one decode per call). [scripts] null is
/// search: its filters are read, calls and `rank` are not.
PageRead readPageMap(
  Map<Object?, Object?> data, {
  required DeclaredScripts? scripts,
  required bool nestedCalls,
  required bool searchExtras,
  String? inputNext,
}) {
  final label = scripts == null ? 'search' : 'page';
  final rawSections = data['sections'];
  final rawItems = data['items'];
  if (rawSections != null && rawSections is! List) {
    throw const OnlineOutputException('sections must be an array');
  }
  if (rawItems != null && rawItems is! List) {
    throw const OnlineOutputException('items must be an array');
  }
  final hasSections = rawSections is List && rawSections.isNotEmpty;
  if (!hasSections && rawItems is! List) {
    throw OnlineOutputException('$label output has neither sections nor items');
  }
  final rawNext = data['next'];
  if (rawNext != null && rawNext is! String) {
    throw const OnlineOutputException('next must be a string or null');
  }

  final notes = ReadNotes();
  final sections = <PageSection>[];
  final budget = CardBudget();
  if (hasSections) {
    sections.addAll(
      readSections(
        rawSections.cast<Object?>(),
        scripts: scripts,
        nestedCalls: nestedCalls,
        searchExtras: searchExtras,
        budget: budget,
        notes: notes,
      ),
    );
  } else {
    final cards = readCardList(
      rawItems as List,
      'items',
      budget,
      notes,
      bounded: scripts != null,
    );
    if (cards.isNotEmpty) {
      sections.add(
        PageSection(
          layout: SectionLayout.list,
          cards: cards,
          ranked: scripts != null && _readRank(data['rank'], notes),
        ),
      );
    }
  }
  if (budget.over > 0) {
    notes.add('${budget.over} cards over the limit of $maxPageCards');
  }

  String? next = rawNext as String?;
  if (next != null && tokenBytes(next) > maxTokenBytes) {
    notes.add('next is larger than $maxTokenBytes bytes');
    next = null;
  }
  if (next != null && (next.isEmpty || next == inputNext)) next = null;

  return PageRead(
    OnlinePage(
      sections: List.unmodifiable(sections),
      filters: List.unmodifiable(
        searchExtras ? _readFilters(data['filters'], notes) : const [],
      ),
      next: next,
      flat: scripts != null && !hasSections,
    ),
    notes.texts,
    notes.dropped,
  );
}

/// Whether a flat list is ranked; a non-bool `rank` is ignored with a note.
bool _readRank(Object? rank, ReadNotes notes) {
  if (rank == null) return false;
  if (rank is bool) return rank;
  notes.add('rank must be true or false');
  return false;
}

List<PageFilter> _readFilters(Object? raw, ReadNotes notes) {
  if (raw is! List) return const [];
  final out = <PageFilter>[];
  for (var i = 0; i < raw.length; i++) {
    if (i >= maxFilters) {
      notes.add(
        '${raw.length - maxFilters} filters over the limit of '
        '$maxFilters',
      );
      break;
    }
    final entry = raw[i];
    final rawTitle = entry is Map ? entry['title'] : null;
    final input = entry is Map ? entry['input'] : null;
    final title = rawTitle is String ? cleanText(rawTitle) : '';
    if (title.isEmpty ||
        title.runes.length > maxFilterTitleRunes ||
        input is! String ||
        input.isEmpty ||
        tokenBytes(input) > maxTokenBytes) {
      notes.add('filter #${i + 1}: title or input is not valid');
      continue;
    }
    final rawKind = (entry as Map)['kind'];
    final kind = namedKind(rawKind);
    if (rawKind != null && kind == null) {
      notes.add('filter #${i + 1}: unknown kind');
    }
    out.add(PageFilter(title: title, input: input, kind: kind));
  }
  return out;
}
