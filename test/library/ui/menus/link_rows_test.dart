import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/folders/folder_locations.dart';
import 'package:hilody/src/library/ui/menus/go_to_menu.dart';
import 'package:hilody/src/library/ui/menus/link_rows.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';

import 'menu_fixtures.dart';

void main() {
  group('folderDestination', () {
    test('builds folder destination with reveal trailing when supported', () {
      final dest = folderDestination(env(), folderRef('Jazz/Blue'));
      expect(dest.kind, GoDestKind.folder);
      expect(dest.name, 'Jazz › Blue');
      expect(
        dest.action,
        MenuAction.go(
          const FolderLocation(sourceUid: sourceUid, key: 'Jazz/Blue').path,
        ),
      );
      expect(dest.trailing!.tooltip, 'Show in file manager');
      expect(
        dest.trailing!.action,
        const MenuAction.reveal('/home/u/Music/Jazz/Blue'),
      );
    });

    test('omits reveal trailing when file manager cannot reveal', () {
      final dest = folderDestination(env(canReveal: false), folderRef('Blue'));
      expect(dest.trailing, isNull);
      expect(dest.action, isA<GoAction>());
    });
  });

  group('revealRow', () {
    test('works where the file manager can show a path', () {
      final row = revealRow(env(), '/a/b');
      expect(row.active, isTrue);
      expect(row.action, const MenuAction.reveal('/a/b'));
    });

    test('is dimmed with "coming soon" where it cannot', () {
      final row = revealRow(env(canReveal: false), '/a/b');
      expect(row.soon, isTrue);
      expect(row.active, isFalse);
    });

    test('is inert without a path', () {
      final row = revealRow(env(), null);
      expect(row.enabled, isFalse);
      expect(row.action, isNull);
    });
  });
}
