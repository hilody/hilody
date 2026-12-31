/// Whether the composer is one line (hint + Send / Stop): the phone shell, at
/// rest and [blank] (the skill alone counts as nothing). Anything written keeps
/// it whole, as does a sheet or picker it opened. The notice card is outside
/// the box and keeps nothing open.
bool composerFolded({
  required bool mobile,
  required bool focused,
  required bool blank,
  required bool panelOpen,
}) => mobile && !focused && blank && !panelOpen;
