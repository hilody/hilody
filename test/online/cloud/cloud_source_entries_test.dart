import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart'
    show AccountPrefill;
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/online/ui/cloud/accounts/account_form_page.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final entries =
      (ExtensionRegistry()..install(const [OnlineExtension()])).cloudSources;

  test('registers Subsonic, then WebDAV', () {
    expect(entries.map((e) => e.source.kind), ['subsonic', 'webdav']);
  });

  for (final locale in ['vi', 'en']) {
    testWidgets('entries match the cloud kinds ($locale)', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      for (final entry in entries) {
        final kind = CloudKind.values.byName(entry.source.kind);
        expect(entry.shortName(context), kind.shortTitle);
        expect(entry.icon, kind.icon);
        expect(entry.source.traits.browseView, kind.primaryBrowseView);

        const prefill = AccountPrefill('kind', 'http://a.example', 'u');
        final add = entry.accountPage(
          context,
          prefill: prefill,
          setupPath: '/setup',
        ) as CloudAccountFormPage;
        expect(
          (add.kind, add.uid, add.prefill, add.setupPath),
          (kind, null, prefill, '/setup'),
        );
        final edit =
            entry.accountPage(context, uid: 'id') as CloudAccountFormPage;
        expect((edit.kind, edit.uid, edit.prefill), (kind, 'id', null));
      }
    });
  }
}
