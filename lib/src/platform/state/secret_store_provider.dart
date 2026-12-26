import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/keyring_secret_store.dart';
import '../domain/secret_store.dart';

final secretStoreProvider = Provider<SecretStore>(
  (ref) => const KeyringSecretStore(),
);
