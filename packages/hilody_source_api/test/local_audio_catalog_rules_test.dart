import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

void main() {
  test('audio extensions match in any case', () {
    for (final ext in audioExtensions) {
      expect(isAudioPath('/m/a.$ext'), isTrue, reason: ext);
      expect(isAudioPath('/m/A.${ext.toUpperCase()}'), isTrue, reason: ext);
    }
    expect(isAudioPath('/m/a.txt'), isFalse);
    expect(isAudioPath('/m/a'), isFalse);
    expect(isAudioPath('/m.mp3/a'), isFalse);
    expect(isAudioPath('/m/a.mp3.bak'), isFalse);
  });

  test('every junk folder name is skipped', () {
    const junk = [
      'lost+found', '@eaDir', '@eadir', '.Trash', '.Trash-1000', '.Trashes', //
      r'$RECYCLE.BIN', r'$Recycle.Bin', '.snapshot', '.snapshots', '.zfs',
      '.stversions', '#recycle', '@Recycle', '@recycle', '#snapshot',
      '.@__thumb', '.AppleDouble', '__MACOSX', 'System Volume Information',
    ];
    for (final name in junk) {
      expect(isSkippedFolderName(name), isTrue, reason: name);
    }
  });

  test('any dot-folder is skipped, ordinary names are not', () {
    expect(isSkippedFolderName('.cache'), isTrue);
    expect(isSkippedFolderName('.hidden album'), isTrue);
    for (final name in ['Music', 'Live', 'A B', 'Trash', 'snapshot']) {
      expect(isSkippedFolderName(name), isFalse, reason: name);
    }
  });
}
