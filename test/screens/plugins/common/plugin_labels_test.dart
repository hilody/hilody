import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/screens/plugins/common/plugin_icon.dart';
import 'package:hilody/src/screens/plugins/common/plugin_labels.dart';
import 'package:hilody_ui/hilody_ui.dart';

void main() {
  test('a package size rounds to the nearest KB, at least 1', () {
    expect(formatPackageSize(18 * 1024 + 100), '18 KB');
    expect(formatPackageSize(18 * 1024 + 600), '19 KB');
    expect(formatPackageSize(1), '1 KB');
  });

  test('ai-chat row has the Trò chuyện AI chip', () async {
    final vi = await AppLocalizations.delegate.load(const Locale('vi'));
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    expect(kindLabel(vi, PluginKind.aiChat), 'Trò chuyện AI');
    expect(kindLabel(en, PluginKind.aiChat), 'AI chat');
  });

  test('kind noun phrase keeps the AI acronym', () async {
    final vi = await AppLocalizations.delegate.load(const Locale('vi'));
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    expect(kindPluginLabel(vi, PluginKind.aiChat), 'Plugin AI');
    expect(kindPluginLabel(en, PluginKind.aiChat), 'AI plugin');
    expect(kindPluginLabel(vi, PluginKind.lyrics), 'Plugin lời bài');
    expect(kindPluginLabel(vi, null), isNull);
  });

  test('a metadata plugin is named Metadata', () async {
    final vi = await AppLocalizations.delegate.load(const Locale('vi'));
    expect(kindLabel(vi, PluginKind.metadata), 'Metadata');
    expect(PluginIcon.glyphOf(PluginKind.metadata), KIcons.artists);
    expect(kindPluginLabel(vi, PluginKind.metadata), 'Plugin metadata');
    expect(
      kindGroupHelp(vi, StoreKindGroup.metadata),
      'Tìm thông tin bài hát để điền vào tag.',
    );
  });

  test('every kind has a chip label and help', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    for (final kind in PluginKind.values) {
      expect(kindLabel(en, kind), isNotNull, reason: kind.wire);
    }
    for (final g in StoreKindGroup.values) {
      expect(kindGroupHelp(en, g), isNotEmpty);
    }
  });

  test('StoreKindGroup lists the 5 groups covering every PluginKind', () async {
    final vi = await AppLocalizations.delegate.load(const Locale('vi'));
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    expect(StoreKindGroup.values, const [
      StoreKindGroup.lyrics,
      StoreKindGroup.translate,
      StoreKindGroup.streaming,
      StoreKindGroup.metadata,
      StoreKindGroup.aiChat,
    ]);
    final covered = {for (final g in StoreKindGroup.values) ...g.kinds};
    expect(covered, PluginKind.values.toSet());
    expect(vi.pluginsFilterKindAll, 'Tất cả');
    expect(en.pluginsFilterKindAll, 'All');
  });
}
