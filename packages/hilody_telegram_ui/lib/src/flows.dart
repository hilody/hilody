/// The state of the pages. The app keeps a flow as long as the user may come
/// back to it, so a page that is left and opened again shows the same step.
/// A page calls `leave` when it goes: what waits for Telegram is given up and
/// no token stays in memory.
library;

import 'dart:async';
import 'dart:math';

import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_ui/hilody_ui.dart' show sessionMayRemain;
import 'package:material_ui/material_ui.dart';

import 'account_app.dart';
import 'app.dart';

part 'account_flow.dart';

typedef BotIdentity = ({String uid, String name, String username});

final _tme = Uri.https('t.me');

/// `https://t.me/<username>` with [query] as written, as Telegram reads it.
Uri botUrl(String username, [String? query]) =>
    _tme.replace(path: '/$username', query: query);

abstract class _Flow extends ChangeNotifier {
  bool _disposed = false;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Runs [over] when the clock reaches [until]. It looks each second: one long
  /// timer stands still while the device sleeps.
  Timer _at(DateTime until, DateTime Function() now, void Function() over) =>
      Timer.periodic(const Duration(seconds: 1), (timer) {
        if (now().isBefore(until)) return;
        timer.cancel();
        over();
        _changed();
      });

  bool _opening = false;

  /// A button pressed twice opens once.
  Future<void> _once(Future<void> Function() open) async {
    if (_opening) return;
    _opening = true;
    try {
      await open();
    } finally {
      _opening = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Runs [body] on the account's connection. Its token is cancelled with [cancel]
/// (the page has gone) and when the app gives the connection up; only the second
/// is an error to tell.
Future<Result<T, SourceError>> _onAccount<T>(
  TelegramBotApp app,
  String uid,
  CancelToken cancel,
  Future<Result<T, SourceError>> Function(BotLinks links, CancelToken stop)
  body,
) async {
  try {
    return await app.withAccount(uid, (provider, dropped) async {
      final links = app.source.links(provider);
      if (links == null) {
        return const Err(SourceError(SourceErrorKind.protocol));
      }
      final stop = CancelToken();
      final forget = [cancel.listen(stop.cancel), dropped.listen(stop.cancel)];
      try {
        final result = await body(links, stop);
        return result is Err && dropped.isCancelled && !cancel.isCancelled
            ? const Err(SourceError(SourceErrorKind.protocol))
            : result;
      } finally {
        for (final end in forget) {
          end();
        }
      }
    });
  } on SourceError catch (error) {
    return Err(error);
  } on Object {
    return const Err(SourceError(SourceErrorKind.protocol));
  }
}

/// Why a token was not taken.
enum CodeProblem {
  wrong,
  expired,
  flood,
  offline,
  tooOld,
  keyring,
  otherBot,
  unknown,
}

/// Pasting a token: the second step of adding a bot, and signing in again.
class CodeFlow extends _Flow {
  CodeFlow(this.app, {this.again, this.onSignedIn, this.now = DateTime.now});

  final TelegramBotApp app;

  /// The account being signed in again, with the id of its bot.
  final ({BotIdentity bot, String account})? again;

  /// Also called when the page that submitted is gone.
  final Future<void> Function(BotIdentity bot, {required bool existing})?
  onSignedIn;
  final DateTime Function() now;

  final text = TextEditingController();
  bool checking = false;
  CodeProblem? problem;

  /// When a rate limit ends; null when Telegram told no time.
  DateTime? retryAt;

  /// Signed in again: the page closes.
  bool signedInAgain = false;

  TelegramBotSignIn? _signIn;
  Timer? _wait;
  int _leaves = 0;

  /// Whether the keyring can be written, asked before a code is; null while
  /// asked.
  bool? keyring;

  Future<void> checkKeyring() async {
    keyring = null;
    _changed();
    try {
      keyring = await app.keyringWorks();
    } on Object {
      keyring = false;
    }
    _changed();
  }

  bool get waiting => retryAt?.isAfter(now()) ?? false;

  /// The user typed: the old complaint is about another text.
  void edited() {
    if (problem == CodeProblem.wrong ||
        problem == CodeProblem.expired ||
        problem == CodeProblem.otherBot) {
      problem = null;
    }
    _changed();
  }

  Future<void> submit() async {
    if (checking || waiting || text.text.trim().isEmpty) return;
    checking = true;
    problem = null;
    retryAt = null;
    _wait?.cancel();
    _changed();
    final leaves = _leaves;
    final signIn = _signIn = app.source.signIn(account: again?.account);
    final step = await signIn.submit(text.text);
    // A sign-in that is done must be saved, also when the page has gone:
    // dropping it would leave a session nobody has.
    if (step case SignInDone(:final user, :final login?)) {
      await _save(user, login);
    } else {
      final failure = step is SignInFailed ? step.failure : null;
      if (leaves == _leaves) {
        unawaited(_giveUp(signIn));
        _fail(failure);
      }
    }
    _signIn = null;
    checking = false;
    _changed();
  }

  void _fail(TelegramFailure? failure) {
    problem = switch (failure?.kind) {
      TelegramFailureKind.badToken => CodeProblem.wrong,
      TelegramFailureKind.tokenExpired => CodeProblem.expired,
      TelegramFailureKind.rateLimited ||
      TelegramFailureKind.tooManyAttempts => CodeProblem.flood,
      TelegramFailureKind.network ||
      TelegramFailureKind.timeout => CodeProblem.offline,
      TelegramFailureKind.appOutdated => CodeProblem.tooOld,
      TelegramFailureKind.otherAccount => CodeProblem.otherBot,
      TelegramFailureKind.closed => null,
      _ => CodeProblem.unknown,
    };
    final seconds = failure?.seconds ?? 0;
    if (problem == CodeProblem.flood && seconds > 0) {
      final until = retryAt = now().add(Duration(seconds: seconds));
      _wait?.cancel();
      _wait = _at(until, now, () {
        problem = null;
        retryAt = null;
      });
    }
  }

  Future<void> _save(TgUser user, TelegramLogin login) async {
    final handle = '@${user.username ?? ''}';
    try {
      if (again case final again?) {
        if (!await app.signInAgain(again.bot.uid, login.auth)) {
          problem = CodeProblem.otherBot;
          _tellLeft(login);
          return;
        }
        _clear();
        signedInAgain = true;
        app.say((s) => s.signedInAgain(again.bot.name));
        await onSignedIn?.call(again.bot, existing: true);
        return;
      }
      final saved = await app.addAccount(login.auth, user.name);
      _clear();
      final left = sessionMayRemain[login.auth] ?? false;
      app.say(
        saved.existing
            ? (s) => left
                  ? '${s.already(saved.name)}. ${s.sessionLeft}'
                  : s.already(saved.name)
            : (s) => s.connected,
      );
      await onSignedIn?.call((
        uid: saved.uid,
        name: saved.name,
        username: handle.substring(1),
      ), existing: saved.existing);
      return;
    } on SourceError catch (error) {
      problem = error.loginStoreUnavailable
          ? CodeProblem.keyring
          : switch (error.kind) {
              SourceErrorKind.unreachable ||
              SourceErrorKind.offline ||
              SourceErrorKind.timeout => CodeProblem.offline,
              _ => CodeProblem.unknown,
            };
    } on Object {
      problem = CodeProblem.unknown;
    }
    // Only a sign-in that was not kept gets here with it.
    _tellLeft(login);
  }

  void _tellLeft(TelegramLogin login) {
    if (sessionMayRemain[login.auth] ?? false) app.say((s) => s.sessionLeft);
  }

  void _clear() {
    if (!_disposed) text.clear();
  }

  Future<void> _giveUp(TelegramBotSignIn signIn) async {
    if (await signIn.cancel()) app.say((s) => s.sessionLeft);
  }

  void leave() {
    _leaves++;
    if (_signIn case final signIn?) unawaited(_giveUp(signIn));
    text.clear();
    if (problem == CodeProblem.wrong ||
        problem == CodeProblem.expired ||
        problem == CodeProblem.otherBot) {
      problem = null;
    }
  }

  @override
  void dispose() {
    leave();
    _wait?.cancel();
    text.dispose();
    super.dispose();
  }
}

enum ChatState { idle, waiting, slow, failed, done }

/// Naming the owner of the bot: a link with a one-time code, then Start.
class ChatFlow extends _Flow {
  ChatFlow(this.app, this.uid);

  static const slowAfter = Duration(minutes: 1);

  final TelegramBotApp app;
  final String uid;

  ChatState state = ChatState.idle;

  /// Set in [ChatState.failed].
  SourceError? error;

  /// The username of the bot, known with the first link.
  String? _bot;

  CancelToken? _cancel;
  Completer<Uri?>? _link;
  Timer? _slow;

  /// Who wrote to the bot without the code and is asked about now. It stays the
  /// same person until [confirm] or [decline].
  TgUser? asked;
  List<TgUser> _writers = const [];
  final _declined = <int>{};

  /// Names the owner in the wait that runs; null once one was named.
  void Function(TgUser writer)? _accept;

  /// [asked] says it is them.
  void confirm() {
    final writer = asked;
    final accept = _accept;
    if (writer == null || accept == null) return;
    _accept = null;
    asked = null;
    // Somebody was seen: no "no Start yet" while the folder is added.
    _slow?.cancel();
    state = ChatState.waiting;
    accept(writer);
    _changed();
  }

  /// [asked] says it is somebody else: they are not asked about again.
  void decline() {
    final writer = asked;
    if (writer == null) return;
    _declined.add(writer.id);
    asked = null;
    _ask();
    _changed();
  }

  void _ask() =>
      asked ??= _writers.where((w) => !_declined.contains(w.id)).firstOrNull;

  void _forgetWriters() {
    asked = null;
    _accept = null;
    _writers = const [];
    _declined.clear();
  }

  Future<void> openBot() => _once(() async {
    final url = await _linkOfRun();
    if (url != null) await app.openLink(url);
  });

  Future<void> copyLink() => _once(() async {
    final url = await _linkOfRun();
    if (url == null) return;
    await app.copy('$url');
    app.say((s) => s.linkCopied);
  });

  /// The link of the wait that runs, or of a new one. Null when there is none.
  /// Once linked it only opens the bot: a new code would unlink what is done.
  Future<Uri?> _linkOfRun() {
    final bot = _bot;
    if (state == ChatState.done && bot != null) {
      return Future.value(botUrl(bot));
    }
    final running = _link;
    if (running != null) return running.future;
    final link = _link = Completer<Uri?>();
    final cancel = _cancel = CancelToken();
    state = ChatState.waiting;
    error = null;
    _changed();
    _slow = Timer(slowAfter, () {
      if (state == ChatState.waiting) {
        state = ChatState.slow;
        _changed();
      }
    });
    unawaited(_run(link, cancel));
    return link.future;
  }

  Future<void> _run(Completer<Uri?> link, CancelToken cancel) async {
    final result = await _onAccount<String>(app, uid, cancel, (
      links,
      stop,
    ) async {
      final linked = await links.linkOwner(
        onWriters: (writers) {
          // Of a wait that was given up, or after the owner was named.
          if (cancel.isCancelled || _disposed || _accept == null) return;
          _writers = writers;
          _ask();
          _changed();
        },
        cancel: stop,
      );
      switch (linked) {
        case Err(:final error):
          return Err(error);
        case Ok(:final value):
          _bot = value.url.pathSegments.first;
          _accept = value.accept;
          if (!stop.isCancelled) link.complete(value.url);
          return value.owner;
      }
    });
    if (!link.isCompleted) link.complete(null);
    // Given up by [leave]: the state is already what it has to be.
    if (cancel.isCancelled || _disposed) return;
    _slow?.cancel();
    _link = null;
    _forgetWriters();
    switch (result) {
      case Ok(:final value):
        try {
          await app.addFolder(uid, value, app.source.ownerFolderName());
          state = ChatState.done;
        } on Object {
          state = ChatState.failed;
          error = const SourceError(SourceErrorKind.protocol);
        }
      case Err(error: final failed):
        state = failed.kind == SourceErrorKind.cancelled
            ? ChatState.idle
            : ChatState.failed;
        error = failed;
    }
    _changed();
  }

  /// The code of the link is worth nothing after this.
  void leave() {
    _cancel?.cancel();
    _slow?.cancel();
    _link = null;
    _forgetWriters();
    if (state != ChatState.done) state = ChatState.idle;
  }

  @override
  void dispose() {
    leave();
    super.dispose();
  }
}

enum ChannelPhase { putBot, link, topics }

/// Adding a channel or group to a bot: the bot goes in, then a link to one post
/// tells which chat it is.
class ChannelFlow extends _Flow {
  ChannelFlow(
    this.app,
    this.uid, {
    this.username,
    this.onAdded,
    this.now = DateTime.now,
  });

  final TelegramBotApp app;
  final String uid;

  /// Of the bot, without `@`; asked for when null.
  String? username;

  /// The page closes: a channel is in the Library ([folderKey]), or some
  /// topics are (null).
  void Function(String? folderKey)? onAdded;
  final DateTime Function() now;

  ChannelPhase phase = ChannelPhase.putBot;

  /// The link step was reached, so it can be opened again.
  bool linkReached = false;
  final text = TextEditingController();
  bool checking = false;
  ChannelRefusal? refusal;

  /// The folder of a channel that is there already.
  String? duplicate;
  SourceError? error;
  DateTime? retryAt;

  /// What the group's read came to; null with [ChannelPhase.topics] while it
  /// runs, and after it failed.
  ChannelTopics? found;

  /// The group being read, or not read to its end, and how far the read is.
  String group = '';
  ({int messages, int songs}) read = (messages: 0, songs: 0);

  /// Which of the two buttons waits for the name of the bot (true: groups).
  bool? asking;

  /// Folder keys of topics already in the Library.
  Set<String> had = {};
  Set<String> picked = {};
  bool adding = false;

  CancelToken? _cancel;
  CancelToken? _ask;
  Timer? _wait;

  bool get waiting => retryAt?.isAfter(now()) ?? false;

  void openLinkStep() {
    linkReached = true;
    phase = ChannelPhase.link;
    _changed();
  }

  void openPutStep() {
    phase = ChannelPhase.putBot;
    _changed();
  }

  /// One step back; false when this is the first.
  bool back() {
    if (phase == ChannelPhase.putBot) return false;
    if (checking && phase == ChannelPhase.topics) {
      _giveUpRead();
    } else {
      phase = phase == ChannelPhase.topics
          ? ChannelPhase.link
          : ChannelPhase.putBot;
    }
    _changed();
    return true;
  }

  /// Opens Telegram on the list of channels ([group]: of groups), then the link
  /// step waits for the user.
  Future<void> putBot({required bool group}) => _once(() async {
    error = null;
    var name = username;
    if (name == null) {
      asking = group;
      _changed();
      name = username = await _askUsername();
      asking = null;
      _changed();
    }
    // Without it there is no link: the error stays on this step.
    if (_disposed || name == null) return;
    await app.openLink(
      botUrl(
        name,
        '${group ? 'startgroup' : 'startchannel'}&admin=manage_chat',
      ),
    );
    openLinkStep();
  });

  Future<String?> _askUsername() async {
    final cancel = _ask = CancelToken();
    final result = await _onAccount<String>(
      app,
      uid,
      cancel,
      (links, stop) => links.username(cancel: stop),
    );
    // The page has gone: Telegram must not open by itself.
    if (cancel.isCancelled) return null;
    if (result case Err(error: final failed)) _fail(failed);
    return result is Ok<String, SourceError> ? result.value : null;
  }

  void edited() {
    refusal = null;
    duplicate = null;
    // It says why the button is off.
    if (!waiting) error = null;
    _changed();
  }

  Future<void> submit() async {
    if (checking || waiting || text.text.trim().isEmpty) return;
    checking = true;
    refusal = null;
    duplicate = null;
    error = null;
    retryAt = null;
    found = null;
    read = (messages: 0, songs: 0);
    _wait?.cancel();
    _changed();
    final cancel = _cancel = CancelToken();
    final result = await _onAccount(
      app,
      uid,
      cancel,
      (links, stop) => links.addChannel(
        text.text,
        onRead: (name, messages, songs) {
          if (cancel.isCancelled || _disposed) return;
          group = name;
          read = (messages: messages, songs: songs);
          phase = ChannelPhase.topics;
          _changed();
        },
        cancel: stop,
      ),
    );
    if (cancel.isCancelled || _disposed) {
      // Unless a later check is running by now.
      if (_cancel == cancel) {
        checking = false;
        _changed();
      }
      return;
    }
    try {
      switch (result) {
        case Err(error: final failed):
          phase = ChannelPhase.link;
          _fail(failed);
        case Ok(value: ChannelRefused(:final reason)):
          refusal = reason;
        case Ok(value: ChannelAdded(:final folderKey, :final name)):
          if (await app.hasFolder(uid, folderKey)) {
            duplicate = folderKey;
          } else {
            await app.addFolder(uid, folderKey, name);
            app.say((s) => s.added(name));
            _finish(folderKey);
          }
        case Ok(value: final ChannelTopics topics):
          final there = <String>{};
          for (final topic in topics.topics) {
            if (await app.hasFolder(uid, topic.folderKey)) {
              there.add(topic.folderKey);
            }
          }
          had = there;
          found = topics;
          picked = {?topics.selected}..removeAll(there);
          phase = ChannelPhase.topics;
        case Ok(value: ChannelUnread(:final name, error: final failed)):
          group = name;
          phase = ChannelPhase.topics;
          _fail(failed);
      }
    } on Object {
      if (phase == ChannelPhase.topics) phase = ChannelPhase.link;
      app.say((s) => s.addFailed);
    }
    checking = false;
    _changed();
  }

  void _fail(SourceError failed) {
    if (failed.kind == SourceErrorKind.cancelled) return;
    error = failed;
    final after = failed.retryAfter;
    if (failed.kind == SourceErrorKind.rateLimited && after != null) {
      final until = retryAt = now().add(after);
      _wait?.cancel();
      _wait = _at(until, now, () {
        error = null;
        retryAt = null;
      });
    }
    _changed();
  }

  List<ChannelAdded> get free => [
    for (final topic in found?.topics ?? const <ChannelAdded>[])
      if (!had.contains(topic.folderKey)) topic,
  ];

  void pick(String folderKey) {
    if (!picked.remove(folderKey)) picked.add(folderKey);
    _changed();
  }

  void pickAll() {
    picked = picked.length < free.length
        ? {for (final topic in free) topic.folderKey}
        : {};
    _changed();
  }

  Future<void> addPicked() async {
    final of = found;
    if (of == null || adding || picked.isEmpty) return;
    adding = true;
    _changed();
    final chosen = [
      for (final topic in free)
        if (picked.contains(topic.folderKey)) topic,
    ];
    final cancel = _cancel = CancelToken();
    var count = 0;
    final result = await _onAccount<void>(app, uid, cancel, (
      links,
      stop,
    ) async {
      for (final topic in chosen) {
        final put = await links.addTopic(topic, of, cancel: stop);
        if (put case Err()) return put;
        await app.addFolder(uid, topic.folderKey, topic.name);
        had.add(topic.folderKey);
        picked.remove(topic.folderKey);
        count++;
      }
      return const Ok(null);
    });
    adding = false;
    if (count > 0) app.say((s) => s.addedTopics(count));
    if (_disposed) return;
    if (result is Ok) {
      _finish(null);
    } else if (!cancel.isCancelled) {
      app.say((s) => s.addFailed);
    }
    _changed();
  }

  void _finish(String? folderKey) {
    if (_disposed) return;
    _toStart();
    onAdded?.call(folderKey);
  }

  void _toStart() {
    text.clear();
    phase = ChannelPhase.putBot;
    linkReached = false;
    found = null;
  }

  /// A read is not finished behind the user's back.
  void _giveUpRead() {
    if (!checking || phase != ChannelPhase.topics) return;
    _cancel?.cancel();
    checking = false;
    phase = ChannelPhase.link;
  }

  /// What waits is given up; the step and the pasted link stay.
  void leave() {
    _ask?.cancel();
    _giveUpRead();
    _cancel?.cancel();
  }

  /// The user gave the whole thing up: opened again, it starts over.
  void reset() {
    leave();
    _toStart();
  }

  @override
  void dispose() {
    leave();
    _wait?.cancel();
    text.dispose();
    super.dispose();
  }
}

enum BotStep { make, code, chat, channel }

/// Adding a bot: every step on one line, one of them open.
class BotAddFlow extends _Flow {
  BotAddFlow(this.app, {Random? random, DateTime Function() now = DateTime.now})
    : _random = random ?? Random() {
    newName = _name();
    code = CodeFlow(app, onSignedIn: _connectedTo, now: now)
      ..addListener(_changed);
    unawaited(code.checkKeyring());
  }

  final TelegramBotApp app;

  /// The display name offered to @BotFather's first question.
  static const displayName = 'Hilody';

  final Random _random;

  /// The username offered to @BotFather's second question.
  late String newName;

  String _name() => 'hilody_${100000 + _random.nextInt(900000)}_bot';

  /// @BotFather was opened from here: the code step still shows what to answer.
  bool asked = false;

  late final CodeFlow code;
  ChatFlow? chat;

  BotStep step = BotStep.make;

  /// The furthest step reached: it and those before it can be opened.
  BotStep far = BotStep.make;

  BotIdentity? bot;

  /// The account this flow added, the only one it may replace.
  String? _made;

  bool get connected => bot != null;

  void open(BotStep to) {
    step = to;
    if (to.index > far.index) far = to;
    _changed();
  }

  Future<void> makeBot() => _once(() async {
    await app.copy(newName);
    await app.openLink(botUrl('BotFather', 'text=/newbot'));
    if (_disposed) return;
    asked = true;
    open(BotStep.code);
  });

  Future<void> copyName(String name) async {
    await app.copy(name);
    app.say((s) => s.copied(name));
  }

  /// Another username, for when @BotFather says this one is taken.
  Future<void> rename() async {
    newName = _name();
    _changed();
    await copyName(newName);
  }

  Future<void> _connectedTo(BotIdentity next, {required bool existing}) async {
    if (_disposed) return;
    final old = _made;
    if (bot?.uid != next.uid) {
      chat?.dispose();
      chat = ChatFlow(app, next.uid)..addListener(_chatChanged);
      _made = existing ? null : next.uid;
      if (old != null && old != next.uid) {
        // The new bot is connected whether or not the old one goes.
        unawaited(app.removeAccount(old).catchError((Object _) {}));
      }
    }
    bot = next;
    step = BotStep.chat;
    if (far.index < BotStep.chat.index) far = BotStep.chat;
    _changed();
  }

  void _chatChanged() {
    if (chat?.state == ChatState.done && step == BotStep.chat) {
      step = BotStep.channel;
    }
    _changed();
  }

  /// One step back; false when the page is to close. Once connected the last two
  /// steps are free choices, so it closes.
  bool back() {
    if (connected || step != BotStep.code || far != BotStep.code) return false;
    step = BotStep.make;
    _changed();
    return true;
  }

  void leave() {
    code.leave();
    chat?.leave();
    // The page was left with this bot: it is the user's now, not a slip that a
    // code pasted later may undo.
    _made = null;
  }

  @override
  void dispose() {
    _disposed = true;
    code.dispose();
    chat?.dispose();
    super.dispose();
  }
}
