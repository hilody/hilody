import Darwin
import Flutter
import UIKit
import UniformTypeIdentifiers

private func log(_ message: String) {
  NSLog("[DocumentChannel] %@", message)
}

private func failure(_ code: String) -> FlutterError {
  FlutterError(code: code, message: nil, details: nil)
}

private func resolvedPath(_ url: URL) -> String? {
  guard let resolved = realpath(url.path, nil) else { return nil }
  defer { free(resolved) }
  return String(cString: resolved)
}

/// The channel handler retains the picker delegate. All dialog state and
/// scoped URL handles belong to the main queue.
final class DocumentChannel: NSObject, UIDocumentPickerDelegate,
  UIAdaptivePresentationControllerDelegate
{
  private let registrar: FlutterPluginRegistrar
  private var picker: UIDocumentPickerViewController?
  private var reply: FlutterResult?
  private var resolvingKey: String?
  private var temporaryDirectory: URL?
  private var handles: [(key: String, url: URL)] = []

  private init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    super.init()
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let documents = DocumentChannel(registrar: registrar)
    let channel = FlutterMethodChannel(
      name: "kanaru/documents", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      documents.handle(call, result)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    log("call \(call.method) busy=\(reply != nil)")
    switch call.method {
    case "read":
      guard let key = args["uri"] as? String, let limit = args["max"] as? Int,
        limit >= 0, let url = handles.first(where: { $0.key == key })?.url
      else { return result(failure("not_found")) }
      DocumentRead(result).start(url, limit: limit)
    case "open", "export":
      guard reply == nil else { return result(failure("busy")) }
      reply = result
      if call.method == "open" {
        let extensions = args["extensions"] as? [String] ?? []
        let types = extensions.compactMap { UTType(filenameExtension: $0) }
        present(UIDocumentPickerViewController(forOpeningContentTypes: types + [.data], asCopy: false))
      } else {
        exportCopy(args)
      }
    case "create": result(failure("unavailable"))
    case "write": result(failure("unsupported"))
    case "discard": result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func exportCopy(_ args: [String: Any]) {
    guard let name = args["name"] as? String, !name.isEmpty,
      name != ".", name != "..", !name.contains("/"), !name.contains("\0"),
      let bytes = args["bytes"] as? FlutterStandardTypedData
    else { return finish(failure("io")) }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString, isDirectory: true)
    temporaryDirectory = directory
    let file = directory.appendingPathComponent(name, isDirectory: false)
    let data = bytes.data
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        try data.write(to: file)
        DispatchQueue.main.async {
          self.present(UIDocumentPickerViewController(forExporting: [file], asCopy: true))
        }
      } catch {
        DispatchQueue.main.async { self.finish(failure("io")) }
      }
    }
  }

  private func present(_ controller: UIDocumentPickerViewController) {
    guard let host = registrar.viewController, host.viewIfLoaded?.window != nil,
      host.presentedViewController == nil, !host.isBeingDismissed
    else {
      log("present refused: host=\(registrar.viewController != nil)")
      return finish(failure("unavailable"))
    }
    picker = controller
    controller.delegate = self
    controller.presentationController?.delegate = self
    host.present(controller, animated: true) {
      log("presented")
    }
  }

  /// Some iOS versions leave the picker on screen after a choice, and a late
  /// callback for an abandoned picker must not leave it stuck either.
  private func close(_ controller: UIDocumentPickerViewController) {
    log("close current=\(controller === picker) presented=\(controller.presentingViewController != nil)")
    if controller.presentingViewController != nil && !controller.isBeingDismissed {
      controller.dismiss(animated: true)
    }
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    log("swiped away")
    if presentationController.presentedViewController === picker { finish(nil) }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    log("cancelled")
    close(controller)
    if controller === picker { finish(nil) }
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
  ) {
    log("picked \(urls.count)")
    close(controller)
    guard controller === picker else { return }
    guard let url = urls.first else { return finish(nil) }
    if temporaryDirectory != nil {
      return finish(["name": url.lastPathComponent])
    }

    let key = UUID().uuidString
    handles.append((key, url))
    if handles.count > 8 { handles.removeFirst() }
    let response = ["uri": key, "name": url.lastPathComponent]
    guard url.isFileURL else { return finish(response) }

    // A provider may stall even during metadata lookup. Ignore any late
    // dismissal callback or path resolution belonging to an earlier picker.
    picker = nil
    resolvingKey = key
    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
      if self?.resolvingKey == key { self?.finish(failure("io")) }
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let path = resolvedPath(url)
      DispatchQueue.main.async {
        guard self.resolvingKey == key else { return }
        guard let path = path else { return self.finish(failure("io")) }
        var document = response
        document["localPath"] = path
        self.finish(document)
      }
    }
  }

  private func finish(_ value: Any?) {
    let outcome = (value as? FlutterError)?.code ?? (value == nil ? "nil" : "ok")
    log("finish \(outcome) reply=\(reply != nil)")
    let result = reply
    reply = nil
    resolvingKey = nil
    picker = nil
    if let directory = temporaryDirectory {
      try? FileManager.default.removeItem(at: directory)
      temporaryDirectory = nil
    }
    result?(value)
  }
}

/// A stuck provider must not hold the next read behind it. Only the main
/// queue consumes the reply, so a late coordinator callback is harmless.
private final class DocumentRead {
  private var reply: FlutterResult?
  private let coordinator = NSFileCoordinator(filePresenter: nil)

  init(_ result: @escaping FlutterResult) {
    reply = result
  }

  func start(_ url: URL, limit: Int) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
      guard let self = self, let result = self.reply else { return }
      self.reply = nil
      result(failure("io"))
      DispatchQueue.global().async { self.coordinator.cancel() }
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      var error: NSError?
      var answer: Any = failure("io")
      self.coordinator.coordinate(readingItemAt: url, options: [], error: &error) { file in
        answer = self.read(file, limit: limit)
      }
      let value: Any = error == nil ? answer : failure("io")
      DispatchQueue.main.async {
        self.reply?(value)
        self.reply = nil
      }
    }
  }

  private func read(_ url: URL, limit: Int) -> Any {
    do {
      guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
      else { return failure("not_found") }
      let file = try FileHandle(forReadingFrom: url)
      defer { try? file.close() }
      var data = Data()
      while true {
        let remaining = limit - data.count
        let count = min(64 * 1024 - 1, remaining) + 1
        guard let chunk = try file.read(upToCount: count), !chunk.isEmpty else {
          return FlutterStandardTypedData(bytes: data)
        }
        if chunk.count > remaining { return failure("too_large") }
        data.append(chunk)
      }
    } catch CocoaError.fileReadNoSuchFile {
      return failure("not_found")
    } catch {
      return failure("io")
    }
  }
}
