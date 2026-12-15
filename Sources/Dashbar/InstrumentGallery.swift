import SwiftUI

/// `Dashbar --snapshot out.png --demo --gallery`: every Instrument part in every state on one sheet, dark beside light,
/// to compare against the design mock. Invented data only. Snapshot mode only; nothing in the app shows it.
struct InstrumentGallery: View {
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            GalleryColumn().environment(\.colorScheme, .dark)
            GalleryColumn().environment(\.colorScheme, .light)
        }
    }
}

private typealias T = UI.Instrument

private struct GalleryColumn: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .top, spacing: T.Step.s24) {
            VStack(alignment: .leading, spacing: T.Step.s16) {
                section("Header and tabs") {
                    Header()
                    TabBar(selection: .constant(.overview))
                    VStack(alignment: .leading, spacing: T.Step.s8) {
                        HeaderCounts(paused: false, waiting: 1, working: 2, idle: 3)
                        HeaderCounts(paused: false, waiting: 2, working: 1, idle: 0)
                        HeaderCounts(paused: false, waiting: 0, working: 0, idle: 5)
                        HeaderCounts(paused: true, waiting: 1, working: 2, idle: 0)
                    }
                    .padding(.horizontal, T.gutter).padding(.vertical, T.Step.s8)
                }
                section("ReadoutView: needs you, with the countdown ruler") {
                    ReadoutView(first: "billing-api", second: "to run a command.", firstKeep: " wants",
                            figure: ReadoutFigure(value: "0:24", dim: ".8", caption: "left to answer"), tone: .needsYou,
                            cells: [ReadoutCell(label: "Agent", value: "Claude · Opus", tool: .claude),
                                    ReadoutCell(label: "Waiting", value: "35", unit: "s"),
                                    ReadoutCell(label: "Context", value: "12", unit: "%"),
                                    ReadoutCell(label: "Server", value: ":4000", color: T.link)]) {
                        CountdownRuler(waited: 35, total: 60, endLabel: "times out at 1:00")
                    }
                    Hairline()
                    ReadoutView(first: "customer-onboarding-identity-checks-v2", second: "to run a command.", firstKeep: " wants",
                            figure: ReadoutFigure(value: "0:41", dim: ".9", caption: "left to answer"), tone: .needsYou,
                            cells: []) {
                        CountdownRuler(waited: 5, total: 60, endLabel: "times out at 1:00")
                    }
                }
                section("ReadoutView: working, quiet, a unit, a trace, paused") {
                    ReadoutView(first: "Two agents working.", second: "Nothing needs you.",
                            figure: ReadoutFigure(value: "4:09", caption: ", the longest", captionLead: "storefront-web"),
                            tone: .working,
                            cells: [ReadoutCell(label: "Subagents", value: "3", unit: "running"),
                                    ReadoutCell(label: "Idle", value: "3"),
                                    ReadoutCell(label: "Servers", value: "4"),
                                    ReadoutCell(label: "Claude 5-hour", value: "55", unit: "%")])
                    Hairline()
                    ReadoutView(first: "Every limit is on course.", second: "Claude did 92% of today's work.",
                            figure: ReadoutFigure(value: "167", unit: "M", caption: "tokens today"),
                            cells: [ReadoutCell(label: UsageRules.costLabel, value: UsageRules.estimate(77.09)),
                                    ReadoutCell(label: "Sessions", value: "9"),
                                    ReadoutCell(label: "Subagents", value: "25", unit: "%"),
                                    ReadoutCell(label: "Busiest hour", value: "11:00")])
                    Hairline()
                    ReadoutView(first: "Your Mac has headroom.", second: "Memory pressure is normal.",
                            figure: ReadoutFigure(value: "34", unit: "%", caption: "CPU of 12 cores"),
                            cells: [ReadoutCell(label: "User", value: "24", unit: "%"),
                                    ReadoutCell(label: "System", value: "10", unit: "%"),
                                    ReadoutCell(label: "Load", value: "3.10"),
                                    ReadoutCell(label: "Uptime", value: "3d 4h")]) {
                        TraceBand(values: GalleryData.cpu, range: 0...100, startLabel: "CPU, 2 min ago",
                                  accessibilityText: "CPU over the last two minutes, now 34%")
                    }
                    Hairline()
                    ReadoutView(first: "Paused.", second: "Readings are on hold.",
                            figure: ReadoutFigure(value: "14:32", caption: "last reading"),
                            cells: [ReadoutCell(label: "Subagents", value: "3", unit: "running"),
                                    ReadoutCell(label: "Idle", value: "3"),
                                    ReadoutCell(label: "Servers", value: "4"),
                                    ReadoutCell(label: "Claude 5-hour", value: "55", unit: "%")])
                }
                section("Footer: hints, clean-up link; filtering") {
                    GalleryFooter(filtering: false)
                    GalleryFooter(filtering: true)
                }
            }
            .frame(width: UI.panelWidth)

            VStack(alignment: .leading, spacing: T.Step.s16) {
                section("Group headings and rows") {
                    VStack(alignment: .leading, spacing: 0) {
                        GroupHeading(title: "Needs you", count: 1, tone: .needsYou, column: "waiting")
                        InstrumentRow(number: 1, glyph: .tool(.claude), title: "billing-api",
                                      caption: GalleryData.caption("Fix flaky invoice export test", model: "Opus", context: 12),
                                      value: "35s", chevron: true, below: AnyView(GalleryPrompt(ringed: false)))
                        GroupHeading(title: "Working", count: 2, tone: .working, column: "running for", rule: true)
                        InstrumentRow(number: 2, glyph: .tool(.claude), title: "storefront-web",
                                      caption: GalleryData.caption("Add Stripe checkout and webhooks", subagents: 3, model: "Sonnet", context: 34),
                                      value: "4:09", chevron: true, actions: GalleryData.actions, action: {})
                        InstrumentRow(number: 3, glyph: .tool(.codex), title: "mobile-app",
                                      caption: GalleryData.caption("Codex session", host: "Terminal"),
                                      value: "3:03", chevron: true, isSelected: true, actions: GalleryData.actions)
                        GroupHeading(title: "Idle", count: 4, column: "idle for", rule: true)
                        InstrumentRow(number: 4, glyph: .tool(.claude), title: "docs-site", inline: "Sonnet",
                                      inlineLinks: AnyView(PortLink(port: 5173) {}), value: "1h 35m", chevron: true)
                        InstrumentRow(number: 5, glyph: .tool(.google), title: "notes-ios", inline: "Gemini", value: "2h 50m",
                                      chevron: true, isOpen: true, actions: GalleryData.actions,
                                      below: AnyView(GalleryDetail()))
                        InstrumentRow(number: 6, glyph: .tool(.server), title: "ml-notebooks", inline: "python jupyter-lab",
                                      inlineLinks: AnyView(PortLink(port: 8888) {}), value: "—", chevron: true)
                        // Selected, with more on its title line than fits beside the actions: the ports go, then the words.
                        InstrumentRow(number: 6, glyph: .tool(.server), title: "ml-notebooks", inline: "python jupyter-lab ·",
                                      inlineLinks: AnyView(HStack(spacing: T.Step.s6) { PortLink(port: 8888) {}; PortLink(port: 8889) {} }),
                                      value: "—", chevron: true, isSelected: true, actions: GalleryData.actions)
                        InstrumentRow(number: 6, glyph: .tool(.server), title: "ml-notebooks-and-a-longer-name", inline: "python jupyter-lab ·",
                                      inlineLinks: AnyView(PortLink(port: 8888) {}), value: "—", chevron: true, isSelected: true,
                                      actions: GalleryData.actions)
                        InstrumentRow(number: 7, glyph: .tool(.opencode), title: "customer-onboarding-identity-checks-v2",
                                      inline: "OpenCode", value: "41m", chevron: true)
                        InstrumentRow(number: 8, glyph: .tool(.copilot), title: "api-gateway", inline: "Copilot", value: "52m")
                        InstrumentRow(number: 9, glyph: .symbol("hammer"), title: "notes-ios",
                                      caption: RowCaption(text: ".build", mono: true), value: "1.15 GB", chevron: true)
                    }
                    .padding(.horizontal, T.gutter)
                }
                section("Touch: actions always shown, under the caption") {
                    VStack(alignment: .leading, spacing: 0) {
                        InstrumentRow(number: 2, glyph: .tool(.claude), title: "storefront-web",
                                      caption: GalleryData.caption("Add Stripe checkout and webhooks", subagents: 3, model: "Sonnet", context: 34),
                                      value: "4:09", chevron: true, actions: GalleryData.actions)
                    }
                    .padding(.horizontal, T.gutter)
                    .environment(\.touchFriendly, true)
                }
                section("Several prompts: the ring") {
                    VStack(alignment: .leading, spacing: T.Step.s16) {
                        GalleryPrompt(ringed: true)
                        GalleryPrompt(ringed: false)
                    }
                    .padding(.leading, T.gutter + T.Row.belowIndent).padding(.trailing, T.gutter)
                    .padding(.vertical, T.Step.s8)
                }
            }
            .frame(width: UI.panelWidth)

            VStack(alignment: .leading, spacing: T.Step.s16) {
                section("Runways") {
                    VStack(alignment: .leading, spacing: T.Runway.spacing) {
                        ForEach(GalleryData.runways.indices, id: \.self) { i in GalleryData.runways[i] }
                    }
                    .padding(.horizontal, T.gutter).padding(.vertical, T.Step.s8)
                }
                section("Hairlines, key hints, pills, traces") {
                    VStack(alignment: .leading, spacing: T.Step.s12) {
                        Hairline()
                        Hairline(strong: true)
                        KeyHintBar(hints: [KeyHint(key: "⏎", word: "allow once"), KeyHint(key: "⌫", word: "deny"),
                                           KeyHint(key: "↑↓", word: "select"), KeyHint(key: "⌘K", word: "filter")])
                        HStack(spacing: T.Step.s6) {
                            InstrumentPill(title: "Allow once", key: "⏎", style: .filled) {}
                            InstrumentPill(title: "Deny", key: "⌫") {}
                            InstrumentPill(title: "Move to Trash", key: "⌫", style: .danger) {}
                            Spacer(minLength: 0)
                            InstrumentPill(title: "Open session", key: "⌘O", style: .text) {}
                        }
                        HStack(spacing: T.Step.s12) {
                            Trace(values: GalleryData.cpu, range: 0...100).frame(width: 64, height: 16)
                            Trace(values: GalleryData.cpu.reversed(), color: T.text3).frame(width: 64, height: 16)
                            Trace(values: GalleryData.cpu, range: 0...100, endDot: true, baseline: true).frame(height: 16)
                        }
                        HStack(spacing: T.Step.s8) {
                            ForEach(InstrumentTool.allCases, id: \.self) { tool in
                                HStack(spacing: T.Step.s4) {
                                    ToolGlyph(tool: tool)
                                    Text(tool.name).font(T.Font.l1).foregroundStyle(T.text2)
                                }
                            }
                        }
                        HStack(spacing: T.Step.s4) {
                            InstrumentIconButton(symbol: "pause.fill", help: "Pause", glyph: T.IconButton.barGlyph, color: T.text3) {}
                            InstrumentIconButton(symbol: "play.fill", help: "Resume", glyph: T.IconButton.barGlyph, pressed: true, color: T.text3) {}
                            GalleryData.actions
                        }
                    }
                    .padding(.horizontal, T.gutter).padding(.vertical, T.Step.s8)
                }
            }
            .frame(width: UI.panelWidth)
        }
        .padding(T.Step.s24)
        .background(scheme == .dark ? Color(white: 0.09) : Color(white: 0.92))
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: T.Step.s6) {
            Text(title).font(T.Font.l2Bold).foregroundStyle(T.text2)
            VStack(alignment: .leading, spacing: 0) { content() }
                .frame(width: UI.panelWidth, alignment: .leading)
                .background(T.panel)
                .clipShape(RoundedRectangle(cornerRadius: T.Radius.panel, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: T.Radius.panel, style: .continuous).strokeBorder(T.hair))
        }
    }
}

private struct GalleryFooter: View {
    let filtering: Bool
    @State private var query = ""
    @State private var open = false
    @FocusState private var focused: Bool

    var body: some View {
        PanelFooter(hints: [KeyHint(key: "↑↓", word: "select"), KeyHint(key: "⏎", word: "open"),
                            KeyHint(key: "1–5", word: "tabs"), KeyHint(key: "⌘K", word: "filter")],
                    query: $query, filtering: $open, prompt: "Filter workspaces…", focused: $focused,
                    filterCount: filtering ? "2 of 10" : nil, cleanupTotal: 7_000_000_000)
            .onAppear { if filtering { query = "api"; open = true } }
    }
}

/// A permission prompt block, as the Overview worker will build it: owner line, command on the inset, buttons.
private struct GalleryPrompt: View {
    let ringed: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: T.Step.s6) {
            if ringed {
                HStack(spacing: T.Step.s6) {
                    ToolGlyph(tool: .claude)
                    Text("Claude · Opus").font(T.Font.l2).foregroundStyle(T.text2)
                    Spacer(minLength: 0)
                    Text("waiting 2m 10s").font(T.Font.l2).monospacedDigit().foregroundStyle(T.text3)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("npm test -- --runInBand src/invoices/export.test.ts").font(T.Font.l2Mono).foregroundStyle(T.text)
                Text("Run the invoice export tests").font(T.Font.l2).foregroundStyle(T.text2)
            }
            .padding(.horizontal, T.Step.s6).padding(.vertical, T.Step.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: T.Radius.command, style: .continuous).fill(T.inset))
            HStack(spacing: T.Step.s6) {
                InstrumentPill(title: "Allow once", key: ringed ? "⏎" : nil, style: .filled) {}
                InstrumentPill(title: "Deny", key: ringed ? "⌫" : nil) {}
                Spacer(minLength: 0)
                InstrumentPill(title: "Open session", key: ringed ? "⌘O" : nil, style: .text) {}
            }
        }
        .padding(.bottom, T.Step.s4)
        .promptFocusRing(ringed)
    }
}

private struct GalleryDetail: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(["Claude session · idle 2h 50m", "node vite :5173 · 144 MB"], id: \.self) { line in
                Text(line).font(T.Font.l2).foregroundStyle(T.text2).frame(height: T.Row.detailLine)
            }
        }
        .padding(.leading, T.Step.s10)
        .overlay(alignment: .leading) { Hairline(axis: .vertical) }
        .padding(.leading, T.Row.detailIndent - T.Row.belowIndent)
        .padding(.bottom, T.Step.s6)
    }
}

@MainActor
private enum GalleryData {
    static let cpu: [Double] = (0..<60).map { i in
        let x = Double(i)
        return 28 + 10 * sin(x / 5) + 6 * (sin(x * 127.1 * 3.1 + 311.7) * 0.5 + 0.5)
    }

    static var actions: AnyView {
        AnyView(HStack(spacing: T.IconButton.spacing) {
            InstrumentIconButton(symbol: "chevron.left.forwardslash.chevron.right", help: "Open in VS Code") {}
            InstrumentIconButton(symbol: "terminal", help: "Open in Ghostty") {}
            InstrumentIconButton(symbol: "folder", help: "Show in Finder") {}
            PortLink(port: 3000) {}
            InstrumentIconButton(symbol: "arrow.up.forward.app", help: "Open in the Dashbar window") {}
        })
    }

    /// A row's caption as Overview words it (`OverviewRules.caption`): "+3 subagents", "· Sonnet · 34% context".
    static func caption(_ title: String, subagents: Int = 0, model: String? = nil, context: Int? = nil,
                        host: String? = nil) -> RowCaption {
        let c = OverviewRules.caption(title: title, subagentsRunning: subagents, account: nil, model: model, context: context,
                                      agents: 1, host: host)
        return RowCaption(text: c.text, plus: c.plus, tail: c.tail)
    }

    /// A used line from the window's start to `now`, rising to `used` with a little wobble.
    static func path(now: Double, used: Double, steps: Int = 24) -> [RunwayPoint] {
        (0...steps).map { i in
            let f = Double(i) / Double(steps)
            let wobble = sin(f * 9) * 0.02 * used
            return RunwayPoint(elapsed: f * now, used: max(0, min(used, used * pow(f, 1.2) + wobble)))
        }
    }

    static let runways: [RunwayBlock] = [
        RunwayBlock(title: RunwayTitle(tool: .claude, name: "Claude", window: "5-hour", usedPercent: 55),
                    runway: Runway(points: path(now: 0.565, used: 0.55), now: 0.565, forecast: 0.88, color: T.claude),
                    verdict: RunwayVerdict(lead: "On course", rest: " · about 88% used at reset", reset: "resets 16:43 · in 2h 11m")),
        RunwayBlock(title: RunwayTitle(tool: .claude, name: "Claude", window: "5-hour", usedPercent: 71, tone: .warn),
                    runway: Runway(points: path(now: 0.5, used: 0.71), now: 0.5, forecast: 1.4, color: T.claude,
                                   state: .runsOutEarly(at: 0.81)),
                    verdict: RunwayVerdict(lead: "Runs out at 16:03", rest: " · 40m before reset", reset: "resets 16:43 · in 2h 11m", tone: .warn)),
        // The mark close to the reset: nothing drawn over the line, the now marker or the dash.
        RunwayBlock(title: RunwayTitle(tool: .claude, name: "Claude", window: "5-hour", usedPercent: 83, tone: .warn),
                    runway: Runway(points: path(now: 0.83, used: 0.83), now: 0.83, color: T.claude, state: .runsOutEarly(at: 0.96)),
                    verdict: RunwayVerdict(lead: "Runs out at 16:31", rest: " · 12m before reset", reset: "resets 16:43 · in 51m", tone: .warn)),
        // About when it resets: the mark at the right edge, no hatch, no separate time.
        RunwayBlock(title: RunwayTitle(tool: .claude, name: "Claude", window: "5-hour", usedPercent: 83, tone: .warn),
                    runway: Runway(points: path(now: 0.83, used: 0.83), now: 0.83, color: T.claude, state: .runsOutEarly(at: 1)),
                    verdict: RunwayVerdict(lead: "Runs out about when it resets", reset: "resets 13:59 · in 49m", tone: .warn)),
        // Too long beside the reset (12-hour clock, a long lead): the rest gives way, the reset stays whole.
        RunwayBlock(title: RunwayTitle(tool: .codex, name: "Codex", window: "5-hour", usedPercent: 33, tone: .warn),
                    runway: Runway(points: path(now: 0.26, used: 0.33), now: 0.26, color: T.codex, state: .runsOutEarly(at: 0.78)),
                    verdict: RunwayVerdict(lead: "Runs out at 11:54 AM", rest: " · 2h 10m before reset", reset: "resets 2:04 PM · in 3h 45m",
                                           tone: .warn)),
        RunwayBlock(title: RunwayTitle(tool: .claude, name: "Claude", window: "5-hour", usedPercent: 4),
                    runway: Runway(points: path(now: 0.16, used: 0.04), now: 0.16, color: T.claude, state: .tooEarly),
                    verdict: RunwayVerdict(lead: "Too early to forecast", rest: " · resets in 4h 12m")),
        RunwayBlock(title: RunwayTitle(tool: .claude, name: "Claude", window: "5-hour", usedPercent: 100, tone: .bad),
                    runway: Runway(points: path(now: 0.76, used: 1.0), now: 0.76, color: T.claude, state: .usedUp(since: 0.6)),
                    verdict: RunwayVerdict(lead: "Used up", rest: " · resets in 1h 12m", tone: .bad)),
        RunwayBlock(title: RunwayTitle(tool: .claude, name: "Claude", window: "5-hour", usedPercent: 55, tone: .stale),
                    runway: Runway(points: path(now: 0.565, used: 0.55), now: 0.565, forecast: 0.88, color: T.claude, stale: true),
                    verdict: RunwayVerdict(lead: "On course", rest: " · about 88% used at reset", reset: "resets 16:43 · in 2h 11m", tone: .stale)),
        RunwayBlock(title: RunwayTitle(tool: .codex, name: "Codex", window: "Weekly", usedPercent: 34),
                    runway: Runway(points: path(now: 0.56, used: 0.34), now: 0.56, forecast: 0.61, color: T.codex,
                                   dayTicks: (1...6).map { Double($0) / 7 - 0.03 }),
                    verdict: RunwayVerdict(lead: "On course", rest: " · about 61% used at reset", reset: "resets Mon 02:08")),
        RunwayBlock(title: RunwayTitle(window: "Weekly", usedPercent: 38),
                    runway: Runway(points: path(now: 0.62, used: 0.38), now: 0.62, forecast: 0.62, color: T.claude,
                                   dayTicks: (1...6).map { Double($0) / 7 - 0.05 }, today: (6.0 / 7 - 0.33)...(6.0 / 7 - 0.19)),
                    verdict: RunwayVerdict(lead: "On course", rest: " · about 62% used at reset", reset: "resets Sun 12:31")),
        RunwayBlock(title: RunwayTitle(tool: .google, name: "Antigravity", window: "Gemini Pro", usedPercent: 12),
                    runway: Runway(points: path(now: 0.4, used: 0.12), now: 0.4, forecast: 0.3, color: T.google),
                    verdict: RunwayVerdict(lead: "On course", rest: " · about 30% used at reset", reset: "resets 19:25 · in 4h 53m")),
    ]
}
