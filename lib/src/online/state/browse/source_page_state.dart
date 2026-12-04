import '../../domain/contract/script_call.dart';
import '../../domain/failure/online_failure.dart';
import 'tab_state.dart';

/// One tab of the page. A page whose `home` answered with one page has one
/// entry with no [title] (the UI says "Khám phá") and no [call].
class TabEntry {
  const TabEntry({this.title, this.call, required this.state});

  final String? title;
  final ScriptCall? call;
  final TabState state;

  TabEntry withState(TabState state) =>
      TabEntry(title: title, call: call, state: state);
}

/// What the source page shows.
sealed class SourcePageState {
  const SourcePageState();
}

/// The scripts, the install row or the settings are not known yet.
final class SourcePageLoading extends SourcePageState {
  const SourcePageLoading();
}

/// A required field is empty: nothing was run.
final class SourcePageNeedsConfig extends SourcePageState {
  const SourcePageNeedsConfig(this.fieldTitles);

  final List<String> fieldTitles;
}

/// `home` failed (or the selected tab's first load found no network).
/// [retryAt] and [span] are fixed when the failure arrived.
final class SourcePageFailed extends SourcePageState {
  const SourcePageFailed(this.failure, [this.retryAt, this.span]);

  final OnlineFailure failure;
  final DateTime? retryAt;
  final Duration? span;
}

final class SourcePageReady extends SourcePageState {
  const SourcePageReady({
    required this.tabs,
    required this.selected,
    required this.singlePage,
  });

  final List<TabEntry> tabs;
  final int selected;

  /// `home` answered with one page: no tab bar.
  final bool singlePage;

  SourcePageReady withTab(int i, TabState state) => SourcePageReady(
    tabs: [
      for (var t = 0; t < tabs.length; t++)
        if (t == i) tabs[t].withState(state) else tabs[t],
    ],
    selected: selected,
    singlePage: singlePage,
  );

  SourcePageReady withSelected(int i) =>
      SourcePageReady(tabs: tabs, selected: i, singlePage: singlePage);
}
