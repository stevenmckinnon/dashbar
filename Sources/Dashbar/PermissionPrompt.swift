import SwiftUI

/// A Claude Code permission prompt, answered from Dashbar: what Claude wants to do, Allow once, Deny, or go to the session
/// (which hands the prompt back to the terminal, with every option Claude Code offers there).
struct PermissionPrompt: View {
    @EnvironmentObject var store: Store
    @Environment(\.promptFocusScope) private var focusScope
    let request: PermissionRequest
    /// Name the project, where the prompt isn't already under its workspace.
    var showsProject = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: UI.Size.caption, weight: .semibold))
                    .foregroundStyle(UI.attention)
                    .accessibilityHidden(true)
                Text(heading).font(.system(size: UI.Size.body, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 6)
                SurfaceClock(by: 1) { ctx in
                    Text(Self.remaining(request.expires, now: ctx.date))
                        .font(.system(size: UI.Size.caption).monospacedDigit())
                        .foregroundStyle(UI.textSecondary)
                        .help("Time left to answer here. The session's terminal is asking too, and still will after this")
                }
            }
            // Never cut here: a person must see everything they are allowing. A long request scrolls in a box of
            // fixed height (the island sizes itself once per state) and says it is longer than the box.
            if let detail = request.shownDetail {
                if PermissionRequest.isLong(detail) {
                    ScrollView(.vertical) { detailText(detail) }
                        .scrollIndicators(.visible)
                        .frame(height: Self.longHeight)
                        .background(RoundedRectangle(cornerRadius: UI.innerRadius, style: .continuous).fill(Color.primary.opacity(0.06)))
                    Text(PermissionRequest.longNote(detail))
                        .font(.system(size: UI.Size.caption, weight: .medium)).foregroundStyle(.primary)
                } else {
                    detailText(detail)
                        .background(RoundedRectangle(cornerRadius: UI.innerRadius, style: .continuous).fill(Color.primary.opacity(0.06)))
                }
            }
            if let note = request.omittedNote {
                Text(note).font(.system(size: UI.Size.caption, weight: .medium)).foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let why = request.why {
                Text(verbatim: why).font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary).lineLimit(2)
            }
            HStack(spacing: 6) {
                PromptButton(title: "Allow once", prominent: true) { store.answer(request, .allow) }
                    .help("Let Claude do this once. Nothing is added to your permission rules.")
                PromptButton(title: "Deny", prominent: false) { store.answer(request, .deny) }
                    .help("Tell Claude no. It carries on with your reply in mind.")
                Spacer(minLength: 6)
                Button { store.openSession(for: request) } label: {
                    Text("Open session").font(.system(size: UI.Size.caption, weight: .medium)).foregroundStyle(UI.textSecondary)
                }
                .buttonStyle(PressStyle())
                .help("Answer in the session instead, with every option Claude Code offers")
                // Where keyboard focus starts on Overview while a prompt waits: one Shift-Tab from Deny, two from
                // Allow once. Never on Allow itself, so no single key press approves anything.
                .modifier(DefaultFocus(scope: store.permissionRequests.first?.id == request.id ? focusScope : nil))
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: UI.innerRadius + 2, style: .continuous).fill(UI.attention.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: UI.innerRadius + 2, style: .continuous).strokeBorder(UI.attention.opacity(0.35)))
        .accessibilityElement(children: .contain)
        // The request itself is read from the text inside, in full; a one-line summary here would be cut short.
        .accessibilityLabel("Claude needs permission" + (request.project.isEmpty ? "" : " in \(request.project)") + ": \(request.action)")
    }

    /// About six lines of the monospaced caption text.
    static let longHeight: CGFloat = 96

    private func detailText(_ detail: String) -> some View {
        Text(verbatim: detail)
            .font(.system(size: UI.Size.caption, design: .monospaced))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).padding(.vertical, 6)
    }

    private var heading: String {
        var text = request.action
        if showsProject, !request.project.isEmpty { text += " in \(request.project)" }
        if let agent = request.agentType { text += " (\(agent))" }
        // Under a session row the row already names the account.
        if showsProject, let account = store.accountLabel(for: request) { text += " · \(account)" }
        return text
    }

    /// "0:42": time left to answer here (the terminal asks too, and keeps asking after).
    static func remaining(_ expires: Date, now: Date) -> String {
        let s = max(0, Int(expires.timeIntervalSince(now).rounded(.up)))
        return String(format: "%d:%02d left", s / 60, s % 60)
    }
}

/// Takes the default keyboard focus in `scope`, when there is one.
private struct DefaultFocus: ViewModifier {
    let scope: Namespace.ID?
    func body(content: Content) -> some View {
        if let scope { content.prefersDefaultFocus(true, in: scope) } else { content }
    }
}

extension PermissionRequest {
    /// Up to this much shows as plain text in the card; anything longer scrolls in a box and says so.
    static let shownLines = 5
    static let shownCharacters = 300

    /// Everything Dashbar has of the request, uncut. The bridge's own limits (file contents and edits left out, input
    /// over 16 KB dropped) are the only cut, and `omittedNote` says when one applied.
    var shownDetail: String? { detail(limit: .max, maxLines: .max) }

    /// Longer than the card shows at a glance.
    static func isLong(_ text: String) -> Bool {
        text.components(separatedBy: "\n").count > shownLines || text.count > shownCharacters
    }

    /// "Scroll to see all 23 lines" under a long request, so nobody answers having read only the top of it.
    static func longNote(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n").count
        if lines > shownLines { return "Scroll to see all \(lines) lines before you answer." }
        return "Scroll to see all \(text.count.formatted()) characters before you answer."
    }

    /// Said when part of the request never reached Dashbar, so the full version is only in the terminal: the bridge
    /// drops input over 16 KB (or input it can't read), and always leaves out file contents and edits.
    var omittedNote: String? {
        let tooLong = "This request was too long to pass to Dashbar. The full "
            + (["Bash", "Monitor", "PowerShell"].contains(tool) ? "command" : "request") + " is only in the terminal."
        switch tool {
        case "Bash", "Monitor", "PowerShell": return input["command"] == nil ? tooLong : nil
        case "Edit", "MultiEdit", "Write", "NotebookEdit":
            if input["file_path"] == nil && input["notebook_path"] == nil { return tooLong }
            return "The change itself is shown only in the terminal."
        case "Read": return input["file_path"] == nil ? tooLong : nil
        case "WebFetch": return input["url"] == nil ? tooLong : nil
        case "WebSearch": return input["query"] == nil ? tooLong : nil
        case "Glob", "Grep": return input["pattern"] == nil ? tooLong : nil
        case "Agent", "Task": return input["description"] == nil && input["prompt"] == nil ? tooLong : nil
        default:
            // Some tools take nothing, so this can't tell a dropped input from an empty one: it says only what is true.
            return input.isEmpty ? "No details reached Dashbar. Check the terminal for the full request." : nil
        }
    }
}

/// A small text button drawn by hand, so it also renders in offline snapshots. Prominent is filled with the text
/// colour, as the panel's Allow once is (`InstrumentPill(.filled)`: the Instrument's text on its panel colour, both
/// following the view's colour scheme, so the island's always-dark card gets the crisp light pill); neither uses a
/// status colour, since answering isn't a status.
private struct PromptButton: View {
    let title: String
    let prominent: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: UI.Size.caption, weight: .semibold))
                .foregroundStyle(prominent ? AnyShapeStyle(UI.Instrument.panel) : AnyShapeStyle(.primary))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(prominent ? UI.Instrument.text.opacity(hover ? UI.Instrument.Opacity.pillHover : 1)
                                                      : Color.primary.opacity(hover ? 0.14 : 0.08)))
                .touchTarget()
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
    }
}


// MARK: - Instrument: a prompt under its workspace's row

private typealias T = UI.Instrument

/// A waiting prompt under its workspace's row on Overview. A permission prompt: the command in monospace on the inset
/// with its reason, then Allow once (filled), Deny, and Open session on the right. A session waiting for an answer in its
/// own app: what it waits for, "Answer it in the session.", and Open session. With several prompts each names its agent
/// and wait, and the ringed one (`PromptFocus`) carries the ring and the only key hints.
///
/// The permission rules hold as they did: answers go through `Store.answer` (Allow is once only), nothing is answered
/// by itself, a command shown cut short is shown whole before Allow can answer it (`PromptFocus.activateAllow`), and
/// the request is never shortened past that: "Show all" shows every character Dashbar has.
struct OverviewPromptBlock: View {
    @EnvironmentObject var store: Store
    @Environment(\.promptFocusScope) private var focusScope
    let prompt: OverviewPrompt
    @ObservedObject var keys: OverviewKeys
    @ObservedObject private var settings = AppSettings.shared
    let several: Bool
    let now: Date
    /// The Dashbar window: the buttons sit beside the command instead of under it.
    var wide = false

    private var ringed: Bool { keys.focus.isRinged(prompt.id) }
    private var hints: Bool { keys.focus.showsKeyHints(prompt.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if several { owner.padding(.bottom, T.Step.s4) }
            switch prompt {
            case .permission(let r, _): permission(r)
            case .waiting(let s): waiting(s)
            }
        }
        .padding(.top, T.Row.promptTop)
        .padding(.bottom, T.Row.promptBottom)
        .contentShape(Rectangle())
        // A click anywhere in it rings it (a click on a button also answers it, ringed or not).
        .simultaneousGesture(TapGesture().onEnded { keys.focus.click(prompt: prompt.id) })
        .promptFocusRing(several && ringed)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        let ws = URL(fileURLWithPath: prompt.root).lastPathComponent
        switch prompt {
        case .permission(let r, _): return "\(prompt.agent.name) needs permission in \(ws): \(r.action)"
        case .waiting(let s): return "\(s.waitingSentence) in \(ws)\(s.startedLabel.map { ", \($0)" } ?? ""). Answer it in the session."
        }
    }

    /// "✳ Claude · Opus … waiting 2m 11s".
    private var owner: some View {
        HStack(spacing: T.Step.s6) {
            ToolGlyph(tool: OverviewInputs.tool(prompt.agent))
            Text(OverviewRules.agentLabel(prompt.agent, model: prompt.session.flatMap { store.contexts[$0.id]?.model }))
                .font(T.Font.l2).foregroundStyle(T.text2).lineLimit(1)
            if let started = prompt.session?.startedLabel {
                Text("· " + started).font(T.Font.l2).foregroundStyle(T.text3).lineLimit(1)
            }
            if let account = prompt.session?.account ?? prompt.request.flatMap(store.accountLabel(for:)) {
                Text("· " + account).font(T.Font.l2).foregroundStyle(T.text3).lineLimit(1)
            }
            Spacer(minLength: T.Step.s8)
            Text("waiting " + Words.waited(now.timeIntervalSince(prompt.asked)))
                .font(T.Font.l2).monospacedDigit().foregroundStyle(T.text3).fixedSize()
        }
        .frame(height: T.Size.l2Line)
    }

    // MARK: Permission

    @ViewBuilder private func permission(_ r: PermissionRequest) -> some View {
        if wide {
            HStack(alignment: .center, spacing: T.Step.s12) {
                commandBox(r)
                permissionButtons(r).fixedSize()
            }
            if let note = r.omittedNote {
                Text(note).font(T.Font.l2Medium).foregroundStyle(T.text).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, T.Step.s4)
            }
        } else {
            commandBox(r)
            if let note = r.omittedNote {
                Text(note).font(T.Font.l2Medium).foregroundStyle(T.text).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, T.Step.s4)
            }
            permissionButtons(r)
                .padding(.top, T.Step.s6)
        }
    }

    /// The command on the inset fill with its reason, and "Show all" while it is cut short.
    @ViewBuilder private func commandBox(_ r: PermissionRequest) -> some View {
        let detail = r.shownDetail
        let clamped = detail.map(PromptFocus.clamps) ?? false
        let open = !clamped || keys.focus.isExpanded(r.id)
        VStack(alignment: .leading, spacing: T.Step.s2) {
            if let detail {
                commandText(detail, open: open)
            }
            HStack(alignment: .firstTextBaseline, spacing: T.Step.s8) {
                Text(reason(r)).font(T.Font.l2).foregroundStyle(T.text2).lineLimit(1).truncationMode(.tail)
                    .help(reason(r))
                Spacer(minLength: 0)
                if let detail, clamped, !open {
                    Button(PromptFocus.showAllTitle(detail)) { keys.focus.expand(r.id) }
                        .buttonStyle(PressStyle())
                        .font(T.Font.l2Medium).foregroundStyle(T.text2).fixedSize()
                        .help("Show the whole request. Allow once shows it first, too.")
                }
            }
        }
        .padding(.horizontal, T.Step.s8).padding(.vertical, T.Step.s6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: T.Radius.command, style: .continuous).fill(T.inset))
    }

    /// Allow once, Deny, and Open session on the right.
    private func permissionButtons(_ r: PermissionRequest) -> some View {
        let clamped = r.shownDetail.map(PromptFocus.clamps) ?? false
        let open = !clamped || keys.focus.isExpanded(r.id)
        return HStack(spacing: T.Step.s6) {
            InstrumentPill(title: "Allow once", key: hints ? "⏎" : nil, style: .filled) {
                OverviewActions.perform(keys.focus.activateAllow(r.id, now: Date()), store: store, keys: keys, prompts: [prompt])
            }
            .help(open ? "Let Claude do this once. Nothing is added to your permission rules."
                       : "Shows the whole request first; press again to let Claude do it once.")
            InstrumentPill(title: "Deny", key: hints ? "⌫" : nil) {
                OverviewActions.perform(keys.focus.activateDeny(r.id, now: Date()), store: store, keys: keys, prompts: [prompt])
            }
            .help("Tell Claude no. It carries on with your reply in mind.")
            Spacer(minLength: T.Step.s6)
            openSession
        }
    }

    /// The command in SF Mono: two lines and an ellipsis while cut short, every character once shown; a very long one
    /// scrolls in a box that says how long it is, so nobody answers having read only the top of it.
    @ViewBuilder private func commandText(_ detail: String, open: Bool) -> some View {
        let text = Text(verbatim: detail).font(T.Font.l2Mono).foregroundStyle(T.text)
        if !open {
            text.lineLimit(PromptFocus.clampLines).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if detail.components(separatedBy: "\n").count > Self.scrollLines || detail.count > Self.scrollCharacters {
            ScrollView(.vertical) {
                text.textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.visible)
            .frame(height: Self.scrollHeight)
            Text(PermissionRequest.longNote(detail)).font(T.Font.l2Medium).foregroundStyle(T.text)
        } else {
            text.textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Past these an expanded request scrolls in a box rather than push the table down.
    static let scrollLines = 16
    static let scrollCharacters = 1_600
    static let scrollHeight: CGFloat = 16 * T.Size.l2Line

    /// Claude's own words for it when it gave some ("Run the invoice export tests"), else what it wants to do.
    private func reason(_ r: PermissionRequest) -> String {
        var text = r.why ?? r.action
        if let agent = r.agentType { text += " · from the \(agent) subagent" }
        return text
    }

    // MARK: Waiting in the session

    @ViewBuilder private func waiting(_ s: LiveSession) -> some View {
        if wide {
            HStack(alignment: .center, spacing: T.Step.s12) {
                waitingBox(s)
                InstrumentPill(title: "Open session", key: hints ? "⌘O" : nil) { OverviewActions.openSession(prompt, store: store) }
                    .help(OpenSession.hint(s))
            }
        } else {
            waitingBox(s)
            HStack(spacing: T.Step.s6) {
                InstrumentPill(title: "Open session", key: hints ? "⌘O" : nil) { OverviewActions.openSession(prompt, store: store) }
                    .help(OpenSession.hint(s))
                Spacer(minLength: 0)
            }
            .padding(.top, T.Step.s6)
        }
    }

    private func waitingBox(_ s: LiveSession) -> some View {
        VStack(alignment: .leading, spacing: T.Step.s2) {
            Text(s.waitingSentence).font(T.Font.l2Medium).foregroundStyle(T.text).lineLimit(2)
            Text("Answer it in the session.").font(T.Font.l2).foregroundStyle(T.text2)
            // Claude's permission prompts can be answered here once the hook is added. Said once, quietly, and only
            // where it would have helped; Settings is where it is added, never here.
            if Self.offersAnswering(s, hookAdded: settings.claudePermissions) {
                SettingsButton(tab: .permissionPrompts) {
                    Text(Self.answeringHint).font(T.Font.l2).foregroundStyle(T.text3)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(PressStyle())
                .help("Opens Settings → Integrations. Answering in Dashbar stays off until you add it there, and Dashbar never answers by itself.")
            }
        }
        .padding(.horizontal, T.Step.s8).padding(.vertical, T.Step.s6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: T.Radius.command, style: .continuous).fill(T.inset))
    }

    /// Under a Claude session waiting at a permission prompt while Dashbar's hook isn't added (in any account): the
    /// prompt already asked can only be answered in the session, so it speaks of the next one. One line; a click opens
    /// Settings → Integrations, where the hook is added.
    static let answeringHint = "Answer here next time: turn it on in Settings."

    /// Only Claude Code's permission prompts can be answered in Dashbar; a question, or another tool, never can.
    static func offersAnswering(_ s: LiveSession, hookAdded: Bool) -> Bool {
        !hookAdded && s.agent == .claude && s.waitingFor == "permission prompt"
    }

    private var openSession: some View {
        InstrumentPill(title: "Open session", key: hints ? "⌘O" : nil, style: .text) { OverviewActions.openSession(prompt, store: store) }
            .help("Answer in the session instead, with every option Claude Code offers")
            // Where keyboard focus starts on Overview while a prompt waits: one Shift-Tab from Deny, two from Allow
            // once. Never on Allow itself, so no single key press approves anything.
            .modifier(DefaultFocus(scope: store.permissionRequests.first?.id == prompt.id ? focusScope : nil))
    }
}
