import Flutter
import WebKit

/// Removes the data of every web page shown in the app (channel
/// `hilody/web_data`, method `clear`, answer true).
///
/// Same contract as `WebDataChannel.kt`.
enum WebDataChannel {
  private static let channelName = "hilody/web_data"

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "clear" else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.main.async {
        WKWebsiteDataStore.default().removeData(
          ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
          modifiedSince: .distantPast
        ) {
          result(true)
        }
      }
    }
  }
}
