import Foundation

/// Semantic storage categories for visual encoding and filtering.
public enum FileCategory: Int, CaseIterable, Identifiable, Sendable, Hashable, Codable {
    case video = 0
    case images = 1
    case audio = 2
    case documents = 3
    case archives = 4
    case code = 5
    case apps = 6
    case caches = 7
    case other = 8

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .video: "Video"
        case .images: "Images"
        case .audio: "Audio"
        case .documents: "Documents"
        case .archives: "Archives"
        case .code: "Code & Dev"
        case .apps: "Apps & Images"
        case .caches: "Caches & Logs"
        case .other: "Other"
        }
    }

    public var shortName: String {
        switch self {
        case .video: "Video"
        case .images: "Images"
        case .audio: "Audio"
        case .documents: "Docs"
        case .archives: "Archives"
        case .code: "Code"
        case .apps: "Apps"
        case .caches: "Caches"
        case .other: "Other"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .video: "film.fill"
        case .images: "photo.fill"
        case .audio: "waveform"
        case .documents: "doc.text.fill"
        case .archives: "archivebox.fill"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .apps: "app.badge.fill"
        case .caches: "tray.2.fill"
        case .other: "doc.fill"
        }
    }

    /// Directories whose contents are predominantly caches, build artifacts, or logs.
    public static let cacheDirectoryNames: Set<String> = [
        "Caches",
        "Logs",
        ".cache",
        "CachedData",
        "GPUCache",
        "Code Cache",
        "ShaderCache",
        "DerivedData",
        "Cache_Data",
        "CrashReporter",
        "DiagnosticReports"
    ]

    /// macOS bundle extensions commonly treated as packages.
    public static let packageExtensions: Set<String> = [
        "app",
        "bundle",
        "framework",
        "kext",
        "plugin",
        "xpc",
        "appex",
        "xcodeproj",
        "xcworkspace",
        "xcarchive",
        "playground",
        "photoslibrary",
        "fcpbundle",
        "logicx",
        "band",
        "rtfd",
        "pages",
        "numbers",
        "key",
        "vmwarevm",
        "pvm",
        "utm"
    ]

    private static let extensionLookup: [String: FileCategory] = {
        var map: [String: FileCategory] = [:]
        let groups: [(FileCategory, [String])] = [
            (.video, [
                "mp4", "mov", "mkv", "avi", "webm", "m4v", "wmv", "flv", "ts", "m2ts",
                "mpg", "mpeg", "3gp", "ogv", "vob", "rmvb", "prores", "braw", "r3d", "mxf"
            ]),
            (.images, [
                "jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp",
                "svg", "ico", "icns", "raw", "cr2", "cr3", "nef", "arw", "dng", "orf", "raf",
                "psd", "psb", "ai", "eps", "avif", "jxl", "exr", "hdr", "tga", "sketch", "fig"
            ]),
            (.audio, [
                "mp3", "m4a", "aac", "flac", "wav", "aiff", "aif", "ogg", "opus", "wma",
                "alac", "mid", "midi", "caf", "m4b", "m4r", "ac3", "dts", "dsf", "ape"
            ]),
            (.documents, [
                "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key",
                "txt", "rtf", "rtfd", "md", "markdown", "csv", "tsv", "epub", "mobi", "azw3",
                "odt", "ods", "odp", "tex", "org", "rst", "ics", "vcf", "eml", "msg", "mbox"
            ]),
            (.archives, [
                "zip", "tar", "gz", "tgz", "bz2", "tbz2", "xz", "txz", "7z", "rar", "zst",
                "lz4", "lzma", "cab", "cpio", "xar", "ar", "br", "war", "ear", "jar", "whl",
                "bak", "backup", "sparsebundle", "sparseimage"
            ]),
            (.code, [
                "swift", "c", "cc", "cpp", "cxx", "h", "hpp", "m", "mm", "rs", "go", "py",
                "js", "mjs", "cjs", "ts", "tsx", "jsx", "java", "kt", "kts", "scala", "rb",
                "php", "cs", "fs", "lua", "pl", "sh", "zsh", "bash", "fish", "ps1", "bat",
                "html", "htm", "css", "scss", "sass", "less", "json", "jsonc", "yaml", "yml",
                "toml", "xml", "plist", "sql", "graphql", "proto", "tf", "hcl", "nix", "zig",
                "dart", "r", "jl", "ex", "exs", "erl", "hs", "ml", "mli", "clj", "vue", "svelte",
                "gradle", "cmake", "mk", "makefile", "dockerfile", "lock", "o", "a", "pyc",
                "class", "rlib", "d", "map", "pbxproj", "storyboard", "xib", "metal", "glsl",
                "xcodeproj", "xcworkspace", "ipynb", "parquet", "sqlite", "sqlite3", "db"
            ]),
            (.apps, [
                "app", "dmg", "pkg", "mpkg", "iso", "img", "bin", "exe", "msi", "deb", "rpm",
                "appimage", "ipa", "apk", "aab", "dylib", "so", "dll", "framework", "bundle",
                "kext", "xpc", "appex", "plugin", "wasm", "xcarchive", "vmwarevm", "pvm", "utm",
                "vmdk", "qcow2", "vdi", "vhdx"
            ]),
            (.caches, [
                "log", "cache", "tmp", "temp", "swp", "swo", "crash", "ips", "diag", "dmp",
                "part", "crdownload", "download", "partial", "wal", "shm", "db-wal", "db-shm",
                "dsym", "trace", "profraw", "gcda", "gcno", "core"
            ])
        ]
        for (cat, exts) in groups {
            for ext in exts {
                map[ext] = cat
            }
        }
        return map
    }()

    /// Package extensions whose entire internal payload represents an application or VM image.
    public static let appBundleExtensions: Set<String> = [
        "app",
        "xcarchive",
        "kext",
        "plugin",
        "appex",
        "xpc",
        "vmwarevm",
        "pvm",
        "utm"
    ]

    /// Fast file categorization using lowercase extension and inherited directory context.
    public static func classify(
        fileExtension rawExt: String,
        inCacheDirectory: Bool = false,
        inAppBundle: Bool = false
    ) -> FileCategory {
        if inAppBundle {
            return .apps
        }
        if inCacheDirectory {
            return .caches
        }
        guard !rawExt.isEmpty else {
            return .other
        }
        return extensionLookup[rawExt.lowercased()] ?? .other
    }

    public static func isAppBundleExtension(_ rawExt: String) -> Bool {
        guard !rawExt.isEmpty else { return false }
        return appBundleExtensions.contains(rawExt.lowercased())
    }

    public static func isPackageExtension(_ rawExt: String) -> Bool {
        guard !rawExt.isEmpty else { return false }
        return packageExtensions.contains(rawExt.lowercased())
    }
}

/// Compact inline byte breakdown across all 9 `FileCategory` cases without heap allocations.
public struct CategoryTotals: Sendable, Equatable {
    public var video: UInt64 = 0
    public var images: UInt64 = 0
    public var audio: UInt64 = 0
    public var documents: UInt64 = 0
    public var archives: UInt64 = 0
    public var code: UInt64 = 0
    public var apps: UInt64 = 0
    public var caches: UInt64 = 0
    public var other: UInt64 = 0

    public init() {}

    public subscript(category: FileCategory) -> UInt64 {
        get {
            switch category {
            case .video: video
            case .images: images
            case .audio: audio
            case .documents: documents
            case .archives: archives
            case .code: code
            case .apps: apps
            case .caches: caches
            case .other: other
            }
        }
        set {
            switch category {
            case .video: video = newValue
            case .images: images = newValue
            case .audio: audio = newValue
            case .documents: documents = newValue
            case .archives: archives = newValue
            case .code: code = newValue
            case .apps: apps = newValue
            case .caches: caches = newValue
            case .other: other = newValue
            }
        }
    }

    public mutating func add(_ bytes: UInt64, to category: FileCategory) {
        switch category {
        case .video: video &+= bytes
        case .images: images &+= bytes
        case .audio: audio &+= bytes
        case .documents: documents &+= bytes
        case .archives: archives &+= bytes
        case .code: code &+= bytes
        case .apps: apps &+= bytes
        case .caches: caches &+= bytes
        case .other: other &+= bytes
        }
    }

    public mutating func merge(_ rhs: CategoryTotals) {
        video &+= rhs.video
        images &+= rhs.images
        audio &+= rhs.audio
        documents &+= rhs.documents
        archives &+= rhs.archives
        code &+= rhs.code
        apps &+= rhs.apps
        caches &+= rhs.caches
        other &+= rhs.other
    }

    public mutating func subtract(_ rhs: CategoryTotals) {
        video = video > rhs.video ? video - rhs.video : 0
        images = images > rhs.images ? images - rhs.images : 0
        audio = audio > rhs.audio ? audio - rhs.audio : 0
        documents = documents > rhs.documents ? documents - rhs.documents : 0
        archives = archives > rhs.archives ? archives - rhs.archives : 0
        code = code > rhs.code ? code - rhs.code : 0
        apps = apps > rhs.apps ? apps - rhs.apps : 0
        caches = caches > rhs.caches ? caches - rhs.caches : 0
        other = other > rhs.other ? other - rhs.other : 0
    }

    public mutating func subtract(_ bytes: UInt64, from category: FileCategory) {
        let current = self[category]
        self[category] = current > bytes ? current - bytes : 0
    }

    public var totalBytes: UInt64 {
        video &+ images &+ audio &+ documents &+ archives &+ code &+ apps &+ caches &+ other
    }

    public var dominantCategory: FileCategory {
        var best: FileCategory = .other
        var bestBytes: UInt64 = 0
        for category in FileCategory.allCases {
            let value = self[category]
            if value > bestBytes {
                bestBytes = value
                best = category
            }
        }
        return best
    }

    public func sortedEntries() -> [(category: FileCategory, bytes: UInt64)] {
        FileCategory.allCases
            .map { ($0, self[$0]) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
    }
}
