import 'dart:io';

import 'package:hilody_architecture/src/architecture_core.dart';
import 'package:hilody_architecture/src/cli.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const _yaml = '''
package: app
special: [rust]
modules:
  foundation: []
  media: [foundation]
  playback: [media]
  library: [playback]
  screens: [library]
  shell: [screens]
''';

void main() {
  group('ArchitectureConfig', () {
    test('allows the transitive closure', () {
      final cfg = ArchitectureConfig.parse(_yaml);
      expect(cfg.package, 'app');
      expect(cfg.allowed['library'], containsAll(['playback', 'media', 'foundation']));
      expect(cfg.allowed['media'], isNot(contains('library')));
    });

    test('package defaults to hilody', () {
      expect(ArchitectureConfig.parse('modules:\n  a: []\n').package, 'hilody');
    });

    test('detects a cycle', () {
      final cfg = ArchitectureConfig.parse('modules:\n  a: [b]\n  b: [a]\n');
      expect(cfg.findCycle(), isNotNull);
      expect(ArchitectureConfig.parse(_yaml).findCycle(), isNull);
    });
  });

  group('ignore and layout helpers', () {
    test('architecture ignore comments are recognised', () {
      expect(isArchitectureIgnore('// ignore: module_dependency'), isTrue);
      expect(isArchitectureIgnore('// ignore_for_file: hilody_architecture'), isTrue);
      expect(isArchitectureIgnore('// ignore: unused_import, screens_no_data'), isTrue);
      expect(isArchitectureIgnore('// ignore: unused_import'), isFalse);
      expect(isArchitectureIgnore('// module_dependency is a rule'), isFalse);
    });

    test('layout API allowed only in hilody_ui and shell', () {
      expect(layoutApiAllowed('/r/packages/hilody_ui/lib/a.dart'), isTrue);
      expect(layoutApiAllowed('/r/lib/src/shell/a.dart'), isTrue);
      expect(layoutApiAllowed('/r/lib/src/library/ui/a.dart'), isFalse);
    });
  });

  group('CLI on a fixture app', () {
    late Directory root;

    setUp(() {
      root = Directory.systemTemp.createTempSync('arch_lint_');
      File(p.join(root.path, 'architecture.yaml')).writeAsStringSync(_yaml);
    });
    tearDown(() => root.deleteSync(recursive: true));

    void write(String rel, String content) {
      final f = File(p.join(root.path, rel))..createSync(recursive: true);
      f.writeAsStringSync(content);
    }

    (int, String) check() {
      final out = StringBuffer();
      final code = run([root.path], out: out, err: out);
      return (code, out.toString());
    }

    test('clean app exits 0', () {
      write('lib/src/media/m.dart', "import '../foundation/f.dart';\n");
      write('lib/src/foundation/f.dart', '');
      write('lib/src/library/ui/u.dart', "import 'package:app/src/playback/p.dart';\n");
      write('lib/src/playback/p.dart', '');
      expect(check().$1, 0);
    });

    test('upward relative import is reported', () {
      write('lib/src/media/m.dart', "import '../library/l.dart';\n");
      write('lib/src/library/l.dart', '');
      final (code, out) = check();
      expect(code, 1);
      expect(out, contains('lib/src/media/m.dart:1:8'));
      expect(out, contains('[module_dependency]'));
    });

    test('package import, export, part and conditional import are checked', () {
      write('lib/src/media/a.dart', "import 'package:app/src/library/l.dart';\n");
      write('lib/src/media/b.dart', "export 'package:app/src/library/l.dart';\n");
      write('lib/src/media/c.dart', "part '../library/l.dart';\n");
      write('lib/src/media/d.dart',
          "import 'x.dart' if (dart.library.io) '../library/l.dart';\n");
      write('lib/src/media/x.dart', '');
      write('lib/src/library/l.dart', '');
      final (code, out) = check();
      expect(code, 1);
      for (final f in ['a', 'b', 'c', 'd']) {
        expect(out, contains('lib/src/media/$f.dart'));
      }
    });

    test('domain may not import Flutter', () {
      write('lib/src/media/domain/t.dart', "import 'package:flutter/material.dart';\n");
      expect(check().$2, contains('[domain_no_flutter]'));
    });

    test('screens may not import data or database', () {
      write('lib/src/screens/s.dart', "import '../library/data/repo.dart';\n");
      write('lib/src/library/data/repo.dart', '');
      expect(check().$2, contains('[screens_no_data]'));
    });

    test('state may not import ui', () {
      write('lib/src/library/ui/u.dart', '');
      write('lib/src/screens/home/ui/u.dart', '');
      write('lib/src/library/state/a.dart', "import '../ui/u.dart';\n");
      write('lib/src/library/state/b.dart', "export 'package:app/src/library/ui/u.dart';\n");
      write('lib/src/screens/home/state/c.dart', "import '../ui/u.dart';\n");
      write('lib/src/library/state/ok.dart', "import 'a.dart';\n");
      final (code, out) = check();
      expect(code, 1);
      expect(RegExp('state_no_ui').allMatches(out), hasLength(3));
      expect(out, isNot(contains('state/ok.dart')));
    });

    test('rust only from a data folder', () {
      write('lib/src/rust/api.dart', '');
      write('lib/src/library/ui/u.dart', "import '../../rust/api.dart';\n");
      write('lib/src/library/data/d.dart', "import '../../rust/api.dart';\n");
      final (_, out) = check();
      expect(out, contains('lib/src/library/ui/u.dart'));
      expect(out, isNot(contains('lib/src/library/data/d.dart')));
      expect(out, contains('[rust_only_from_data]'));
    });

    test('layout APIs outside shell are reported, inside shell are not', () {
      const body = 'void f(ctx) { MediaQuery.sizeOf(ctx); LayoutBuilder(builder: null); }\n';
      write('lib/src/library/ui/u.dart', body);
      write('lib/src/shell/s.dart', body);
      final (code, out) = check();
      expect(code, 1);
      expect(RegExp(r'library/ui/u\.dart.*layout_api_outside_shell').allMatches(out), hasLength(2));
      expect(out, isNot(contains('shell/s.dart')));
    });

    group('hilody_source_api doors', () {
      const api = 'package:hilody_source_api';
      List<String> reported(Map<String, String> files) {
        for (final e in files.entries) {
          write('lib/src/${e.key}', '${e.value};\n');
        }
        final out = check().$2;
        return [
          for (final f in files.keys)
            if (out.contains(RegExp('lib/src/$f:.*source_api_door'))) f,
        ];
      }

      test('net.dart is closed outside library data and state', () {
        final files = {
          'storage/data/a.dart': "import '$api/net.dart'",
          'online/ui/a.dart': "import '$api/net.dart'",
          'plugins/data/a.dart': "import '$api/net.dart'",
          'library/domain/a.dart': "import '$api/net.dart'",
          'media/a.dart': "export '$api/net.dart'",
        };
        expect(reported(files), files.keys.toList());
      });

      test('net.dart is open to library data and state', () {
        expect(
          reported({
            'library/data/a.dart': "import '$api/net.dart'",
            'library/state/a.dart': "export '$api/net.dart'",
          }),
          isEmpty,
        );
      });

      const limited = 'platform/data/limited_http_body.dart';

      test('the body limit file may re-export its two helpers', () {
        expect(
          reported({limited: "export '$api/net.dart' show discardBody, limitedHttpBody"}),
          isEmpty,
        );
      });

      test('the body limit file may not re-export all of net.dart', () {
        expect(reported({limited: "export '$api/net.dart'"}), [limited]);
      });

      test('the body limit file may not show one more name', () {
        expect(
          reported({limited: "export '$api/net.dart' show limitedHttpBody, SourceHttpClient"}),
          [limited],
        );
      });

      test('testing.dart and src/ are closed everywhere', () {
        final files = {
          'storage/data/t.dart': "import '$api/testing.dart'",
          'storage/data/s.dart': "import '$api/src/result.dart'",
        };
        expect(reported(files), files.keys.toList());
      });

      test('testing.dart and src/ are closed to the composition root', () {
        write('lib/a.dart', "import '$api/testing.dart';\n");
        write('lib/b.dart', "export '$api/src/result.dart';\n");
        write('lib/c.dart', "import '$api/net.dart';\n");
        final out = check().$2;
        expect(out, contains(RegExp(r'lib/a\.dart:.*source_api_door')));
        expect(out, contains(RegExp(r'lib/b\.dart:.*source_api_door')));
        expect(out, isNot(contains('lib/c.dart')));
      });

      test('the pure door is open to domain files', () {
        expect(
          reported({'library/domain/a.dart': "import '$api/hilody_source_api.dart'"}),
          isEmpty,
        );
      });

      test('hilody_source_api importing the app is reported', () {
        write('packages/hilody_source_api/lib/x.dart', "import 'package:app/hilody.dart';\n");
        final out = check().$2;
        expect(out, contains('packages/hilody_source_api/lib/x.dart'));
        expect(out, contains('hilody_source_api may not import the app'));
      });

      test('a source package importing the app is reported', () {
        const names = ['hilody_subsonic', 'hilody_webdav'];
        for (final name in names) {
          write('packages/$name/lib/x.dart', "import 'package:app/hilody.dart';\n");
        }
        final out = check().$2;
        for (final name in names) {
          expect(out, contains('packages/$name/lib/x.dart'));
          expect(out, contains('$name may not import the app'));
        }
      });
    });

    group('source package doors', () {
      const registration = 'lib/src/online/online_extension.dart';
      const others = ['lib/src/library/data/a.dart', 'lib/a.dart'];
      List<String> reported(String uri, List<String> files) {
        for (final f in files) {
          write(f, "import '$uri';\n");
        }
        final out = check().$2;
        return [
          for (final f in files)
            if (out.contains(RegExp('$f:.*source_api_door'))) f,
        ];
      }

      for (final name in ['hilody_subsonic', 'hilody_webdav']) {
        test('the main door of $name is open to the registration only', () {
          final uri = 'package:$name/$name.dart';
          expect(reported(uri, [registration, ...others]), others);
        });

        test('testing.dart and src/ of $name are closed', () {
          for (final door in ['testing.dart', 'src/x.dart']) {
            final files = [registration, ...others];
            expect(reported('package:$name/$door', files), files);
          }
        });
      }
    });

    test('ignore comments for architecture rules fail the gate', () {
      write('lib/src/media/m.dart', '// ignore: module_dependency\nvoid f() {}\n');
      final (code, out) = check();
      expect(code, 1);
      expect(out, contains('[architecture_ignore]'));
    });

    test('unrelated ignore comments are fine', () {
      write('lib/src/media/m.dart', '// ignore: unused_element\nvoid f() {}\n');
      expect(check().$1, 0);
    });

    test('cyclic architecture.yaml exits 2', () {
      File(p.join(root.path, 'architecture.yaml'))
          .writeAsStringSync('modules:\n  a: [b]\n  b: [a]\n');
      write('lib/src/a/a.dart', '');
      expect(check().$1, 2);
    });

    test('missing architecture.yaml exits 2', () {
      File(p.join(root.path, 'architecture.yaml')).deleteSync();
      expect(check().$1, 2);
    });
  });
}
