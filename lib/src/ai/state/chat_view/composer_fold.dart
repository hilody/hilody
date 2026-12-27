/// Whether the composer is one line (hint + Send / Stop): the phone shell, at
/// rest and with nothing in it. Anything written, attached or to act on keeps
/// it whole, as does a sheet or picker it opened. The notice card is outside
/// the box and keeps nothing open.
bool composerFolded({
  required bool mobile,
  required bool focused,
  required String text,
  required bool hasChips,
  required bool hasSkill,
  required bool panelOpen,
}) =>
    mobile &&
    !focused &&
    text.trim().isEmpty &&
    !hasChips &&
    !hasSkill &&
    !panelOpen;
