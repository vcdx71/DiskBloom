import Foundation

/// Consistent decimal-SI byte formatting matching macOS Finder and Disk Utility (1 KB = 1000 bytes).
public enum ByteFormatting {
    public static func string(from bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: Int64(min(bytes, UInt64(Int64.max))))
    }

    public static func compactString(from bytes: UInt64) -> String {
        if bytes < 1_000 {
            return "\(bytes) B"
        }
        let units = ["KB", "MB", "GB", "TB", "PB"]
        var value = Double(bytes) / 1_000.0
        var unitIdx = 0
        while value >= 1_000.0 && unitIdx < units.count - 1 {
            value /= 1_000.0
            unitIdx += 1
        }
        if value >= 100 {
            return String(format: "%.0f %@", value, units[unitIdx])
        } else if value >= 10 {
            return String(format: "%.1f %@", value, units[unitIdx])
        } else {
            return String(format: "%.2f %@", value, units[unitIdx])
        }
    }

    public static func percentString(part: UInt64, total: UInt64) -> String {
        guard total > 0 else { return "0%" }
        let pct = (Double(part) / Double(total)) * 100.0
        if pct < 0.1 && part > 0 {
            return "<0.1%"
        }
        if pct >= 10.0 {
            return String(format: "%.0f%%", pct)
        }
        return String(format: "%.1f%%", pct)
    }

    public static func countString(_ count: Int, singular: String, plural: String? = nil) -> String {
        let p = plural ?? (singular + "s")
        let formatted = count.formatted(.number)
        return count == 1 ? "\(formatted) \(singular)" : "\(formatted) \(p)"
    }
}
