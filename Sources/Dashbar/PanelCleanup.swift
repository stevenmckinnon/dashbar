import SwiftUI
import AppKit

// MARK: - Clean up

struct CleanupCard: View {
    @EnvironmentObject var store: Store
    var query = ""
    @State private var showAll = false

    private var matching: [CleanupItem] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let all = Cleanup.sorted(store.cleanup)   // largest first, whatever order the items arrived in
        return q.isEmpty ? all : all.filter { $0.project.lowercased().contains(q) || $0.kind.lowercased().contains(q) }
    }

    var body: some View {
        Card(title: "Clean-up", count: nil, trailing: store.cleanupScanned ? Fmt.diskBytes(store.cleanupTotal) : nil) {
            if !store.cleanupScanned {
                HStack(spacing: UI.Space.s) {
                    ProgressView().controlSize(.small)
                    Text("Measuring cache folders…").font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                }
            } else if store.cleanup.isEmpty && AppSettings.shared.scanRoots.isEmpty {
                // Nothing was scanned, so "nothing worth cleaning" wouldn't be true.
                EmptyRow(text: "No folders to scan. Add your projects' folders in Settings, under Folders.")
            } else if store.cleanup.isEmpty {
                EmptyRow(text: "Nothing worth cleaning")
            } else if matching.isEmpty {
                EmptyRow(text: "No folders match “\(query)”")
            } else {
                let items = showAll || !query.isEmpty ? matching : Array(matching.prefix(8))
                VStack(spacing: 0) { ForEach(items) { CleanupRow(item: $0) } }
                HStack(alignment: .firstTextBaseline, spacing: UI.Space.s) {
                    Text(CleanupNote.text)
                        .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if query.isEmpty && store.cleanup.count > 8 {
                        Button(showAll ? "Show less" : "Show all \(store.cleanup.count)") { showAll.toggle() }
                            .buttonStyle(PressStyle()).font(.system(size: UI.Size.caption, weight: .medium)).foregroundStyle(UI.textInfo)
                            .fixedSize()
                    }
                }
            }
        }
    }
}

/// One rebuildable folder as a `ListRow`: what kind it is, the project over the folder's name, its size, and a button
/// that moves it to the Trash after an inline confirmation. Nothing is ever deleted outright.
struct CleanupRow: View {
    @EnvironmentObject var store: Store
    let item: CleanupItem
    @Environment(\.touchFriendly) private var touch
    @Environment(\.inWindow) private var inWindow
    @State private var confirm = debugConfirm
    @FocusState private var focusedAction: Int?

    /// The window and touch Macs show the size and the Trash button side by side; the panel shows the size on the
    /// row's edge and puts the button in its place on hover or keyboard focus, as the Servers tab does with memory.
    private var alwaysShowsActions: Bool { inWindow || touch }

    private var size: some View { Text(Fmt.diskBytes(item.size)) }

    var body: some View {
        ListRow(title: item.project, titleTruncation: .middle) {
            Image(systemName: icon)
                .font(.system(size: UI.Size.emphasis, weight: .medium))
                .foregroundStyle(UI.textSecondary)
                .accessibilityHidden(true)
        } caption: {
            // The folder's literal name, so monospace.
            Text(item.kind).font(.system(size: UI.Size.caption, design: .monospaced))
        } trailing: {
            if alwaysShowsActions && !confirm { size }
        } actions: { revealed in
            if confirm {
                HStack(spacing: UI.Space.xxs) {
                    ConfirmButton(title: "Move to Trash") { store.trash(item); confirm = false }
                        .focused($focusedAction, equals: 1)
                    IconButton(symbol: "xmark", help: "Cancel") { confirm = false }
                }
            } else {
                let shown = revealed || focusedAction != nil
                // In the panel the size holds the row's edge until the button takes its place.
                ZStack(alignment: .trailing) {
                    if !alwaysShowsActions {
                        size
                            .font(.system(size: UI.Size.caption).monospacedDigit())
                            .foregroundStyle(UI.textSecondary)
                            .opacity(shown ? 0 : 1)
                    }
                    IconButton(symbol: "trash", help: "Move \(item.kind) in \(item.project) to the Trash") { confirm = true }
                        .focused($focusedAction, equals: 0)
                        .opacity(shown ? 1 : 0)
                        .allowsHitTesting(shown)
                }
            }
        }
        .help(item.path)
        .onHover { if !$0 && focusedAction == nil { confirm = false } }
        .contextMenu {
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)]) }
            Divider()
            Button("Move to Trash…", role: .destructive) { confirm = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Move to Trash") { confirm = true }
    }

    private var icon: String {
        switch item.kind {
        case "node_modules": return "shippingbox"
        case "DerivedData", ".build": return "hammer"
        default: return "archivebox"
        }
    }
}

/// Under the clean-up list, in the panel and the window alike: packages come back by installing them again, build output
/// and DerivedData by building again.
enum CleanupNote {
    static let text = "Moves to the Trash. Reinstall packages or rebuild to get them back."
}
