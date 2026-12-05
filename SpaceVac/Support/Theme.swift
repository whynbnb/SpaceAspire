import SwiftUI

@MainActor
private enum Formatters {
    static let bytes: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useAll]
        formatter.isAdaptive = true
        return formatter
    }()

    /// Live scanning progress needs a constant number of fraction digits so
    /// the status bar does not jitter when the adaptive formatter switches
    /// between "408.5 GB" and "409 GB" every frame.
    static let progressNumber: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 1
        formatter.usesGroupingSeparator = true
        return formatter
    }()
}

extension Int64 {
    @MainActor
    var fileSizeString: String {
        Formatters.bytes.string(fromByteCount: self)
    }

    /// Fixed one-decimal size string used only by the scanning status bar.
    @MainActor
    var scanProgressSizeString: String {
        let value = Double(self)
        let magnitude = abs(value)
        let scaled: Double
        let unit: String
        switch magnitude {
        case let v where v >= 1_000_000_000_000:
            scaled = value / 1_000_000_000_000
            unit = "TB"
        case let v where v >= 1_000_000_000:
            scaled = value / 1_000_000_000
            unit = "GB"
        case let v where v >= 1_000_000:
            scaled = value / 1_000_000
            unit = "MB"
        case let v where v >= 1_000:
            scaled = value / 1_000
            unit = "KB"
        default:
            scaled = value
            unit = "B"
        }
        let number = Formatters.progressNumber.string(from: NSNumber(value: scaled)) ?? "0.0"
        return "\(number) \(unit)"
    }
}

extension Date {
    var shortDateTimeString: String {
        formatted(date: .abbreviated, time: .shortened)
    }
}

extension MarkTag {
    var title: String {
        switch self {
        case .red: return "红"
        case .orange: return "橙"
        case .yellow: return "黄"
        case .green: return "绿"
        case .blue: return "蓝"
        case .purple: return "紫"
        case .gray: return "灰"
        }
    }

    var color: Color {
        switch self {
        case .red: return Color(red: 0.91, green: 0.30, blue: 0.28)
        case .orange: return Color(red: 0.95, green: 0.56, blue: 0.20)
        case .yellow: return Color(red: 0.93, green: 0.76, blue: 0.20)
        case .green: return Color(red: 0.29, green: 0.69, blue: 0.40)
        case .blue: return Color(red: 0.26, green: 0.55, blue: 0.92)
        case .purple: return Color(red: 0.61, green: 0.40, blue: 0.90)
        case .gray: return Color(red: 0.55, green: 0.57, blue: 0.60)
        }
    }
}
