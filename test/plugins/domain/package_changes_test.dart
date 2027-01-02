import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/facts/package_changes.dart';
import 'package:hilody/src/plugins/domain/facts/package_facts.dart';

void main() {
  test('changes list the files, new addresses and new API only', () {
    const installed = (
      manifestText: '{"v":1}',
      scripts: {
        'a.js': "fetch('https://a.com')",
        'gone.js': '1',
        'same.js': '2',
      },
    );
    const candidate = (
      manifestText: '{"v":2}',
      scripts: {
        'a.js': "fetch('https://a.com'); fetch('https://new.com')",
        'added.js': "localStorage.getItem('k')",
        'same.js': '2',
      },
    );
    PackageFacts read(PackageTexts t) =>
        packageFacts(manifestText: t.manifestText, scripts: t.scripts);
    PackageChanges compare(PackageTexts from, PackageTexts to) =>
        packageChanges(
          installed: from,
          installedFacts: read(from),
          candidate: to,
          candidateFacts: read(to),
        );

    final changes = compare(installed, candidate);
    expect(changes.files, {
      'plugin.json': FileChange.changed,
      'src/a.js': FileChange.changed,
      'src/added.js': FileChange.added,
      'src/gone.js': FileChange.removed,
    });
    expect(changes.newHosts, ['new.com']);
    expect(changes.newApis, [PluginApi.localStorage]);

    final same = compare(installed, installed);
    expect(same.files, isEmpty);
    expect(same.newHosts, isEmpty);
    expect(same.newApis, isEmpty);
  });
}
