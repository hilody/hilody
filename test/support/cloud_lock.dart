import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';

/// Every cloud kind is Pro locked while [locked] is true.
Override cloudLockOverride(ValueNotifier<bool> locked) =>
    cloudSourceBlockProvider.overrideWith((ref, kind) {
      locked.addListener(ref.invalidateSelf);
      ref.onDispose(() => locked.removeListener(ref.invalidateSelf));
      return locked.value ? CloudSourceBlock.locked : null;
    });
