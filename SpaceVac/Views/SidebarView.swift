import AppKit
import SwiftUI

struct SidebarView: View {
    @ObservedObject var explorer: ExplorerModel
    let onScan: (URL) -> Void
    let onSelectPath: (String) -> Void
    let onAddDirectory: () -> Void

    var body: some View {
        List {
            Section("扫描") {
                ForEach(QuickLocation.scanRoots) { location in
                    Button {
                        onScan(location.url)
                    } label: {
                        HStack(spacing: 6) {
                            Label(location.title, systemImage: location.systemImage)
                            Spacer(minLength: 4)
                            if isCurrentRoot(location) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(location.url.path)
                }

                Button {
                    onAddDirectory()
                } label: {
                    Label("选择文件夹…", systemImage: "folder.badge.plus")
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Section("应用数据") {
                ForEach(QuickLocation.appData) { location in
                    Button {
                        onSelectPath(location.url.path)
                    } label: {
                        HStack(spacing: 6) {
                            Label(location.title, systemImage: location.systemImage)
                            Spacer(minLength: 4)
                            if !directoryExists(location.url.path) {
                                Image(systemName: "questionmark.circle")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(location.url.path)
                }
            }

        }
        .listStyle(.sidebar)
        .background(.regularMaterial)
    }

    private func isCurrentRoot(_ location: QuickLocation) -> Bool {
        PathUtils.canonical(explorer.scanRoot.path) == PathUtils.canonical(location.url.path)
    }

    private func directoryExists(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

}
