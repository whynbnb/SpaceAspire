import SwiftUI

/// Color schemes for the treemap. The recursive display draws many small
/// tiles inside each folder, so the palette controls how noisy that gets:
/// the default family palette keeps every nested level close to its parent
/// hue, while the rainbow palette keeps the original per-item random hues.
enum TreemapPalette: String, CaseIterable, Identifiable, Sendable {
    case family
    case rainbow
    case soft
    case mono

    var id: String { rawValue }

    var title: String {
        switch self {
        case .family: L("同系分层", "Family")
        case .rainbow: L("彩虹", "Rainbow")
        case .soft: L("柔和", "Soft")
        case .mono: L("单色", "Monochrome")
        }
    }

    var detail: String {
        switch self {
        case .family:
            L("子文件夹沿用父文件夹的色相，并按层级逐渐变暗，递归时最清晰。",
              "Nested folders keep their parent's hue and darken with depth, which stays clear when recursion is on.")
        case .rainbow:
            L("每个文件夹和文件使用独立颜色，色彩最丰富，递归时也最热闹。",
              "Every folder and file gets its own color. The most colorful option, and the busiest when recursion is on.")
        case .soft:
            L("低饱和度的柔和配色，层级之间对比更轻。",
              "A low-saturation palette with gentle contrast between levels.")
        case .mono:
            L("统一使用中性色，仅靠明暗区分层级，适合专注观察大小。",
              "A neutral palette that separates levels by brightness alone, for focusing on sizes.")
        }
    }

    /// A few representative colors used in the settings preview.
    var swatches: [Color] {
        switch self {
        case .family:
            [color(familyHue: 0.58, itemHue: 0.58, seed: 0.1, depth: 0, isDirectory: true),
             color(familyHue: 0.58, itemHue: 0.58, seed: 0.4, depth: 1, isDirectory: true),
             color(familyHue: 0.58, itemHue: 0.58, seed: 0.7, depth: 2, isDirectory: true),
             color(familyHue: 0.12, itemHue: 0.12, seed: 0.3, depth: 0, isDirectory: true)]
        case .rainbow:
            [color(familyHue: 0.58, itemHue: 0.58, seed: 0.1, depth: 0, isDirectory: true),
             color(familyHue: 0.12, itemHue: 0.12, seed: 0.4, depth: 0, isDirectory: true),
             color(familyHue: 0.33, itemHue: 0.33, seed: 0.7, depth: 0, isDirectory: true),
             color(familyHue: 0.82, itemHue: 0.82, seed: 0.9, depth: 0, isDirectory: true)]
        case .soft:
            [color(familyHue: 0.58, itemHue: 0.58, seed: 0.1, depth: 0, isDirectory: true),
             color(familyHue: 0.13, itemHue: 0.13, seed: 0.4, depth: 0, isDirectory: true),
             color(familyHue: 0.38, itemHue: 0.38, seed: 0.7, depth: 0, isDirectory: true),
             color(familyHue: 0.88, itemHue: 0.88, seed: 0.9, depth: 0, isDirectory: true)]
        case .mono:
            [color(familyHue: 0, itemHue: 0, seed: 0.1, depth: 0, isDirectory: true),
             color(familyHue: 0, itemHue: 0, seed: 0.4, depth: 1, isDirectory: true),
             color(familyHue: 0, itemHue: 0, seed: 0.7, depth: 2, isDirectory: true),
             color(familyHue: 0, itemHue: 0, seed: 0.9, depth: 3, isDirectory: true)]
        }
    }

    /// - Parameters:
    ///   - familyHue: The top-level hue family (identical for all nested tiles).
    ///   - itemHue: The stable hue of this item itself, used by per-item palettes.
    ///   - seed: A stable per-item value in 0..<1 derived from the item path.
    ///   - depth: Nesting depth, where 0 is the current folder's children.
    func color(familyHue: Double, itemHue: Double, seed: Double,
               depth: Int, isDirectory: Bool) -> Color {
        let level = Double(min(depth, 5))
        switch self {
        case .family:
            let offset = depth == 0 ? 0 : (seed - 0.5) * 0.055
            let childHue = wrap(familyHue + offset)
            let saturation = isDirectory
                ? max(0.26, 0.52 - 0.045 * level)
                : max(0.16, 0.34 - 0.03 * level)
            let brightness = isDirectory
                ? max(0.42, 0.74 - 0.065 * level + (seed - 0.5) * 0.04)
                : max(0.34, 0.60 - 0.05 * level + (seed - 0.5) * 0.03)
            return Color(hue: childHue, saturation: saturation, brightness: brightness)

        case .rainbow:
            return Color(hue: itemHue,
                         saturation: isDirectory ? 0.52 : 0.34,
                         brightness: isDirectory ? 0.74 : 0.60)

        case .soft:
            let offset = depth == 0 ? 0 : (seed - 0.5) * 0.035
            let childHue = wrap(familyHue + offset)
            let saturation = isDirectory
                ? max(0.14, 0.30 - 0.025 * level)
                : max(0.10, 0.20 - 0.02 * level)
            let brightness = isDirectory
                ? max(0.55, 0.80 - 0.045 * level)
                : max(0.46, 0.68 - 0.035 * level + (seed - 0.5) * 0.03)
            return Color(hue: childHue, saturation: saturation, brightness: brightness)

        case .mono:
            let saturation = isDirectory ? 0.07 : 0.05
            let brightness = isDirectory
                ? max(0.40, 0.74 - 0.07 * level + (seed - 0.5) * 0.05)
                : max(0.34, 0.62 - 0.05 * level + (seed - 0.5) * 0.04)
            return Color(hue: 0.60, saturation: saturation, brightness: brightness)
        }
    }

    private func wrap(_ hue: Double) -> Double {
        let value = hue.truncatingRemainder(dividingBy: 1)
        return value < 0 ? value + 1 : value
    }
}

enum TreemapColor {
    /// Stable hue and per-item seed derived from the node path so tiles keep
    /// their color while live updates reorder and resize them.
    static func seed(for id: String) -> (hue: Double, seed: Double) {
        var hash: UInt64 = 14695981039346656037
        for byte in id.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        let slot = Double(hash % 256)
        let seed = slot / 256
        let hue = (0.53 + slot * 0.6180339887498949).truncatingRemainder(dividingBy: 1)
        return (hue, seed)
    }
}
