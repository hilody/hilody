import 'package:flutter/widgets.dart' show IconData;
import 'package:kanaru_ui/kanaru_ui.dart';

/// Names of the glyphs the online search states use, all from the design
/// system; call sites name the intent, so a change is one line here.
const IconData onlineFillQueryIcon = KIcons.fillQuery;
const IconData onlineOfflineIcon = KIcons.offlineNetwork;
const IconData onlineServerDownIcon = KIcons.serverUnreachable;
const IconData onlineRateLimitedIcon = KIcons.rateLimited;
const IconData onlineErrorIcon = KIcons.offline;
