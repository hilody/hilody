import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/platform/data/link_opener_channel.dart';
import 'package:kanaru/src/platform/data/link_opener_linux.dart';
import 'package:kanaru/src/platform/data/link_opener_unsupported.dart';
import 'package:kanaru/src/platform/state/link_opener_provider.dart';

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

  test('the provider follows the running system', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(linkOpenerProvider), isA<LinuxLinkOpener>());
  }, skip: !Platform.isLinux);
}
