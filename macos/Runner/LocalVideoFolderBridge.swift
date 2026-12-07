import Cocoa
import FlutterMacOS

final class LocalVideoFolderBridge {
  private static let channelName = "com.meteor.kikoeruflutter/local_video_folder"
  private static let resourceKeys: Set<URLResourceKey> = [
    .isDirectoryKey,
    .isSymbolicLinkKey,
    .contentModificationDateKey,
    .fileSizeKey,
  ]

  private enum ErrorCode {
    static let alreadyActive = "already_active"
    static let pickerUnavailable = "picker_unavailable"
    static let folderAccessFailed = "folder_access_failed"
    static let invalidArguments = "invalid_arguments"
    static let accessDenied = "access_denied"
    static let listFailed = "list_failed"
    static let releaseFailed = "release_failed"
  }

  private enum ListError: Error {
    case inaccessible
    case failed
  }

  private final class FolderSession {
    let url: URL
    var isAccessing: Bool

    init(url: URL, isAccessing: Bool) {
      self.url = url
      self.isAccessing = isAccessing
    }
  }

  private let channel: FlutterMethodChannel
  private var pendingPick: FlutterResult?
  private var sessions: [String: FolderSession] = [:]

  init(controller: FlutterViewController) {
    channel = FlutterMethodChannel(
      name: LocalVideoFolderBridge.channelName,
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "pickFolder":
      pickFolder(result: result)
    case "listVideos":
      listVideos(call: call, result: result)
    case "releaseFolder":
      releaseFolder(call: call, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func pickFolder(result: @escaping FlutterResult) {
    guard pendingPick == nil else {
      result(
        FlutterError(
          code: ErrorCode.alreadyActive,
          message: "A local video folder picker is already active.",
          details: nil
        )
      )
      return
    }
    guard NSApp != nil else {
      result(
        FlutterError(
          code: ErrorCode.pickerUnavailable,
          message: "The local video folder picker is unavailable.",
          details: nil
        )
      )
      return
    }

    pendingPick = result
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false

    let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
      guard let self = self, let pending = self.pendingPick else {
        return
      }
      self.pendingPick = nil
      guard response == .OK, let url = panel.url else {
        pending(nil)
        return
      }
      self.completePick(url: url, result: pending)
    }

    if let window = NSApp.keyWindow ?? NSApp.mainWindow {
      panel.beginSheetModal(for: window, completionHandler: completion)
    } else {
      panel.begin(completionHandler: completion)
    }
  }

  private func completePick(url: URL, result: @escaping FlutterResult) {
    guard url.startAccessingSecurityScopedResource() else {
      result(
        FlutterError(
          code: ErrorCode.folderAccessFailed,
          message: "Unable to access the selected folder.",
          details: nil
        )
      )
      return
    }

    do {
      let bookmark = try url.bookmarkData(
        options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
        includingResourceValuesForKeys: nil,
        relativeTo: nil
      )
      let id = bookmark.base64EncodedString()
      if let existing = sessions[id], existing.isAccessing {
        existing.url.stopAccessingSecurityScopedResource()
      }
      sessions[id] = FolderSession(url: url, isAccessing: true)

      let displayName = FileManager.default.displayName(atPath: url.path)
      let fallbackName = url.lastPathComponent.isEmpty ? "Selected folder" : url.lastPathComponent
      result([
        "id": id,
        "name": displayName.isEmpty ? fallbackName : displayName,
      ])
    } catch {
      url.stopAccessingSecurityScopedResource()
      result(
        FlutterError(
          code: ErrorCode.folderAccessFailed,
          message: "Unable to create a bookmark for the selected folder.",
          details: nil
        )
      )
    }
  }

  private func listVideos(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let arguments = call.arguments as? [String: Any],
      let rawId = arguments["id"] as? String,
      let rawExtensions = arguments["extensions"] as? [Any]
    else {
      result(
        FlutterError(
          code: ErrorCode.invalidArguments,
          message: "id and extensions are required.",
          details: nil
        )
      )
      return
    }

    let id = rawId.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !id.isEmpty else {
      result(
        FlutterError(
          code: ErrorCode.invalidArguments,
          message: "id and extensions are required.",
          details: nil
        )
      )
      return
    }

    let extensions = Set(
      rawExtensions
        .compactMap { $0 as? String }
        .map { rawExtension -> String in
          let trimmed = rawExtension
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
          return String(trimmed.drop(while: { $0 == "." }))
        }
        .filter { !$0.isEmpty }
    )
    if extensions.isEmpty {
      result([[String: Any]]())
      return
    }

    let session: FolderSession
    if let existing = sessions[id] {
      session = existing
    } else {
      guard let bookmark = Data(base64Encoded: id) else {
        result(
          FlutterError(
            code: ErrorCode.invalidArguments,
            message: "The folder id is not a valid bookmark token.",
            details: nil
          )
        )
        return
      }

      var isStale = false
      let url: URL
      do {
        url = try URL(
          resolvingBookmarkData: bookmark,
          options: [.withSecurityScope],
          relativeTo: nil,
          bookmarkDataIsStale: &isStale
        )
      } catch {
        result(
          FlutterError(
            code: ErrorCode.accessDenied,
            message: "The selected folder is no longer accessible.",
            details: nil
          )
        )
        return
      }
      guard !isStale else {
        result(
          FlutterError(
            code: ErrorCode.accessDenied,
            message: "The selected folder authorization is stale. Select the folder again.",
            details: nil
          )
        )
        return
      }
      guard url.startAccessingSecurityScopedResource() else {
        result(
          FlutterError(
            code: ErrorCode.accessDenied,
            message: "The selected folder is no longer accessible.",
            details: nil
          )
        )
        return
      }

      session = FolderSession(url: url, isAccessing: true)
      sessions[id] = session
    }

    if !session.isAccessing {
      guard session.url.startAccessingSecurityScopedResource() else {
        result(
          FlutterError(
            code: ErrorCode.accessDenied,
            message: "The selected folder is no longer accessible.",
            details: nil
          )
        )
        return
      }
      session.isAccessing = true
    }

    let rootURL = session.url
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        let videos = try LocalVideoFolderBridge.collectVideos(
          in: rootURL,
          extensions: extensions
        )
        DispatchQueue.main.async {
          result(videos)
        }
      } catch ListError.inaccessible {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: ErrorCode.accessDenied,
              message: "The selected folder is no longer accessible.",
              details: nil
            )
          )
        }
      } catch {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: ErrorCode.listFailed,
              message: "Unable to list videos in the selected folder.",
              details: nil
            )
          )
        }
      }
    }
  }

  private func releaseFolder(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let arguments = call.arguments as? [String: Any],
      let rawId = arguments["id"] as? String
    else {
      result(
        FlutterError(
          code: ErrorCode.invalidArguments,
          message: "id is required.",
          details: nil
        )
      )
      return
    }

    let id = rawId.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !id.isEmpty, Data(base64Encoded: id) != nil else {
      result(
        FlutterError(
          code: ErrorCode.invalidArguments,
          message: "id is required.",
          details: nil
        )
      )
      return
    }

    if let session = sessions.removeValue(forKey: id), session.isAccessing {
      session.url.stopAccessingSecurityScopedResource()
    }
    result(nil)
  }

  private static func collectVideos(
    in rootURL: URL,
    extensions: Set<String>
  ) throws -> [[String: Any]] {
    let fileManager = FileManager.default
    var enumerationError: Error?
    guard
      let enumerator = fileManager.enumerator(
        at: rootURL,
        includingPropertiesForKeys: Array(resourceKeys),
        options: [.skipsPackageDescendants],
        errorHandler: { _, error in
          if enumerationError == nil {
            enumerationError = error
          }
          return true
        }
      )
    else {
      throw ListError.inaccessible
    }

    let rootPath = rootURL.standardizedFileURL.path
    let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
    var videos: [[String: Any]] = []

    for case let fileURL as URL in enumerator {
      let candidatePath = fileURL.standardizedFileURL.path
      guard candidatePath.hasPrefix(rootPrefix) else {
        continue
      }

      guard let values = try? fileURL.resourceValues(forKeys: resourceKeys) else {
        continue
      }

      if values.isSymbolicLink == true {
        var isDirectory: ObjCBool = false
        if fileManager.fileExists(atPath: fileURL.path, isDirectory: &isDirectory),
           isDirectory.boolValue {
          enumerator.skipDescendants()
        }
        continue
      }
      if values.isDirectory == true {
        continue
      }

      let fileExtension = fileURL.pathExtension.lowercased()
      guard extensions.contains(fileExtension) else {
        continue
      }

      let relativePath = String(candidatePath.dropFirst(rootPrefix.count))
      let components = relativePath.split(separator: "/", omittingEmptySubsequences: true)
      let relativeDirectory = components.dropLast().joined(separator: "/")
      let modified = values.contentModificationDate.map {
        max(0, Int($0.timeIntervalSince1970 * 1000))
      } ?? 0
      let size = max(0, values.fileSize ?? 0)

      videos.append([
        "name": fileURL.lastPathComponent,
        "path": candidatePath,
        "relativeDirectory": relativeDirectory,
        "modified": modified,
        "size": size,
      ])
    }

    if enumerationError != nil {
      throw ListError.failed
    }
    return videos
  }
}
