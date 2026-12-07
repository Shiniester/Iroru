import Flutter
import UIKit

final class LocalVideoFolderBridge: NSObject, UIDocumentPickerDelegate {
    private enum ErrorCode {
        static let alreadyActive = "already_active"
        static let pickerUnavailable = "picker_unavailable"
        static let folderAccessFailed = "folder_access_failed"
        static let invalidArguments = "invalid_arguments"
        static let accessDenied = "access_denied"
        static let listFailed = "list_failed"
        static let releaseFailed = "release_failed"
    }

    private struct FolderSession {
        let url: URL
        let startedAccessing: Bool
    }

    private let controller: FlutterViewController
    private let channel: FlutterMethodChannel
    private var pendingPickResult: FlutterResult?
    private var activePicker: UIDocumentPickerViewController?
    private var sessions: [String: FolderSession] = [:]

    init(controller: FlutterViewController) {
        self.controller = controller
        channel = FlutterMethodChannel(
            name: "com.meteor.kikoeruflutter/local_video_folder",
            binaryMessenger: controller.binaryMessenger
        )
        super.init()
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self else {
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
        guard pendingPickResult == nil else {
            result(FlutterError(
                code: ErrorCode.alreadyActive,
                message: "A local video folder picker is already active.",
                details: nil
            ))
            return
        }
        guard controller.presentedViewController == nil else {
            result(FlutterError(
                code: ErrorCode.pickerUnavailable,
                message: "The folder picker is not available.",
                details: nil
            ))
            return
        }

        // The string-based initializer is available on iOS 13 and avoids
        // strongly linking UniformTypeIdentifiers on older systems.
        let picker = UIDocumentPickerViewController(
            documentTypes: ["public.folder"],
            in: .open
        )
        picker.delegate = self
        picker.allowsMultipleSelection = false
        pendingPickResult = result
        activePicker = picker
        controller.present(picker, animated: true)
    }

    func documentPicker(
        _ controller: UIDocumentPickerViewController,
        didPickDocumentsAt urls: [URL]
    ) {
        guard controller === activePicker else { return }
        activePicker = nil
        guard let result = pendingPickResult else { return }
        guard let url = urls.first else {
            pendingPickResult = nil
            result(nil)
            return
        }

        let startedAccessing = url.startAccessingSecurityScopedResource()
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let bookmark = try url.bookmarkData(
                    options: [.minimalBookmark],
                    includingResourceValuesForKeys: nil,
                    relativeTo: nil
                )
                let id = bookmark.base64EncodedString()
                let name = LocalVideoFolderBridge.displayName(for: url)

                DispatchQueue.main.async {
                    let previous = self.sessions[id]
                    let sessionURL: URL
                    let sessionStartedAccessing: Bool
                    if startedAccessing,
                       let previous = previous,
                       previous.startedAccessing {
                        previous.url.stopAccessingSecurityScopedResource()
                        sessionURL = url
                        sessionStartedAccessing = true
                    } else if let previous = previous, previous.startedAccessing {
                        sessionURL = previous.url
                        sessionStartedAccessing = true
                    } else {
                        sessionURL = url
                        sessionStartedAccessing = startedAccessing
                    }
                    self.sessions[id] = FolderSession(
                        url: sessionURL,
                        startedAccessing: sessionStartedAccessing
                    )
                    self.pendingPickResult = nil
                    result(["id": id, "name": name])
                }
            } catch {
                if startedAccessing {
                    url.stopAccessingSecurityScopedResource()
                }
                DispatchQueue.main.async {
                    self.pendingPickResult = nil
                    result(FlutterError(
                        code: ErrorCode.folderAccessFailed,
                        message: "Unable to access the selected folder.",
                        details: nil
                    ))
                }
            }
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        guard controller === activePicker else { return }
        activePicker = nil
        guard let result = pendingPickResult else { return }
        pendingPickResult = nil
        result(nil)
    }

    private func listVideos(call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let arguments = call.arguments as? [String: Any],
              let id = arguments["id"] as? String,
              !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let rawExtensions = arguments["extensions"] as? [Any] else {
            result(FlutterError(
                code: ErrorCode.invalidArguments,
                message: "id and extensions are required.",
                details: nil
            ))
            return
        }

        let extensions = Set(rawExtensions.compactMap { element -> String? in
            guard let value = element as? String else { return nil }
            var normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            while normalized.hasPrefix(".") {
                normalized.removeFirst()
            }
            return normalized.isEmpty ? nil : normalized
        })
        guard !extensions.isEmpty else {
            result([Any]())
            return
        }

        let folderURL: URL
        if let session = sessions[id] {
            folderURL = session.url
            if !session.startedAccessing {
                let startedAccessing = session.url.startAccessingSecurityScopedResource()
                if startedAccessing {
                    sessions[id] = FolderSession(
                        url: session.url,
                        startedAccessing: true
                    )
                }
            }
        } else {
            guard let bookmark = Data(base64Encoded: id) else {
                result(FlutterError(
                    code: ErrorCode.invalidArguments,
                    message: "Invalid folder bookmark.",
                    details: nil
                ))
                return
            }
            var isStale = false
            do {
                let resolvedURL = try URL(
                    resolvingBookmarkData: bookmark,
                    options: [],
                    relativeTo: nil,
                    bookmarkDataIsStale: &isStale
                )
                guard !isStale else {
                    result(FlutterError(
                        code: ErrorCode.accessDenied,
                        message: "The selected folder is no longer authorized. Select it again.",
                        details: nil
                    ))
                    return
                }
                let startedAccessing = resolvedURL.startAccessingSecurityScopedResource()
                sessions[id] = FolderSession(
                    url: resolvedURL,
                    startedAccessing: startedAccessing
                )
                folderURL = resolvedURL
            } catch {
                result(FlutterError(
                    code: ErrorCode.accessDenied,
                    message: "The selected folder is no longer authorized. Select it again.",
                    details: nil
                ))
                return
            }
        }

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let videos = try LocalVideoFolderBridge.collectVideos(
                    in: folderURL,
                    extensions: extensions
                )
                DispatchQueue.main.async {
                    result(videos)
                }
            } catch LocalVideoFolderError.accessDenied {
                DispatchQueue.main.async {
                    result(FlutterError(
                        code: ErrorCode.accessDenied,
                        message: "The selected folder is no longer authorized. Select it again.",
                        details: nil
                    ))
                }
            } catch {
                DispatchQueue.main.async {
                    result(FlutterError(
                        code: ErrorCode.listFailed,
                        message: "Unable to list videos in the selected folder.",
                        details: nil
                    ))
                }
            }
        }
    }

    private func releaseFolder(call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let arguments = call.arguments as? [String: Any],
              let id = arguments["id"] as? String,
              !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            result(FlutterError(
                code: ErrorCode.invalidArguments,
                message: "id is required.",
                details: nil
            ))
            return
        }
        guard Data(base64Encoded: id) != nil else {
            result(FlutterError(
                code: ErrorCode.invalidArguments,
                message: "Invalid folder bookmark.",
                details: nil
            ))
            return
        }

        if let session = sessions.removeValue(forKey: id), session.startedAccessing {
            session.url.stopAccessingSecurityScopedResource()
        }
        result(nil)
    }

    private static func displayName(for url: URL) -> String {
        let displayName = FileManager.default.displayName(atPath: url.path)
        if !displayName.isEmpty {
            return displayName
        }
        return url.lastPathComponent.isEmpty ? "Selected folder" : url.lastPathComponent
    }

    private static func collectVideos(
        in rootURL: URL,
        extensions: Set<String>
    ) throws -> [[String: Any]] {
        let fileManager = FileManager.default
        let resourceKeys: [URLResourceKey] = [
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .contentModificationDateKey,
            .fileSizeKey,
        ]
        let keySet = Set(resourceKeys)
        let rootPath = rootURL.standardizedFileURL.path
        let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"

        guard fileManager.fileExists(atPath: rootPath),
              fileManager.isReadableFile(atPath: rootPath) else {
            throw LocalVideoFolderError.accessDenied
        }
        guard let enumerator = fileManager.enumerator(
            at: rootURL,
            includingPropertiesForKeys: resourceKeys,
            options: [.skipsPackageDescendants],
            errorHandler: { _, _ in true }
        ) else {
            throw LocalVideoFolderError.accessDenied
        }

        var videos: [[String: Any]] = []
        while let item = enumerator.nextObject() {
            guard let fileURL = item as? URL else { continue }
            let path = fileURL.standardizedFileURL.path
            guard path.hasPrefix(rootPrefix) else { continue }

            guard let values = try? fileURL.resourceValues(forKeys: keySet) else {
                continue
            }
            if values.isSymbolicLink == true {
                if values.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            if values.isDirectory == true {
                continue
            }

            let fileExtension = fileURL.pathExtension.lowercased()
            guard !fileExtension.isEmpty, extensions.contains(fileExtension) else {
                continue
            }

            let relativePath = String(path.dropFirst(rootPrefix.count))
            let relativeDirectory = (relativePath as NSString).deletingLastPathComponent
            let modified: Int
            if let modificationDate = values.contentModificationDate {
                modified = max(0, Int(modificationDate.timeIntervalSince1970 * 1000))
            } else {
                modified = 0
            }
            let size = max(0, values.fileSize ?? 0)

            videos.append([
                "name": fileURL.lastPathComponent,
                "path": path,
                "relativeDirectory": relativeDirectory,
                "modified": modified,
                "size": size,
            ])
        }
        return videos
    }
}

private enum LocalVideoFolderError: Error {
    case accessDenied
}
