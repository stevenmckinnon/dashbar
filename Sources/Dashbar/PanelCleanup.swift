import SwiftUI
import AppKit

private typealias T = UI.Instrument
private typealias W = ReadoutRules.CleanupWords

// MARK: - Moving folders to the Trash

/// The one way Clean-up moves folders: each in turn, checked first, then handed to the Trash (never removed). A folder
/// that fails its check stops the move there, so nothing after a surprise is touched; one the Trash refuses is noted and
/// the rest carry on. Pure apart from the two closures, so tests pass their own.
enum CleanupMove {
    struct Outcome: Equatable {
        /// Item ids, in the order they were moved.
        var moved: [String] = []
        /// Passed the check, but the Trash refused them. Still listed.
        var failed: [String] = []
        /// The folder whose check failed, which stopped the move.
        var refused: String? = nil
        /// After `refused`: never tried.
        var notTried: [String] = []

        /// What to tell the user, or nil when everything went.
        func notice(for items: [CleanupItem]) -> String? {
            let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            func name(_ id: String) -> (kind: String, project: String) {
                byID[id].map { ($0.kind, $0.project) } ?? (URL(fileURLWithPath: id).lastPathComponent, "")
            }
            return W.failure(failed: failed.map(name), refused: refused.map(name), notTried: notTried.count, total: items.count)
        }
    }

    /// Still what the scan found: a real folder (not a link) named as its kind, a kind Clean-up looks for, never at the
    /// top of the disk or inside the Trash; DerivedData only in its own place under `home`.
    static func isSafe(_ item: CleanupItem, home: URL = homeDir) -> Bool {
        let url = URL(fileURLWithPath: item.path).standardizedFileURL
        guard url.lastPathComponent == item.kind, url.pathComponents.count >= 4 else { return false }
        if item.kind == "DerivedData" {
            guard url.path == home.appendingPathComponent("Library/Developer/Xcode/DerivedData").standardizedFileURL.path else { return false }
        } else {
            guard Cleanup.targets.contains(item.kind),
                  !url.path.hasPrefix(home.appendingPathComponent(".Trash").standardizedFileURL.path + "/") else { return false }
        }
        guard let rv = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              rv.isDirectory == true, rv.isSymbolicLink != true else { return false }
        return true
    }

    /// Moves `items` in order. `trash` is the Trash (`FileManager.trashItem`, recoverable); nothing here deletes.
    static func run(_ items: [CleanupItem],
                    isSafe: (CleanupItem) -> Bool = { CleanupMove.isSafe($0) },
                    trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) -> Outcome {
        var o = Outcome()
        for (i, item) in items.enumerated() {
            guard isSafe(item) else {
                o.refused = item.id
                o.notTried = items[(i + 1)...].map(\.id)
                break
            }
            do {
                try trash(URL(fileURLWithPath: item.path))
                o.moved.append(item.id)
            } catch {
                o.failed.append(item.id)
            }
        }
        return o
    }
}

// MARK: - The Clean-up tab (Instrument)

/// What's ticked on the Clean-up tab, shared by its readout (above the scroll), its table (inside it) and, in the panel,
/// the move bar pinned under it.
@MainActor
final class CleanupSelection: ObservableObject {
    static let shared = CleanupSelection()
    @Published var ticked: Set<String> = [] { didSet { touched = true } }
    /// The ticked folders are waiting on the one confirmation.
    @Published var confirming = false
    /// A single row's own Move to Trash, waiting on its confirmation under that row. One question at a time: asking
    /// about the ticked folders closes it, and asking about a row closes theirs.
    @Published var askingOne: String?
    private var touched = false

    /// Snapshots only: `DASHBAR_DEMO_TICKED=N` ticks the first N rows, `=confirm` ticks two and asks.
    private let demo: (count: Int, confirm: Bool)? = {
        guard CommandLine.arguments.contains("--demo"),
              let v = ProcessInfo.processInfo.environment["DASHBAR_DEMO_TICKED"] else { return nil }
        return v == "confirm" ? (2, true) : Int(v).map { ($0, false) }
    }()

    /// The ticked folders among those shown, in the order shown.
    func ticked(in shown: [CleanupItem]) -> [CleanupItem] {
        if let demo, !touched { return Array(shown.prefix(demo.count)) }
        return shown.filter { ticked.contains($0.id) }
    }
    var isConfirming: Bool { confirming || (demo?.confirm == true && !touched) }

    /// Asks about the ticked folders (it only asks; nothing moves until the red button).
    func askTicked() { askingOne = nil; confirming = true }
    func askOne(_ id: String) { askingOne = id; confirming = false }
    func cancel() { confirming = false; askingOne = nil }
    /// Select all (the shown folders not in use), or Clear once every one of those is ticked (`CleanupTable`).
    func toggleAll(_ shown: [CleanupItem], inUse: Set<String>) {
        let now = ticked.union(ticked(in: shown).map(\.id))
        ticked = CleanupTable.toggleAll(ids: shown.map(\.id), inUse: inUse, ticked: now)
    }

    /// After the confirmation: the ticked folders go to the Trash through the store (`CleanupMove`), never deleted.
    func moveTicked(_ items: [CleanupItem], store: Store) {
        confirming = false
        ticked.subtract(items.map(\.id))
        store.trash(items)
    }
}

/// The folders as the list shows them: largest first, narrowed by the filter. One in use (`Cleanup.inUse`) keeps its place
/// and says so.
enum CleanupTable {
    static func shown(_ items: [CleanupItem], query: String) -> [CleanupItem] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        return Cleanup.sorted(q.isEmpty ? items : items.filter { $0.project.lowercased().contains(q) || $0.kind.lowercased().contains(q) })
    }

    /// Every shown folder that isn't in use is ticked, so the button reads "Clear". With every shown folder in
    /// use, true once any is ticked by hand (Select all would have nothing to tick).
    static func allTicked(ids: [String], inUse: Set<String>, ticked: Set<String>) -> Bool {
        let safe = ids.filter { !inUse.contains($0) }
        return safe.isEmpty ? ids.contains(where: ticked.contains) : safe.allSatisfy(ticked.contains)
    }
    /// Select all ticks the shown folders not in use (one in use is ticked only by hand); Clear unticks every shown
    /// folder, any ticked by hand included.
    static func toggleAll(ids: [String], inUse: Set<String>, ticked: Set<String>) -> Set<String> {
        allTicked(ids: ids, inUse: inUse, ticked: ticked) ? ticked.subtracting(ids) : ticked.union(ids.filter { !inUse.contains($0) })
    }
    /// Select all has something to tick or untick.
    static func canSelectAll(ids: [String], inUse: Set<String>, ticked: Set<String>) -> Bool {
        ids.contains { !inUse.contains($0) } || ids.contains(where: ticked.contains)
    }
}

extension Store {
    /// The ids of the clean-up folders in a project in use right now (`Cleanup.inUse`).
    var cleanupInUse: Set<String> { Cleanup.inUse(cleanup, roots: Cleanup.rootsInUse(workspaces)) }
}

/// What a key does on the Clean-up tab. Pure, so the routing is tested: ↑↓ select (from the top or the bottom when
/// nothing is), space ticks the selected row, ⌫ asks about the ticked folders or else the selected row (it only ever
/// asks), Esc closes a question. Nothing while a text field has the keyboard, and `.none` for a key with nothing to do,
/// so the key carries on as usual (Esc then closes the panel).
enum CleanupKeys {
    enum Key { case up, down, space, delete, escape }
    enum Action: Equatable { case none, select(String), toggle(String), askTicked, askOne(String), cancel }

    static func action(_ key: Key, ids: [String], cursor: String?, ticked: Int, asking: Bool, askingOne: String?,
                       textFieldFocused: Bool) -> Action {
        guard !textFieldFocused else { return .none }
        let i = cursor.flatMap { ids.firstIndex(of: $0) }
        switch key {
        case .up, .down:
            guard !ids.isEmpty else { return .none }
            let next = key == .down ? (i.map { min($0 + 1, ids.count - 1) } ?? 0) : (i.map { max($0 - 1, 0) } ?? ids.count - 1)
            return .select(ids[next])
        case .space:
            return i.map { .toggle(ids[$0]) } ?? .none
        case .delete:
            if ticked > 0 { return .askTicked }
            return i.map { .askOne(ids[$0]) } ?? .none
        case .escape:
            return asking || askingOne != nil ? .cancel : .none
        }
    }
}

/// The Clean-up tab's readout: what can be rebuilt, or what's ticked.
struct CleanupReadout: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var selection = CleanupSelection.shared
    let query: String

    var body: some View {
        let ticked = Set(selection.ticked(in: CleanupTable.shown(store.cleanup, query: query)).map(\.id))
        let input = ReadoutRules.CleanupInput(
            items: store.cleanup.map { .init(size: $0.size, project: $0.project, selected: ticked.contains($0.id)) },
            scanned: store.cleanupScanned, lastScan: store.lastCleanupScan, movedToTrash: store.movedToTrash,
            noFolders: AppSettings.shared.scanRoots.isEmpty)
        RulesReadout(readout: ReadoutRules.cleanup(input, now: Date()))
    }
}

/// Clean-up as one list, largest first, a tick box per folder. Once something is ticked the move bar appears (its note and
/// "Move 3, 3.4 GB", then the one confirmation that states the count and size): in the panel (`pinnedBar`) under the
/// scroll, so it is always in sight, in the Dashbar window under the list. A row's own right-click menu moves just that
/// folder, asking under its row. Keys: ↑↓ select (keeping the row in sight), space ticks, ⌫ asks to move, Esc closes the
/// question. In the panel they come through invisible shortcut buttons, so they work wherever focus is, never while the
/// filter field has it; in the window they need the list focused.
struct CleanupTab: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var selection = CleanupSelection.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let query: String
    /// The panel: the move bar is pinned outside the scroll (`CleanupMoveBar`) and the keys are shortcuts.
    var pinnedBar = false
    /// The panel's filter field has the keyboard: the keys are the field's.
    var filterFocused = false
    @State private var cursor: String?
    @FocusState private var focused: Bool

    var body: some View {
        let inUse = store.cleanupInUse
        let shown = CleanupTable.shown(store.cleanup, query: query)
        let ticked = selection.ticked(in: shown)
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                if store.cleanupScanned && !store.cleanup.isEmpty {
                    if shown.isEmpty {
                        Text(ReadoutRules.noMatch("folders", query: query))
                            .font(T.Font.l2).foregroundStyle(T.text2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        list(shown, ticked: Set(ticked.map(\.id)), inUse: inUse)
                        if !pinnedBar && !ticked.isEmpty { CleanupMoveControls(ticked: ticked, inUse: inUse).padding(.top, T.Step.s12) }
                    }
                } else {
                    // Scanning, nothing to rebuild or no folders chosen: the readout says which; under it, one quiet line
                    // instead of an empty frame.
                    Text(W.looksFor)
                        .font(T.Font.l2).foregroundStyle(T.text2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background { if pinnedBar { keyCarriers(shown: shown, ticked: ticked, proxy: proxy) } }
            .focusable(!pinnedBar)
            .focusEffectDisabled()
            .focused($focused)
            .onKeyPress(keys: [.upArrow, .downArrow, .space, .delete, .escape]) { press in
                guard !pinnedBar, let key = Self.key(press.key) else { return .ignored }
                return handle(key, shown: shown, ticked: ticked, proxy: proxy) ? .handled : .ignored
            }
            .onAppear { if !pinnedBar { DispatchQueue.main.async { focused = true } } }
        }
        .onChange(of: store.cleanup.map(\.id)) { _, ids in
            // Folders that went (moved, or gone from a rescan) can't stay ticked or be asked about.
            let keep = selection.ticked.intersection(ids)
            if keep != selection.ticked { selection.ticked = keep }
            if keep.isEmpty { selection.confirming = false }
            if let one = selection.askingOne, !ids.contains(one) { selection.askingOne = nil }
        }
    }

    private func list(_ shown: [CleanupItem], ticked: Set<String>, inUse: Set<String>) -> some View {
        let ids = shown.map(\.id)
        return VStack(alignment: .leading, spacing: 0) {
            PanelHeading(title: W.heading) {
                if CleanupTable.canSelectAll(ids: ids, inUse: inUse, ticked: ticked) {
                    QuietLink(title: W.selectAll(allTicked: CleanupTable.allTicked(ids: ids, inUse: inUse, ticked: ticked)),
                              help: "Folders in use are left out: tick those yourself") {
                        selection.toggleAll(shown, inUse: inUse)
                    }
                }
            }
            ForEach(shown) { item in
                CleanupTableRow(item: item, ticked: ticked.contains(item.id), selected: cursor == item.id,
                                inUse: inUse.contains(item.id),
                                confirming: selection.askingOne == item.id,
                                toggle: { toggle(item) },
                                askToMove: { selection.askOne(item.id) },
                                cancel: { selection.askingOne = nil },
                                move: { selection.askingOne = nil; store.trash(item) })
                    .id(item.id)
            }
        }
    }

    private func toggle(_ item: CleanupItem) {
        if selection.ticked.contains(item.id) { selection.ticked.remove(item.id) } else { selection.ticked.insert(item.id) }
        cursor = item.id
    }

    private static func key(_ k: KeyEquivalent) -> CleanupKeys.Key? {
        switch k {
        case .upArrow: return .up
        case .downArrow: return .down
        case .space: return .space
        case .delete: return .delete
        case .escape: return .escape
        default: return nil
        }
    }

    private func action(_ key: CleanupKeys.Key, shown: [CleanupItem], ticked: [CleanupItem]) -> CleanupKeys.Action {
        CleanupKeys.action(key, ids: shown.map(\.id), cursor: cursor, ticked: ticked.count, asking: selection.isConfirming,
                           askingOne: selection.askingOne, textFieldFocused: pinnedBar && filterFocused)
    }

    /// Does what `CleanupKeys` decided, and keeps the selected row (with any question under it) in sight.
    @discardableResult
    private func handle(_ key: CleanupKeys.Key, shown: [CleanupItem], ticked: [CleanupItem], proxy: ScrollViewProxy) -> Bool {
        switch action(key, shown: shown, ticked: ticked) {
        case .none:
            return false
        case .select(let id):
            cursor = id
            reveal(id, proxy: proxy)
        case .toggle(let id):
            if let item = shown.first(where: { $0.id == id }) { toggle(item) }
        case .askTicked:
            selection.askTicked()
        case .askOne(let id):
            selection.askOne(id)
            reveal(id, proxy: proxy)
        case .cancel:
            selection.cancel()
        }
        return true
    }

    /// Scrolls just far enough to show the row and anything under it, once a question there is laid out.
    private func reveal(_ id: String, proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { proxy.scrollTo(id) }
        }
    }

    /// The panel's keys as invisible shortcut buttons, as Overview's are: they reach the tab wherever focus is (after a
    /// click on a row or a button, the filter closed again, another tab and back, the panel reopened), never while the
    /// filter field has the keyboard, and each is off while it has nothing to do, so that key carries on as usual (Esc
    /// closes the panel).
    private func keyCarriers(shown: [CleanupItem], ticked: [CleanupItem], proxy: ScrollViewProxy) -> some View {
        Group {
            carrier(.up, .upArrow, shown: shown, ticked: ticked, proxy: proxy)
            carrier(.down, .downArrow, shown: shown, ticked: ticked, proxy: proxy)
            carrier(.space, .space, shown: shown, ticked: ticked, proxy: proxy)
            carrier(.delete, .delete, shown: shown, ticked: ticked, proxy: proxy)
            carrier(.escape, .escape, shown: shown, ticked: ticked, proxy: proxy)
        }
        .opacity(0)
        .focusable(false)
        .accessibilityHidden(true)
    }

    private func carrier(_ key: CleanupKeys.Key, _ equivalent: KeyEquivalent, shown: [CleanupItem], ticked: [CleanupItem],
                         proxy: ScrollViewProxy) -> some View {
        Button("") { handle(key, shown: shown, ticked: ticked, proxy: proxy) }
            .keyboardShortcut(equivalent, modifiers: [])
            .disabled(action(key, shown: shown, ticked: ticked) == .none)
    }
}

/// Clean-up's move bar in the panel, pinned between the scrolling list and the footer (`fixedBottom(for:)` in
/// `DashboardView`) while something is ticked, so ⌫ and the question are in sight however long the list is.
struct CleanupMoveBar: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var selection = CleanupSelection.shared
    let query: String

    var body: some View {
        let ticked = store.cleanupScanned ? selection.ticked(in: CleanupTable.shown(store.cleanup, query: query)) : []
        if !ticked.isEmpty {
            CleanupMoveControls(ticked: ticked, inUse: store.cleanupInUse)
                .frame(height: T.moveBarHeight)
                .overlay(alignment: .top) { Hairline() }
                .padding(.horizontal, T.gutter)
        }
    }
}

/// What moving is, and the button that asks; then the one confirmation.
struct CleanupMoveControls: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var selection = CleanupSelection.shared
    let ticked: [CleanupItem]
    let inUse: Set<String>

    var body: some View {
        let size = ticked.reduce(UInt64(0)) { $0 + $1.size }
        HStack(spacing: T.Step.s6) {
            if selection.isConfirming {
                Text(W.confirm(count: ticked.count, size: size, inUse: ticked.filter { inUse.contains($0.id) }.count))
                    .font(T.Font.l2).foregroundStyle(T.text).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                InstrumentPill(title: W.moveToTrash, style: .danger) { selection.moveTicked(ticked, store: store) }
                InstrumentPill(title: W.cancel, style: .text) { selection.confirming = false }
            } else {
                Text(W.barNote).font(T.Font.l2).foregroundStyle(T.text2).lineLimit(1)
                    .help(CleanupNote.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                InstrumentPill(title: W.moveButton(ticked: ticked.count, size: size), key: "⌫", style: .filled) { selection.askTicked() }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// One folder: a tick box, its project, the folder's name (and that it is in use), its size. Clicking the row ticks it; its
/// right-click menu reveals it in Finder or moves just this folder (after its own confirmation, under the row).
private struct CleanupTableRow: View {
    let item: CleanupItem
    let ticked: Bool
    let selected: Bool
    /// In a project with an agent working or waiting, or a dev server running: said after its kind, and its own
    /// question says so too.
    let inUse: Bool
    let confirming: Bool
    let toggle: () -> Void
    let askToMove: () -> Void
    let cancel: () -> Void
    let move: () -> Void

    var body: some View {
        PanelRow(glyph: .custom(AnyView(TickBox(on: ticked))), title: item.project,
                 quiet: item.kind + (inUse ? " · " + W.inUse : ""), value: Fmt.diskBytes(item.size), isSelected: selected,
                 below: confirming ? AnyView(ConfirmLine(question: W.confirm(count: 1, size: item.size, single: (item.kind, item.project)),
                                                         detail: inUse ? W.inUseDetail : nil, confirm: W.moveToTrash, cancel: W.cancel, onConfirm: move, onCancel: cancel)) : nil,
                 spoken: "\(item.project), \(item.kind)\(inUse ? ", in use" : ""), \(Fmt.diskBytes(item.size))", expands: false,
                 action: toggle)
            .accessibilityValue(ticked ? "Ticked" : "Not ticked")
            .help(item.path)
            .contextMenu {
                Button(ticked ? "Untick" : "Tick", action: toggle)
                Button("Reveal in Finder") { reveal() }
                Divider()
                Button("Move to Trash…", role: .destructive, action: askToMove)
            }
            .accessibilityAction(named: "Reveal in Finder") { reveal() }
            .accessibilityAction(named: "Move to Trash", askToMove)
    }

    private func reveal() { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)]) }
}

/// A tick box in the glyph column: an outline, filled with a check when ticked. Neutral: ticking isn't a state colour.
private struct TickBox: View {
    let on: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: T.Radius.checkbox, style: .continuous)
            .fill(on ? T.text : Color.clear)
            .overlay(RoundedRectangle(cornerRadius: T.Radius.checkbox, style: .continuous)
                .strokeBorder(on ? T.text : T.hairStrong, lineWidth: T.hairline))
            .overlay {
                if on {
                    Image(systemName: "checkmark").font(.system(size: T.Size.chevron, weight: .bold)).foregroundStyle(T.panel)
                }
            }
            .frame(width: T.Size.glyph, height: T.Size.glyph)
            .accessibilityHidden(true)
    }
}

/// A destructive question under a row or a table: the words, then the red button and Cancel.
struct ConfirmLine: View {
    let question: String
    var detail: String? = nil
    let confirm: String
    let cancel: String
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: T.Step.s6) {
            (Text(question).foregroundStyle(T.text) + Text(detail.map { " " + $0 } ?? "").foregroundStyle(T.text3))
                .font(T.Font.l2).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            InstrumentPill(title: confirm, style: .danger, action: onConfirm)
            InstrumentPill(title: cancel, style: .text, action: onCancel)
        }
        .padding(.bottom, T.Step.s6)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Clean up (the old card, still used by the Dashbar window)

/// Under the clean-up list, in the panel and the window alike: packages come back by installing them again, build output
/// and DerivedData by building again.
enum CleanupNote {
    static let text = "Moves to the Trash. Reinstall packages or rebuild to get them back."
}
