import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/link_opener_channel.dart';
import 'package:hilody/src/platform/data/link_opener_linux.dart';
import 'package:hilody/src/platform/data/link_opener_unsupported.dart';
import 'package:hilody/src/platform/state/link_opener_provider.dart';

void main() {
  test('linux uses the process opener', () {
    expect(linkOpenerFor('linux'), isA<LinuxLinkOpener>());
  });

  test('android and ios use the channel opener', () {
    expect(linkOpenerFor('android'), isA<ChannelLinkOpener>());
    expect(linkOpenerFor('ios'), isA<ChannelLinkOpener>());
  });

  test('other systems open nothing', () {
    for (final os in ['macos', 'windows', 'fuchsia']) {
      expect(linkOpenerFor(os), isA<UnsupportedLinkOpener>(), reason: os);
    }
  });

  test('the external opener follows the same systems', () async {
    expect(externalLinkOpenerFor('linux'), isA<LinuxLinkOpener>());
    expect(externalLinkOpenerFor('android'), isA<ChannelLinkOpener>());
    expect(externalLinkOpenerFor('ios'), isA<ChannelLinkOpener>());
    final other = externalLinkOpenerFor('windows');
    expect(await other.openExternal(Uri.parse('https://a.example')), isFalse);
  });

  test('the provider follows the running system', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(linkOpenerProvider), isA<LinuxLinkOpener>());
    expect(container.read(externalLinkOpenerProvider), isA<LinuxLinkOpener>());
  }, skip: !Platform.isLinux);
}
