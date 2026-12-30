import 'variable_catalog.dart';

/// Queue entries the short version keeps around the loaded one.
const int queueShortEntries = 50;

/// The [VariableMissing] reason when the player holds no song.
const nothingPlaying = 'nothing is playing';

/// The [VariableMissing] reason when the assistant cannot read the song the
/// player holds: hidden, removed, or online where only the library is read.
const playingSongUnavailable = 'the playing song is not available';

/// Why a text with variables was not sent.
sealed class FillIssue {
  const FillIssue();
}

/// The variable has no value now ([reason] is a short English phrase).
class FillMissing extends FillIssue {
  const FillMissing(this.variable, this.reason);

  final AiVariable variable;
  final String reason;
}

/// The variable's privacy group is off and the user did not allow bypass.
class FillGroupOff extends FillIssue {
  const FillGroupOff(this.variable);

  final AiVariable variable;
}

/// `{{input}}` is still in the text: the user has to type it first.
class FillLeftoverInput extends FillIssue {
  const FillLeftoverInput();
}
