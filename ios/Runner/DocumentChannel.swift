import Darwin
import Flutter
import UIKit
import UniformTypeIdentifiers
import os

/// Failures only; public so a release build shows them in the device log.
private let logger = Logger(subsystem: "io.github.hilody.hilody", category: "DocumentChannel")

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
  private var persistFolder: Bool?
  // Main queue only. Each stored URL owns one successful startAccessing call.
  // A close or a fresh pick invalidates earlier in-flight resolutions for the id.
  private var pending: [String: URL] = [:]
  private var open: [Int: URL] = [:]
  // A renewal may arrive after the batch reply. Deliver it with the next path.
  private var renewals: [Int: Data] = [:]
  private var generation: [Int: Int] = [:]
  private var handles: [(key: String, url: URL)] = []

  private init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    super.init()
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let documents = DocumentChannel(registrar: registrar)
    let channel = FlutterMethodChannel(
      name: "hilody/documents", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      documents.handle(call, result)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "excludeFromBackup":
      guard let path = args["path"] as? String else { return result(failure("io")) }
      var url = URL(fileURLWithPath: path)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      do {
        try url.setResourceValues(values)
        result(nil)
      } catch {
        result(failure("io"))
      }
    case "pickFolder":
      guard reply == nil else { return result(failure("busy")) }
      reply = result
      persistFolder = args["persist"] as? Bool ?? false
      let controller = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
      controller.directoryURL = (args["initialDirectory"] as? String).map {
        URL(fileURLWithPath: $0, isDirectory: true)
      } ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
      present(controller)
    case "openAccess":
      guard let rows = call.arguments as? [[String: Any]] else { return result(failure("io")) }
      openAccess(rows, result)
    case "adoptAccess":
      guard let id = args["id"] as? Int, let path = args["path"] as? String,
        let url = pending.removeValue(forKey: path)
      else { return result(failure("not_found")) }
      generation[id, default: 0] += 1
      renewals[id] = nil
      open.updateValue(url, forKey: id)?.stopAccessingSecurityScopedResource()
      result(nil)
    case "discardAccess":
      guard let path = args["path"] as? String else { return result(failure("io")) }
      pending.removeValue(forKey: path)?.stopAccessingSecurityScopedResource()
      result(nil)
    case "closeAccess":
      guard let id = args["id"] as? Int else { return result(failure("io")) }
      generation[id, default: 0] += 1
      renewals[id] = nil
      open.removeValue(forKey: id)?.stopAccessingSecurityScopedResource()
      result(nil)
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

  private func resolveFolder(_ url: URL, persist: Bool) {
    let key = UUID().uuidString
    resolvingKey = key
    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
      if self?.resolvingKey == key { self?.finish(failure("io")) }
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let scoped = url.startAccessingSecurityScopedResource()
      var retainScope = false
      defer { if scoped && !retainScope { url.stopAccessingSecurityScopedResource() } }
      do {
        guard url.isFileURL, let path = resolvedPath(url),
          let home = resolvedPath(URL(fileURLWithPath: NSHomeDirectory()))
        else { throw CocoaError(.fileReadUnknown) }
        let external = path != home && !path.hasPrefix(home + "/")
        var bookmark: Data?
        if persist && external {
          guard scoped else { throw CocoaError(.fileReadNoPermission) }
          bookmark = try url.bookmarkData()
          retainScope = true
        }
        let data = bookmark
        DispatchQueue.main.async {
          guard self.resolvingKey == key else {
            if data != nil { url.stopAccessingSecurityScopedResource() }
            return
          }
          var response: [String: Any] = ["path": path]
          if let bytes = data {
            self.pending.updateValue(url, forKey: path)?.stopAccessingSecurityScopedResource()
            response["bookmark"] = FlutterStandardTypedData(bytes: bytes)
          }
          self.finish(response)
        }
      } catch {
        DispatchQueue.main.async {
          if self.resolvingKey == key { self.finish(failure("folder_access")) }
        }
      }
    }
  }

  // Only read and written on the main queue.
  private final class AccessRow {
    let id: Int
    let version: Int
    var path: String?

    init(id: Int, version: Int) {
      self.id = id
      self.version = version
    }
  }

  private func openAccess(_ rows: [[String: Any]], _ result: @escaping FlutterResult) {
    // All batch state and scope ownership stay on the main queue. Return ready
    // rows before Dart's five-second deadline, but keep late grants for retries.
    let group = DispatchGroup()
    var response: [AccessRow] = []
    for row in rows {
      guard let id = row["id"] as? Int, let root = row["root"] as? String,
        let bytes = row["bookmark"] as? FlutterStandardTypedData
      else { continue }
      let output = AccessRow(id: id, version: generation[id, default: 0])
      response.append(output)
      let current = open[id]
      let data = bytes.data
      group.enter()
      DispatchQueue.global(qos: .userInitiated).async {
        if let url = current, let path = resolvedPath(url),
          !path.split(separator: "/").contains(".Trash")
        {
          DispatchQueue.main.async {
            output.path = path
            group.leave()
          }
          return
        }
        let folder = Self.resolveBookmark(data, root: root)
        DispatchQueue.main.async {
          defer { group.leave() }
          guard self.generation[id, default: 0] == output.version else {
            folder?.url.stopAccessingSecurityScopedResource()
            return
          }
          // The held URL no longer reaches the folder: release its scope, so
          // this and later calls go by the bookmark.
          if let stale = current, self.open[id] == stale {
            self.open[id] = nil
            stale.stopAccessingSecurityScopedResource()
          }
          guard let folder = folder else { return }
          // Overlapping retries may finish in either order.
          if let existing = self.open[id] {
            folder.url.stopAccessingSecurityScopedResource()
            guard existing == folder.url else { return }
          } else {
            self.open[id] = folder.url
            self.renewals[id] = folder.bookmark
          }
          output.path = folder.path
        }
      }
    }
    var reply: FlutterResult? = result
    let finish = {
      guard let send = reply else { return }
      reply = nil
      send(response.map { row -> [String: Any] in
        guard self.generation[row.id, default: 0] == row.version, let path = row.path else {
          return ["id": row.id, "ok": false]
        }
        var entry: [String: Any] = ["id": row.id, "ok": true, "path": path]
        if let bytes = self.renewals.removeValue(forKey: row.id) {
          entry["bookmark"] = FlutterStandardTypedData(bytes: bytes)
        }
        return entry
      })
    }
    group.notify(queue: .main, execute: finish)
    DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: finish)
  }

  private static func resolveBookmark(
    _ data: Data, root: String
  ) -> (url: URL, path: String, bookmark: Data?)? {
    do {
      var stale = false
      let url = try URL(
        resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
        relativeTo: nil, bookmarkDataIsStale: &stale)
      guard !url.pathComponents.contains(".Trash"), url.startAccessingSecurityScopedResource() else {
        logger.error("folder access failed: stale=\(stale, privacy: .public)")
        return nil
      }
      guard let path = resolvedPath(url), !path.split(separator: "/").contains(".Trash") else {
        url.stopAccessingSecurityScopedResource()
        logger.error("folder path unavailable")
        return nil
      }
      var directory: ObjCBool = false
      let manager = FileManager.default
      guard manager.fileExists(atPath: path, isDirectory: &directory), directory.boolValue,
        manager.isReadableFile(atPath: path)
      else {
        url.stopAccessingSecurityScopedResource()
        logger.error("folder is unreadable or not a directory")
        return nil
      }
      var renewed: Data?
      if stale || (path != root && path != "/private" + root && root != "/private" + path) {
        do { renewed = try url.bookmarkData() }
        catch { logger.error("bookmark renewal failed: \((error as NSError).code, privacy: .public)") }
      }
      return (url, path, renewed)
    } catch {
      logger.error("bookmark resolution failed: \((error as NSError).code, privacy: .public)")
      return nil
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
      logger.error("present refused: host=\(self.registrar.viewController != nil, privacy: .public)")
      if persistFolder != nil { return finish(nil) }
      return finish(failure("unavailable"))
    }
    picker = controller
    controller.delegate = self
    controller.presentationController?.delegate = self
    host.present(controller, animated: true)
  }

  /// Some iOS versions leave the picker on screen after a choice, and a late
  /// callback for an abandoned picker must not leave it stuck either.
  private func close(_ controller: UIDocumentPickerViewController) {
    if controller.presentingViewController != nil && !controller.isBeingDismissed {
      controller.dismiss(animated: true)
    }
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    if presentationController.presentedViewController === picker { finish(nil) }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    close(controller)
    if controller === picker { finish(nil) }
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
  ) {
    close(controller)
    guard controller === picker else { return }
    guard let url = urls.first else { return finish(nil) }
    if let persist = persistFolder {
      picker = nil
      resolveFolder(url, persist: persist)
      return
    }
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
    if let error = value as? FlutterError {
      logger.error("failed: \(error.code, privacy: .public)")
    }
    let result = reply
    reply = nil
    persistFolder = nil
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
