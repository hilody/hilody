import 'package:material_ui/material_ui.dart';

/// True from 200 % text scale (tested at 1.99 to absorb rounding). The one
/// rule widgets use to switch to their large-text layout.
bool isLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(14) / 14 >= 1.99;

/// Text scale from which pages start to make room for big text: one-column
/// hubs, wider cards with two title lines, wrapping count rows. Page titles
/// stop growing here.
const double kBigTextScale = 1.5;

/// True from [kBigTextScale] (with a little slack for rounding).
bool isBigText(TextScaler scaler) => scaler.scale(14) / 14 >= 1.49;

/// Text scale of a page's header title: it stops growing at [kBigTextScale].
TextScaler pageTitleScaler(BuildContext context) =>
    MediaQuery.textScalerOf(context).clamp(maxScaleFactor: kBigTextScale);
