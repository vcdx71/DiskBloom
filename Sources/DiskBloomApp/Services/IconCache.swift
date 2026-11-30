import AppKit
import DiskBloomCore
import Foundation
import UniformTypeIdentifiers

/// Fast main-actor cache of native macOS file and folder icons.
@MainActor
final class IconCache {
    static let shared = IconCache()

    private let cache = NSCache<NSString, NSImage>()
    private let genericFolderIcon: NSImage

    private init() {
        cache.countLimit = 600
        let folder = NSWorkspace.shared.icon(for: .folder)
        folder.size = NSSize(width: 24, height: 24)
        self.genericFolderIcon = folder
    }

    func icon(for node: ScanNode) -> NSImage {
        if node.isDirectory {
            // Packages (.app, .xcodeproj, etc.) and top-level special folders get real path icons.
            if node.isPackage || isSpecialFolder(node.name) {
                let key = ("path:" + node.fullPath) as NSString
                if let cached = cache.object(forKey: key) {
                    return cached
                }
                let img = NSWorkspace.shared.icon(forFile: node.fullPath)
                img.size = NSSize(width: 24, height: 24)
                cache.setObject(img, forKey: key)
                return img
            }
            return genericFolderIcon
        }

        let ext = node.fileExtension
        let key = ("ext:" + (ext.isEmpty ? "_generic_" : ext)) as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let img: NSImage
        if !ext.isEmpty, let utType = UTType(filenameExtension: ext) {
            img = NSWorkspace.shared.icon(for: utType)
        } else {
            img = NSWorkspace.shared.icon(for: .data)
        }
        img.size = NSSize(width: 24, height: 24)
        cache.setObject(img, forKey: key)
        return img
    }

    func icon(forVolumeURL url: URL) -> NSImage {
        let key = ("vol:" + url.path) as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        img.size = NSSize(width: 36, height: 36)
        cache.setObject(img, forKey: key)
        return img
    }

    private func isSpecialFolder(_ name: String) -> Bool {
        switch name {
        case "Applications", "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Library", "Developer", "Public":
            return true
        default:
            return false
        }
    }
}
