import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/catalog/catalog.dart';
import 'package:hilody/src/plugins/domain/install/update_diff.dart';
import 'package:hilody/src/plugins/domain/package/package_reader.dart';
import 'package:hilody/src/plugins/domain/package/plugin_package.dart';

import '../fixtures/zip_builders.dart';
import 'plugin_test_support.dart';

UpdateDiff _diff({
  int installedVersion = 3,
  PluginKind installedKind = PluginKind.lyrics,
  int version = 4,
  PluginKind? kind = PluginKind.lyrics,
}) => diffUpdate(
  installedVersion: installedVersion,
  installedKind: installedKind,
  candidate: UpdateCandidate(version: version, kind: kind),
);

PluginPackage _package(Map<String, Object?> manifest) =>
    switch (readPackage(validZip(manifest: manifest))) {
      Ok(:final value) => value,
      Err(:final error) => fail('refused: $error'),
    };

CatalogEntry _entry({
  PluginKind? kind = PluginKind.lyrics,
  int version = 3,
  List<String> hosts = const ['music.example.com'],
  String? sha256,
  int? size,
}) => CatalogEntry(
  slug: 'demo',
  kind: kind,
  name: 'Demo',
  version: version,
  apiVersion: 1,
  hosts: hosts,
  path: Uri.parse('https://r.example.com/demo.zip'),
  sha256: sha256,
  size: size,
);

void main() {
  group('diffUpdate', () {
    test('a newer version of the same kind', () {
      final d = _diff();
      expect(d.versionOrder, VersionOrder.newer);
      expect(d.kindChange, KindChange.none);
    });

    test('same and older versions', () {
      expect(_diff(version: 3).versionOrder, VersionOrder.same);
      expect(_diff(version: 2).versionOrder, VersionOrder.older);
    });

    test('kind change: same, translate family allowed, others refused', () {
      expect(
        _diff(
          installedKind: PluginKind.translate,
          kind: PluginKind.aiTranslate,
        ).kindChange,
        KindChange.allowed,
      );
      expect(
        _diff(
          installedKind: PluginKind.aiTranslate,
          kind: PluginKind.translate,
        ).kindChange,
        KindChange.allowed,
      );
      expect(
        _diff(
          installedKind: PluginKind.aiTranslate,
          kind: PluginKind.aiTranslate,
        ).kindChange,
        KindChange.none,
      );
      expect(_diff(kind: PluginKind.streaming).kindChange, KindChange.refused);
      expect(
        _diff(
          installedKind: PluginKind.aiTranslate,
          kind: PluginKind.aiChat,
        ).kindChange,
        KindChange.refused,
      );
      expect(
        _diff(
          installedKind: PluginKind.aiChat,
          kind: PluginKind.aiTranslate,
        ).kindChange,
        KindChange.refused,
      );
      expect(
        _diff(
          installedKind: PluginKind.aiChat,
          kind: PluginKind.aiChat,
        ).kindChange,
        KindChange.none,
      );
      expect(
        _diff(
          installedKind: PluginKind.translate,
          kind: PluginKind.lyrics,
        ).kindChange,
        KindChange.refused,
      );
      expect(_diff(kind: null).kindChange, KindChange.refused);
    });

    test('works from a catalog entry and from a package alike', () {
      final entry = UpdateCandidate.fromEntry(
        _entry(version: 5, hosts: ['new.example.com']),
      );
      final fromEntry = diffUpdate(
        installedVersion: 3,
        installedKind: PluginKind.lyrics,
        candidate: entry,
      );
      final package = _package(
        withMeta((m) {
          m['version'] = 5;
          m['hosts'] = ['new.example.com'];
        }),
      );
      final fromPackage = diffUpdate(
        installedVersion: 3,
        installedKind: PluginKind.lyrics,
        candidate: UpdateCandidate.fromPackage(package),
      );
      expect(fromPackage.versionOrder, fromEntry.versionOrder);
      expect(fromPackage.kindChange, fromEntry.kindChange);
    });
  });

  group('catalogMatches', () {
    // validManifest: lyrics, version 3, host music.example.com.
    test('an entry that agrees gives no difference', () {
      final package = _package(validManifest());
      expect(catalogMatches(_entry(), package), isEmpty);
    });

    test('kind and version differences; other hosts are no difference', () {
      final package = _package(validManifest());
      expect(catalogMatches(_entry(kind: PluginKind.translate), package), [
        CatalogMismatch.kind,
      ]);
      expect(catalogMatches(_entry(kind: null), package), [
        CatalogMismatch.kind,
      ]);
      expect(catalogMatches(_entry(version: 4), package), [
        CatalogMismatch.version,
      ]);
      expect(
        catalogMatches(_entry(hosts: ['other.example.com']), package),
        isEmpty,
      );
    });

    test('sha256 and size are compared only when the entry gives them', () {
      final zip = validZip();
      final package = switch (readPackage(zip)) {
        Ok(:final value) => value,
        Err(:final error) => fail('$error'),
      };
      expect(
        catalogMatches(
          _entry(sha256: package.sha256, size: zip.length),
          package,
        ),
        isEmpty,
      );
      expect(
        catalogMatches(_entry(sha256: 'a' * 64, size: zip.length + 1), package),
        [CatalogMismatch.sha256, CatalogMismatch.size],
      );
      expect(catalogMatches(_entry(), package), isEmpty);
    });

    test('several differences are all listed', () {
      final package = _package(validManifest());
      expect(
        catalogMatches(_entry(kind: PluginKind.streaming, version: 9), package),
        [CatalogMismatch.kind, CatalogMismatch.version],
      );
    });
  });
}
