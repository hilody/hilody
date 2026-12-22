import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/hilody_bootstrap.dart';
import 'package:hilody/src/fonts/data/font_registrar.dart';
import 'package:hilody/src/platform/data/system_accent/android_system_accent.dart';
import 'package:hilody/src/platform/data/system_accent/dbus_portal_accent_source.dart';
import 'package:hilody/src/platform/data/system_accent/linux_system_accent.dart';
import 'package:hilody/src/platform/data/system_accent/system_accent_holder.dart';
import 'package:hilody/src/platform/data/system_accent/unsupported_system_accent.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/domain/system_accent.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/system_accent_provider.dart';
import 'package:logging/logging.dart';

import '../database/support/test_db.dart';
import '../support/fake_system_accent.dart';
import '../support/memory_settings_store.dart';
import '../support/test_app_paths.dart';

class _TestHolder extends SystemAccentHolder {
  _TestHolder();
  int stopped = 0;

  @override
  Future<void> refresh() async {}

  @override
  Future<void> stopWatching() async {
    stopped++;
  }
}

class _FakeDBusClient extends DBusClient {
  _FakeDBusClient({this.onCallMethod, this.onClose})
    : super(DBusAddress.unix(dir: Directory.systemTemp));

  Future<DBusMethodSuccessResponse> Function(
    String? destination,
    DBusObjectPath path,
    String? interface,
    String name,
    Iterable<DBusValue> values,
    DBusSignature? replySignature,
  )?
  onCallMethod;

  Future<void> Function()? onClose;

  int callCount = 0;
  int readOneCount = 0;
  int addMatchCount = 0;
  int removeMatchCount = 0;
  int closeCount = 0;
  bool closed = false;

  @override
  Future<DBusMethodSuccessResponse> callMethod({
    String? destination,
    required DBusObjectPath path,
    String? interface,
    required String name,
    Iterable<DBusValue> values = const [],
    DBusSignature? replySignature,
    bool noReplyExpected = false,
    bool noAutoStart = false,
    bool allowInteractiveAuthorization = false,
  }) {
    callCount++;
    if (name == 'ReadOne') readOneCount++;
    if (name == 'AddMatch') addMatchCount++;
    if (name == 'RemoveMatch') removeMatchCount++;
    final handler = onCallMethod;
    if (handler != null) {
      return handler(
        destination,
        path,
        interface,
        name,
        values,
        replySignature,
      );
    }
    if (name == 'GetNameOwner') {
      return Future.value(
        DBusMethodSuccessResponse(const [DBusString(':1.42')]),
      );
    }
    if (name == 'AddMatch' || name == 'RemoveMatch') {
      return Future.value(DBusMethodSuccessResponse());
    }
    return Future.value(DBusMethodSuccessResponse());
  }

  @override
  Future<void> close() async {
    closeCount++;
    final handler = onClose;
    if (handler != null) {
      await handler();
    }
    closed = true;
  }
}

DBusMethodSuccessResponse _rgbReply(double r, double g, double b) =>
    DBusMethodSuccessResponse([
      DBusVariant(DBusStruct([DBusDouble(r), DBusDouble(g), DBusDouble(b)])),
    ]);

DBusMethodResponseException _dbusError(String errorName) =>
    DBusMethodResponseException(DBusMethodErrorResponse(errorName));

/// Fake signal stream that mirrors dbus 0.8.0's DBusSignalStream (never emits
/// onDone when the client closes) and can also deliver a late signal to the
/// captured listener callback after cancel to test stale-session guards.
class _FakeSignalStream extends Stream<DBusSignal> {
  int listenCount = 0;
  int cancelCount = 0;
  void Function(DBusSignal)? _lastOnData;
  final _controller = StreamController<DBusSignal>.broadcast();

  void emit(DBusSignal signal) {
    if (!_controller.isClosed) _controller.add(signal);
  }

  void emitError(Object error, [StackTrace? stackTrace]) {
    if (!_controller.isClosed) _controller.addError(error, stackTrace);
  }

  void emitLateAfterCancel(DBusSignal signal) {
    _lastOnData?.call(signal);
  }

  @override
  StreamSubscription<DBusSignal> listen(
    void Function(DBusSignal event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    listenCount++;
    _lastOnData = onData;
    final inner = _controller.stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
    return _CountingSubscription<DBusSignal>(
      inner,
      onCancel: () => cancelCount++,
    );
  }
}

class _CountingSubscription<T> implements StreamSubscription<T> {
  _CountingSubscription(this._inner, {required this.onCancel});

  final StreamSubscription<T> _inner;
  final void Function() onCancel;
  bool _cancelled = false;

  @override
  Future<void> cancel() {
    if (!_cancelled) {
      _cancelled = true;
      onCancel();
    }
    return _inner.cancel();
  }

  @override
  void onData(void Function(T data)? handleData) => _inner.onData(handleData);

  @override
  void onDone(void Function()? handleDone) => _inner.onDone(handleDone);

  @override
  void onError(Function? handleError) => _inner.onError(handleError);

  @override
  void pause([Future<void>? resumeSignal]) => _inner.pause(resumeSignal);

  @override
  void resume() => _inner.resume();

  @override
  bool get isPaused => _inner.isPaused;

  @override
  Future<E> asFuture<E>([E? futureValue]) => _inner.asFuture<E>(futureValue);
}

DBusSignal _rgbSignal(double r, double g, double b) => _settingChanged([
  const DBusString(portalAppearanceNamespace),
  const DBusString(portalAccentColorKey),
  DBusVariant(DBusStruct([DBusDouble(r), DBusDouble(g), DBusDouble(b)])),
]);

class _FakePortalSource implements PortalAccentSource {
  _FakePortalSource({this.onRead, this.onClose, this.onCancelChanges});

  Future<PortalAccentReadResult> Function()? onRead;
  final Future<void> Function()? onClose;
  final Future<void> Function()? onCancelChanges;

  int readCount = 0;
  int listenCount = 0;
  int cancelCount = 0;
  int closeCount = 0;
  final _changes = StreamController<PortalAccentValue>.broadcast();

  void setOnRead(Future<PortalAccentReadResult> Function() next) {
    onRead = next;
  }

  void emitSignal(PortalAccentValue value) => _changes.add(value);

  void emitSignalError(Object error) => _changes.addError(error);

  @override
  Future<PortalAccentReadResult> read() {
    readCount++;
    final handler = onRead;
    if (handler == null) {
      return Future.value(const PortalAccentNotFound());
    }
    return handler();
  }

  @override
  Stream<PortalAccentValue> get changes => Stream.multi((controller) {
    listenCount++;
    final sub = _changes.stream.listen(
      controller.add,
      onError: controller.addError,
      onDone: controller.close,
    );
    controller.onCancel = () {
      cancelCount++;
      unawaited(sub.cancel());
      return onCancelChanges?.call();
    };
  });

  @override
  Future<void> close() async {
    closeCount++;
    await onClose?.call();
    if (!_changes.isClosed) {
      await _changes.close();
    }
  }
}

class _FakeNetworkCost implements NetworkCost {
  @override
  NetworkCostLevel get current => NetworkCostLevel.unmetered;

  @override
  Stream<NetworkCostLevel> get changes => const Stream.empty();

  @override
  Future<void> dispose() async {}
}

class _SilentSocketServer {
  _SilentSocketServer._(this._server) {
    _server.listen((socket) {
      openConnections++;
      final eof = Completer<void>();
      eofs.add(eof);
      acceptedCount++;
      _notifyAcceptWaiters();
      // Intentionally never answer D-Bus auth or Hello.
      socket.listen(
        (_) {},
        onDone: () {
          openConnections--;
          unawaited(socket.close());
          if (!eof.isCompleted) eof.complete();
        },
        onError: (Object error, StackTrace stackTrace) {
          openConnections--;
          unawaited(socket.close());
          if (!eof.isCompleted) eof.completeError(error, stackTrace);
        },
      );
    });
  }

  static Future<_SilentSocketServer> bindLoopback() async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    return _SilentSocketServer._(server);
  }

  static Future<_SilentSocketServer> bindUnix(String socketPath) async {
    final server = await ServerSocket.bind(
      InternetAddress(socketPath, type: InternetAddressType.unix),
      0,
    );
    return _SilentSocketServer._(server);
  }

  final ServerSocket _server;
  final List<Completer<void>> eofs = [];
  final List<(int target, Completer<void> completer)> _acceptWaiters = [];
  int acceptedCount = 0;
  int openConnections = 0;

  int get port => _server.port;

  Future<void> waitForAccepts(
    int count, {
    Duration timeout = const Duration(seconds: 10),
  }) {
    if (acceptedCount >= count) return Future.value();
    final completer = Completer<void>();
    _acceptWaiters.add((count, completer));
    return completer.future.timeout(timeout);
  }

  Future<void> waitForAllEofs({
    required int expectedCount,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    await waitForAccepts(expectedCount, timeout: timeout);
    expect(eofs.length, expectedCount);
    await Future.wait(eofs.map((c) => c.future.timeout(timeout)));
  }

  void _notifyAcceptWaiters() {
    _acceptWaiters.removeWhere((entry) {
      final (target, completer) = entry;
      if (acceptedCount >= target) {
        if (!completer.isCompleted) completer.complete();
        return true;
      }
      return false;
    });
  }

  Future<void> close() => _server.close();
}

class _ThrowingValuesSignal extends DBusSignal {
  _ThrowingValuesSignal(this._error)
    : super(
        sender: portalBusName,
        path: DBusObjectPath(portalObjectPath),
        interface: portalSettingsInterface,
        name: 'SettingChanged',
        values: const [],
      );

  final Object _error;

  @override
  List<DBusValue> get values => throw _error;
}

DBusSignal _settingChanged(List<DBusValue> values) => DBusSignal(
  sender: portalBusName,
  path: DBusObjectPath(portalObjectPath),
  interface: portalSettingsInterface,
  name: 'SettingChanged',
  values: values,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('domain & SystemAccentHolder', () {
    test('normalizeOpaqueArgb forces alpha to 0xFF including signed 32-bit ints', () {
      expect(normalizeOpaqueArgb(0x00112233), 0xFF112233);
      expect(normalizeOpaqueArgb(0x80112233), 0xFF112233);
      expect(normalizeOpaqueArgb(0xFFABCDEF), 0xFFABCDEF);
      expect(normalizeOpaqueArgb(0x00000000), 0xFF000000);
      // Kotlin Int `0xFF112233.toInt()` arrives as signed negative 32-bit int.
      final signedNative = 0xFF112233.toSigned(32);
      expect(signedNative, isNegative);
      expect(normalizeOpaqueArgb(signedNative), 0xFF112233);
    });

    test('SystemAccentState and PortalAccentColor normalize alpha (including signed ints) and compare by value', () {
      final a = SystemAccentAvailable(0x00445566);
      final b = SystemAccentAvailable(0xFF445566);
      final signedAvailable = SystemAccentAvailable(0xFF445566.toSigned(32));
      expect(a.argb, 0xFF445566);
      expect(signedAvailable.argb, 0xFF445566);
      expect(a, b);
      expect(a, signedAvailable);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(SystemAccentAvailable(0xFF445567)));

      final portalA = PortalAccentColor(0x00445566);
      final portalB = PortalAccentColor(0xFF445566.toSigned(32));
      expect(portalA.argb, 0xFF445566);
      expect(portalB.argb, 0xFF445566);
      expect(portalA, portalB);
      expect(portalA.hashCode, portalB.hashCode);

      // Non-const instances verify == and hashCode beyond const canonicalization.
      expect(SystemAccentPending(), SystemAccentPending());
      expect(SystemAccentPending().hashCode, SystemAccentPending().hashCode);
      expect(
        SystemAccentUnavailable(SystemAccentUnavailableReason.unsupported),
        SystemAccentUnavailable(SystemAccentUnavailableReason.unsupported),
      );
      expect(
        SystemAccentUnavailable(SystemAccentUnavailableReason.unsupported),
        isNot(
          SystemAccentUnavailable(SystemAccentUnavailableReason.needsAndroid12),
        ),
      );
    });

    test(
      'holder deduplicates updates and ignores writes after dispose',
      () async {
        final holder = _TestHolder();
        final seen = <SystemAccentState>[];
        final done = holder.changes.listen(seen.add).asFuture<void>();
        expect(holder.current, const SystemAccentPending());

        holder.update(const SystemAccentPending());
        holder.update(SystemAccentAvailable(0xFF112233));
        holder.update(SystemAccentAvailable(0x00112233));
        holder.update(
          const SystemAccentUnavailable(
            SystemAccentUnavailableReason.unsupported,
          ),
        );
        await pumpEventQueue();

        expect(seen, [
          SystemAccentAvailable(0xFF112233),
          const SystemAccentUnavailable(
            SystemAccentUnavailableReason.unsupported,
          ),
        ]);

        await holder.dispose();
        await holder.dispose();
        holder.update(SystemAccentAvailable(0xFF998877));
        await done;

        expect(holder.stopped, 1);
        expect(holder.isDisposed, isTrue);
        expect(
          holder.current,
          const SystemAccentUnavailable(
            SystemAccentUnavailableReason.unsupported,
          ),
        );
      },
    );

    testWidgets(
      'holder dispose completes without hanging when a changes listener is paused (fakeAsync)',
      (tester) async {
        final holder = _TestHolder();
        var doneSeen = false;
        final sub = holder.changes.listen(
          (_) {},
          onDone: () => doneSeen = true,
        );
        sub.pause();

        var disposed = false;
        unawaited(holder.dispose().then((_) => disposed = true));
        await tester.pump();

        expect(disposed, isTrue);
        expect(holder.stopped, 1);
        expect(doneSeen, isFalse);

        // Resuming the paused listener delivers the pending done event.
        sub.resume();
        await tester.pump();
        expect(doneSeen, isTrue);
        unawaited(sub.cancel());
      },
    );
  });

  group('AndroidSystemAccent', () {
    const method = MethodChannel('test/system_accent');
    const events = EventChannel('test/system_accent/events');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    late int methodCalls;
    late int eventListens;
    late int eventCancels;
    MockStreamHandlerEventSink? sink;

    setUp(() {
      methodCalls = 0;
      eventListens = 0;
      eventCancels = 0;
      sink = null;
      messenger.setMockMethodCallHandler(method, null);
      messenger.setMockStreamHandler(events, null);
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(method, null);
      messenger.setMockStreamHandler(events, null);
    });

    void attachEventStream({Object? initialEvent}) {
      messenger.setMockStreamHandler(
        events,
        MockStreamHandler.inline(
          onListen: (arguments, s) {
            eventListens++;
            sink = s;
            if (initialEvent != null) s.success(initialEvent);
          },
          onCancel: (arguments) {
            eventCancels++;
            sink = null;
          },
        ),
      );
    }

    test('parseAndroidSystemAccent handles valid payloads, signed ints, alpha and malformed input', () {
      expect(
        parseAndroidSystemAccent({'argb': 0xFF123456, 'reason': null}),
        SystemAccentAvailable(0xFF123456),
      );
      expect(
        parseAndroidSystemAccent({'argb': 0x00123456}),
        SystemAccentAvailable(0xFF123456),
      );
      expect(
        parseAndroidSystemAccent({
          'argb': 0xFFABCDEF.toSigned(32),
          'reason': null,
        }),
        SystemAccentAvailable(0xFFABCDEF),
      );
      expect(
        parseAndroidSystemAccent({'argb': null, 'reason': 'needsAndroid12'}),
        const SystemAccentUnavailable(
          SystemAccentUnavailableReason.needsAndroid12,
        ),
      );
      expect(
        parseAndroidSystemAccent({'argb': null, 'reason': 'unsupported'}),
        const SystemAccentUnavailable(
          SystemAccentUnavailableReason.unsupported,
        ),
      );

      for (final bad in <Object?>[
        null,
        'unsupported',
        123,
        <String, Object?>{},
        {'argb': '0xFF112233', 'reason': null},
        {'argb': 0xFF112233, 'reason': 'unsupported'},
        {'argb': null, 'reason': 'unknownReason'},
        {'argb': null, 'reason': 42},
      ]) {
        expect(parseAndroidSystemAccent(bad), isNull, reason: '$bad');
      }
    });

    test('probes MethodChannel first, then subscribes to EventChannel and deduplicates', () async {
      messenger.setMockMethodCallHandler(method, (call) async {
        methodCalls++;
        expect(call.method, 'getSystemAccent');
        return {'argb': 0xFF224466.toSigned(32), 'reason': null};
      });
      attachEventStream(
        initialEvent: {'argb': 0xFF224466.toSigned(32), 'reason': null},
      );

      final accent = AndroidSystemAccent(method: method, events: events);
      addTearDown(accent.dispose);
      final seen = <SystemAccentState>[];
      accent.changes.listen(seen.add);

      await pumpEventQueue();
      expect(methodCalls, 1);
      expect(eventListens, 1);
      expect(accent.current, SystemAccentAvailable(0xFF224466));

      // Duplicate and malformed events are ignored; real changes propagate.
      sink!.success({'argb': 0x00224466, 'reason': null});
      sink!.success('malformed');
      sink!.success({'argb': 0xFF88AA22.toSigned(32), 'reason': null});
      sink!.error(code: 'transient', message: 'ignore');
      await pumpEventQueue();

      expect(seen, [
        SystemAccentAvailable(0xFF224466),
        SystemAccentAvailable(0xFF88AA22),
      ]);
      expect(accent.current, SystemAccentAvailable(0xFF88AA22));
    });

    test('maps needsAndroid12 and unsupported from MethodChannel', () async {
      messenger.setMockMethodCallHandler(method, (_) async {
        return {'argb': null, 'reason': 'needsAndroid12'};
      });
      attachEventStream();

      final oldAndroid = AndroidSystemAccent(method: method, events: events);
      addTearDown(oldAndroid.dispose);
      await pumpEventQueue();
      expect(
        oldAndroid.current,
        const SystemAccentUnavailable(
          SystemAccentUnavailableReason.needsAndroid12,
        ),
      );

      messenger.setMockMethodCallHandler(method, (_) async {
        return {'argb': null, 'reason': 'unsupported'};
      });
      final oemUnsupported = AndroidSystemAccent(
        method: method,
        events: events,
      );
      addTearDown(oemUnsupported.dispose);
      await pumpEventQueue();
      expect(
        oemUnsupported.current,
        const SystemAccentUnavailable(
          SystemAccentUnavailableReason.unsupported,
        ),
      );
    });

    test('MissingPluginException stays Pending without FlutterError and recovers on refresh', () async {
      final reportedErrors = <FlutterErrorDetails>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = reportedErrors.add;
      addTearDown(() => FlutterError.onError = previousOnError);

      // No mock handlers registered -> MissingPluginException.
      final accent = AndroidSystemAccent(method: method, events: events);
      addTearDown(accent.dispose);
      await pumpEventQueue();

      expect(accent.current, const SystemAccentPending());
      expect(eventListens, 0);
      expect(reportedErrors, isEmpty);

      // Native Activity attaches later; refresh() probes and starts listening.
      messenger.setMockMethodCallHandler(method, (_) async {
        methodCalls++;
        return {'argb': 0xFF336699, 'reason': null};
      });
      attachEventStream();

      await accent.refresh();
      await pumpEventQueue();

      expect(accent.current, SystemAccentAvailable(0xFF336699));
      expect(eventListens, 1);
      expect(reportedErrors, isEmpty);

      sink!.success({'argb': 0xFF4477AA, 'reason': null});
      await pumpEventQueue();
      expect(accent.current, SystemAccentAvailable(0xFF4477AA));
    });

    test('PlatformException keeps Pending or existing Available and recovers on refresh', () async {
      var shouldFail = true;
      messenger.setMockMethodCallHandler(method, (_) async {
        if (shouldFail) throw PlatformException(code: 'busy');
        return {'argb': 0xFF556677, 'reason': null};
      });
      attachEventStream();

      final accent = AndroidSystemAccent(method: method, events: events);
      addTearDown(accent.dispose);
      await pumpEventQueue();
      expect(accent.current, const SystemAccentPending());
      expect(eventListens, 0);

      shouldFail = false;
      await accent.refresh();
      await pumpEventQueue();
      expect(accent.current, SystemAccentAvailable(0xFF556677));

      // A later transient failure does not erase the known Available state.
      shouldFail = true;
      await accent.refresh();
      await pumpEventQueue();
      expect(accent.current, SystemAccentAvailable(0xFF556677));
    });

    test(
      'dispose cancels EventChannel subscription and ignores late replies',
      () async {
        final completer = Completer<Object?>();
        messenger.setMockMethodCallHandler(method, (_) => completer.future);
        attachEventStream();

        final pending = AndroidSystemAccent(method: method, events: events);
        await pending.dispose();
        completer.complete({'argb': 0xFF112233, 'reason': null});
        await pumpEventQueue();
        expect(pending.current, const SystemAccentPending());
        expect(eventListens, 0);

        messenger.setMockMethodCallHandler(method, (_) async {
          return {'argb': 0xFF112233, 'reason': null};
        });
        final active = AndroidSystemAccent(method: method, events: events);
        await pumpEventQueue();
        expect(eventListens, 1);
        await active.dispose();
        await pumpEventQueue();
        expect(eventCancels, 1);
      },
    );

    test('live event arriving while refresh probe is in-flight is not overwritten by stale probe reply', () async {
      final secondProbe = Completer<Object?>();
      var probeCount = 0;
      messenger.setMockMethodCallHandler(method, (_) {
        probeCount++;
        if (probeCount == 1) {
          return Future.value({'argb': 0xFF111111, 'reason': null});
        }
        return secondProbe.future;
      });
      attachEventStream();

      final accent = AndroidSystemAccent(method: method, events: events);
      addTearDown(accent.dispose);
      await pumpEventQueue();
      expect(accent.current, SystemAccentAvailable(0xFF111111));
      expect(sink, isNotNull);

      // Start a refresh whose probe reply stays in-flight.
      final refreshFuture = accent.refresh();
      await pumpEventQueue();

      // Live event updates color before the probe returns.
      sink!.success({'argb': 0xFF222222, 'reason': null});
      await pumpEventQueue();
      expect(accent.current, SystemAccentAvailable(0xFF222222));

      // Stale probe reply must not overwrite the newer live event.
      secondProbe.complete({'argb': 0xFF111111, 'reason': null});
      await refreshFuture;
      expect(accent.current, SystemAccentAvailable(0xFF222222));
    });
  });

  group('Linux Portal parsers', () {
    test('parsePortalAccentRgb handles valid, boundary, out-of-range, non-finite and wrong length', () {
      expect(
        parsePortalAccentRgb([0.2, 0.4, 0.6]),
        PortalAccentColor(0xFF336699),
      );
      expect(
        parsePortalAccentRgb([0.0, 0.0, 0.0]),
        PortalAccentColor(0xFF000000),
      );
      expect(
        parsePortalAccentRgb([1.0, 1.0, 1.0]),
        PortalAccentColor(0xFFFFFFFF),
      );
      expect(
        parsePortalAccentRgb([1.0, 0.0, 0.5]),
        PortalAccentColor(0xFFFF0080),
      );

      for (final unset in [
        [-0.1, 0.5, 0.5],
        [0.5, 1.1, 0.5],
        [-1.0, -1.0, -1.0],
        [double.nan, 0.5, 0.5],
        [0.5, double.infinity, 0.5],
        [0.5, 0.5, double.negativeInfinity],
      ]) {
        expect(
          parsePortalAccentRgb(unset),
          const PortalAccentUnset(),
          reason: '$unset',
        );
      }

      expect(parsePortalAccentRgb(const []), isNull);
      expect(parsePortalAccentRgb(const [0.5, 0.5]), isNull);
      expect(parsePortalAccentRgb(const [0.1, 0.2, 0.3, 0.4]), isNull);
    });

    test('parsePortalAccentValue validates DBus runtime types without unsafe casts', () {
      final valid = DBusVariant(
        DBusStruct(const [DBusDouble(0.0), DBusDouble(0.5), DBusDouble(1.0)]),
      );
      expect(parsePortalAccentValue(valid), PortalAccentColor(0xFF0080FF));

      final unset = DBusVariant(
        DBusStruct(const [
          DBusDouble(-1.0),
          DBusDouble(-1.0),
          DBusDouble(-1.0),
        ]),
      );
      expect(parsePortalAccentValue(unset), const PortalAccentUnset());

      for (final bad in <DBusValue>[
        const DBusString('not a struct'),
        const DBusVariant(DBusString('wrong inner')),
        DBusVariant(DBusStruct(const [DBusDouble(0.2), DBusDouble(0.4)])),
        DBusVariant(
          DBusStruct(const [DBusDouble(0.2), DBusInt32(1), DBusDouble(0.6)]),
        ),
      ]) {
        expect(parsePortalAccentValue(bad), isNull, reason: '$bad');
      }
    });

    test('parsePortalSettingChangedSignal filters namespace/key and rejects wrong types', () {
      final validSignal = _settingChanged([
        const DBusString(portalAppearanceNamespace),
        const DBusString(portalAccentColorKey),
        DBusVariant(
          DBusStruct(const [DBusDouble(1.0), DBusDouble(0.0), DBusDouble(0.0)]),
        ),
      ]);
      expect(
        parsePortalSettingChangedSignal(validSignal),
        PortalAccentColor(0xFFFF0000),
      );

      final unsetSignal = _settingChanged([
        const DBusString(portalAppearanceNamespace),
        const DBusString(portalAccentColorKey),
        DBusVariant(
          DBusStruct(const [DBusDouble(2.0), DBusDouble(0.0), DBusDouble(0.0)]),
        ),
      ]);
      expect(
        parsePortalSettingChangedSignal(unsetSignal),
        const PortalAccentUnset(),
      );

      final otherKey = _settingChanged([
        const DBusString(portalAppearanceNamespace),
        const DBusString('color-scheme'),
        const DBusVariant(DBusUint32(1)),
      ]);
      expect(parsePortalSettingChangedSignal(otherKey), isNull);

      final otherKeyValidRgb = _settingChanged([
        const DBusString(portalAppearanceNamespace),
        const DBusString('other-color'),
        DBusVariant(
          DBusStruct(const [DBusDouble(0.1), DBusDouble(0.2), DBusDouble(0.3)]),
        ),
      ]);
      expect(parsePortalSettingChangedSignal(otherKeyValidRgb), isNull);

      final otherNamespace = _settingChanged([
        const DBusString('org.example.other'),
        const DBusString(portalAccentColorKey),
        DBusVariant(
          DBusStruct(const [DBusDouble(0.1), DBusDouble(0.2), DBusDouble(0.3)]),
        ),
      ]);
      expect(parsePortalSettingChangedSignal(otherNamespace), isNull);

      // Malformed length and runtime types must return null, never throw.
      for (final bad in [
        _settingChanged(const [DBusString(portalAppearanceNamespace)]),
        _settingChanged([
          const DBusString(portalAppearanceNamespace),
          const DBusString(portalAccentColorKey),
          const DBusVariant(DBusUint32(1)),
          const DBusString('extra'),
        ]),
        _settingChanged([
          const DBusInt32(1),
          const DBusString(portalAccentColorKey),
          DBusVariant(
            DBusStruct(const [
              DBusDouble(0.1),
              DBusDouble(0.2),
              DBusDouble(0.3),
            ]),
          ),
        ]),
        _settingChanged([
          const DBusString(portalAppearanceNamespace),
          const DBusBoolean(true),
          DBusVariant(
            DBusStruct(const [
              DBusDouble(0.1),
              DBusDouble(0.2),
              DBusDouble(0.3),
            ]),
          ),
        ]),
        _settingChanged(const [
          DBusString(portalAppearanceNamespace),
          DBusString(portalAccentColorKey),
          DBusString('not a variant'),
        ]),
      ]) {
        expect(parsePortalSettingChangedSignal(bad), isNull, reason: '$bad');
      }
    });

    test('isDefinitivePortalAccentError distinguishes permanent vs transient errors', () {
      for (final name in [
        'org.freedesktop.portal.Error.NotFound',
        'org.freedesktop.DBus.Error.UnknownMethod',
        'org.freedesktop.DBus.Error.UnknownInterface',
        'org.freedesktop.DBus.Error.UnknownObject',
        'org.freedesktop.DBus.Error.ServiceUnknown',
      ]) {
        expect(isDefinitivePortalAccentError(name), isTrue, reason: name);
      }
      for (final name in [
        'org.freedesktop.DBus.Error.Timeout',
        'org.freedesktop.DBus.Error.NoReply',
        'org.freedesktop.DBus.Error.Failed',
      ]) {
        expect(isDefinitivePortalAccentError(name), isFalse, reason: name);
      }
    });

    test('DBusPortalAccentSource treats malformed or empty ReadOne payloads as transient and ServiceUnknown as NotFound', () async {
      final replies = <Future<DBusMethodSuccessResponse> Function()>[
        () async =>
            DBusMethodSuccessResponse(const [DBusVariant(DBusString('bad'))]),
        () async => DBusMethodSuccessResponse([
          DBusVariant(DBusStruct(const [DBusDouble(0.2), DBusDouble(0.4)])),
        ]),
        () async => DBusMethodSuccessResponse(const []),
        () async => _rgbReply(0.2, 0.4, 0.6),
        () async =>
            DBusMethodSuccessResponse(const [DBusVariant(DBusString('bad'))]),
        () async =>
            throw _dbusError('org.freedesktop.DBus.Error.ServiceUnknown'),
      ];
      var replyIndex = 0;
      final client = _FakeDBusClient(
        onCallMethod: (_, _, _, name, _, _) {
          if (name == 'ReadOne') {
            return replies[replyIndex++]();
          }
          if (name == 'GetNameOwner') {
            return Future.value(
              DBusMethodSuccessResponse(const [DBusString(':1.1')]),
            );
          }
          return Future.value(DBusMethodSuccessResponse());
        },
      );
      final source = DBusPortalAccentSource(createClient: () => client);
      addTearDown(source.close);

      // Direct read(): malformed variant, truncated struct, and empty reply are transient.
      expect(await source.read(), isA<PortalAccentTransientError>());
      expect(await source.read(), isA<PortalAccentTransientError>());
      expect(await source.read(), isA<PortalAccentTransientError>());

      // Next valid reply succeeds on the same client.
      expect(await source.read(), PortalAccentColor(0xFF336699));

      // Malformed payload after a valid value is still transient, never NotFound.
      expect(await source.read(), isA<PortalAccentTransientError>());

      // ServiceUnknown maps definitively to PortalAccentNotFound.
      expect(await source.read(), const PortalAccentNotFound());
    });

    test('LinuxSystemAccent keeps Pending at startup and keeps Available on refresh when ReadOne payload is malformed', () async {
      final replies = <DBusMethodSuccessResponse>[
        DBusMethodSuccessResponse(const [DBusVariant(DBusString('bad'))]),
        _rgbReply(0.2, 0.4, 0.6),
        DBusMethodSuccessResponse(const [DBusVariant(DBusString('bad'))]),
      ];
      var idx = 0;
      final client = _FakeDBusClient(
        onCallMethod: (_, _, _, name, _, _) {
          if (name == 'ReadOne') return Future.value(replies[idx++]);
          if (name == 'GetNameOwner') {
            return Future.value(
              DBusMethodSuccessResponse(const [DBusString(':1.1')]),
            );
          }
          return Future.value(DBusMethodSuccessResponse());
        },
      );
      final accent = LinuxSystemAccent(
        source: DBusPortalAccentSource(createClient: () => client),
      );
      addTearDown(accent.dispose);
      final seen = <SystemAccentState>[];
      accent.changes.listen(seen.add);

      await pumpEventQueue();
      // Startup malformed payload stays Pending (never Unavailable) and does not subscribe.
      expect(accent.current, const SystemAccentPending());
      expect(client.addMatchCount, 0);
      expect(seen, isEmpty);

      // Refresh recovers with valid tuple.
      await accent.refresh();
      await pumpEventQueue();
      expect(accent.current, SystemAccentAvailable(0xFF336699));
      expect(seen, [SystemAccentAvailable(0xFF336699)]);

      // Refresh with malformed payload keeps previous Available (never Unavailable).
      await accent.refresh();
      await pumpEventQueue();
      expect(accent.current, SystemAccentAvailable(0xFF336699));
      expect(seen, [SystemAccentAvailable(0xFF336699)]);
    });

    test('DBusPortalAccentSource classifies definitive vs transient D-Bus errors, resets on socket error, and closes late reply after close', () async {
      final clients = <_FakeDBusClient>[];
      var readStep = 0;
      final lateReply = Completer<DBusMethodSuccessResponse>();

      final source = DBusPortalAccentSource(
        createClient: () {
          final client = _FakeDBusClient(
            onCallMethod: (_, _, _, name, _, _) {
              if (name != 'ReadOne') {
                return Future.value(DBusMethodSuccessResponse());
              }
              return switch (readStep++) {
                0 => Future.error(
                  _dbusError('org.freedesktop.portal.Error.NotFound'),
                ),
                1 => Future.error(
                  _dbusError('org.freedesktop.DBus.Error.ServiceUnknown'),
                ),
                2 => Future.error(
                  _dbusError('org.freedesktop.DBus.Error.NoReply'),
                ),
                3 => Future.error(const SocketException('bus disconnected')),
                4 => Future.value(_rgbReply(0.0, 0.5, 1.0)),
                _ => lateReply.future,
              };
            },
          );
          clients.add(client);
          return client;
        },
      );

      // Definitive errors map to PortalAccentNotFound without resetting client.
      expect(await source.read(), const PortalAccentNotFound());
      expect(await source.read(), const PortalAccentNotFound());
      // Transient D-Bus error keeps the connected client.
      expect(await source.read(), isA<PortalAccentTransientError>());
      expect(clients.length, 1);
      expect(clients[0].closed, isFalse);

      // Socket error resets and closes client 0; next read opens client 1.
      expect(await source.read(), isA<PortalAccentTransientError>());
      expect(clients[0].closed, isTrue);
      expect(await source.read(), PortalAccentColor(0xFF0080FF));
      expect(clients.length, 2);
      expect(clients[1].closed, isFalse);

      // Late ReadOne completion after close() is ignored and reuses the shared close future.
      final pendingRead = source.read();
      await source.close();
      expect(await pendingRead, isA<PortalAccentTransientError>());
      expect(clients[1].closed, isTrue);
      expect(clients[1].closeCount, 1);
      lateReply.complete(_rgbReply(1.0, 1.0, 1.0));
      await pumpEventQueue();
      expect(clients[1].closeCount, 1);
    });

    testWidgets(
      'H1: after client A timeout resets session (stream A never done), client B re-subscribes and late signals from A are ignored',
      (tester) async {
        final clients = <_FakeDBusClient>[];
        final streamsByClient = <DBusClient, _FakeSignalStream>{};
        final hangClientARefresh = Completer<DBusMethodSuccessResponse>();

        final source = DBusPortalAccentSource(
          createClient: () {
            final index = clients.length;
            late final _FakeDBusClient client;
            var clientReads = 0;
            client = _FakeDBusClient(
              onCallMethod: (_, _, _, name, _, _) {
                if (name != 'ReadOne') {
                  return Future.value(DBusMethodSuccessResponse());
                }
                clientReads++;
                if (index == 0) {
                  // Client A: first read succeeds, refresh hangs until timeout.
                  if (clientReads == 1) {
                    return Future.value(_rgbReply(0.2, 0.4, 0.6));
                  }
                  return hangClientARefresh.future;
                }
                // Client B: returns a new color.
                return Future.value(_rgbReply(0.0, 1.0, 0.0));
              },
            );
            clients.add(client);
            streamsByClient[client] = _FakeSignalStream();
            return client;
          },
          createSignalStream: (client) => streamsByClient[client]!,
        );

        final accent = LinuxSystemAccent(source: source);
        await tester.pump();

        expect(clients.length, 1);
        final clientA = clients[0];
        final streamA = streamsByClient[clientA]!;
        expect(accent.current, SystemAccentAvailable(0xFF336699));
        expect(streamA.listenCount, 1);
        expect(streamA.cancelCount, 0);

        // Refresh on A times out after 3s; stream A never emits onDone.
        unawaited(accent.refresh());
        await tester.pump(const Duration(seconds: 3));
        expect(clientA.closed, isTrue);
        expect(streamA.cancelCount, 1);
        expect(accent.current, SystemAccentAvailable(0xFF336699));

        // Next refresh creates client B, reads new color, and re-subscribes on B.
        unawaited(accent.refresh());
        await tester.pump();
        expect(clients.length, 2);
        final clientB = clients[1];
        final streamB = streamsByClient[clientB]!;
        expect(accent.current, SystemAccentAvailable(0xFF00FF00));
        expect(streamB.listenCount, 1);
        expect(streamA.cancelCount, 1);

        // Signal on client B updates state live.
        streamB.emit(_rgbSignal(0.0, 0.0, 1.0));
        await tester.pump();
        expect(accent.current, SystemAccentAvailable(0xFF0000FF));

        // Late signal from old client A (normal or direct callback) is ignored.
        streamA.emit(_rgbSignal(1.0, 0.0, 0.0));
        streamA.emitLateAfterCancel(_rgbSignal(1.0, 0.0, 0.0));
        await tester.pump();
        expect(accent.current, SystemAccentAvailable(0xFF0000FF));

        var disposed = false;
        unawaited(accent.dispose().then((_) => disposed = true));
        await tester.pump();
        expect(disposed, isTrue);
      },
    );

    test('CR3: signal stream SocketException resets session and next refresh opens a new client and re-subscribes', () async {
      final clients = <_FakeDBusClient>[];
      final streamsByClient = <DBusClient, _FakeSignalStream>{};

      final source = DBusPortalAccentSource(
        createClient: () {
          final index = clients.length;
          final client = _FakeDBusClient(
            onCallMethod: (_, _, _, name, _, _) {
              if (name != 'ReadOne') {
                return Future.value(DBusMethodSuccessResponse());
              }
              return Future.value(
                index == 0
                    ? _rgbReply(0.2, 0.4, 0.6)
                    : _rgbReply(0.0, 1.0, 0.0),
              );
            },
          );
          clients.add(client);
          streamsByClient[client] = _FakeSignalStream();
          return client;
        },
        createSignalStream: (client) => streamsByClient[client]!,
      );

      final accent = LinuxSystemAccent(source: source);
      addTearDown(accent.dispose);
      await pumpEventQueue();

      expect(clients, hasLength(1));
      final clientA = clients[0];
      final streamA = streamsByClient[clientA]!;
      expect(accent.current, SystemAccentAvailable(0xFF336699));
      expect(streamA.listenCount, 1);
      expect(streamA.cancelCount, 0);
      expect(clientA.closed, isFalse);

      // Known bus error on signal stream must reset session A (cancel + close).
      streamA.emitError(const SocketException('signal bus disconnected'));
      await pumpEventQueue();
      expect(clientA.closed, isTrue);
      expect(streamA.cancelCount, 1);
      expect(accent.current, SystemAccentAvailable(0xFF336699));

      // Next refresh creates client B, reads new color, and re-subscribes on stream B.
      await accent.refresh();
      await pumpEventQueue();
      expect(clients, hasLength(2));
      final clientB = clients[1];
      final streamB = streamsByClient[clientB]!;
      expect(clientB.closed, isFalse);
      expect(accent.current, SystemAccentAvailable(0xFF00FF00));
      expect(streamB.listenCount, 1);

      // Live signals on client B flow through normally.
      streamB.emit(_rgbSignal(0.0, 0.0, 1.0));
      await pumpEventQueue();
      expect(accent.current, SystemAccentAvailable(0xFF0000FF));
    });

    test('isolates unawaited AddMatch and RemoveMatch rejections without escaping zone and recovers on refresh', () async {
      final uncaughtErrors = <Object>[];
      final clients = <_FakeDBusClient>[];
      final bodyDone = Completer<void>();

      runZonedGuarded(
        () async {
          try {
            final source = DBusPortalAccentSource(
              createClient: () {
                final index = clients.length;
                final client = _FakeDBusClient(
                  onCallMethod: (_, _, _, name, _, _) {
                    if (name == 'ReadOne') {
                      return Future.value(
                        index == 0
                            ? _rgbReply(0.2, 0.4, 0.6)
                            : _rgbReply(0.0, 1.0, 0.5),
                      );
                    }
                    if (name == 'GetNameOwner') {
                      return Future.value(
                        DBusMethodSuccessResponse(const [DBusString(':1.1')]),
                      );
                    }
                    if (name == 'AddMatch' && index == 0) {
                      return Future.error(
                        _dbusError('org.freedesktop.DBus.Error.AccessDenied'),
                      );
                    }
                    if (name == 'RemoveMatch') {
                      return Future.error(
                        _dbusError('org.freedesktop.DBus.Error.Failed'),
                      );
                    }
                    return Future.value(DBusMethodSuccessResponse());
                  },
                );
                clients.add(client);
                return client;
              },
            );

            final accent = LinuxSystemAccent(source: source);
            await pumpEventQueue();

            // Client 0 read succeeded, AddMatch failed asynchronously -> client 0 invalidated.
            expect(clients.length, 1);
            expect(clients[0].addMatchCount, 1);
            expect(clients[0].closed, isTrue);
            expect(accent.current, SystemAccentAvailable(0xFF336699));
            expect(uncaughtErrors, isEmpty);

            // Next refresh creates client 1 and registers a live AddMatch listener.
            await accent.refresh();
            await pumpEventQueue();
            expect(clients.length, 2);
            expect(clients[1].closed, isFalse);
            expect(clients[1].addMatchCount, 1);
            expect(accent.current, SystemAccentAvailable(0xFF00FF80));
            expect(uncaughtErrors, isEmpty);

            // Dispose triggers RemoveMatch rejection on client 1 -> also isolated.
            await accent.dispose();
            await pumpEventQueue();
            expect(clients[1].removeMatchCount, 1);
            expect(uncaughtErrors, isEmpty);
            bodyDone.complete();
          } on Object catch (e, st) {
            bodyDone.completeError(e, st);
          }
        },
        (error, _) {
          uncaughtErrors.add(error);
        },
      );

      await bodyDone.future;
      expect(uncaughtErrors, isEmpty);
    });

    testWidgets(
      'F2: async busZone error while ReadOne is pending cancels timer and drops late reply without disturbing next session (fakeAsync)',
      (tester) async {
        final pendingReads = <Completer<DBusMethodSuccessResponse>>[];
        final clients = <_FakeDBusClient>[];

        final source = DBusPortalAccentSource(
          createClient: () {
            final index = clients.length;
            final client = _FakeDBusClient(
              onCallMethod: (_, _, _, name, _, _) {
                if (name != 'ReadOne') {
                  return Future.value(DBusMethodSuccessResponse());
                }
                final completer = Completer<DBusMethodSuccessResponse>();
                pendingReads.add(completer);
                if (index == 0) {
                  // Simulate an internal AddMatch/bus error inside busZone
                  // arriving while ReadOne is still pending.
                  scheduleMicrotask(() {
                    throw _dbusError('org.freedesktop.DBus.Error.AccessDenied');
                  });
                }
                return completer.future;
              },
            );
            clients.add(client);
            return client;
          },
        );

        // Attempt 1: invalidated while ReadOne is pending; returns transient immediately.
        PortalAccentReadResult? result1;
        unawaited(source.read().then((r) => result1 = r));
        await tester.pump();
        expect(clients.length, 1);
        expect(clients[0].closed, isTrue);
        expect(result1, isA<PortalAccentTransientError>());

        // Attempt 2 starts on fresh session 1 before session 0's late reply arrives.
        PortalAccentReadResult? result2;
        unawaited(source.read().then((r) => result2 = r));
        await tester.pump();
        expect(clients.length, 2);
        expect(clients[1].closed, isFalse);

        // Late RGB reply on invalidated session 0 must be ignored and not disturb session 1.
        pendingReads[0].complete(_rgbReply(1.0, 0.0, 0.0));
        await tester.pump();
        expect(clients[0].closeCount, 1);
        expect(result2, isNull);
        expect(clients[1].closed, isFalse);

        // Fresh session 1 still completes normally with its own color.
        pendingReads[1].complete(_rgbReply(0.0, 1.0, 0.0));
        await tester.pump();
        expect(result2, PortalAccentColor(0xFF00FF00));

        var closed = false;
        unawaited(source.close().then((_) => closed = true));
        await tester.pump();
        expect(closed, isTrue);
      },
    );

    test('CR2: late StateError from superseded read A logs severe with stack without resetting active read B on the same session', () async {
      final pendingReads = <Completer<DBusMethodSuccessResponse>>[];
      final clients = <_FakeDBusClient>[];
      final severeRecords = <LogRecord>[];
      final logSub = Logger('platform.system_accent').onRecord.listen((record) {
        if (record.level >= Level.SEVERE) {
          severeRecords.add(record);
        }
      });
      addTearDown(logSub.cancel);

      final source = DBusPortalAccentSource(
        createClient: () {
          final client = _FakeDBusClient(
            onCallMethod: (_, _, _, name, _, _) {
              if (name != 'ReadOne') {
                return Future.value(DBusMethodSuccessResponse());
              }
              final completer = Completer<DBusMethodSuccessResponse>();
              pendingReads.add(completer);
              return completer.future;
            },
          );
          clients.add(client);
          return client;
        },
      );
      addTearDown(source.close);

      // Start read A, then supersede it with read B on the same session.
      final futureA = source.read();
      final futureB = source.read();
      expect(await futureA, const PortalAccentTransientError('closed'));
      expect(pendingReads, hasLength(2));
      expect(clients, hasLength(1));
      expect(clients.single.closed, isFalse);

      // Late StateError from superseded read A must only log severe (with stack),
      // never close the session or disturb pending read B.
      final lateStack = StackTrace.current;
      pendingReads[0].completeError(StateError('late read A bug'), lateStack);
      await pumpEventQueue();
      expect(clients.single.closed, isFalse);
      expect(severeRecords, hasLength(1));
      expect(severeRecords.single.error, isA<StateError>());
      expect(severeRecords.single.stackTrace, isNotNull);

      // Active read B still resolves with its RGB color on the same session.
      pendingReads[1].complete(_rgbReply(1.0, 0.0, 0.0));
      expect(await futureB, PortalAccentColor(0xFFFF0000));
      expect(clients, hasLength(1));
      expect(clients.single.closed, isFalse);
    });

    test('F4/N5: busZone isolates AddMatch error but forwards StateError in signal callback to parent zone', () async {
      final uncaughtErrors = <Object>[];
      final clients = <_FakeDBusClient>[];
      final streams = <DBusClient, _FakeSignalStream>{};
      final bodyDone = Completer<void>();

      runZonedGuarded(
        () async {
          try {
            final source = DBusPortalAccentSource(
              createClient: () {
                final index = clients.length;
                final client = _FakeDBusClient(
                  onCallMethod: (_, _, _, name, _, _) {
                    if (name == 'ReadOne') {
                      return Future.value(_rgbReply(0.2, 0.4, 0.6));
                    }
                    return Future.value(DBusMethodSuccessResponse());
                  },
                );
                clients.add(client);
                if (index == 0) {
                  // Client 0 uses default DBusSignalStream so AddMatch runs in busZone.
                } else {
                  streams[client] = _FakeSignalStream();
                }
                return client;
              },
              createSignalStream: (client) {
                final fakeStream = streams[client];
                if (fakeStream != null) return fakeStream;
                // Client 0: emit an unawaited AddMatch DBus error in busZone.
                scheduleMicrotask(() {
                  throw _dbusError('org.freedesktop.DBus.Error.AccessDenied');
                });
                return _FakeSignalStream();
              },
            );

            final sub = source.changes.listen((_) {});
            addTearDown(sub.cancel);
            addTearDown(source.close);

            // Client 0: AddMatch error in busZone is isolated and resets client 0.
            expect(await source.read(), PortalAccentColor(0xFF336699));
            await pumpEventQueue();
            expect(clients.length, 1);
            expect(clients[0].closed, isTrue);
            expect(uncaughtErrors, isEmpty);

            // Client 1: StateError thrown inside the signal callback cleans up
            // session 1 and propagates to the parent zone error handler.
            expect(await source.read(), PortalAccentColor(0xFF336699));
            await pumpEventQueue();
            expect(clients.length, 2);
            expect(clients[1].closed, isFalse);

            streams[clients[1]]!.emit(
              _ThrowingValuesSignal(StateError('signal callback bug')),
            );
            await pumpEventQueue();
            expect(clients[1].closed, isTrue);
            expect(uncaughtErrors, hasLength(1));
            expect(uncaughtErrors.single, isA<StateError>());
            bodyDone.complete();
          } on Object catch (e, st) {
            bodyDone.completeError(e, st);
          }
        },
        (error, _) {
          uncaughtErrors.add(error);
        },
      );

      await bodyDone.future;
      expect(uncaughtErrors, hasLength(1));
      expect(uncaughtErrors.single, isA<StateError>());
    });

    test('OR1/OR2/CR4: String bus errors stay transient, non-dbus FormatException propagates, and unexpected async error logs severe once', () async {
      final uncaughtErrors = <Object>[];
      final severeRecords = <LogRecord>[];
      final logSub = Logger('platform.system_accent').onRecord.listen((record) {
        if (record.level >= Level.SEVERE) {
          severeRecords.add(record);
        }
      });
      addTearDown(logSub.cancel);

      final clients = <_FakeDBusClient>[];
      final streams = <DBusClient, _FakeSignalStream>{};
      final bodyDone = Completer<void>();

      runZonedGuarded(
        () async {
          try {
            var step = 0;
            final source = DBusPortalAccentSource(
              createClient: () {
                final client = _FakeDBusClient(
                  onCallMethod: (_, _, _, name, _, _) {
                    if (name != 'ReadOne') {
                      return Future.value(DBusMethodSuccessResponse());
                    }
                    switch (step++) {
                      case 0:
                        // Plain String wire-parse error from dbus 0.8.0.
                        return Future.error('Invalid endian value received');
                      case 1:
                        // Async String error thrown inside busZone.
                        scheduleMicrotask(() {
                          throw 'String missing trailing nul';
                        });
                        return Future.value(_rgbReply(0.2, 0.4, 0.6));
                      case 2:
                        // FormatException originating from package:dbus parse.
                        return Future<DBusMethodSuccessResponse>.sync(() {
                          DBusAddress('invalid');
                          return _rgbReply(0.0, 0.0, 0.0);
                        });
                      case 3:
                        // Non-dbus FormatException from caller/app code.
                        return Future.error(
                          const FormatException('app parse bug'),
                        );
                      case 4:
                        // Unexpected async StateError to verify single severe log.
                        return Future.error(StateError('single log bug'));
                      default:
                        return Future.value(_rgbReply(0.0, 1.0, 0.0));
                    }
                  },
                );
                clients.add(client);
                streams[client] = _FakeSignalStream();
                return client;
              },
              createSignalStream: (client) => streams[client]!,
            );
            final sub = source.changes.listen((_) {});
            addTearDown(sub.cancel);
            addTearDown(source.close);

            // Step 0: plain String error from fake bus -> transient, no parent error, no severe log.
            expect(
              await source.read(),
              const PortalAccentTransientError('String'),
            );
            expect(clients[0].closed, isTrue);
            expect(uncaughtErrors, isEmpty);
            expect(severeRecords, isEmpty);

            // Step 1: async String thrown in busZone -> isolates as known bus error and resets client 1.
            expect(await source.read(), isA<PortalAccentTransientError>());
            await pumpEventQueue();
            expect(clients[1].closed, isTrue);
            expect(uncaughtErrors, isEmpty);
            expect(severeRecords, isEmpty);

            // Step 2: FormatException from package:dbus parsing -> transient, no severe log.
            expect(
              await source.read(),
              const PortalAccentTransientError('FormatException'),
            );
            expect(clients[2].closed, isTrue);
            expect(uncaughtErrors, isEmpty);
            expect(severeRecords, isEmpty);

            // Step 3: FormatException from non-dbus code -> NOT swallowed; rethrown and logged once.
            await expectLater(source.read(), throwsA(isA<FormatException>()));
            expect(clients[3].closed, isTrue);
            expect(severeRecords, hasLength(1));

            // Step 4: unexpected async StateError -> rethrown and logged severe once (not twice).
            severeRecords.clear();
            await expectLater(source.read(), throwsA(isA<StateError>()));
            expect(clients[4].closed, isTrue);
            expect(severeRecords, hasLength(1));

            // Step 5: non-dbus FormatException thrown inside signal callback reaches parent zone.
            severeRecords.clear();
            expect(await source.read(), PortalAccentColor(0xFF00FF00));
            streams[clients[5]]!.emit(
              _ThrowingValuesSignal(
                const FormatException('signal callback parse bug'),
              ),
            );
            await pumpEventQueue();
            expect(clients[5].closed, isTrue);
            expect(severeRecords, hasLength(1));
            expect(uncaughtErrors, hasLength(1));
            expect(uncaughtErrors.single, isA<FormatException>());

            bodyDone.complete();
          } on Object catch (e, st) {
            bodyDone.completeError(e, st);
          }
        },
        (error, _) {
          uncaughtErrors.add(error);
        },
      );

      await bodyDone.future;
      expect(uncaughtErrors, hasLength(1));
    });

    testWidgets(
      'F4: synchronous and asynchronous callMethod errors cancel read timer and propagate non-bus errors (fakeAsync)',
      (tester) async {
        final clients = <_FakeDBusClient>[];
        var step = 0;
        final source = DBusPortalAccentSource(
          createClient: () {
            final client = _FakeDBusClient(
              onCallMethod: (_, _, _, name, _, _) {
                if (name != 'ReadOne') {
                  return Future.value(DBusMethodSuccessResponse());
                }
                switch (step++) {
                  case 0:
                    throw const SocketException('sync socket failure');
                  case 1:
                    throw StateError('sync programming bug');
                  default:
                    return Future.error(StateError('async programming bug'));
                }
              },
            );
            clients.add(client);
            return client;
          },
        );

        // Step 0: sync SocketException cancels timer, resets client 0, returns transient.
        PortalAccentReadResult? syncSocketResult;
        unawaited(source.read().then((r) => syncSocketResult = r));
        await tester.pump();
        expect(syncSocketResult, isA<PortalAccentTransientError>());
        expect(clients[0].closed, isTrue);

        // Step 1: sync StateError cancels timer, resets client 1, and propagates StateError.
        Object? syncBug;
        unawaited(
          source.read().then<void>(
            (_) {},
            onError: (Object e, StackTrace _) => syncBug = e,
          ),
        );
        await tester.pump();
        expect(syncBug, isA<StateError>());
        expect(clients[1].closed, isTrue);

        // Step 2: async StateError cancels timer, resets client 2, and propagates StateError.
        Object? asyncBug;
        unawaited(
          source.read().then<void>(
            (_) {},
            onError: (Object e, StackTrace _) => asyncBug = e,
          ),
        );
        await tester.pump();
        expect(asyncBug, isA<StateError>());
        expect(clients[2].closed, isTrue);

        // Close source cleanly; testWidgets asserts zero leaked 3s read timers.
        var closed = false;
        unawaited(source.close().then((_) => closed = true));
        await tester.pump();
        expect(closed, isTrue);
      },
    );

    test('closes socket immediately when connect finishes after close on a silent handshake server', () async {
      final server = await _SilentSocketServer.bindLoopback();
      addTearDown(server.close);

      final address = DBusAddress.tcp(
        InternetAddress.loopbackIPv4.address,
        port: server.port,
      );

      // Case 1: close() called synchronously before RawSocket.connect completes.
      final earlyClosed = DBusPortalAccentSource(address: address);
      final earlyRead = earlyClosed.read();
      await earlyClosed.close();
      expect(await earlyRead, isA<PortalAccentTransientError>());

      await server.waitForAllEofs(expectedCount: 1);
      expect(server.openConnections, 0);

      // Case 2: close() called after the server has accepted a silent handshake.
      final connected = DBusPortalAccentSource(address: address);
      final connectedRead = connected.read();
      await server.waitForAccepts(2);
      await connected.close();
      expect(await connectedRead, isA<PortalAccentTransientError>());

      await server.waitForAllEofs(expectedCount: 2);
      expect(server.openConnections, 0);

      // Case 3: retries that time out against a silent handshake close every socket.
      final retrying = DBusPortalAccentSource(
        address: address,
        readTimeout: Duration.zero,
      );
      addTearDown(retrying.close);
      expect(await retrying.read(), isA<PortalAccentTransientError>());
      expect(await retrying.read(), isA<PortalAccentTransientError>());
      await server.waitForAllEofs(expectedCount: 4);
      expect(server.openConnections, 0);
    });

    test('resolveSessionBusAddress covers explicit, XDG_RUNTIME_DIR, XDG_USER_DIR, and /run/user/<uid>/bus', () {
      expect(
        resolveSessionBusAddress(
          environment: const {
            'DBUS_SESSION_BUS_ADDRESS': 'unix:path=/tmp/explicit-bus',
            'XDG_RUNTIME_DIR': '/tmp/runtime',
            'XDG_USER_DIR': '/tmp/user',
          },
          readUid: () => 1000,
        )?.value,
        'unix:path=/tmp/explicit-bus',
      );
      expect(
        resolveSessionBusAddress(
          environment: const {
            'XDG_RUNTIME_DIR': '/tmp/runtime',
            'XDG_USER_DIR': '/tmp/user',
          },
          readUid: () => 1000,
        )?.value,
        'unix:path=/tmp/runtime/bus',
      );
      expect(
        resolveSessionBusAddress(
          environment: const {'XDG_USER_DIR': '/tmp/user'},
          readUid: () => 1000,
        )?.value,
        'unix:path=/tmp/user/bus',
      );
      expect(
        resolveSessionBusAddress(
          environment: const {},
          readUid: () => 4242,
        )?.value,
        'unix:path=/run/user/4242/bus',
      );
      expect(
        resolveSessionBusAddress(environment: const {}, readUid: () => null),
        isNull,
      );
      if (Platform.isLinux) {
        expect(
          resolveSessionBusAddress(environment: const {})?.value,
          matches(RegExp(r'^unix:path=/run/user/\d+/bus$')),
        );
      }
      // Malformed or out-of-range TCP addresses return null without falling back.
      for (final badAddress in [
        'not-a-valid-bus-address',
        'tcp:host=127.0.0.1,port=99999',
        'tcp:host=127.0.0.1,port=-1',
        'tcp:host=127.0.0.1,port=abc',
      ]) {
        expect(
          resolveSessionBusAddress(
            environment: {
              'DBUS_SESSION_BUS_ADDRESS': badAddress,
              'XDG_RUNTIME_DIR': '/tmp/must-not-fallback',
            },
            readUid: () => throw StateError('must not call readUid'),
          ),
          isNull,
          reason: badAddress,
        );
      }
      expect(
        resolveSessionBusAddress(
          environment: const {
            'DBUS_SESSION_BUS_ADDRESS': 'tcp:host=127.0.0.1,port=0',
          },
        )?.value,
        'tcp:host=127.0.0.1,port=0',
      );
      expect(
        resolveSessionBusAddress(
          environment: const {
            'DBUS_SESSION_BUS_ADDRESS': 'tcp:host=127.0.0.1,port=65535',
          },
        )?.value,
        'tcp:host=127.0.0.1,port=65535',
      );
    });

    test('CR1: invalid TCP port or unparseable DBUS_SESSION_BUS_ADDRESS returns transient and keeps LinuxSystemAccent Pending without parent zone errors', () async {
      final uncaughtErrors = <Object>[];
      final bodyDone = Completer<void>();

      runZonedGuarded(
        () async {
          try {
            for (final address in [
              'tcp:host=127.0.0.1,port=99999',
              'tcp:host=127.0.0.1,port=-1',
              'not-a-valid-bus-address',
            ]) {
              final env = {'DBUS_SESSION_BUS_ADDRESS': address};
              final source = DBusPortalAccentSource(
                environment: env,
                readUid: () => throw StateError('must not read uid'),
              );
              addTearDown(source.close);
              expect(
                await source.read(),
                isA<PortalAccentTransientError>(),
                reason: address,
              );

              final accent = LinuxSystemAccent(
                source: DBusPortalAccentSource(
                  environment: env,
                  readUid: () => throw StateError('must not read uid'),
                ),
              );
              addTearDown(accent.dispose);
              await pumpEventQueue();
              expect(
                accent.current,
                const SystemAccentPending(),
                reason: address,
              );
            }
            // Direct DBusAddress with invalid port is also rejected as transient.
            final directSource = DBusPortalAccentSource(
              address: DBusAddress.tcp('127.0.0.1', port: 99999),
            );
            addTearDown(directSource.close);
            expect(
              await directSource.read(),
              isA<PortalAccentTransientError>(),
            );

            bodyDone.complete();
          } on Object catch (e, st) {
            bodyDone.completeError(e, st);
          }
        },
        (error, _) {
          uncaughtErrors.add(error);
        },
      );

      await bodyDone.future;
      expect(uncaughtErrors, isEmpty);
    });

    test('closes fallback Unix socket immediately when DBUS_SESSION_BUS_ADDRESS and XDG_RUNTIME_DIR are absent', () async {
      final tempDir = await Directory.systemTemp.createTemp('dbus-fb-');
      addTearDown(() => tempDir.delete(recursive: true));
      final server = await _SilentSocketServer.bindUnix('${tempDir.path}/bus');
      addTearDown(server.close);

      // Neither DBUS_SESSION_BUS_ADDRESS nor XDG_RUNTIME_DIR is set; uses XDG_USER_DIR/bus.
      final source = DBusPortalAccentSource(
        environment: {'XDG_USER_DIR': tempDir.path},
        readUid: () =>
            throw StateError('must not fall back to real /run/user/<uid>/bus'),
      );
      final readFuture = source.read();
      await source.close();
      expect(await readFuture, isA<PortalAccentTransientError>());

      await server.waitForAllEofs(expectedCount: 1);
      expect(server.openConnections, 0);

      // Unresolvable session bus address fails transiently without opening any bus.
      final unresolvable = DBusPortalAccentSource(
        environment: const {},
        readUid: () => null,
      );
      addTearDown(unresolvable.close);
      expect(await unresolvable.read(), isA<PortalAccentTransientError>());
    });
  });

  group('LinuxSystemAccent', () {
    test('runs ReadOne before subscribing and applies live SettingChanged directly without re-reading', () async {
      final readGate = Completer<PortalAccentReadResult>();
      final source = _FakePortalSource(onRead: () => readGate.future);
      final accent = LinuxSystemAccent(source: source);
      addTearDown(accent.dispose);

      final seen = <SystemAccentState>[];
      accent.changes.listen(seen.add);

      // Before ReadOne completes, changes must not be subscribed.
      await pumpEventQueue();
      expect(source.readCount, 1);
      expect(source.listenCount, 0);
      expect(accent.current, const SystemAccentPending());

      readGate.complete(PortalAccentColor(0xFF336699));
      await pumpEventQueue();
      expect(source.listenCount, 1);
      expect(accent.current, SystemAccentAvailable(0xFF336699));

      // Live SettingChanged updates state directly without another read().
      source.emitSignal(PortalAccentColor(0xFFAA4422));
      source.emitSignal(PortalAccentColor(0xFFAA4422));
      source.emitSignal(const PortalAccentUnset());
      source.emitSignalError(StateError('transient signal error'));
      source.emitSignal(PortalAccentColor(0xFF11AA55));
      await pumpEventQueue();

      expect(source.readCount, 1);
      expect(seen, [
        SystemAccentAvailable(0xFF336699),
        SystemAccentAvailable(0xFFAA4422),
        const SystemAccentUnavailable(
          SystemAccentUnavailableReason.unsupported,
        ),
        SystemAccentAvailable(0xFF11AA55),
      ]);
    });

    test('maps PortalAccentNotFound and PortalAccentUnset to Unavailable(unsupported)', () async {
      final notFoundSource = _FakePortalSource(
        onRead: () async => const PortalAccentNotFound(),
      );
      final notFound = LinuxSystemAccent(source: notFoundSource);
      addTearDown(notFound.dispose);
      await pumpEventQueue();
      expect(
        notFound.current,
        const SystemAccentUnavailable(
          SystemAccentUnavailableReason.unsupported,
        ),
      );
      expect(notFoundSource.listenCount, 0);

      final unsetSource = _FakePortalSource(
        onRead: () async => const PortalAccentUnset(),
      );
      final unset = LinuxSystemAccent(source: unsetSource);
      addTearDown(unset.dispose);
      await pumpEventQueue();
      expect(
        unset.current,
        const SystemAccentUnavailable(
          SystemAccentUnavailableReason.unsupported,
        ),
      );
      // Unset still listens so a user setting an accent later updates live.
      expect(unsetSource.listenCount, 1);
      unsetSource.emitSignal(PortalAccentColor(0xFF123456));
      await pumpEventQueue();
      expect(unset.current, SystemAccentAvailable(0xFF123456));
    });

    testWidgets(
      '3s ReadOne timeout stays Pending without subscribing, drops late reply, and recovers on refresh (fakeAsync)',
      (tester) async {
        final hanging = Completer<DBusMethodSuccessResponse>();
        final clients = <_FakeDBusClient>[];
        final source = DBusPortalAccentSource(
          createClient: () {
            final index = clients.length;
            final client = _FakeDBusClient(
              onCallMethod: (_, _, _, name, _, _) {
                if (name == 'ReadOne') {
                  if (index == 0) return hanging.future;
                  return Future.value(_rgbReply(0.2667, 0.5333, 0.8));
                }
                if (name == 'GetNameOwner') {
                  return Future.value(
                    DBusMethodSuccessResponse(const [DBusString(':1.1')]),
                  );
                }
                return Future.value(DBusMethodSuccessResponse());
              },
            );
            clients.add(client);
            return client;
          },
        );
        final accent = LinuxSystemAccent(source: source);
        var refreshDone = false;
        unawaited(accent.refresh().then((_) => refreshDone = true));

        await tester.pump();
        expect(clients.length, 1);
        expect(clients[0].addMatchCount, 0);
        expect(accent.current, const SystemAccentPending());
        expect(refreshDone, isFalse);

        // Still in-flight just before the 3s deadline.
        await tester.pump(const Duration(milliseconds: 2999));
        expect(refreshDone, isFalse);
        expect(accent.current, const SystemAccentPending());
        expect(clients[0].closed, isFalse);
        expect(clients[0].addMatchCount, 0);

        // Exactly at 3000ms the timeout completes: resets client 0, stays Pending.
        await tester.pump(const Duration(milliseconds: 1));
        expect(refreshDone, isTrue);
        expect(accent.current, const SystemAccentPending());
        expect(clients[0].closed, isTrue);
        expect(clients[0].addMatchCount, 0);

        // Late reply arriving after the deadline is ignored.
        hanging.complete(_rgbReply(1.0, 0.0, 0.0));
        await tester.pump();
        expect(accent.current, const SystemAccentPending());
        expect(clients[0].addMatchCount, 0);

        // A later refresh creates client 1, succeeds, and subscribes.
        unawaited(accent.refresh());
        await tester.pump();
        expect(clients.length, 2);
        expect(accent.current, SystemAccentAvailable(0xFF4488CC));
        expect(clients[1].addMatchCount, 1);

        var disposed = false;
        unawaited(accent.dispose().then((_) => disposed = true));
        await tester.pump();
        expect(disposed, isTrue);
      },
    );

    testWidgets(
      'F3: 3s ReadOne timeout completes refresh at 3000ms even when close hangs and late reply reuses shared close future (fakeAsync)',
      (tester) async {
        final hangingRead = Completer<DBusMethodSuccessResponse>();
        final hangingClose = Completer<void>();
        final clients = <_FakeDBusClient>[];
        final source = DBusPortalAccentSource(
          createClient: () {
            final index = clients.length;
            final client = _FakeDBusClient(
              onCallMethod: (_, _, _, name, _, _) {
                if (name == 'ReadOne') {
                  if (index == 0) return hangingRead.future;
                  return Future.value(_rgbReply(0.2667, 0.5333, 0.8));
                }
                if (name == 'GetNameOwner') {
                  return Future.value(
                    DBusMethodSuccessResponse(const [DBusString(':1.1')]),
                  );
                }
                return Future.value(DBusMethodSuccessResponse());
              },
              onClose: index == 0 ? () => hangingClose.future : null,
            );
            clients.add(client);
            return client;
          },
        );
        final accent = LinuxSystemAccent(source: source);
        var refreshDone = false;
        unawaited(accent.refresh().then((_) => refreshDone = true));

        await tester.pump();
        expect(clients.length, 1);
        expect(refreshDone, isFalse);

        // Still in-flight at 2999ms.
        await tester.pump(const Duration(milliseconds: 2999));
        expect(refreshDone, isFalse);
        expect(clients[0].closeCount, 0);

        // Exactly at 3000ms refresh completes even though client 0's close hangs.
        await tester.pump(const Duration(milliseconds: 1));
        expect(refreshDone, isTrue);
        expect(accent.current, const SystemAccentPending());
        expect(clients[0].closeCount, 1);
        expect(clients[0].closed, isFalse);

        // Let the single 500ms background close timeout finish cleanly.
        await tester.pump(const Duration(milliseconds: 500));
        expect(clients[0].closeCount, 1);

        // Late reply arriving after background close timed out must not call
        // close() again or schedule another 500ms timer (testWidgets checks
        // zero pending timers at exit).
        hangingRead.complete(_rgbReply(1.0, 0.0, 0.0));
        await tester.pump();
        expect(clients[0].closeCount, 1);
        expect(accent.current, const SystemAccentPending());

        // Next refresh opens client 1 and succeeds.
        unawaited(accent.refresh());
        await tester.pump();
        expect(clients.length, 2);
        expect(accent.current, SystemAccentAvailable(0xFF4488CC));

        var disposed = false;
        unawaited(accent.dispose().then((_) => disposed = true));
        await tester.pump();
        expect(disposed, isTrue);
      },
    );

    testWidgets(
      'disposing during a hanging ReadOne cancels the read timer immediately (fakeAsync)',
      (tester) async {
        final hanging = Completer<DBusMethodSuccessResponse>();
        final client = _FakeDBusClient(
          onCallMethod: (_, _, _, _, _, _) => hanging.future,
        );
        final source = DBusPortalAccentSource(createClient: () => client);
        final accent = LinuxSystemAccent(source: source);

        await tester.pump();
        var disposed = false;
        unawaited(accent.dispose().then((_) => disposed = true));
        await tester.pump();
        expect(disposed, isTrue);
        expect(client.closed, isTrue);
        expect(accent.current, const SystemAccentPending());
      },
    );

    test('transient bus error keeps Pending without subscribing and recovers on refresh', () async {
      var fail = true;
      final source = _FakePortalSource(
        onRead: () async {
          if (fail) return const PortalAccentTransientError('SocketException');
          return PortalAccentColor(0xFF778899);
        },
      );
      final accent = LinuxSystemAccent(source: source);
      addTearDown(accent.dispose);
      await pumpEventQueue();
      expect(accent.current, const SystemAccentPending());
      expect(source.listenCount, 0);

      fail = false;
      await accent.refresh();
      await pumpEventQueue();
      expect(accent.current, SystemAccentAvailable(0xFF778899));
      expect(source.listenCount, 1);
    });

    test('live SettingChanged is not overwritten by an earlier in-flight refresh read', () async {
      final secondRead = Completer<PortalAccentReadResult>();
      var call = 0;
      final source = _FakePortalSource(
        onRead: () {
          call++;
          if (call == 1) {
            return Future.value(PortalAccentColor(0xFF111111));
          }
          return secondRead.future;
        },
      );
      final accent = LinuxSystemAccent(source: source);
      addTearDown(accent.dispose);
      await pumpEventQueue();
      expect(accent.current, SystemAccentAvailable(0xFF111111));

      final refreshFuture = accent.refresh();
      await pumpEventQueue();
      // Newer signal arrives while refresh() is awaiting read().
      source.emitSignal(PortalAccentColor(0xFF222222));
      await pumpEventQueue();
      expect(accent.current, SystemAccentAvailable(0xFF222222));

      // Stale read completes with old color; must not overwrite live signal.
      secondRead.complete(PortalAccentColor(0xFF111111));
      await refreshFuture;
      expect(accent.current, SystemAccentAvailable(0xFF222222));
    });

    test('F5: overlapping reads on injected PortalAccentSource returning B then A do not let A overwrite B', () async {
      final readA = Completer<PortalAccentReadResult>();
      final readB = Completer<PortalAccentReadResult>();
      final readC = Completer<PortalAccentReadResult>();
      final readD = Completer<PortalAccentReadResult>();
      final queue = [readA, readB, readC, readD];
      var index = 0;
      final source = _FakePortalSource(onRead: () => queue[index++].future);

      // Constructor starts read A; explicit refresh starts read B while A is pending.
      final accent = LinuxSystemAccent(source: source);
      addTearDown(accent.dispose);
      final refreshB = accent.refresh();
      await pumpEventQueue();
      expect(source.readCount, 2);

      // B completes first with newer color, then older A completes with stale color.
      readB.complete(PortalAccentColor(0xFF222222));
      await refreshB;
      expect(accent.current, SystemAccentAvailable(0xFF222222));

      readA.complete(PortalAccentColor(0xFF111111));
      await pumpEventQueue();
      expect(accent.current, SystemAccentAvailable(0xFF222222));

      // Also verify newer NotFound (D) is not overwritten by older color (C).
      final refreshC = accent.refresh();
      final refreshD = accent.refresh();
      await pumpEventQueue();
      readD.complete(const PortalAccentNotFound());
      await refreshD;
      expect(
        accent.current,
        const SystemAccentUnavailable(
          SystemAccentUnavailableReason.unsupported,
        ),
      );
      readC.complete(PortalAccentColor(0xFF333333));
      await refreshC;
      expect(
        accent.current,
        const SystemAccentUnavailable(
          SystemAccentUnavailableReason.unsupported,
        ),
      );
    });

    testWidgets(
      'dispose completes within disposeTimeout even when cancel/close hang and ignores late signals (fakeAsync)',
      (tester) async {
        final hangCancel = Completer<void>();
        final hangClose = Completer<void>();
        final source = _FakePortalSource(
          onRead: () async => PortalAccentColor(0xFF223344),
          onCancelChanges: () => hangCancel.future,
          onClose: () => hangClose.future,
        );
        final accent = LinuxSystemAccent(source: source);
        await tester.pump();
        expect(accent.current, SystemAccentAvailable(0xFF223344));

        var disposed = false;
        unawaited(accent.dispose().then((_) => disposed = true));
        await tester.pump();
        expect(disposed, isFalse);

        // Single bounded 500ms disposeTimeout covers both cancel and close.
        await tester.pump(const Duration(milliseconds: 499));
        expect(disposed, isFalse);
        await tester.pump(const Duration(milliseconds: 1));
        expect(disposed, isTrue);

        // Late signals after dispose are ignored.
        source.emitSignal(PortalAccentColor(0xFF999999));
        await tester.pump();
        expect(accent.current, SystemAccentAvailable(0xFF223344));
      },
    );
  });

  group('platform choice, providers & buildHilodyRoot isolation', () {
    test(
      'UnsupportedSystemAccent is synchronously unavailable and silent',
      () async {
        const source = UnsupportedSystemAccent();
        expect(
          source.current,
          const SystemAccentUnavailable(
            SystemAccentUnavailableReason.unsupported,
          ),
        );
        expect(await source.changes.isEmpty, isTrue);
        await source.refresh();
        await source.dispose();
      },
    );

    test('systemAccentFactoryFor and systemAccentSourceFor map OSes without opening real D-Bus', () async {
      var clientOpens = 0;
      final linuxFactory = systemAccentFactoryFor(
        'linux',
        createLinuxPortalSource: () => DBusPortalAccentSource(
          createClient: () {
            clientOpens++;
            throw StateError('must not open D-Bus client during selection');
          },
        ),
      );
      await pumpEventQueue();
      expect(clientOpens, 0);

      final fakePortal = _FakePortalSource(
        onRead: () async => PortalAccentColor(0xFF112233),
      );
      final linux = systemAccentSourceFor(
        'linux',
        createLinuxPortalSource: () => fakePortal,
      );
      expect(linux, isA<LinuxSystemAccent>());
      await pumpEventQueue();
      expect(fakePortal.readCount, 1);
      expect(clientOpens, 0);
      await linux.dispose();

      final androidFactory = systemAccentFactoryFor('android');
      final android = androidFactory();
      expect(android, isA<AndroidSystemAccent>());
      await android.dispose();

      for (final os in ['ios', 'macos', 'windows', 'fuchsia']) {
        expect(
          systemAccentFactoryFor(os)(),
          isA<UnsupportedSystemAccent>(),
          reason: os,
        );
      }

      // Invoking linuxFactory with the throwing spy is intentionally omitted
      // above; verify the selected factory itself is non-null and lazy.
      expect(linuxFactory, isNotNull);
      expect(clientOpens, 0);
    });

    test('systemAccentSourceProvider defaults to UnsupportedSystemAccent and systemAccentProvider mirrors source', () async {
      final defaultContainer = ProviderContainer();
      addTearDown(defaultContainer.dispose);
      expect(
        defaultContainer.read(systemAccentSourceProvider),
        isA<UnsupportedSystemAccent>(),
      );
      expect(
        defaultContainer.read(systemAccentProvider),
        const SystemAccentUnavailable(
          SystemAccentUnavailableReason.unsupported,
        ),
      );

      final fake = FakeSystemAccent(const SystemAccentPending());
      addTearDown(fake.dispose);
      final container = ProviderContainer(
        overrides: [systemAccentSourceProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      expect(container.read(systemAccentProvider), const SystemAccentPending());

      final seen = <SystemAccentState>[];
      container.listen(systemAccentProvider, (_, next) => seen.add(next));

      fake.setAvailable(0xFF335577);
      fake.setUnavailable(SystemAccentUnavailableReason.needsAndroid12);
      await pumpEventQueue();

      expect(seen, [
        SystemAccentAvailable(0xFF335577),
        const SystemAccentUnavailable(
          SystemAccentUnavailableReason.needsAndroid12,
        ),
      ]);
      expect(
        container.read(systemAccentProvider),
        const SystemAccentUnavailable(
          SystemAccentUnavailableReason.needsAndroid12,
        ),
      );
    });

    testWidgets(
      'buildHilodyRoot defaults to UnsupportedSystemAccent without opening D-Bus and allows test override',
      (tester) async {
        final db = openTestDb();
        addTearDown(() => tester.runAsync(db.close));
        final dir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('accent-boot-default-'),
        );
        addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));

        BootstrapResult makeStarted() => BootstrapResult(
          nativeVersions: 'test',
          paths: TestAppPaths.single(dir!),
          settings: MemorySettingsStore(),
          deviceId: 'test-device',
          database: db,
          registry: ExtensionRegistry(),
        );

        late WidgetRef capturedRef;
        await tester.pumpWidget(
          buildHilodyRoot(
            started: makeStarted(),
            fontRegistrar: FontRegistrar(),
            resolveWindowMode: () async => false,
            edgeToEdge: false,
            overrides: [
              networkCostProvider.overrideWithValue(_FakeNetworkCost()),
            ],
            child: Consumer(
              builder: (_, ref, _) {
                capturedRef = ref;
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        try {
          expect(
            capturedRef.read(systemAccentSourceProvider),
            isA<UnsupportedSystemAccent>(),
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(pumpEventQueue);
          await tester.pump(const Duration(milliseconds: 1));
        }

        // Explicit test override works with no duplicate override error.
        final testOverride = FakeSystemAccent(
          SystemAccentAvailable(0xFF667788),
        );
        addTearDown(testOverride.dispose);
        await tester.pumpWidget(
          buildHilodyRoot(
            started: makeStarted(),
            fontRegistrar: FontRegistrar(),
            resolveWindowMode: () async => false,
            edgeToEdge: false,
            overrides: [
              networkCostProvider.overrideWithValue(_FakeNetworkCost()),
              systemAccentSourceProvider.overrideWithValue(testOverride),
            ],
            child: Consumer(
              builder: (_, ref, _) {
                capturedRef = ref;
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        try {
          expect(
            capturedRef.read(systemAccentProvider),
            SystemAccentAvailable(0xFF667788),
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(pumpEventQueue);
          await tester.pump(const Duration(milliseconds: 1));
        }
      },
    );

    testWidgets(
      'buildHilodyRoot wires createSystemAccent lazily and disposes it on unmount',
      (tester) async {
        final db = openTestDb();
        addTearDown(() => tester.runAsync(db.close));
        final dir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('accent-boot-create-'),
        );
        addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));

        final created = FakeSystemAccent(SystemAccentAvailable(0xFF114477));
        var factoryCalls = 0;
        late WidgetRef capturedRef;
        await tester.pumpWidget(
          buildHilodyRoot(
            started: BootstrapResult(
              nativeVersions: 'test',
              paths: TestAppPaths.single(dir!),
              settings: MemorySettingsStore(),
              deviceId: 'test-device',
              database: db,
              registry: ExtensionRegistry(),
            ),
            fontRegistrar: FontRegistrar(),
            resolveWindowMode: () async => false,
            edgeToEdge: false,
            createSystemAccent: () {
              factoryCalls++;
              return created;
            },
            overrides: [
              networkCostProvider.overrideWithValue(_FakeNetworkCost()),
            ],
            child: Consumer(
              builder: (_, ref, _) {
                capturedRef = ref;
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        expect(factoryCalls, 0);
        expect(
          capturedRef.read(systemAccentProvider),
          SystemAccentAvailable(0xFF114477),
        );
        expect(factoryCalls, 1);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(pumpEventQueue);
        await tester.pump(const Duration(milliseconds: 1));
        expect(created.disposeCount, 1);
      },
    );
  });
}
