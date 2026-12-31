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
                        InstrumentHeaderCounts(counts: [.init(text: "1 needs you", tone: .needsYou), .init(text: "2 working", tone: .working)])
                        InstrumentHeaderCounts(counts: [.init(text: "2 need you", tone: .needsYou)])
                        InstrumentHeaderCounts(counts: [.init(text: "5 idle", tone: .neutral)])
                        InstrumentHeaderCounts(counts: [.init(text: "Paused", tone: .neutral)])
                    }
                    .padding(.horizontal, T.gutter).padding(.vertical, T.Step.s8)
                }
                section("Readout: needs you, with the countdown") {
                    ReadoutView(first: "billing-api", second: "to run a command.", firstKeep: " wants",
                            figure: ReadoutFigure(value: "0:24", dim: ".8", caption: "left to answer"), tone: .needsYou) {
                        CountdownBar(waited: 35, total: 60, endLabel: "then in the session")
                    }
                    Hairline()
                    ReadoutView(first: "customer-onboarding-identity-checks-v2", second: "to run a command.", firstKeep: " wants",
                            figure: ReadoutFigure(value: "0:41", dim: ".9", caption: "left to answer"), tone: .needsYou) {
                        CountdownBar(waited: 5, total: 60, endLabel: "then in the session")
                    }
                }
                section("Readout: working, quiet, a trace, paused") {
                    ReadoutView(first: "Two agents working.", second: "Nothing needs you.",
                            figure: ReadoutFigure(value: "4:09", caption: ", the longest", captionLead: "storefront-web"), tone: .working)
                    Hairline()
                    ReadoutView(first: "Every limit is on course.", second: "Claude did 92% of today's work.",
                            figure: ReadoutFigure(value: "167", unit: "M", caption: "tokens today"))
                    Hairline()
                    ReadoutView(first: "Your Mac has headroom.", second: "Memory pressure is normal.",
                            figure: ReadoutFigure(value: "34", unit: "%", caption: "CPU of 12 cores")) {
                        Trace(values: GalleryData.cpu, range: 0...100).frame(height: T.Readout.trace)
                    }
                    Hairline()
                    ReadoutView(first: "Paused.", second: "Readings are on hold.",
                            figure: ReadoutFigure(value: "14:32", caption: "last reading"))
                }
                section("Footer: clean-up link; filtering") {
                    GalleryFooter(filtering: false)
                    GalleryFooter(filtering: true)
                }
            }
            .frame(width: UI.panelWidth)

            VStack(alignment: .leading, spacing: T.Step.s16) {
                section("Headings and rows") {
                    VStack(alignment: .leading, spacing: 0) {
                        PanelHeading(title: "Needs you", color: T.amber)
                        PanelRow(glyph: .tool(.claude), title: "billing-api", caption: .init(text: "Fix flaky invoice export test"),
                                 value: "35s", below: AnyView(GalleryPrompt(ringed: false)), spoken: "billing-api") {}
                        PanelHeading(title: "Working", color: T.green)
                        PanelRow(glyph: .tool(.claude), title: "storefront-web", links: AnyView(PortLinks(ports: [3000])),
                                 caption: .init(text: "Add Stripe checkout and webhooks", tail: "· 3 subagents"),
                                 value: "4:09", spoken: "storefront-web") {}
                        PanelRow(glyph: .tool(.codex), title: "mobile-app", caption: .init(text: "Codex session"),
                                 detail: AnyView(RowDetail(text: "Terminal")), value: "3:03", isSelected: true, spoken: "mobile-app") {}
                        PanelHeading(title: "Idle") { QuietLink(title: "Usage ›", help: "") {} }
                        PanelRow(glyph: .tool(.claude), title: "docs-site", links: AnyView(PortLinks(ports: [5173])), value: "1h 35m", spoken: "docs-site") {}
                        PanelRow(glyph: .tool(.google), title: "notes-ios", detail: AnyView(RowDetail(text: "Gemini")), value: "2h 50m",
                                 isOpen: true, below: AnyView(GalleryDetail()), spoken: "notes-ios") {}
                        PanelRow(glyph: .tool(.server), title: "ml-notebooks", links: AnyView(PortLinks(ports: [8888, 8889, 8890, 8891])),
                                 quiet: "barely used", value: "144 MB", spoken: "ml-notebooks") {}
                        PanelRow(glyph: .tool(.opencode), title: "customer-onboarding-identity-checks-v2", value: "41m", spoken: "") {}
                        PanelRow(glyph: .tool(.copilot), title: "api-gateway", note: AnyView(RowDetail(text: "context 82%")), value: "52m", spoken: "") {}
                    }
                    .padding(.horizontal, T.gutter)
                }
                section("Touch: details always shown") {
                    PanelRow(glyph: .tool(.claude), title: "storefront-web", caption: .init(text: "Add Stripe checkout and webhooks", tail: "· 3 subagents"),
                             detail: AnyView(RowDetail(text: "Sonnet · context 34%")), value: "4:09", spoken: "storefront-web") {}
                        .padding(.horizontal, T.gutter)
                        .environment(\.touchFriendly, true)
                }
                section("Several prompts: the ring") {
                    VStack(alignment: .leading, spacing: T.Step.s16) {
                        GalleryPrompt(ringed: true)
                        GalleryPrompt(ringed: false)
                    }
                    .padding(.leading, T.gutter + T.Panel.indent).padding(.trailing, T.gutter)
                    .padding(.vertical, T.Step.s8)
                }
            }
            .frame(width: UI.panelWidth)

            VStack(alignment: .leading, spacing: T.Step.s16) {
                section("Plan limits: bars, and the forecast a click opens") {
                    VStack(alignment: .leading, spacing: T.Step.s16) {
                        ForEach(GalleryData.runways.indices, id: \.self) { i in
                            VStack(alignment: .leading, spacing: T.Step.s4) { GalleryData.runways[i].0; GalleryData.runways[i].1 }
                        }
                    }
                    .padding(.horizontal, T.gutter).padding(.vertical, T.Step.s8)
                }
                section("Hairlines, a key hint, pills, traces") {
                    VStack(alignment: .leading, spacing: T.Step.s12) {
                        Hairline()
                        Hairline(strong: true)
                        KeyHint(key: "esc", word: "clears")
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
                            Trace(values: GalleryData.cpu, range: 0...100, endDot: true).frame(height: 16)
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
        PanelFooter(query: $query, filtering: $open, prompt: "Filter workspaces…", focused: $focused,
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

    /// A used line from the window's start to `now`, rising to `used` with a little wobble.
    static func path(now: Double, used: Double, steps: Int = 24) -> [RunwayPoint] {
        (0...steps).map { i in
            let f = Double(i) / Double(steps)
            let wobble = sin(f * 9) * 0.02 * used
            return RunwayPoint(elapsed: f * now, used: max(0, min(used, used * pow(f, 1.2) + wobble)))
        }
    }

    static let runways: [(Runway, RunwayVerdict)] = [
        (Runway(points: path(now: 0.565, used: 0.55), now: 0.565, forecast: 0.88, color: T.claude),
                    RunwayVerdict(lead: "On course", rest: " · about 88% used at reset", reset: "resets 16:43 · in 2h 11m")),
        (Runway(points: path(now: 0.5, used: 0.71), now: 0.5, forecast: 1.4, color: T.claude,
                                   state: .runsOutEarly(at: 0.81)),
                    RunwayVerdict(lead: "Runs out at 16:03", rest: " · 40m before reset", reset: "resets 16:43 · in 2h 11m", tone: .warn)),
        // The mark close to the reset: nothing drawn over the line, the now marker or the dash.
        (Runway(points: path(now: 0.83, used: 0.83), now: 0.83, color: T.claude, state: .runsOutEarly(at: 0.96)),
                    RunwayVerdict(lead: "Runs out at 16:31", rest: " · 12m before reset", reset: "resets 16:43 · in 51m", tone: .warn)),
        // About when it resets: the mark at the right edge, no hatch, no separate time.
        (Runway(points: path(now: 0.83, used: 0.83), now: 0.83, color: T.claude, state: .runsOutEarly(at: 1)),
                    RunwayVerdict(lead: "Runs out about when it resets", reset: "resets 13:59 · in 49m", tone: .warn)),
        // Too long beside the reset (12-hour clock, a long lead): the rest gives way, the reset stays whole.
        (Runway(points: path(now: 0.26, used: 0.33), now: 0.26, color: T.codex, state: .runsOutEarly(at: 0.78)),
                    RunwayVerdict(lead: "Runs out at 11:54 AM", rest: " · 2h 10m before reset", reset: "resets 2:04 PM · in 3h 45m",
                                           tone: .warn)),
        (Runway(points: path(now: 0.16, used: 0.04), now: 0.16, color: T.claude, state: .tooEarly),
                    RunwayVerdict(lead: "Too early to forecast", rest: " · resets in 4h 12m")),
        (Runway(points: path(now: 0.76, used: 1.0), now: 0.76, color: T.claude, state: .usedUp(since: 0.6)),
                    RunwayVerdict(lead: "Used up", rest: " · resets in 1h 12m", tone: .bad)),
        (Runway(points: path(now: 0.565, used: 0.55), now: 0.565, forecast: 0.88, color: T.claude, stale: true),
                    RunwayVerdict(lead: "On course", rest: " · about 88% used at reset", reset: "resets 16:43 · in 2h 11m", tone: .stale)),
        (Runway(points: path(now: 0.56, used: 0.34), now: 0.56, forecast: 0.61, color: T.codex,
                                   dayTicks: (1...6).map { Double($0) / 7 - 0.03 }),
                    RunwayVerdict(lead: "On course", rest: " · about 61% used at reset", reset: "resets Mon 02:08")),
        (Runway(points: path(now: 0.62, used: 0.38), now: 0.62, forecast: 0.62, color: T.claude,
                                   dayTicks: (1...6).map { Double($0) / 7 - 0.05 }, today: (6.0 / 7 - 0.33)...(6.0 / 7 - 0.19)),
                    RunwayVerdict(lead: "On course", rest: " · about 62% used at reset", reset: "resets Sun 12:31")),
        (Runway(points: path(now: 0.4, used: 0.12), now: 0.4, forecast: 0.3, color: T.google),
                    RunwayVerdict(lead: "On course", rest: " · about 30% used at reset", reset: "resets 19:25 · in 4h 53m")),
    ]
}
