import 'online_card.dart';
import 'read_notes.dart';
import 'script_call.dart';

/// How a section shows its cards.
enum SectionLayout { top, list, shelf }

/// A filter the plugin offers; [input] is handed back to `search` as given.
/// [kind]: the one kind of card it returns, when the plugin says so.
class PageFilter {
  const PageFilter({required this.title, required this.input, this.kind});

  final String title;
  final String input;
  final OnlineCardKind? kind;
}

class PageSection {
  const PageSection({
    this.title,
    required this.layout,
    required this.cards,
    this.moreFilter,
    this.ranked = false,
    this.lazy,
    this.moreCall,
  });

  final String? title;
  final SectionLayout layout;
  final List<OnlineCard> cards;

  /// The `input` of a filter that shows the whole section, or null.
  final String? moreFilter;

  /// Cards come in rank order (a browse flat list the plugin ranked).
  final bool ranked;

  /// Loads the cards of this section (then [cards] is empty).
  final ScriptCall? lazy;

  /// Loads the whole section ("see all").
  final ScriptCall? moreCall;
}

/// One page of a search, after the reader's checks.
class OnlinePage {
  const OnlinePage({
    this.sections = const [],
    this.filters = const [],
    this.next,
    this.flat = false,
  });

  final List<PageSection> sections;
  final List<PageFilter> filters;

  /// Token of the following page, or null at the end.
  final String? next;

  /// Built from a plain `items` list, not from sections.
  final bool flat;
}

/// A read page with what the reader dropped. [notes] hold item positions and
/// fixed reasons only, never plugin text.
class PageRead {
  const PageRead(this.page, [this.notes = const [], this.dropped = 0]);

  final OnlinePage page;
  final List<String> notes;

  /// Notes past the limit of note texts, counted only.
  final int dropped;

  /// A short line for the app log, or null when nothing was dropped.
  String? get rejectionSummary => dropSummary(notes, dropped);
}
