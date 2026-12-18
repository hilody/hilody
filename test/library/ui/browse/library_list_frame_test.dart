import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/ui/browse/library_list_frame.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../../../support/memory_settings_store.dart';

class _FrameHost extends StatefulWidget {
  const _FrameHost({
    super.key,
    required this.initialScope,
    required this.onInput,
  });

  final Object? initialScope;
  final ValueChanged<LibraryListInput> onInput;

  @override
  State<_FrameHost> createState() => _FrameHostState();
}

class _FrameHostState extends State<_FrameHost> {
  late Object? _scope = widget.initialScope;
  bool _keepFilter = false;
  int _rebuilds = 0;

  void update({Object? scope, bool keepFilter = false}) => setState(() {
    _scope = scope;
    _keepFilter = keepFilter;
  });

  void rebuild() => setState(() => _rebuilds++);

  @override
  Widget build(BuildContext context) {
    return LibraryListFrame(
      list: BrowseList.folders,
      filterHint: 'Filter',
      filterScope: _scope,
      keepFilter: _keepFilter,
      builder: (context, input) {
        widget.onInput(input);
        return (
          leading: Text('build $_rebuilds'),
          body: const SizedBox.shrink(),
        );
      },
    );
  }
}

Future<GlobalKey<_FrameHostState>> _pumpHost(
  WidgetTester tester, {
  required Object? initialScope,
  required ValueChanged<LibraryListInput> onInput,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  final key = GlobalKey<_FrameHostState>();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      ],
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        locale: const Locale('en'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: _FrameHost(
            key: key,
            initialScope: initialScope,
            onInput: onInput,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return key;
}

Future<void> _openAndType(WidgetTester tester, String text) async {
  await tester.tap(byIconButton('Filter'));
  await tester.pump();
  await tester.enterText(find.byType(TextField), text);
  await tester.pump(const Duration(milliseconds: 300));
}

String _fieldText(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).controller!.text;

void main() {
  testWidgets('scope change clears the text, field stays open', (tester) async {
    late LibraryListInput latest;
    final host = await _pumpHost(
      tester,
      initialScope: 'A',
      onInput: (input) => latest = input,
    );
    await _openAndType(tester, 'abc');
    expect(_fieldText(tester), 'abc');
    expect(latest.filter, 'abc');

    host.currentState!.update(scope: 'B');
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(_fieldText(tester), '');
    expect(latest.filter, '');
    expect(latest.filterOpen, isTrue);
  });

  testWidgets('keepFilter keeps the text', (tester) async {
    late LibraryListInput latest;
    final host = await _pumpHost(
      tester,
      initialScope: 'A',
      onInput: (input) => latest = input,
    );
    await _openAndType(tester, 'abc');
    expect(latest.filter, 'abc');

    host.currentState!.update(scope: 'B', keepFilter: true);
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(_fieldText(tester), 'abc');
    expect(latest.filter, 'abc');
    expect(latest.filterOpen, isTrue);
  });

  testWidgets('no scope: rebuild keeps the text', (tester) async {
    late LibraryListInput latest;
    final host = await _pumpHost(
      tester,
      initialScope: null,
      onInput: (input) => latest = input,
    );
    await _openAndType(tester, 'abc');
    expect(latest.filter, 'abc');

    host.currentState!.rebuild();
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(_fieldText(tester), 'abc');
    expect(latest.filter, 'abc');
  });
}
