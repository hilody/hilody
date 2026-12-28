/// The sign-in of an account. Unlike a bot code it is a talk of several steps on
/// one connection, so leaving the page gives it up and nothing typed is kept.
part of 'flows.dart';

enum AccountStep { phone, qr, code, password, pay, email }

enum AccountProblem {
  phoneInvalid,
  phoneBanned,
  noAccount,
  codeWrong,
  codeExpired,
  passwordWrong,
  passwordAgain,
  tooManyPasswords,
  flood,
  offline,
  tooOld,
  frozen,
  otherAccount,
  keyring,

  /// Signed in, but the app could not keep the session and signed it out.
  notSaved,

  /// Signed in, but the session was neither kept nor ended.
  sessionLeft,
  unknown,
}

class AccountFlow extends _Flow {
  AccountFlow(this.app, {this.again, this.now = DateTime.now});

  final TelegramAccountApp app;

  /// The account being signed in again; [account] is its Telegram user id.
  final ({String uid, String name, String account})? again;
  final DateTime Function() now;

  final phone = TextEditingController();
  final code = TextEditingController();
  final password = TextEditingController();

  AccountStep step = AccountStep.phone;

  /// The step the QR step was opened from.
  AccountStep? from;
  bool desktop = false;

  /// A call of a typed step runs.
  bool busy = false;

  /// Signed in; the app is keeping the session.
  bool saving = false;
  AccountProblem? problem;

  /// The session of the sign-in that [problem] is about may still be alive.
  bool sessionRemains = false;

  /// When a rate limit ends; null when Telegram told no time.
  DateTime? retryAt;

  /// When another code may be asked for.
  DateTime? resendAt;

  /// Where the code went.
  SignInCode? sent;
  String? hint;

  /// The link of the QR code. Whoever scans it is signed in.
  String? link;

  /// When the next code is due; null when Telegram told no time.
  DateTime? _linkUntil;

  /// Whole seconds [link] still has, from the clock, so that time spent with
  /// the app hidden counts. Zero: it is dead.
  int? get linkSeconds {
    final until = _linkUntil;
    if (until == null) return null;
    final left = until.difference(now()).inMilliseconds;
    return left > 0 ? (left / 1000).ceil() : 0;
  }

  /// Waiting for a scan, with or without a link yet.
  bool scanning = false;

  /// Whether the keyring can be written; null while asked.
  bool? keyring;

  /// Set when the sign-in is done: the page closes.
  SavedTelegramAccount? saved;

  /// The attempt the number, code and password steps talk to, and the one that
  /// waits for a scan.
  TelegramSignIn? _typed, _scan;
  StreamSubscription<SignInStep>? _events;
  Timer? _wait, _tick, _count;

  /// The page that shows the flow. One that slides out while the next one is
  /// here must not give up what the next one does.
  Object? _page;

  /// When the rate limit of a step ends. Going to another step or page and back
  /// does not end it, and asking sooner makes Telegram wait longer.
  final _limits = <AccountStep, DateTime>{};

  /// Goes up when what runs is given up.
  int _run = 0;

  AccountStep get _first => desktop ? AccountStep.qr : AccountStep.phone;

  bool get waiting => retryAt?.isAfter(now()) ?? false;

  /// This attempt cannot go on: the form is out of reach.
  bool get stuck =>
      (step == AccountStep.code || step == AccountStep.password) &&
      switch (problem) {
        AccountProblem.tooOld ||
        AccountProblem.frozen ||
        AccountProblem.otherAccount ||
        AccountProblem.noAccount => true,
        _ => false,
      };

  /// [page] shows: a desktop starts with the QR code.
  void start(Object page, {required bool desktop}) {
    if (_page == page) return;
    if (_page != null) leave();
    _page = page;
    this.desktop = desktop;
    saved = null;
    step = _first;
    _limited();
    unawaited(checkKeyring());
  }

  Future<void> checkKeyring() async {
    keyring = null;
    _changed();
    final page = _page;
    bool works;
    try {
      works = await app.keyringWorks();
    } on Object {
      works = false;
    }
    if (page != _page) return;
    keyring = works;
    if (works && step == AccountStep.qr && !scanning && !saving && !waiting) {
      _startScan();
    }
    _changed();
  }

  /// The user typed: the old complaint is about another text.
  void edited() {
    switch (problem) {
      case AccountProblem.phoneInvalid ||
          AccountProblem.phoneBanned ||
          AccountProblem.codeWrong ||
          AccountProblem.passwordWrong ||
          AccountProblem.passwordAgain:
        problem = null;
      case AccountProblem.noAccount when step == AccountStep.phone:
        problem = null;
      default:
    }
    _changed();
  }

  /// What was typed holds a digit: without one there is no number to send.
  bool get hasNumber => phone.text.contains(RegExp(r'\d'));

  bool get _ready => !busy && !waiting && keyring == true && !stuck;

  Future<void> sendCode() async {
    final number = phone.text.replaceAll(RegExp(r'[\s().-]'), '');
    if (!_ready || !hasNumber || problem == AccountProblem.phoneBanned) {
      return;
    }
    _dropTyped();
    final attempt = _typed = app.source.signIn(account: again?.account);
    await _ask(attempt, () => attempt.sendCode(number));
  }

  Future<void> submitCode() async {
    final attempt = _typed;
    final text = code.text.trim();
    if (attempt == null || !_ready || text.isEmpty) return;
    await _ask(attempt, () => attempt.submitCode(text));
  }

  Future<void> resendCode() async {
    final attempt = _typed;
    if (attempt == null || !_ready || (resendAt?.isAfter(now()) ?? false)) {
      return;
    }
    await _ask(attempt, attempt.resendCode);
  }

  Future<void> submitPassword() async {
    final attempt = _typed;
    final text = password.text;
    if (attempt == null || !_ready || text.isEmpty) return;
    await _ask(attempt, () => attempt.submitPassword(text));
  }

  /// The button of a strip: the same request again.
  Future<void> retry() async {
    switch (step) {
      case AccountStep.phone:
        await sendCode();
      case AccountStep.code:
        await submitCode();
      case AccountStep.password:
        await submitPassword();
      case AccountStep.qr:
        if (waiting || keyring != true) return;
        _startScan();
        _changed();
      case AccountStep.pay || AccountStep.email:
    }
  }

  Future<void> _ask(
    TelegramSignIn attempt,
    Future<SignInStep> Function() call,
  ) async {
    busy = true;
    _quiet();
    _changed();
    final run = _run;
    final answer = await call();
    // A sign-in that is done must be kept, also when the page has gone:
    // dropping it would leave a session nobody has.
    if (answer case SignInDone(:final user, :final login?)) {
      await _save(user, login);
      return;
    }
    // The source signs somebody else out itself; only this tells if it worked.
    final left =
        answer is SignInFailed &&
        answer.failure.kind == TelegramFailureKind.otherAccount &&
        await attempt.cancel();
    if (run != _run || attempt != _typed) return;
    busy = false;
    _on(answer);
    sessionRemains = left;
    _changed();
  }

  void _quiet() {
    problem = null;
    sessionRemains = false;
    retryAt = null;
    _wait?.cancel();
  }

  /// Shows again the limit the step is still under.
  void _limited() {
    final until = _limits[step];
    if (until == null || !until.isAfter(now())) return;
    problem = AccountProblem.flood;
    retryAt = until;
    _wait?.cancel();
    _wait = _at(until, now, () {
      problem = null;
      retryAt = null;
    });
  }

  void _on(SignInStep answer) {
    switch (answer) {
      case SignInCode():
        sent = answer;
        step = AccountStep.code;
        code.clear();
        _countResend(answer.wait);
      case SignInPassword(:final hint):
        this.hint = hint;
        step = AccountStep.password;
        code.clear();
      case SignInFailed(:final failure):
        _fail(failure);
      case SignInQr() || SignInDone():
    }
  }

  void _countResend(int? seconds) {
    _tick?.cancel();
    resendAt = null;
    if (seconds == null || seconds <= 0) return;
    final until = resendAt = now().add(Duration(seconds: seconds));
    // Each second: the button counts down.
    _tick = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!now().isBefore(until)) {
        timer.cancel();
        resendAt = null;
      }
      _changed();
    });
  }

  void _fail(TelegramFailure failure) {
    final kind = failure.kind;
    switch (kind) {
      case TelegramFailureKind.busy:
        return;
      case TelegramFailureKind.paymentRequired:
        step = AccountStep.pay;
        return;
      case TelegramFailureKind.emailRequired:
        step = AccountStep.email;
        return;
      case TelegramFailureKind.notKept || TelegramFailureKind.closed:
        _toFirst();
      default:
    }
    problem = switch (kind) {
      TelegramFailureKind.phoneInvalid => AccountProblem.phoneInvalid,
      TelegramFailureKind.phoneBanned => AccountProblem.phoneBanned,
      TelegramFailureKind.noAccount => AccountProblem.noAccount,
      TelegramFailureKind.codeInvalid => AccountProblem.codeWrong,
      TelegramFailureKind.codeExpired => AccountProblem.codeExpired,
      TelegramFailureKind.passwordInvalid => AccountProblem.passwordWrong,
      TelegramFailureKind.tryAgain => AccountProblem.passwordAgain,
      TelegramFailureKind.tooManyAttempts when step == AccountStep.password =>
        AccountProblem.tooManyPasswords,
      TelegramFailureKind.tooManyAttempts ||
      TelegramFailureKind.rateLimited => AccountProblem.flood,
      TelegramFailureKind.network ||
      TelegramFailureKind.timeout => AccountProblem.offline,
      TelegramFailureKind.appOutdated ||
      TelegramFailureKind.unknownPasswordAlgorithm => AccountProblem.tooOld,
      TelegramFailureKind.frozen => AccountProblem.frozen,
      TelegramFailureKind.otherAccount => AccountProblem.otherAccount,
      TelegramFailureKind.notKept => AccountProblem.sessionLeft,
      _ => AccountProblem.unknown,
    };
    if (problem == AccountProblem.passwordAgain) password.clear();
    // Boxes show no cursor to correct a digit at: the code is typed anew.
    if (sent?.kind == CodeKind.digits &&
        (problem == AccountProblem.codeWrong ||
            problem == AccountProblem.codeExpired)) {
      code.clear();
    }
    if (problem == AccountProblem.codeExpired) {
      _tick?.cancel();
      resendAt = null;
    }
    if (problem == AccountProblem.flood && failure.seconds > 0) {
      _limits[step] = now().add(Duration(seconds: failure.seconds));
      _limited();
    }
  }

  Future<void> _save(TgUser user, TelegramLogin login) async {
    busy = true;
    saving = true;
    _quiet();
    _showLink(null);
    code.clear();
    password.clear();
    _changed();
    AccountProblem? failed;
    try {
      if (again case final again?) {
        if (await app.signInAgain(again.uid, login.auth)) {
          saved = (uid: again.uid, name: again.name, existing: true);
          app.say((s) => s.signedInAgain(again.name));
        } else {
          failed = AccountProblem.otherAccount;
        }
      } else {
        final added = saved = await app.addAccount(login.auth, user.name);
        final left = sessionMayRemain[login.auth] ?? false;
        app.say(
          added.existing
              ? (s) => left
                    ? '${s.accountThere(added.name)}. ${s.sessionLeft}'
                    : s.accountThere(added.name)
              : (s) => s.signedIn,
        );
      }
    } on SourceError catch (error) {
      failed = error.loginStoreUnavailable
          ? AccountProblem.keyring
          : AccountProblem.notSaved;
    } on Object {
      failed = AccountProblem.notSaved;
    }
    final left = sessionMayRemain[login.auth] ?? false;
    if (failed != null && _page == null) {
      app.say(
        (s) => left ? '${s.notSavedTitle}. ${s.sessionLeft}' : s.notSavedTitle,
      );
    }
    if (_disposed) return;
    saving = false;
    busy = false;
    if (failed != null) {
      // This attempt is over: the next try needs a new code.
      _toFirst();
      problem = failed;
      sessionRemains = left;
    }
    _changed();
  }

  void _toFirst() {
    final qr = _first == AccountStep.qr;
    _toPhone();
    if (qr) step = AccountStep.qr;
  }

  /// Back to the number, which stays: the attempt after it is given up.
  void _toPhone() {
    _run++;
    _stopScan();
    _dropTyped();
    _quiet();
    busy = false;
    step = AccountStep.phone;
    from = null;
  }

  void usePhone() {
    if (saving) return;
    _toPhone();
    _limited();
    _changed();
  }

  /// The code step, if any, stays behind the QR code.
  void useQr() {
    if (saving) return;
    from = step == AccountStep.pay || step == AccountStep.email ? null : step;
    step = AccountStep.qr;
    _quiet();
    _limited();
    if (keyring == true && !waiting) _startScan();
    _changed();
  }

  bool get canPop =>
      saving ||
      switch (step) {
        AccountStep.phone => !desktop,
        AccountStep.qr => from == null,
        _ => false,
      };

  void back() {
    if (canPop) return;
    switch (step) {
      case AccountStep.qr:
        _stopScan();
        _quiet();
        step = from!;
        from = null;
        _limited();
        _changed();
      case AccountStep.phone:
        // A number on its way would open the code step over the QR code.
        _toPhone();
        useQr();
        from = null;
      default:
        usePhone();
    }
  }

  void _startScan() {
    _stopScan();
    _quiet();
    scanning = true;
    final attempt = _scan = app.source.signIn(account: again?.account);
    _events = attempt.qr().listen((answer) => _scanned(attempt, answer));
  }

  void _scanned(TelegramSignIn attempt, SignInStep answer) {
    if (answer case SignInDone(:final user, :final login?)) {
      scanning = false;
      unawaited(_save(user, login));
      return;
    }
    if (attempt != _scan) return;
    if (answer case SignInQr(:final link, :final left)) {
      _showLink(link, left);
    } else {
      _showLink(null);
      scanning = false;
      if (answer is SignInPassword) {
        // This attempt goes on; a code asked for earlier is given up.
        _scan = null;
        _dropTyped();
        _typed = attempt;
        from = null;
      }
      _on(answer);
      // Somebody else scanned: a new code for the right one.
      if (problem == AccountProblem.otherAccount && step == AccountStep.qr) {
        _startScan();
        problem = AccountProblem.otherAccount;
        unawaited(
          attempt.cancel().then((left) {
            if (!left || problem != AccountProblem.otherAccount) return;
            sessionRemains = true;
            _changed();
          }),
        );
      }
    }
    _changed();
  }

  /// Also counts anew for a link equal to the last one.
  void _showLink(String? link, [Duration? left]) {
    _count?.cancel();
    this.link = link;
    _linkUntil = left == null ? null : now().add(left);
    if (left == null) return;
    _count = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (linkSeconds == 0) timer.cancel();
      _changed();
    });
  }

  void _stopScan() {
    if (_scan case final attempt?) unawaited(_giveUp(attempt));
    _scan = null;
    unawaited(_events?.cancel());
    _events = null;
    _showLink(null);
    scanning = false;
  }

  void _dropTyped() {
    if (_typed case final attempt?) unawaited(_giveUp(attempt));
    _typed = null;
    _tick?.cancel();
    resendAt = null;
    sent = null;
    hint = null;
    _limits
      ..remove(AccountStep.code)
      ..remove(AccountStep.password);
    code.clear();
    password.clear();
  }

  Future<void> _giveUp(TelegramSignIn attempt) async {
    if (await attempt.cancel()) app.say((s) => s.sessionLeft);
  }

  Future<void> openLink(Uri url) => _once(() => app.openLink(url));

  /// Nothing typed or shown stays. Does not wait for Telegram, and tells no
  /// listener: the page is going. A session being kept is still kept. Nothing
  /// happens when another page than [page] shows.
  void leave([Object? page]) {
    if (page != null && page != _page) return;
    _run++;
    _page = null;
    _stopScan();
    _dropTyped();
    _quiet();
    phone.clear();
    if (!saving) busy = false;
    step = _first;
    from = null;
    keyring = null;
  }

  @override
  void dispose() {
    _disposed = true;
    leave();
    phone.dispose();
    code.dispose();
    password.dispose();
    super.dispose();
  }
}
