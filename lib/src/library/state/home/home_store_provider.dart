import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/state/database_providers.dart';
import '../../data/home/home_repository.dart';
import '../../domain/home/home_store.dart';

/// The Home reads over the app database; tests override it with a fake.
final homeStoreProvider = Provider<HomeStore>(
  (ref) => HomeRepository(ref.watch(appDatabaseProvider)),
);

/// The wall clock the Home reads use (windows, the day check); tests
/// override it.
final homeClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
