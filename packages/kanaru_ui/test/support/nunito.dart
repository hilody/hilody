import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show FontLoader;

/// Loads the bundled Nunito faces (regular, medium, bold) under the family
/// name the theme uses. The test font has one width for every weight; Nunito
/// Bold is really wider, so a test can tell a bold measure from a regular one.
Future<void> loadBundledNunito() async {
  final loader = FontLoader('Nunito');
  for (final f in ['Regular', 'Medium', 'Bold']) {
    final bytes = File('../../assets/fonts/Nunito-$f.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}
