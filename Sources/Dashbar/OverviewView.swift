import SwiftUI
import AppKit

private typealias T = UI.Instrument
private typealias P = UI.Instrument.Page
private typealias W = UI.Instrument.Window
private typealias WW = ReadoutRules.WindowWords

/// The window's Overview: does anything need me, and what is running?
///
/// From the top: the readout (`ReadoutRules.windowOverview`) with its countdown ruler while a prompt waits, the
/// workspaces grouped by state exactly as the panel groups, counts and folds them (`OverviewRules.table`) with each
/// prompt under its row (`PromptFocus` decides which one the keys answer), dev servers outside every workspace, then each
/// account's tightest plan limit. A row says its name, its session, its port and how long; the rest shows while the
/// pointer or the keyboard is on it, and its quick actions are its right-click menu.
struct WindowOverviewPage: View {
    @EnvironmentObject var store: Store
    @StateObject private var keys = OverviewKeys()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var focusScope
    let query: String
    let filterFocused: Bool
    let select: (AppPage) -> Void

    private var filtering: Bool { !query.isEmpty }

    var body: some View {
        let prompts = OverviewInputs.prompts(store)
        let table = OverviewRules.table(store.workspaceGroups, prompts: prompts.map(\.tablePrompt), query: query,
                                        idleOpened: keys.idleOpened, working: OverviewInputs.working(store))
        let signature = prompts.map { "\($0.id):\($0.clamped)" }
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    WindowOverviewReadout()
                    if let warning = store.formatWarning { WarningLine(text: warning) }
                }
                .padding(.horizontal, -T.gutter)   // the page has its own margin
                VStack(alignment: .leading, spacing: P.groupGap) {
                    SurfaceClock(by: 1) { ctx in
                        VStack(alignment: .leading, spacing: P.groupGap) {
                            if table.groups.isEmpty { empty }
                            ForEach(table.groups) { g in group(g, prompts: prompts, now: ctx.date) }
                        }
                    }
                    LooseServers(query: query, calm: true)
                    alsoRunning.padding(.top, -T.Step.s16)   // the end of the list above, not a group
                    if !filtering { WindowOverviewLimits { select(.tab(.agents)) } }
                }
                .padding(.top, T.Step.s12)
            }
            .background { shortcuts(table: table, prompts: prompts, proxy: proxy) }
        }
        .focusScope(focusScope)
        .environment(\.promptFocusScope, focusScope)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2),
                   value: table.groups.flatMap { g in g.rows.map { "\(g.group.rawValue):\($0.id)" } })
        .onChange(of: signature, initial: true) { _, _ in keys.focus.update(prompts: prompts.map(\.focusPrompt), now: Date()) }
    }

    private func group(_ g: OverviewRules.TableGroup, prompts: [OverviewPrompt], now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeading(title: g.group.title, color: g.group == .needsYou ? T.amber : g.group == .working ? T.green : T.text)
                .accessibilityLabel("\(g.group.title), \(g.count)")
                .padding(.bottom, T.Step.s4)
            ForEach(g.rows.prefix(g.rows.count - g.hidden)) { row in
                WindowOverviewRow(keys: keys, row: row, group: g.group, now: now,
                                  prompts: row.prompts.compactMap { p in prompts.first { $0.id == p.id } },
                                  severalPrompts: prompts.count > 1) {
                    keys.focus.focus(row: row.id)
                    select(.workspace(row.id))
                }
                .id(row.id)
            }
            if g.foldShown {
                Disclosure(title: OverviewRules.idleFoldTitle(hidden: g.hidden, opened: keys.idleOpened), isOpen: keys.idleOpened,
                           toggle: toggleFold)
                    .frame(maxWidth: .infinity, minHeight: P.calmRow, alignment: .leading)
                    .background { RowFill(shown: keys.focus.cursor == .row(OverviewRules.foldStop), ringed: true) }
                    .id(OverviewRules.foldStop)
            }
        }
    }

    private func toggleFold() {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { keys.idleOpened.toggle() }
    }

    private var empty: some View {
        Text(filtering ? "No workspaces match “\(query)”"
             : "No agents or dev servers running. Start Claude Code or a dev server and it shows up here.")
            .font(T.Font.l3).foregroundStyle(T.text2)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// "Also running: Cursor": agent apps Dashbar sees but doesn't read, one quiet line at the list's end.
    @ViewBuilder private var alsoRunning: some View {
        let items = filtering ? [] : AgentChips.items(store.otherAgents, sessions: store.sessions)
        if !items.isEmpty {
            Text("Also running: " + items.joined(separator: ", "))
                .font(T.Font.l2).foregroundStyle(T.text3).lineLimit(1).truncationMode(.tail)
                .help("Running on this Mac. Dashbar doesn't list their sessions by workspace.")
        }
    }

    // MARK: Keys

    /// ↑ ↓ move through rows, prompts and the fold row; Return opens the row's page or allows the ringed prompt once,
    /// Delete denies it, ⌘O opens its session. None of them while the filter has the keyboard.
    private func shortcuts(table: OverviewRules.Table, prompts: [OverviewPrompt], proxy: ScrollViewProxy) -> some View {
        Group {
            Button("") { press(.up, table, prompts, proxy) }.keyboardShortcut(.upArrow, modifiers: [])
            Button("") { press(.down, table, prompts, proxy) }.keyboardShortcut(.downArrow, modifiers: [])
            Button("") { press(.returnKey, table, prompts, proxy) }.keyboardShortcut(.return, modifiers: [])
            Button("") { press(.delete, table, prompts, proxy) }.keyboardShortcut(.delete, modifiers: [])
            Button("") { openRinged(prompts) }.keyboardShortcut("o", modifiers: .command)
        }
        .disabled(filterFocused)
        .opacity(0)
        .focusable(false)
        .accessibilityHidden(true)
    }

    private func press(_ key: PromptFocus.Key, _ table: OverviewRules.Table, _ prompts: [OverviewPrompt], _ proxy: ScrollViewProxy) {
        let action = keys.focus.press(key, stops: table.stops, textFieldFocused: filterFocused, now: Date())
        if case .openRow(let id) = action, id != OverviewRules.foldStop {
            // In the window a row opens its workspace's page.
            select(.workspace(id))
            return
        }
        OverviewActions.perform(action, store: store, keys: keys, prompts: prompts) { toggleFold() }
        if case .moved = action, let c = keys.focus.cursor {
            let id: String = { switch c { case .row(let r): return r; case .prompt(let p): return p } }()
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { proxy.scrollTo(id) }
        }
    }

    private func openRinged(_ prompts: [OverviewPrompt]) {
        guard !filterFocused, let t = keys.focus.target, let p = prompts.first(where: { $0.id == t.id }) else { return }
        OverviewActions.openSession(p, store: store)
    }
}

/// The window's Overview readout, ticking as the panel's does: every tenth of a second while a prompt's countdown
/// runs (every second under Reduce Motion, without the tenths), every second otherwise.
private struct WindowOverviewReadout: View {
    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let counting = !store.paused && !store.permissionRequests.isEmpty
        SurfaceClock(by: counting && !reduceMotion ? 0.1 : 1) { ctx in
            RulesReadout(readout: readout(ctx.date), keepsVerb: true, hairline: false)
        }
    }

    private func readout(_ now: Date) -> Readout {
        var r = ReadoutRules.windowOverview(OverviewInputs.input(store, now: now), now: now)
        if reduceMotion { r.figure.tenths = nil }
        return r
    }
}

/// A row's fill while the pointer or the keyboard is on it, with the keyboard's ring.
private struct RowFill: View {
    let shown: Bool
    let ringed: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: T.Radius.rowHover, style: .continuous)
            .fill(shown ? T.fillHover : Color.clear)
            .overlay {
                if shown && ringed {
                    RoundedRectangle(cornerRadius: T.Radius.rowHover, style: .continuous)
                        .strokeBorder(T.link.opacity(T.Opacity.selectionRing), lineWidth: T.FocusRing.rowWidth)
                }
            }
            .padding(.horizontal, -T.Row.hoverInset)
    }
}

/// One workspace: its name and lead session (under the name, or beside it for an idle one), its port, and how long it has
/// been in its state. The agent, context, CPU and memory show while the pointer or the keyboard is on it; a context
/// window that is filling up shows always. A click opens its page and a right-click its quick actions (on a touch Mac,
/// which has neither hover nor right-click, those are buttons under the row). Its prompts sit under it.
private struct WindowOverviewRow: View {
    @EnvironmentObject var store: Store
    @ObservedObject var keys: OverviewKeys
    @Environment(\.touchFriendly) private var touch
    let row: OverviewRules.TableRow
    let group: OverviewRules.Group
    let now: Date
    let prompts: [OverviewPrompt]
    let severalPrompts: Bool
    let open: () -> Void
    @State private var hover = false

    /// A render shows one row as if the pointer were on it with `DASHBAR_OVERVIEW_ROW=docs-site`.
    private static let pointed = ProcessInfo.processInfo.environment["DASHBAR_OVERVIEW_ROW"]

    private var w: Workspace { row.workspace }
    private var isSelected: Bool { keys.focus.cursor == .row(w.root) }
    private var isLit: Bool { hover || isSelected || Self.pointed == w.name }

    var body: some View {
        let lead = WindowFacts.lead(w, prompts: prompts)
        VStack(alignment: .leading, spacing: 0) {
            main(lead)
            if touch {
                HStack(spacing: T.IconButton.spacing) { OverviewQuickActions(workspace: w) }
                    .frame(minHeight: TouchSize.target)
                    .padding(.leading, -T.Step.s4)
            }
            ForEach(prompts) { p in
                OverviewPromptBlock(prompt: p, keys: keys, several: severalPrompts, now: now, wide: true).id(p.id)
                    // Room for the ring between this prompt and the rows around it.
                    .padding(.vertical, severalPrompts ? T.Step.s6 : 0)
            }
        }
    }

    private func main(_ lead: LiveSession?) -> some View {
        let since = WindowFacts.since(w, group, prompts: prompts, store: store)
        let time = since == nil ? "" : OverviewRules.rowValue(group, since: since, now: now)
        return HStack(spacing: T.Step.s16) {
            words(lead).frame(maxWidth: .infinity, alignment: .leading)
            detail(lead)
            ports.frame(width: P.portColumn, alignment: .trailing)
            Text(time)
                .font(T.Font.l3).monospacedDigit().lineLimit(1)
                .foregroundStyle(group == .needsYou ? T.amber : group == .working ? T.text : T.text2)
                .frame(width: P.forColumn, alignment: .trailing)
        }
        .frame(height: group == .idle ? P.limitRow : P.twoLineRow)
        .background { RowFill(shown: isLit, ringed: isSelected) }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(perform: open)
        .contextMenu { WorkspaceMenu(workspace: w, open: open) }
        .help("\(w.name) — \(Fmt.tilde(w.root))")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(spoken(lead, time: time))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Show \(w.name)", open)
    }

    @ViewBuilder private func words(_ lead: LiveSession?) -> some View {
        let c = caption(lead)
        if group == .idle {
            HStack(alignment: .firstTextBaseline, spacing: T.Step.s10) {
                Text(w.name).font(T.Font.l3).foregroundStyle(T.text).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                Text(c.text).font(T.Font.l2).foregroundStyle(T.text2).lineLimit(1).truncationMode(.tail)
            }
        } else {
            VStack(alignment: .leading, spacing: T.Step.s2) {
                Text(w.name).font(T.Font.l3Medium).foregroundStyle(T.text).lineLimit(1).truncationMode(.middle)
                HStack(spacing: T.Row.captionGap) {
                    Text(c.text).lineLimit(1).truncationMode(.tail)
                    if let tail = c.tail { Text(tail).fixedSize() }
                }
                .font(T.Font.l2).foregroundStyle(T.text2)
            }
        }
    }

    private func caption(_ s: LiveSession?) -> (text: String, tail: String?) {
        guard let s else { return (prompts.first.map { "\($0.agent.name) session" } ?? WW.serverOnly, nil) }
        return ReadoutRules.windowCaption(title: s.title,
                                          subagentsRunning: w.sessions.reduce(0) { $0 + store.subagents(for: $1).running.count },
                                          account: s.account)
    }

    @ViewBuilder private func detail(_ lead: LiveSession?) -> some View {
        if isLit {
            Text(detailText(lead)).font(T.Font.l2).monospacedDigit().foregroundStyle(T.text2).lineLimit(1).fixedSize()
                .help(lead.flatMap { store.contexts[$0.id]?.explanation } ?? "")
        } else if let note = ReadoutRules.windowContextNote(lead.flatMap { store.contexts[$0.id]?.fraction }) {
            Text(note.text).font(T.Font.l2).monospacedDigit().foregroundStyle(note.tone == .problem ? T.red : T.amber).fixedSize()
        }
    }

    private func detailText(_ lead: LiveSession?) -> String {
        let usage = store.workspaceUsage[w.root]
        let working = OverviewInputs.working(store)
        let others = lead == nil ? [] : w.sessions.filter { $0.id != lead?.id }.map { s in
            (tool: s.agent.name, state: ReadoutRules.agentStateWord(OverviewRules.agentState(s, now: now, working: working)))
        }
        let what = lead.map { OverviewRules.agentLabel($0.agent, model: store.contexts[$0.id]?.model) }
            ?? prompts.first.map { OverviewRules.agentLabel($0.agent, model: nil) } ?? w.servers.first?.hint
        return ReadoutRules.windowRowDetail(what: what, context: lead.flatMap { OverviewInputs.contextPercent(store.contexts[$0.id]) },
                                            others: ReadoutRules.windowOthers(others), cpu: usage?.cpu, memory: usage?.memory)
    }

    /// The first port as a link, and how many more: ":8080 +11".
    @ViewBuilder private var ports: some View {
        if let port = w.ports.first, !touch {   // among the buttons under the row there
            HStack(spacing: 0) {
                PortLink(port: port) { Launcher.browse(port: port) }
                if w.ports.count > 1 {
                    Text(verbatim: "+\(w.ports.count - 1)").font(T.Font.l2).foregroundStyle(T.text3)
                        .help("Ports " + w.ports.map { ":" + String($0) }.joined(separator: ", "))
                }
            }
            .padding(.trailing, w.ports.count > 1 ? 0 : -T.Step.s4)
            .fixedSize()
        }
    }

    private func spoken(_ s: LiveSession?, time: String) -> String {
        var parts = [w.name, group.title, s?.spokenTitle ?? caption(s).text, time, detailText(s)]
        if !w.ports.isEmpty { parts.append("ports " + w.ports.prefix(3).map(String.init).joined(separator: ", ")) }
        return InstrumentSpeech.expand(parts.filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

/// A row's right-click menu: the panel's quick actions (`OverviewQuickActions`) in words.
private struct WorkspaceMenu: View {
    let workspace: Workspace
    let open: () -> Void

    var body: some View {
        Button("Show \(workspace.name)", action: open)
        Divider()
        ForEach(HostApp.shortcuts(for: workspace, limit: 1), id: \.name) { host in
            Button("Go to Session in \(host.name)") { HostApp.open(host, in: workspace) }
        }
        if let editor = Launcher.editor { Button("Open in \(editor.name)") { Launcher.open(workspace.root, in: editor) } }
        if let term = Launcher.terminal { Button("Open in \(term.name)") { Launcher.open(workspace.root, in: term) } }
        Button("Reveal in Finder") { Launcher.reveal(workspace.root) }
        if !workspace.ports.isEmpty {
            Divider()
            ForEach(OverviewRules.shownPorts(workspace.ports).shown, id: \.self) { p in
                Button("Open localhost:" + String(p)) { Launcher.browse(port: p) }
            }
        }
        Divider()
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(workspace.root, forType: .string)
        }
    }
}

/// "Plan limits": the limit closest to running out for each account, as Usage draws it. A click opens Usage, which has
/// them all with their forecasts. Nothing at all when no tool reports limits.
private struct WindowOverviewLimits: View {
    @EnvironmentObject var store: Store
    let openUsage: () -> Void
    @State private var nameColumn: CGFloat = 0

    var body: some View {
        let rows = OverviewLimitRow.rows(store)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: T.Step.s4) {
                HStack(spacing: T.Step.s8) {
                    PageHeading(title: WW.planLimits)
                    Spacer(minLength: T.Step.s8)
                    WindowLink(title: WW.usageLink, help: "Show every limit and your usage (⌘2)", action: openUsage)
                }
                SurfaceClock(by: 30) { ctx in
                    VStack(alignment: .leading, spacing: 0) {
                        if let fetched = store.claudePlan?.fetchedAt, let stale = store.claudePlan?.stale, rows.contains(where: \.stale) {
                            Text(RunwayModel.staleLine(asOf: fetched, reason: OverviewRules.staleReason(rateLimited: stale == .rateLimited)))
                                .font(T.Font.l2).foregroundStyle(T.text2).lineLimit(1)
                                .help(stale.explanation)
                        }
                        ForEach(rows) { row in
                            if let limit = row.limit {
                                WindowOverviewLimit(row: row, limit: limit, now: ctx.date, nameColumn: min(nameColumn, P.limitName), open: openUsage)
                            } else {
                                OverviewLimitView(row: row, now: ctx.date).padding(.vertical, T.Step.s8)
                            }
                        }
                    }
                }
            }
            .onPreferenceChange(UsageNameWidth.self) { nameColumn = $0 }
        }
    }
}

private struct WindowOverviewLimit: View {
    @EnvironmentObject var store: Store
    let row: OverviewLimitRow
    let limit: RateLimit
    let now: Date
    let nameColumn: CGFloat
    let open: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: open) {
            LimitLine(tool: row.tool, account: row.account, label: PlanStrip.shortLabel(limit), limit: limit,
                      model: row.runway(store, now: now), now: now, nameColumn: nameColumn, isLit: hover)
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .accessibilityHint("Shows every limit and your usage")
    }
}

/// "Usage ›": a quiet link on a heading.
private struct WindowLink: View {
    let title: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title).font(T.Font.l2).foregroundStyle(hover ? T.text : T.text2).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(title.replacingOccurrences(of: " ›", with: ""))
    }
}
