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

  final Future<void> Function()? onClose;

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
    closed = true;
    await onClose?.call();
  }
}

DBusMethodSuccessResponse _rgbReply(double r, double g, double b) =>
    DBusMethodSuccessResponse([
      DBusVariant(DBusStruct([DBusDouble(r), DBusDouble(g), DBusDouble(b)])),
    ]);

DBusMethodResponseException _dbusError(String errorName) =>
    DBusMethodResponseException(DBusMethodErrorResponse(errorName));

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
      '3s ReadOne timeout stays Pending without subscribing and recovers on refresh (fakeAsync)',
      (tester) async {
        final hanging = Completer<PortalAccentReadResult>();
        final source = _FakePortalSource(onRead: () => hanging.future);
        final accent = LinuxSystemAccent(source: source);

        await tester.pump();
        expect(source.readCount, 1);
        expect(source.listenCount, 0);
        expect(accent.current, const SystemAccentPending());

        // Still pending just before the 3s deadline.
        await tester.pump(const Duration(milliseconds: 2999));
        expect(accent.current, const SystemAccentPending());
        expect(source.listenCount, 0);

        // At 3s the timeout triggers: remains Pending (not Unavailable), no subscribe.
        await tester.pump(const Duration(milliseconds: 1));
        expect(accent.current, const SystemAccentPending());
        expect(source.listenCount, 0);

        // A later refresh succeeds and subscribes.
        source.setOnRead(() async => PortalAccentColor(0xFF4488CC));
        unawaited(accent.refresh());
        await tester.pump();
        expect(accent.current, SystemAccentAvailable(0xFF4488CC));
        expect(source.listenCount, 1);

        await accent.dispose();
        await tester.pump();
      },
    );

    testWidgets(
      'disposing during a hanging ReadOne cancels the read timer immediately (fakeAsync)',
      (tester) async {
        final hanging = Completer<PortalAccentReadResult>();
        final source = _FakePortalSource(onRead: () => hanging.future);
        final accent = LinuxSystemAccent(source: source);

        await tester.pump();
        await accent.dispose();
        await tester.pump();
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

        // 500ms for cancel + 500ms for close = 1000ms max.
        await tester.pump(const Duration(milliseconds: 500));
        expect(disposed, isFalse);
        await tester.pump(const Duration(milliseconds: 500));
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

    test(
      'systemAccentSourceFor maps android, linux and unsupported OSes',
      () async {
        final android = systemAccentSourceFor('android');
        expect(android, isA<AndroidSystemAccent>());
        await android.dispose();

        final linux = systemAccentSourceFor('linux');
        expect(linux, isA<LinuxSystemAccent>());
        await linux.dispose();

        for (final os in ['ios', 'macos', 'windows', 'fuchsia']) {
          expect(
            systemAccentSourceFor(os),
            isA<UnsupportedSystemAccent>(),
            reason: os,
          );
        }
      },
    );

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
