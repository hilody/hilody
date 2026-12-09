import Flutter
import UIKit

/// Opens a web link in the default handler (channel `kanaru/links`, method
/// `open`, argument map with `url`, answer true/false).
///
/// Same contract as `LinkChannel.kt`: only https links with a host and no user
/// info are opened, Dart checks the same rule, every call is answered exactly
/// once and the link is never logged.
enum LinkChannel {
  private static let channelName = "kanaru/links"

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "open" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let arguments = call.arguments as? [String: Any],
        let text = arguments["url"] as? String,
        let url = openableURL(text)
      else {
        result(false)
        return
      }
      DispatchQueue.main.async {
        UIApplication.shared.open(url, options: [:]) { opened in
          result(opened)
        }
      }
    }
  }

  /// The URL for `text` when it passes the rule, else nil. The URL that is
  /// checked is the one that is opened.
  private static func openableURL(_ text: String) -> URL? {
    guard let url = URL(string: text),
      let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      let scheme = parts.scheme, scheme.lowercased() == "https",
      let host = parts.host, !host.isEmpty,
      parts.user == nil, parts.password == nil,
      !authority(of: text).contains("@")
    else {
      return nil
    }
    return url
  }

  /// Raw text between `//` and the next `/`, `?` or `#`.
  private static func authority(of text: String) -> String {
    guard let marker = text.range(of: "//") else { return "" }
    let rest = text[marker.upperBound...]
    let end = rest.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? rest.endIndex
    return String(rest[..<end])
  }
}
