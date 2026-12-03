import SwiftUI

struct BreadcrumbBar: View {
    let nodes: [DiskNode]
    let emptyTitle: String
    let onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: 6) {
            if nodes.isEmpty {
                Text(emptyTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        ForEach(Array(nodes.enumerated()), id: \.offset) { index, node in
                            if index > 0 {
                                Image(systemName: "chevron.compact.right")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.tertiary)
                            }
                            Button {
                                onSelect(index)
                            } label: {
                                Text(node.name)
                                    .font(.system(size: 12, weight: index == nodes.count - 1 ? .semibold : .regular))
                                    .foregroundStyle(index == nodes.count - 1 ? Color.primary : Color.secondary)
                                    .lineLimit(1)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Spacer(minLength: 8)

                if let current = nodes.last {
                    Text(current.sizeString)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(minHeight: 32)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct StatusBarView: View {
    @ObservedObject var explorer: ExplorerModel

    var body: some View {
        HStack(spacing: 10) {
            if explorer.isScanning {
                ProgressView()
                    .controlSize(.small)
                Text("扫描中 · \(explorer.scannedFiles) 个文件 · \(explorer.scannedBytes.fileSizeString)")
                    .monospacedDigit()
                Button("取消") {
                    explorer.cancelScan()
                }
                .buttonStyle(.link)
            } else if let node = explorer.current {
                Text("\(node.visibleChildren.count) 项可显示 · 共 \(node.sizeString)")
                    .monospacedDigit()
                if node.hiddenBytes > 0 {
                    Text("· 另有小文件 \(node.hiddenBytes.fileSizeString)")
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("就绪")
            }

            Spacer(minLength: 12)

            if explorer.lastScanDuration > 0 && !explorer.isScanning {
                Text("耗时 \(String(format: "%.1f", explorer.lastScanDuration))s")
                    .foregroundStyle(.tertiary)
            }

            Text(PathUtils.abbreviated(explorer.current?.url.path ?? explorer.scanRoot.path))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 11))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}
