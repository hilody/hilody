import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/cloud/song_folder.dart';

void main() {
  test('the parts between folder and file are left out only when asked', () {
    expect(songFolderOf('chat/7/a.mp3', directly: true), (
      folder: 'chat',
      path: 'chat/a.mp3',
    ));
    expect(songFolderOf('chat/7/a.mp3', directly: false), (
      folder: 'chat/7',
      path: 'chat/7/a.mp3',
    ));
    expect(songFolderOf('a.mp3', directly: true), (folder: '', path: 'a.mp3'));
    expect(songPathText('chat/7/a.mp3', 'AC/DC'), 'AC/DC/a.mp3');
    expect(songPathText('chat/7/a.mp3', null), 'a.mp3');
  });
}
