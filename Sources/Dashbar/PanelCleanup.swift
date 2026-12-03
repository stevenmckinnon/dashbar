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

/// What's ticked on the Clean-up tab, shared by its readout (above the scroll) and its table (inside it).
@MainActor
final class CleanupSelection: ObservableObject {
    static let shared = CleanupSelection()
    @Published var ticked: Set<String> = [] { didSet { touched = true } }
    /// The ticked folders are waiting on the one confirmation.
    @Published var confirming = false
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
}

/// The folders in the order the table lists them: Xcode, Packages, Build output, each largest first, narrowed by the
/// filter.
enum CleanupTable {
    static func groups(_ items: [CleanupItem], query: String) -> [(group: ReadoutRules.CleanupInput.Group, items: [CleanupItem])] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let shown = q.isEmpty ? items : items.filter { $0.project.lowercased().contains(q) || $0.kind.lowercased().contains(q) }
        return W.groupOrder.compactMap { g in
            let xs = Cleanup.sorted(shown.filter { ReadoutRules.CleanupInput.Group.of(kind: $0.kind) == g })
            return xs.isEmpty ? nil : (g, xs)
        }
    }
    static func shown(_ items: [CleanupItem], query: String) -> [CleanupItem] { groups(items, query: query).flatMap(\.items) }
}

/// The Clean-up tab's readout: what can be rebuilt, or what's ticked.
struct CleanupReadout: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var selection = CleanupSelection.shared
    let query: String

    var body: some View {
        let ticked = Set(selection.ticked(in: CleanupTable.shown(store.cleanup, query: query)).map(\.id))
        let input = ReadoutRules.CleanupInput(
            items: store.cleanup.map { .init(size: $0.size, group: .of(kind: $0.kind), project: $0.project, selected: ticked.contains($0.id)) },
            scanned: store.cleanupScanned, lastScan: store.lastCleanupScan, movedToTrash: store.movedToTrash,
            noFolders: AppSettings.shared.scanRoots.isEmpty)
        RulesReadout(readout: ReadoutRules.cleanup(input, now: Date()))
    }
}

/// Clean-up as a table: grouped by kind with each group's size, a tick box per folder, then the note, Select all and
/// Move to Trash (one confirmation that states the count and size). A row's own trash button moves just that folder,
/// in two clicks as before. Keys: ↑↓ select, space ticks, ⌫ asks to move.
struct CleanupTab: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var selection = CleanupSelection.shared
    let query: String
    @State private var cursor: String?
    /// A single row's own Move to Trash, waiting on its confirmation.
    @State private var confirmOne: String?
    @FocusState private var focused: Bool

    var body: some View {
        let groups = CleanupTable.groups(store.cleanup, query: query)
        let shown = groups.flatMap(\.items)
        let ticked = selection.ticked(in: shown)
        VStack(alignment: .leading, spacing: 0) {
            if store.cleanupScanned && !store.cleanup.isEmpty {
                if shown.isEmpty {
                    Text(ReadoutRules.noMatch("folders", query: query))
                        .font(T.Font.l2).foregroundStyle(T.text2)
                        .frame(height: T.Row.detailLine, alignment: .leading)
                        .padding(.top, T.Step.s8)
                } else {
                    table(groups, ticked: Set(ticked.map(\.id)))
                    Hairline().padding(.top, T.Group.bottom)
                    footer(shown: shown, ticked: ticked)
                }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(keys: [.upArrow, .downArrow, .space, .delete, .escape]) { press in
            handle(press.key, shown: shown, ticked: ticked) ? .handled : .ignored
        }
        .onAppear { DispatchQueue.main.async { focused = true } }
        .onChange(of: store.cleanup.map(\.id)) { _, ids in
            // Folders that went (moved, or gone from a rescan) can't stay ticked.
            let keep = selection.ticked.intersection(ids)
            if keep != selection.ticked { selection.ticked = keep }
            if keep.isEmpty { selection.confirming = false }
        }
    }

    private func table(_ groups: [(group: ReadoutRules.CleanupInput.Group, items: [CleanupItem])], ticked: Set<String>) -> some View {
        var number = 0
        let numbered: [(group: ReadoutRules.CleanupInput.Group, rows: [(Int, CleanupItem)])] = groups.map { g in
            (g.group, g.items.map { number += 1; return (number, $0) })
        }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(numbered.enumerated()), id: \.offset) { i, g in
                let size = g.rows.reduce(UInt64(0)) { $0 + $1.1.size }
                GroupHeading(title: W.groupTitle(g.group), count: g.rows.count, column: Fmt.diskBytes(size), rule: i > 0)
                ForEach(g.rows, id: \.1.id) { n, item in
                    CleanupTableRow(item: item, number: n, ticked: ticked.contains(item.id), selected: cursor == item.id,
                                    confirming: confirmOne == item.id,
                                    toggle: { toggle(item) },
                                    askToMove: { confirmOne = item.id; selection.confirming = false },
                                    cancel: { confirmOne = nil },
                                    move: { confirmOne = nil; store.trash(item) })
                }
                Color.clear.frame(height: T.Group.bottom)
            }
        }
    }

    @ViewBuilder private func footer(shown: [CleanupItem], ticked: [CleanupItem]) -> some View {
        VStack(alignment: .leading, spacing: T.Step.s8) {
            Text(W.note)
                .font(T.Font.l2).foregroundStyle(T.text2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: T.Step.s6) {
                if selection.isConfirming && !ticked.isEmpty {
                    let size = ticked.reduce(UInt64(0)) { $0 + $1.size }
                    Text(W.confirm(count: ticked.count, size: size))
                        .font(T.Font.l2).foregroundStyle(T.text).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    InstrumentPill(title: W.moveToTrash, style: .danger) {
                        let items = ticked
                        selection.confirming = false
                        selection.ticked.subtract(items.map(\.id))
                        store.trash(items)
                    }
                    InstrumentPill(title: W.cancel, style: .text) { selection.confirming = false }
                } else {
                    let all = ticked.count == shown.count
                    InstrumentPill(title: W.selectAll(allTicked: all), style: .text) {
                        if all { selection.ticked.subtract(shown.map(\.id)) } else { selection.ticked.formUnion(shown.map(\.id)) }
                    }
                    .padding(.leading, -T.Pill.textHorizontal)
                    Spacer(minLength: 0)
                    InstrumentPill(title: W.moveButton(ticked: ticked.count), key: "⌫") {
                        confirmOne = nil
                        selection.confirming = true
                    }
                    .disabled(ticked.isEmpty)
                    .opacity(ticked.isEmpty ? T.Opacity.stale : 1)
                }
            }
            .accessibilityElement(children: .contain)
        }
        .padding(.top, T.Step.s10)
    }

    private func toggle(_ item: CleanupItem) {
        if selection.ticked.contains(item.id) { selection.ticked.remove(item.id) } else { selection.ticked.insert(item.id) }
        cursor = item.id
    }

    private func handle(_ key: KeyEquivalent, shown: [CleanupItem], ticked: [CleanupItem]) -> Bool {
        let ids = shown.map(\.id)
        switch key {
        case .upArrow, .downArrow:
            guard !ids.isEmpty else { return false }
            let i = cursor.flatMap { ids.firstIndex(of: $0) }
            let next = key == .downArrow ? (i.map { min($0 + 1, ids.count - 1) } ?? 0) : (i.map { max($0 - 1, 0) } ?? ids.count - 1)
            cursor = ids[next]
            return true
        case .space:
            guard let c = cursor, let item = shown.first(where: { $0.id == c }) else { return false }
            toggle(item)
            return true
        case .delete:
            // The ticked folders, or else the selected row: either way it only asks.
            if !ticked.isEmpty { confirmOne = nil; selection.confirming = true; return true }
            if let c = cursor, ids.contains(c) { confirmOne = c; return true }
            return false
        case .escape:
            guard selection.confirming || confirmOne != nil else { return false }
            selection.confirming = false
            confirmOne = nil
            return true
        default:
            return false
        }
    }
}

/// One folder: number, tick box, the project over the folder's name (monospace), its size. Clicking the row ticks it;
/// its quick actions reveal it in Finder or move just this folder (after its own confirmation, under the row).
private struct CleanupTableRow: View {
    let item: CleanupItem
    let number: Int
    let ticked: Bool
    let selected: Bool
    let confirming: Bool
    let toggle: () -> Void
    let askToMove: () -> Void
    let cancel: () -> Void
    let move: () -> Void

    var body: some View {
        InstrumentRow(number: number, glyph: .custom(AnyView(TickBox(on: ticked))), title: item.project,
                      caption: RowCaption(text: item.kind, mono: true), value: Fmt.diskBytes(item.size),
                      isSelected: selected,
                      actions: AnyView(HStack(spacing: T.IconButton.spacing) {
                          InstrumentIconButton(symbol: "folder", help: "Reveal \(item.kind) in Finder") { reveal() }
                          InstrumentIconButton(symbol: "trash", help: "Move \(item.kind) in \(item.project) to the Trash", action: askToMove)
                      }),
                      below: confirming ? AnyView(ConfirmLine(question: W.confirm(count: 1, size: item.size, single: (item.kind, item.project)),
                                                              confirm: W.moveToTrash, cancel: W.cancel, onConfirm: move, onCancel: cancel)) : nil,
                      accessibilityText: "\(item.project), \(item.kind), \(Fmt.diskBytes(item.size)), \(ticked ? "ticked" : "not ticked")",
                      action: toggle)
            .help(item.path)
            .contextMenu {
                Button(ticked ? "Untick" : "Tick", action: toggle)
                Button("Reveal in Finder") { reveal() }
                Divider()
                Button("Move to Trash…", role: .destructive, action: askToMove)
            }
            .accessibilityAction(named: ticked ? "Untick" : "Tick", toggle)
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
        .padding(.leading, T.Row.glyph)
        .padding(.bottom, T.Step.s6)
        .accessibilityElement(children: .contain)
    }
}

/// A tab's readout drawn from its rules' `Readout`, with the hairline that tops the table under it. `bandLabel` is the
/// trace band's start tag; `bandSpoken` what VoiceOver hears for it.
struct RulesReadout: View {
    let readout: Readout
    var bandLabel = ""
    var bandSpoken = ""

    var body: some View {
        VStack(spacing: 0) {
            switch readout.band {
            case .cpuTrace(let values)?:
                ReadoutView(first: readout.sentence.line1, second: second, figure: figure, tone: tone, cells: cells) {
                    TraceBand(values: values, range: 0...1, startLabel: bandLabel, accessibilityText: bandSpoken)
                }
            case .countdown(let waited, let total, let end)?:
                ReadoutView(first: readout.sentence.line1, second: second, figure: figure, tone: tone, cells: cells) {
                    CountdownRuler(waited: waited, total: total, endLabel: end)
                }
            case nil:
                ReadoutView(first: readout.sentence.line1, second: second, figure: figure, tone: tone, cells: cells)
            }
            Hairline()
        }
    }

    private var second: String? { readout.sentence.line2.isEmpty ? nil : readout.sentence.line2 }
    private var figure: ReadoutFigure {
        let f = readout.figure
        let lead = f.emphasis.flatMap { e in f.caption.hasPrefix(e) ? e : nil }
        return ReadoutFigure(value: f.value, dim: f.tenths, unit: f.unit,
                             caption: lead.map { String(f.caption.dropFirst($0.count)) } ?? f.caption, captionLead: lead)
    }
    private var tone: ReadoutTone {
        switch readout.figure.tone {
        case .needsYou: return .needsYou
        case .working: return .working
        case .neutral, .problem: return .plain
        }
    }
    private var cells: [ReadoutCell] {
        readout.cells.map { c in
            ReadoutCell(label: c.label, value: c.value + (c.note.map { " " + $0 } ?? ""), unit: c.unit,
                        tool: c.tool.flatMap(InstrumentTool.init(rawValue:)), color: c.isLink ? T.link : nil)
        }
    }
}

extension View {
    /// The Instrument tabs' body inside the panel's scroll area: the Instrument gutter (16, not the old 12) and flush
    /// under the readout's hairline.
    func instrumentTabBody() -> some View {
        padding(.horizontal, UI.Instrument.gutter - UI.gutter).padding(.top, -UI.Space.m)
    }
}

// MARK: - Clean up (the old card, still used by the Dashbar window)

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
