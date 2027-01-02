import '../../../plugins/domain/facts/package_changes.dart';
import '../../../plugins/domain/facts/package_facts.dart';
import '../chat_core.dart';
import '../conversation/ai_message.dart';
import '../conversation/parts.dart';
import '../loop/loop_ports.dart';

/// The package a review is about. It has no place for the plugin's
/// configuration, cookies or keys.
class ReviewSubject {
  const ReviewSubject({
    required this.installId,
    required this.name,
    required this.version,
    required this.package,
    required this.facts,
    this.sha256,
    this.installed,
    this.changes,
  });

  final String installId;
  final String name;
  final int version;

  /// Hash of the package zip; null for a plugin whose row stored none.
  final String? sha256;
  final PackageTexts package;
  final PackageFacts facts;

  /// The installed package and what [package] changes in it: on an update
  /// only, and null when the installed one cannot be read.
  final PackageTexts? installed;
  final PackageChanges? changes;
}

/// Reviews a plugin with an AI. A build without one offers no review.
///
/// Like `ChatCore`, engines extend this class and [PluginReviewSession]: a
/// member added later has to come with a default body.
abstract class PluginReviewCore {
  const PluginReviewCore();

  /// A review of [subject] in the empty conversation [conversationId] of
  /// [store]. [env] offers no tools: the engine brings its own. [language] is
  /// the app's, for the answers.
  PluginReviewSession start({
    required ReviewSubject subject,
    required String language,
    required int conversationId,
    required LoopStore store,
    required ModelRoundRunner runner,
    required LoopEnvironment env,
    void Function(Object error, StackTrace stack)? onInternalError,
  });
}

/// One review. It remembers what the AI was given so far.
abstract class PluginReviewSession {
  ChatDriver get driver;

  /// The first message, asking [question] (already translated).
  List<AiPart> opening(String question);

  /// The message that asks to read on; null when the AI was given the whole
  /// package.
  List<AiPart>? readOn(String question);

  /// [answer] as the app shows it.
  ReviewAnswer read(AiMessage answer);
}

/// What an answer is sorted under.
enum ReviewTopic { hosts, dataRead, dataSent, suspicious }

/// A place in a script that a point names.
class ReviewCitation {
  const ReviewCitation({
    required this.file,
    required this.line,
    required this.found,
  });

  final String file;
  final int line;

  /// Whether there is such a line to point at. It says nothing about whether
  /// the point is right.
  final bool found;
}

class ReviewPoint {
  const ReviewPoint(this.text, {this.citations = const []});

  /// The AI's own words: plain text, never markup or links.
  final String text;
  final List<ReviewCitation> citations;
}

class ReviewSection {
  const ReviewSection(this.topic, this.points);

  final ReviewTopic topic;
  final List<ReviewPoint> points;
}

/// What an answer may deny although the facts show it.
enum ReviewDenial { network, storage, config, session }

/// A reason not to rely on the answer.
sealed class ReviewWarning {
  const ReviewWarning();
}

final class UnfoundCitations extends ReviewWarning {
  const UnfoundCitations();
}

final class DeniedFact extends ReviewWarning {
  const DeniedFact(this.what);

  final ReviewDenial what;
}

/// Something to look at next to the answer.
sealed class ReviewNote {
  const ReviewNote();
}

/// Addresses the facts list and the answer does not mention.
final class UnmentionedHosts extends ReviewNote {
  const UnmentionedHosts(this.hosts);

  final List<String> hosts;
}

final class UnmentionedAiNotes extends ReviewNote {
  const UnmentionedAiNotes();
}

final class UnmentionedHardToRead extends ReviewNote {
  const UnmentionedHardToRead();
}

/// Addresses the answer names and the facts do not list.
final class HostsOnlyInAnswer extends ReviewNote {
  const HostsOnlyInAnswer(this.hosts);

  final List<String> hosts;
}

/// One answer of a review.
class ReviewAnswer {
  const ReviewAnswer({
    required this.inForm,
    required this.filesRead,
    required this.filesTotal,
    required this.bytesRead,
    required this.bytesTotal,
    required this.turnsRead,
    required this.turnsLeft,
    this.sections = const [],
    this.warnings = const [],
    this.notes = const [],
  });

  /// Whether the AI kept to the form asked of it. When not, there is nothing
  /// but its text to show.
  final bool inForm;
  final List<ReviewSection> sections;
  final List<ReviewWarning> warnings;
  final List<ReviewNote> notes;

  /// How much of the package the AI was given so far.
  final int filesRead;
  final int filesTotal;
  final int bytesRead;
  final int bytesTotal;

  /// Turns that read code so far, and an estimate of those still needed.
  final int turnsRead;
  final int turnsLeft;
}
