import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show KeepAliveLink;
import 'package:logging/logging.dart';

import '../../../database/state/database_providers.dart';
import '../../../library/state/track_search_provider.dart';
import '../../../media/domain/track_id.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/state/plugin_page_provider.dart';
import '../../../plugins/state/plugin_run_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../../text/domain/inline_readings.dart';
import '../../../text/domain/reading_script.dart';
import '../../data/reading/ai_reading_store.dart';
import '../../data/translation/romanize_script.dart';
import '../../data/translation/translate_runner.dart';
import '../../data/translation/translation_cache_store.dart';
import '../../data/translation/translation_job_types.dart';
import '../../data/translation/translation_jobs.dart';
import '../../data/translation/translation_services.dart';
import '../../domain/lyrics_status.dart';
import '../../domain/reading/reading_prefs.dart';
import '../../domain/translation/translate_input.dart';
import '../lyrics_choice_commands.dart' show lyricsClockProvider;
import '../track_lyrics_providers.dart';
import '../translation/track_translation_notifier.dart';
import '../translation/translation_engine_providers.dart';
import '../translation/translation_plan.dart';
import '../translation/translation_services_provider.dart';
import '../translation/translation_view.dart';
import 'open_lyrics.dart';
import 'reading_prefs_provider.dart';
import 'reading_script_provider.dart';
import 'reading_settings.dart';

final _log = Logger('hilody.lyrics.ai_reading');

/// An installed AI plugin with a `romanize.lines` script.
class ReadingPlugin extends TranslateService {
  const ReadingPlugin({
    required super.installId,
    required super.name,
    required this.installedAt,
    required this.version,
  }) : super(ai: true);

  final int installedAt;
  final int version;

  /// What choosing this plugin stores.
  AiPluginChoice get choice => (installId: installId, installedAt: installedAt);

  @override
  bool operator ==(Object other) =>
      other is ReadingPlugin &&
      super == other &&
      other.installedAt == installedAt &&
      other.version == version;

  @override
  int get hashCode => Object.hash(super.hashCode, installedAt, version);
}

/// The plugins that can read lyrics. Loading or error while the installed
/// list is: "unknown" never reads as "none".
final readingPluginsProvider =
    Provider.autoDispose<AsyncValue<List<ReadingPlugin>>>((ref) {
      final rows = ref.watch(pluginRowsProvider);
      return ref
          .watch(installedByKindProvider)
          .whenData(
            (installed) => [
              for (final entry in installed.of(PluginKind.aiTranslate))
                if (entry.row.removedAt == null &&
                    rows.manifestOf(entry.row)?.romanize != null)
                  ReadingPlugin(
                    installId: entry.row.installId,
                    name: entry.row.name,
                    installedAt: entry.row.installedAt,
                    version: entry.row.version,
                  ),
            ],
          );
    });

/// What one track would send to be read: [lines] are the song's own language,
/// bracketed readings taken out; [target] is that language.
class AiReadingPlan extends TranslationPlan {
  const AiReadingPlan({
    required super.hash,
    required super.lines,
    required super.target,
    required super.service,
    super.aiBlocked,
    required this.installedAt,
    super.searching,
    this.settled = true,
    this.version,
  }) : super(song: const SongContext());

  /// Of the chosen install: an update in place makes a saved reading differ.
  final int? version;

  /// False while an input is loading again or failed: what was saved still
  /// shows, nothing is sent.
  final bool settled;

  /// Of the chosen install; null when [service] is.
  final int? installedAt;

  @override
  JobRequest get request =>
      JobRequest(lines: lines, song: song, installedAt: installedAt);

  // [hash] stands for [lines]. Equal plans must not ask again.
  @override
  bool operator ==(Object other) =>
      other is AiReadingPlan &&
      other.hash == hash &&
      other.target == target &&
      other.service == service &&
      other.installedAt == installedAt &&
      other.settled == settled &&
      other.searching == searching &&
      other.version == version &&
      other.aiBlocked == aiBlocked;

  @override
  int get hashCode => Object.hash(
    hash,
    target,
    service,
    installedAt,
    settled,
    searching,
    version,
    aiBlocked,
  );
}

/// The text the AI is asked about for [line], and the key of its answer.
String aiReadingText(String line) {
  final inline = inlineReadings(line);
  return inline.hasInlineReadings ? inline.shown : line;
}

/// A line written in two reading systems is left to the engine.
bool _needsTwoReadings(String text) =>
    text.runes.any(isKanaCodePoint) && text.runes.any(isHangulCodePoint);

/// The inputs of [id], or null when nothing may be sent or shown. An input
/// still unknown is never guessed. `service` is null when no plugin is chosen,
/// or the chosen install is gone.
final aiReadingPlanProvider = Provider.autoDispose
    .family<AiReadingPlan?, TrackId>((ref, id) {
      if (!ref.watch(readingEnabledProvider)) return null;
      final shown = ref.watch(trackLyricsProvider(id));
      if (shown is! LyricsShown) return null;
      final lyrics = shown.lyrics;
      // Waited for even without Han: a Cantonese song is never sent.
      final facts = ref.watch(
        lyricsFactsProvider(id).select(
          (f) => (
            ready: f.hasValue,
            fresh: !f.isLoading && !f.hasError,
            tag: f.value?.languageTag,
          ),
        ),
      );
      if (!facts.ready) return null;
      if (effectiveReadingTag(facts.tag, lyrics) == 'yue') return null;
      final script = ref.watch(
        readingScriptProvider((trackId: id, lyrics: lyrics)),
      );
      final lang = script?.detected.songLanguage;
      if (script == null || lang == null) return null;
      final read = ref.watch(readingPrefsProvider((id, lang.bcp47)));
      final prefs = read.value;
      if (prefs == null ||
          !prefs.isActiveFor(lang) ||
          prefs.source != ReadingSourceMode.aiPlugin) {
        return null;
      }
      final listed = ref.watch(readingPluginsProvider);
      final plugins = listed.value;
      if (plugins == null) return null;
      final lines = {
        for (final line in uniqueTrimmedLines(lyrics))
          if (script.detected.languageFor(line) == lang) aiReadingText(line),
      }.where((t) => !_needsTwoReadings(t)).toList(growable: false);
      if (lines.isEmpty) return null;
      final blocked = ref.watch(aiBlockedTrackProvider(id));
      if (!blocked.hasValue) return null;
      final aiBlocked = blocked.requireValue;
      final chosen = prefs.aiPlugin;
      final installed = plugins.where((p) => p.choice == chosen).firstOrNull;
      return AiReadingPlan(
        hash: sha256.convert(utf8.encode(jsonEncode(lines))).toString(),
        lines: lines,
        target: lang.bcp47,
        service: aiBlocked ? null : installed?.installId,
        aiBlocked: aiBlocked,
        installedAt: aiBlocked ? null : installed?.installedAt,
        version: installed?.version,
        searching: shown.searching,
        settled:
            facts.fresh &&
            !read.isLoading &&
            !read.hasError &&
            !listed.isLoading &&
            !listed.hasError,
      );
    });

final aiReadingStoreProvider = Provider<TranslationCacheStore>(
  (ref) => AiReadingStore(ref.watch(appDatabaseProvider)),
);

final readingServicesProvider = Provider<TranslationServices>(
  (ref) => PluginTranslationServices(
    rows: ref.watch(pluginRowsProvider),
    config: ref.watch(pluginConfigStoreProvider),
    reading: true,
  ),
);

/// The second job engine: its own gate, so a translation never waits for it.
class ReadingJobsNotifier extends TranslationJobsNotifier {
  /// The runs the user asked for, and of which track.
  final asked = <JobKey, TrackId>{};

  /// The one door to a send, answered from the state of this moment: the
  /// lyrics on screen ask for exactly this job, or the user asked for it, it
  /// still runs and its plugin is still the chosen install.
  bool _maySend(JobKey key, JobRequest request) {
    AiReadingPlan? planFor(TrackId id) {
      final plan = ref.read(aiReadingPlanProvider(id));
      return plan != null &&
              plan.service == key.installId &&
              plan.installedAt == request.installedAt &&
              plan.hash == key.hash &&
              plan.target == key.target
          ? plan
          : null;
    }

    final asker = asked[key];
    if (asker != null && state[key] is JobRunning && planFor(asker) != null) {
      return true;
    }
    return ref.read(appShownProvider) &&
        ref.read(openLyricsProvider).any((id) => planFor(id)?.settled ?? false);
  }

  @override
  TranslationJobs createEngine(void Function() onChange) => TranslationJobs(
    runner: TranslateRunner(
      ref.read(pluginRunnerProvider),
      ref.read(pluginPausesProvider),
      script: const RomanizeScript(),
    ),
    cache: ref.read(aiReadingStoreProvider),
    services: ref.read(readingServicesProvider),
    mayRun: _maySend,
    keepSent: true,
    // Two at a time is enough for a song and easy on the AI service; the link
    // of the song to play has a plugin run slot of its own.
    parallel: 2,
    // AI services often fail once and answer the next time.
    serverRetryDelays: const [Duration(seconds: 2), Duration(seconds: 5)],
    now: ref.read(lyricsClockProvider),
    onChange: onChange,
  );
}

final readingJobsProvider =
    NotifierProvider<TranslationJobsNotifier, Map<JobKey, JobStatus>>(
      ReadingJobsNotifier.new,
    );

/// The AI reading of one track. Watching it shows what is saved; a run starts
/// only while the lyrics are open and the app is shown, or the user asked.
class TrackAiReading extends TrackTranslation {
  TrackAiReading(super.trackId);

  /// The run the user asked for: it finishes though the lyrics close.
  JobKey? _asked;
  KeepAliveLink? _alive;

  /// Keeps the plan current for [_asked] though no view listens: a kept alive
  /// provider alone pauses its inputs, and the gate would read an old answer.
  ProviderSubscription<AiReadingPlan?>? _planAlive;

  /// What was shown complete since these lyrics were last closed.
  JobKey? _complete;

  bool get _open =>
      ref.read(appShownProvider) &&
      ref.read(openLyricsProvider).contains(trackId);

  /// The open lyrics of a fully loaded [plan] start a run by themselves.
  bool _starts(AiReadingPlan? plan) => _open && (plan?.settled ?? false);

  ReadingJobsNotifier get _jobs =>
      ref.read(readingJobsProvider.notifier) as ReadingJobsNotifier;

  @override
  NotifierProvider<TranslationJobsNotifier, Map<JobKey, JobStatus>>
  get jobsProvider => readingJobsProvider;

  @override
  TranslationCacheStore get cacheStore => ref.read(aiReadingStoreProvider);

  @override
  TranslationServices get services => ref.read(readingServicesProvider);

  @override
  AiReadingPlan? readPlan() => ref.read(aiReadingPlanProvider(trackId));

  @override
  bool get showsPartial => true;

  @override
  void onSaved(JobKey key) {
    if (_open) _complete = key;
  }

  @override
  void listenInputs() {
    ref.onDispose(() => _planAlive?.close());
    ref.listen(aiReadingPlanProvider(trackId), (_, _) => refresh());
    ref.listen(openLyricsProvider.select((s) => s.contains(trackId)), (_, on) {
      if (!on) _complete = null;
      refresh();
    });
    ref.listen(appShownProvider, (_, _) => refresh());
    ref.listen(readingJobsProvider, _onRunEnd);
  }

  @override
  void retranslate() {
    super.retranslate();
    _keepRunning();
  }

  @override
  void retry() {
    super.retry();
    _keepRunning();
  }

  void _keepRunning() {
    final plan = readPlan();
    final service = plan?.service;
    if (plan == null || service == null) return;
    final key = plan.keyFor(service);
    if (ref.read(readingJobsProvider)[key] is! JobRunning) return;
    _jobs.asked.remove(_asked);
    _jobs.asked[key] = trackId;
    _asked = key;
    _alive ??= ref.keepAlive();
    _planAlive ??= ref.container.listen(
      aiReadingPlanProvider(trackId),
      (_, _) {},
    );
  }

  void _onRunEnd(
    Map<JobKey, JobStatus>? previous,
    Map<JobKey, JobStatus> next,
  ) {
    final asked = _asked;
    if (asked != null && next[asked] is! JobRunning) {
      _jobs.asked.remove(asked);
      _asked = null;
      _alive?.close();
      _alive = null;
      _planAlive?.close();
      _planAlive = null;
    }
    // A closed view let go of the run; what it saved still has to show.
    if (_open) return;
    final plan = readPlan();
    final service = plan?.service;
    if (plan == null || service == null) return;
    final key = plan.keyFor(service);
    if (previous?[key] != next[key] && next[key] is! JobRunning) refresh();
  }

  @override
  void startJob(TranslationPlan plan, String service) {
    final key = plan.keyFor(service);
    final job = ref.read(readingJobsProvider)[key];
    // All of it is on screen and its saved row was cleared: nothing is asked
    // again while these lyrics stay open.
    if (job == null &&
        _complete == key &&
        state.installId == service &&
        plan.lines.every(state.map.containsKey)) {
      unawaited(_markDiffering(plan, service));
      return;
    }
    if (_starts(plan as AiReadingPlan) ||
        (_asked == key && job is JobRunning)) {
      super.startJob(plan, service);
      return;
    }
    // Lets go first, so no further chunk is sent.
    showOnly(state);
    unawaited(_showSaved(plan, key));
  }

  Future<void> _markDiffering(TranslationPlan plan, String service) async {
    final shown = state;
    try {
      final snap = await services.snapshot(service);
      if (snap == null ||
          !ref.mounted ||
          state != shown ||
          readPlan() != plan) {
        return;
      }
      showOnly(
        TranslationView(
          status: shown.status,
          map: shown.map,
          sourceLang: shown.sourceLang,
          installId: service,
          settingsDiffer: snap.settingsJson != shown.settingsJson,
          settingsJson: shown.settingsJson,
          madeAt: shown.madeAt,
        ),
        // A re-run keeps it on screen until the new one is complete.
        settled: true,
      );
    } on Object catch (e) {
      _log.warning('Reading settings read failed: ${e.runtimeType}');
    }
  }

  Future<void> _showSaved(TranslationPlan plan, JobKey key) async {
    try {
      final row = await cacheStore.lookup((
        contentHash: key.hash,
        installId: key.installId,
        targetLang: key.target,
      ));
      if (!ref.mounted || _starts(readPlan()) || readPlan() != plan) return;
      showOnly(
        row == null || row.lines.isEmpty
            ? TranslationView.idle
            : TranslationView(
                status: TranslationView.idle.status,
                map: row.lines,
                installId: key.installId,
                settingsJson: row.settingsJson,
              ),
      );
    } on Object catch (e) {
      _log.warning('Saved reading read failed: ${e.runtimeType}');
      if (ref.mounted && !_starts(readPlan()) && readPlan() == plan) {
        showOnly(TranslationView.idle);
      }
    }
  }
}

final trackAiReadingProvider =
    NotifierProvider.family<TrackAiReading, TranslationView, TrackId>(
      TrackAiReading.new,
      isAutoDispose: true,
    );
