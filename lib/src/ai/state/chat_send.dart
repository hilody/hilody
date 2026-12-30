import '../domain/send_result.dart';

export '../domain/send_result.dart';

/// Says which skill a refusal of [failure] is about, so that the note left by
/// it can go when the skill does.
SendResult withSkillOwner(SendResult failure, SkillOwner? owner) {
  if (owner == null) return failure;
  switch (failure) {
    case SendMissingData(:final issues)
        when issues.first is VariableIssue &&
            (issues.first as VariableIssue).skillName != null:
      return SendMissingData(issues, skill: owner);
    case SendOversize(:final variables, :final skillName?):
      return SendOversize(variables, skillName: skillName, skill: owner);
    default:
      return failure;
  }
}
