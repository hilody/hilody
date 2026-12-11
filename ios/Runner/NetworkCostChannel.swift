import Flutter
import Network

/// Tells Dart whether the network costs the user (event channel
/// `kanaru/network_cost`; every message is `unmetered`, `metered`, `offline`
/// or `unknown`).
///
/// Same contract as `NetworkCostChannel.kt`: the level is sent as soon as Dart
/// listens and again on every path change; the monitor runs only while Dart
/// listens. An expensive (cellular, hotspot) or constrained (Low Data Mode)
/// path is `metered`; an unsatisfied path is `offline`.
enum NetworkCostChannel {
  private static let channelName = "kanaru/network_cost"
  private static let handler = Handler()

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterEventChannel(name: channelName, binaryMessenger: messenger)
    channel.setStreamHandler(handler)
  }

  fileprivate static func level(of path: NWPath) -> String {
    if path.status != .satisfied { return "offline" }
    return path.isExpensive || path.isConstrained ? "metered" : "unmetered"
  }

  private final class Handler: NSObject, FlutterStreamHandler {
    private var monitor: NWPathMonitor?

    func onListen(
      withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
    ) -> FlutterError? {
      monitor?.cancel()
      let monitor = NWPathMonitor()
      monitor.pathUpdateHandler = { path in
        let level = NetworkCostChannel.level(of: path)
        // The sink must be used on the main thread.
        DispatchQueue.main.async { events(level) }
      }
      monitor.start(queue: DispatchQueue(label: "hilody.network_cost"))
      self.monitor = monitor
      return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
      monitor?.cancel()
      monitor = nil
      return nil
    }
  }
}
