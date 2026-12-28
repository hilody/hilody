import Flutter
import UIKit

/// Opens a web link in the default handler (`open`) or offers it in the system
/// share sheet (`share`); `openExternal` opens a link the user was asked about.
/// Channel `hilody/links`, argument map with `url`, answer true/false.
///
/// Same contract as `LinkChannel.kt`: `open` and `share` take only https links
/// with a host and no user info, `openExternal` also takes http ones and any tg
/// link. Dart checks the same rules, every call is answered exactly once and
/// the link is never logged.
enum LinkChannel {
  private static let channelName = "hilody/links"

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard ["open", "share", "openExternal"].contains(call.method) else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let arguments = call.arguments as? [String: Any],
        let text = arguments["url"] as? String,
        let url = call.method == "openExternal" ? externalURL(text) : openableURL(text)
      else {
        result(false)
        return
      }
      DispatchQueue.main.async {
        if call.method == "share" {
          result(share(url))
        } else {
          UIApplication.shared.open(url, options: [:]) { opened in
            result(opened)
          }
        }
      }
    }
  }

  /// Presents the share sheet over whatever is on screen. False when there is
  /// no active scene or view controller.
  private static func share(_ url: URL) -> Bool {
    let scene = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }
    var host = scene?.windows.first { $0.isKeyWindow }?.rootViewController
    while let next = host?.presentedViewController { host = next }
    // A second tap while the sheet is up: it is there, nothing failed.
    if host is UIActivityViewController { return true }
    guard let top = host, top.viewIfLoaded?.window != nil, !top.isBeingDismissed
    else { return false }
    let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
    // iPad shows it as a popover and crashes without an anchor.
    if let popover = sheet.popoverPresentationController {
      popover.sourceView = top.view
      popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
      popover.permittedArrowDirections = []
    }
    top.present(sheet, animated: true)
    // Set at once when UIKit accepts the sheet: no completion to wait for.
    return sheet.presentingViewController != nil
  }

  /// The URL for `text` when `openExternal` takes it, else nil.
  private static func externalURL(_ text: String) -> URL? {
    if let url = URL(string: text), url.scheme?.lowercased() == "tg" { return url }
    return openableURL(text, schemes: ["https", "http"])
  }

  /// The URL for `text` when it passes the rule, else nil. The URL that is
  /// checked is the one that is opened.
  private static func openableURL(_ text: String, schemes: [String] = ["https"]) -> URL? {
    guard let url = URL(string: text),
      let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      let scheme = parts.scheme, schemes.contains(scheme.lowercased()),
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
