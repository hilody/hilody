import 'online_page.dart';
import 'read_notes.dart';
import 'script_call.dart';

/// One tab of a home page: [call] loads its content.
class OnlineTab {
  const OnlineTab({required this.title, required this.call});

  final String title;
  final ScriptCall call;
}

sealed class HomeAnswer {
  const HomeAnswer();
}

class HomePage extends HomeAnswer {
  const HomePage(this.page);

  final OnlinePage page;
}

class HomeTabs extends HomeAnswer {
  const HomeTabs(this.tabs);

  final List<OnlineTab> tabs;
}

class HomeRead {
  const HomeRead(this.answer, [this.notes = const [], this.dropped = 0]);

  final HomeAnswer answer;
  final List<String> notes;
  final int dropped;

  String? get rejectionSummary => dropSummary(notes, dropped);
}
