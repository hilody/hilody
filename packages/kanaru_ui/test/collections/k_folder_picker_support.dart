import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/collections/k_folder_picker_rows.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

const folderTexts = KFolderPickerTexts(
  title: 'Pick a folder',
  caption: 'One folder at a time.',
  dismiss: 'Cancel',
  loading: 'Loading folders…',
  failed: 'Could not load folders',
  failedDetail: 'The device did not answer.',
  retry: 'Try again',
  empty: 'No sub-folders.',
  upHint: 'Go to parent folder',
);

KFolderEntry folder(
  String id,
  String name, {
  String? detail,
  String? blocked,
}) => KFolderEntry(id: id, name: name, detail: detail, blocked: blocked);

/// all > music > pop > weeknd, plus a blocked entry at the top.
final tree = <String, KFolderLevel>{
  'all': KFolderLevel(
    id: 'all',
    title: 'All folders',
    entries: [
      folder('music', 'Music', detail: '4 songs · 2 folders'),
      folder('hires', 'Hi-Res'),
      folder('ring', 'Ringtones', blocked: 'Excluded'),
    ],
  ),
  'music': KFolderLevel(
    id: 'music',
    title: 'Music',
    parentId: 'all',
    parentPath: 'All folders',
    trail: const [KFolderCrumb(id: 'all', label: 'All folders')],
    fullPath: '/storage/Music',
    entries: [
      folder('pop', 'Pop', detail: '2 songs'),
      folder('rock', 'Rock'),
    ],
  ),
  'pop': KFolderLevel(
    id: 'pop',
    title: 'Pop',
    parentId: 'music',
    parentPath: 'All folders › Music',
    trail: const [
      KFolderCrumb(id: 'all', label: 'All folders'),
      KFolderCrumb(id: 'music', label: 'Music'),
    ],
    entries: [folder('weeknd', 'The Weeknd')],
  ),
  'weeknd': const KFolderLevel(
    id: 'weeknd',
    title: 'The Weeknd',
    parentId: 'pop',
    parentPath: 'Music › Pop',
  ),
};

KFolderLevel _level(String? id) => tree[id ?? 'all'] ?? tree['all']!;

/// Answers at once.
class SyncSource implements KFolderPickerSource {
  @override
  KFolderLevel level(String? id, {required bool Function() cancelled}) =>
      _level(id);
}

/// Answers when the test completes the request; records `cancelled`.
class AsyncSource implements KFolderPickerSource {
  final requests = <(String?, Completer<KFolderLevel>, bool Function())>[];

  @override
  Future<KFolderLevel> level(String? id, {required bool Function() cancelled}) {
    final c = Completer<KFolderLevel>();
    requests.add((id, c, cancelled));
    return c.future;
  }

  void answer(int i) => requests[i].$2.complete(_level(requests[i].$1));
}

class FnSource implements KFolderPickerSource {
  FnSource(this._fn);
  final FutureOr<KFolderLevel> Function(String? id) _fn;

  @override
  FutureOr<KFolderLevel> level(
    String? id, {
    required bool Function() cancelled,
  }) => _fn(id);
}

class PickerProbe {
  final chosen = <KFolderLevel>[];
  int dismissed = 0;
}

/// Pumps a body in a plain page and returns what it reported.
Future<PickerProbe> pumpBody(
  WidgetTester tester,
  KFolderPickerSource source, {
  Size size = const Size(400, 800),
  double textScale = 1,
  String? openAt,
  Widget? notice,
  Listenable? reload,
  bool reduceMotion = false,
}) async {
  useWindow(tester, size);
  final probe = PickerProbe();
  await tester.pumpWidget(
    host(
      KFolderPickerBody(
        source: source,
        texts: folderTexts,
        primaryLabel: (l) => 'Use ${kFolderPickerLabelName(l.title)}',
        primaryEnabled: (l) => l.id != 'all',
        onChosen: probe.chosen.add,
        onDismiss: () => probe.dismissed++,
        openAt: openAt,
        notice: notice,
        reload: reload,
      ),
      textScale: textScale,
      reduceMotion: reduceMotion,
    ),
  );
  await tester.pump();
  return probe;
}

/// Opens [showKFolderPicker] from a button; returns the result future holder.
Future<Future<String?>> openSheet(
  WidgetTester tester,
  KFolderPickerSource source, {
  Size size = const Size(400, 800),
  Future<bool> Function(BuildContext, KFolderLevel)? onChosen,
}) async {
  useWindow(tester, size);
  late BuildContext ctx;
  await tester.pumpWidget(
    host(
      Builder(
        builder: (c) {
          ctx = c;
          return const SizedBox();
        },
      ),
    ),
  );
  final result = showKFolderPicker(
    ctx,
    source: source,
    texts: folderTexts,
    primaryLabel: (l) => 'Use ${l.title}',
    primaryEnabled: (l) => l.id != 'all',
    onChosen: onChosen,
  );
  await tester.pumpAndSettle();
  return result;
}

Finder get headerFinder => find.byType(KFolderHeader);
Finder get rowFinder => find.byType(KFolderPickerRow);
Finder tapRow(String name) => find.text(name);
