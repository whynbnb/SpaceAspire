import Foundation

enum MarkTag: String, Codable, CaseIterable, Identifiable {
    case red, orange, yellow, green, blue, purple, gray

    var id: String { rawValue }
}

struct FolderMark: Identifiable, Codable, Hashable {
    var id: UUID
    var path: String
    var displayName: String
    var note: String
    var tag: MarkTag
    var isPinned: Bool
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        path: String,
        displayName: String,
        note: String = "",
        tag: MarkTag = .blue,
        isPinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.path = PathUtils.canonical(path)
        self.displayName = displayName
        self.note = note
        self.tag = tag
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
