import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../media/domain/cloud_account_states.dart';
import '../../media/domain/track_id.dart';
import '../../media/domain/track_info.dart';

typedef CloudAccountOpener = void Function(
  BuildContext context,
  String kind,
  String uid,
);
typedef CloudReAdd = void Function(BuildContext context, String uid);
typedef CloudGoneRetry = void Function(TrackId id, String uid);
final openCloudAccountProvider = Provider<CloudAccountOpener?>((_) => null);
final openCloudAccountReAddProvider = Provider<CloudReAdd?>((_) => null);
final cloudGoneRetryProvider = Provider<CloudGoneRetry?>((_) => null);
typedef CloudAccountResolver = CloudAccountState? Function(
  WidgetRef,
  TrackInfo,
);
final cloudAccountResolverProvider = Provider<CloudAccountResolver?>(
  (_) => null,
);
