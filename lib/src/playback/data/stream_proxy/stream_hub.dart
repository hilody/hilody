import '../../domain/remote_origin.dart';
import '../remote_open_coordinator.dart' show OpenClock;
import 'failure_memory.dart';
import 'network_wake.dart';
import 'playthrough.dart';
import 'proxy_limits.dart';
import 'upstream_opener.dart';

typedef StreamConnection = ({UpstreamTarget target, UpstreamOpener opener});

/// Route-owned admission and upstream selection, checked for every chunk.
abstract interface class StreamHub {
  ProxyLimits get limits;
  OpenClock get clock;
  NetworkWake? get wake;
  FailureMemory get memory;
  Future<bool> canServe(String url);
  String sourceName(RemoteOrigin origin);
  StreamConnection? connectionFor(Playthrough playthrough);
}
