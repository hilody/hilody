import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

/// "Fill the search box" arrow (up-left) of the recent-search and suggestion
/// rows. A local glyph until the design-system icon list carries it; the call
/// sites name the intent, so swapping the constant changes one line.
const IconData onlineFillQueryIcon = Icons.north_west;

/// Glyphs of the failure and empty states. The timer and the error circle
/// are the design system's (`KIcons.sleepTimer`, `KIcons.offline`, the
/// mockup's Fluent `timer` and `error_circle`). No `KIcons` entry exists yet
/// for the two below, so they stay Material until the icon list carries them.
const IconData onlineOfflineIcon = Icons.wifi_off;
const IconData onlineServerDownIcon = Icons.cloud_off;
const IconData onlineRateLimitedIcon = KIcons.sleepTimer;
const IconData onlineErrorIcon = KIcons.offline;
