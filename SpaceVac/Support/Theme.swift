import SwiftUI

private enum Formatters {
    static let bytes: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useAll]
        formatter.isAdaptive = true
        return formatter
    }()
}

extension Int64 {
    var fileSizeString: String {
        Formatters.bytes.string(fromByteCount: self)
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
