import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:hilody/hilody.dart';

/// An extension that draws the three places of the local copies.
class FakeLocalCopiesExtension implements HilodyExtension {
  FakeLocalCopiesExtension(this.ui);

  final LocalCopiesUi ui;

  @override
  String get id => 'fake-local-copies';

  @override
  void register(ExtensionRegistry registry) => registry.setLocalCopiesUi(ui);
}

LocalCopiesUi fakeLocalCopiesUi(
  ValueListenable<bool>? available, {
  WidgetBuilder? page,
}) => LocalCopiesUi(
  available: available,
  libraryPage: page ?? (_) => const Text('offline page'),
  homeShelf: (_) => const Text('offline shelf'),
  settingsBlock: (_) => const Text('offline block'),
);

/// An `available` whose reading throws.
class BrokenAvailable extends ValueNotifier<bool> {
  BrokenAvailable() : super(true);

  @override
  bool get value => throw StateError('broken');
}
