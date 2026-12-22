import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/browse/custom_cover_index_providers.dart';
import 'package:hilody/src/library/state/custom_cover_providers.dart';
import 'package:hilody/src/library/ui/browse/item_covers.dart';
import 'package:hilody/src/media/domain/cover_files.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

const _key = 'ab/0123456789abcdef0123456789abcdef';

/// The files the covers of [child] read first.
Future<List<String>> _read(WidgetTester tester, Widget child) async {
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        customCoverIndexProvider.overrideWith(
          (ref, kind) => Stream.value({'item'}),
        ),
        customCoverFileProvider.overrideWith(
          (ref, i) => Stream.value(
            File('/nowhere/${coverRelativePath(_key, CoverSize.full)}'),
          ),
        ),
      ],
      child: MaterialApp(home: Center(child: child)),
    ),
  );
  await tester.pump();
  await tester.pump();
  final paths = [
    for (final cover in tester.widgetList<KCover>(find.byType(KCover)))
      if (cover.image case final FileImage file) file.file.path,
  ];
  await tester.pumpWidget(const SizedBox());
  return paths;
}

void main() {
  testWidgets(
    'a small album or artist tile reads the thumb, a header the full',
    (tester) async {
      Widget album(double side) =>
          AlbumCover(itemKey: 'item', coverKey: null, dimension: side);
      Widget artist(double side) => ArtistCover(
        itemKey: 'item',
        name: 'n',
        coverKey: null,
        dimension: side,
      );
      for (final cover in [album, artist]) {
        expect(await _read(tester, cover(48)), [contains('/thumb/')]);
        expect(await _read(tester, cover(400)), [contains('/full/')]);
      }
    },
  );
}
