import AppKit
import DiskBloomCore
import SwiftUI

public enum VisualizationMode: String, CaseIterable, Identifiable, Sendable {
    case sunburst = "Sunburst"
    case treemap = "Treemap"
    case breakdown = "Breakdown"

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .sunburst: "circle.dotted.circle"
        case .treemap: "square.grid.3x2.fill"
        case .breakdown: "chart.bar.xaxis"
        }
    }
}

public enum VisualizationColorMode: String, CaseIterable, Identifiable, Sendable {
    case byCategory = "By File Type"
    case byFolderSpectrum = "Spectrum"

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .byCategory: "tag.fill"
        case .byFolderSpectrum: "paintpalette.fill"
        }
    }
}

public enum SidebarDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case hierarchy = "Folders"
    case flatFiles = "Largest Files"

    public var id: String { rawValue }
}

public enum FileSortField: String, CaseIterable, Identifiable, Sendable {
    case size = "Size"
    case name = "Name"
    case category = "Kind"
    case modified = "Date Modified"
    case items = "Items"

    public var id: String { rawValue }
}

/// Curated jewel-botanical palette and radial shading rules for DiskBloom.
public enum DiskBloomTheme {
    /// Harmonious perceptual RGB palette per `FileCategory`.
    public static func color(for category: FileCategory) -> Color {
        let rgb = categoryRGB(category)
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    public static func categoryRGB(_ category: FileCategory) -> (r: Double, g: Double, b: Double) {
        switch category {
        case .video:     (0.95, 0.31, 0.43) // Coral Rose
        case .images:    (0.96, 0.63, 0.14) // Warm Amber
        case .audio:     (0.67, 0.38, 0.96) // Electric Violet
        case .documents: (0.12, 0.74, 0.54) // Emerald
        case .archives:  (0.09, 0.73, 0.69) // Ocean Teal
        case .code:      (0.13, 0.64, 0.95) // Cerulean Sky
        case .apps:      (0.39, 0.42, 0.96) // Royal Indigo
        case .caches:    (0.55, 0.59, 0.67) // Warm Slate
        case .other:     (0.58, 0.64, 0.76) // Soft Periwinkle
        }
    }

    /// 12-petal radiant spectrum inspired by DaisyDisk, tuned for modern macOS contrast.
    private static let spectrumHues: [Double] = [
        0.96, // Rose
        0.04, // Coral
        0.10, // Amber
        0.16, // Gold
        0.38, // Mint
        0.47, // Teal
        0.54, // Cyan
        0.59, // Azure
        0.66, // Indigo
        0.74, // Violet
        0.82, // Orchid
        0.90  // Magenta
    ]

    public static func arcFillColor(
        arc: SunburstArc,
        colorMode: VisualizationColorMode,
        colorScheme: ColorScheme,
        isHovered: Bool,
        isDimmed: Bool
    ) -> Color {
        if arc.isOtherGroup {
            let base = colorScheme == .dark
                ? Color(white: 0.34, opacity: isHovered ? 0.85 : 0.55)
                : Color(white: 0.72, opacity: isHovered ? 0.90 : 0.65)
            return isDimmed ? base.opacity(0.45) : base
        }

        let depthStep = Double(max(0, arc.depth - 1))
        let siblingShift = (arc.siblingIndex % 2 == 0) ? 0.0 : -0.045

        let baseColor: Color
        switch colorMode {
        case .byCategory:
            let rgb = categoryRGB(arc.category)
            let ns = NSColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
            var h: CGFloat = 0
            var s: CGFloat = 0
            var b: CGFloat = 0
            var a: CGFloat = 0
            ns.usingColorSpace(.sRGB)?.getHue(&h, saturation: &s, brightness: &b, alpha: &a)

            let sat = max(0.30, min(0.92, Double(s) - depthStep * 0.065 + (isHovered ? 0.06 : 0)))
            let bri: Double = if colorScheme == .dark {
                max(0.42, min(0.98, Double(b) - depthStep * 0.045 + siblingShift + (isHovered ? 0.12 : 0)))
            } else {
                max(0.48, min(0.96, Double(b) + depthStep * 0.035 + siblingShift + (isHovered ? 0.06 : 0)))
            }
            baseColor = Color(hue: Double(h), saturation: sat, brightness: bri)

        case .byFolderSpectrum:
            let hueBase = spectrumHues[arc.topLevelIndex % spectrumHues.count]
            let hueOffset = (Double(arc.siblingIndex % 5) - 2.0) * 0.009
            let hue = (hueBase + hueOffset + 1.0).truncatingRemainder(dividingBy: 1.0)
            let sat = max(0.36, 0.76 - depthStep * 0.075 + (isHovered ? 0.08 : 0))
            let bri: Double = if colorScheme == .dark {
                max(0.44, min(0.98, 0.86 - depthStep * 0.055 + siblingShift + (isHovered ? 0.12 : 0)))
            } else {
                max(0.54, min(0.96, 0.84 + depthStep * 0.025 + siblingShift + (isHovered ? 0.06 : 0)))
            }
            baseColor = Color(hue: hue, saturation: sat, brightness: bri)
        }

        if isDimmed {
            return baseColor.opacity(colorScheme == .dark ? 0.34 : 0.42)
        }
        return baseColor
    }

    public static func tileFillColor(
        tile: TreemapTile,
        colorMode: VisualizationColorMode,
        colorScheme: ColorScheme,
        isHovered: Bool,
        isDimmed: Bool
    ) -> Color {
        if tile.isOtherGroup {
            let base = colorScheme == .dark
                ? Color(white: 0.28, opacity: isHovered ? 0.90 : 0.65)
                : Color(white: 0.76, opacity: isHovered ? 0.92 : 0.72)
            return isDimmed ? base.opacity(0.45) : base
        }

        let baseColor: Color
        switch colorMode {
        case .byCategory:
            let rgb = categoryRGB(tile.category)
            let ns = NSColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
            var h: CGFloat = 0
            var s: CGFloat = 0
            var b: CGFloat = 0
            var a: CGFloat = 0
            ns.usingColorSpace(.sRGB)?.getHue(&h, saturation: &s, brightness: &b, alpha: &a)

            let shift = (tile.colorIndex % 3 == 1) ? -0.05 : (tile.colorIndex % 3 == 2 ? 0.04 : 0.0)
            let sat = max(0.36, min(0.90, Double(s) + (isHovered ? 0.08 : -0.03)))
            let bri = max(0.38, min(0.95, Double(b) + shift + (isHovered ? 0.10 : (colorScheme == .dark ? -0.08 : -0.02))))
            baseColor = Color(hue: Double(h), saturation: sat, brightness: bri)

        case .byFolderSpectrum:
            let hue = spectrumHues[tile.colorIndex % spectrumHues.count]
            let sat = isHovered ? 0.80 : 0.68
            let bri = colorScheme == .dark ? (isHovered ? 0.90 : 0.74) : (isHovered ? 0.88 : 0.78)
            baseColor = Color(hue: hue, saturation: sat, brightness: bri)
        }

        return isDimmed ? baseColor.opacity(0.45) : baseColor
    }

    public static var accentGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.95, green: 0.31, blue: 0.43),
                Color(red: 0.67, green: 0.38, blue: 0.96),
                Color(red: 0.13, green: 0.64, blue: 0.95)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
