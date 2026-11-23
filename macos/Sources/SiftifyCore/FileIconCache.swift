import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class FileIconCache {
    static let shared = FileIconCache()

    private var iconsByPath: [String: NSImage] = [:]
    private lazy var fallbackFileIcon: NSImage = NSWorkspace.shared.icon(for: .data)

    private init() {}

    func icon(forPath path: String) -> NSImage {
        guard !path.isEmpty else {
            return fallbackFileIcon
        }
        if let existing = iconsByPath[path] {
            return existing
        }
        if iconsByPath.count >= 2048 {
            iconsByPath.removeAll(keepingCapacity: true)
        }
        let resolved = NSWorkspace.shared.icon(forFile: path)
        iconsByPath[path] = resolved
        return resolved
    }
}
