import SwiftUI

private typealias T = UI.Instrument

/// The window's History page: how much was used over the last 7 or 30 days and where it went, and how each plan limit
/// has been running. Everything comes from what Dashbar already keeps: the usage scan's day ledger (30 days) and the
/// plan history it records (90 days of window summaries).
///
/// From the top: the readout (`ReadoutRules.history`), the per-day chart stacked by tool with its cost trace (a day can
/// be picked by a click or ← → on the chart, Esc for the whole range), Plan limits (one block per tool or account: a
/// runway per limit against the even pace, the verdict the panel's Usage tab shows, today's share, and the peak of
/// each past window), then Projects, Models and the days as hairline tables.
struct HistoryPage: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    /// 7 or 30 days: only the ranges the kept data fills (`HistoryRange`). A render picks one with
    /// `DASHBAR_HISTORY_RANGE`.
    @State private var range = HistoryRange.clamp(Int(ProcessInfo.processInfo.environment["DASHBAR_HISTORY_RANGE"] ?? "") ?? 30)
    /// The picked day, an index into the days (newest first), or nil for the whole range.
    @State private var selected: Int? = nil

    /// One tool's day ledger, in the order the page lists tools (Claude Code first, so its bars sit at the bottom).
    struct Ledger {
        let name: String
        let tool: InstrumentTool
        let color: Color
        let history: UsageHistory
        /// False for a plan-billed tool (GitHub Copilot): tokens, never a cost.
        let priced: Bool
    }

    private var ledgers: [Ledger] {
        var out = [Ledger(name: "Claude Code", tool: .claude, color: T.claude, history: store.claude.history, priced: true)]
        if store.codex.found { out.append(Ledger(name: "Codex", tool: .codex, color: T.codex, history: store.codex.history, priced: true)) }
        if store.google.found {
            out.append(Ledger(name: GoogleUsage.title(store.googleSources), tool: .google, color: T.google, history: store.google.history, priced: true))
        }
        if store.opencode.found { out.append(Ledger(name: "OpenCode", tool: .opencode, color: T.other, history: store.opencode.history, priced: true)) }
        if store.copilot.summary.found {
            // Beside OpenCode's grey, a lighter one, so the two stack apart.
            out.append(Ledger(name: CopilotCLI.displayName, tool: .copilot, color: store.opencode.found ? T.text3 : T.other,
                              history: store.copilot.summary.history, priced: false))
        }
        return out
    }

    var body: some View {
        let ledgers = ledgers
        let days = ReadoutRules.HistoryInput.days(ledgers.map { ($0.name, $0.history, $0.priced) })
        let shown = Array(days.prefix(range))
        let empty = shown.allSatisfy { $0.total == 0 }
        VStack(alignment: .leading, spacing: 0) {
            if let warning = store.formatWarning {
                NoticeBanner(text: warning, dismiss: nil).padding(.bottom, T.Step.s12)
            }
            RulesReadout(readout: readout(days), notes: .separate, hairline: false).padding(.horizontal, -T.gutter)
            perDayHeading
            if store.usageLoading {
                HStack(spacing: T.Step.s8) {
                    ProgressView().controlSize(.small)
                    Text("Scanning transcripts…").font(T.Font.l2).foregroundStyle(T.text2)
                }
                .frame(height: UI.Instrument.Page.dayChart)
            } else if empty {
                Text("No Claude Code or Codex usage in the last \(range) days.")
                    .font(T.Font.l2).foregroundStyle(T.text2)
                    .frame(maxWidth: .infinity, minHeight: T.Row.oneLine, alignment: .leading)
            } else {
                HistoryDayChart(days: shown, colors: ledgers.map(\.color), selected: $selected)
                legend(ledgers)
            }
            planLimits
                .padding(.top, T.Step.s12)
            if !store.usageLoading && !empty {
                ranks(ledgers)
                    .padding(.top, T.Step.s12)
                HistoryDaysTable(days: shown, ledgers: ledgers, selected: $selected)
                    .padding(.top, T.Step.s12)
                footnote(ledgers)
                    .padding(.top, T.Step.s12)
            }
        }
        .onChange(of: range) { _, _ in selected = nil }
    }

    // MARK: Readout

    private func readout(_ days: [ReadoutRules.HistoryInput.Day]) -> Readout {
        if store.usageLoading {
            return Readout(sentence: .init(line1: "Reading the last \(UsageHistory.days) days of logs…", line2: ""),
                           figure: .init(value: "—", caption: "tokens, last \(range) days", tone: .neutral), cells: [])
        }
        return ReadoutRules.history(.init(rangeDays: range, days: days, selected: selected))
    }

    /// "Per day" over the chart, with the range control at its right (until the window's toolbar carries it).
    private var perDayHeading: some View {
        HStack(spacing: T.Step.s12) {
            Text("Per day").font(T.Font.l2Bold).foregroundStyle(T.text2).accessibilityAddTraits(.isHeader)
            Spacer(minLength: T.Step.s8)
            Text("tokens, stacked by tool").font(T.Font.l1).foregroundStyle(T.text3).accessibilityHidden(true)
            HistoryRangeControl(days: $range)
        }
        .lineLimit(1)
        .frame(height: T.Group.height + T.Step.s6)
        .headingRule()
    }

    private func legend(_ ledgers: [Ledger]) -> some View {
        HStack(spacing: T.Step.s12) {
            ForEach(ledgers, id: \.name) { l in
                HStack(spacing: T.Step.s6) {
                    Capsule().fill(l.color).frame(width: T.Step.s10, height: UI.Instrument.Page.shareLineHeight)
                    Text(l.name).font(T.Font.l2).foregroundStyle(T.text2)
                }
            }
            Spacer(minLength: T.Step.s8)
            Text("Click a day, or ← → on the chart · Esc for the whole range").font(T.Font.l2).foregroundStyle(T.text3)
        }
        .lineLimit(1)
        .frame(height: T.Row.oneLine)
        .accessibilityHidden(true)
    }

    // MARK: Plan limits

    @ViewBuilder private var planLimits: some View {
        let specs = HistoryPlanBlock.blocks(store: store, settings: settings)
        VStack(alignment: .leading, spacing: 0) {
            GroupHeading(title: "Plan limits", column: "Kept for \(Int(PlanHistory.windowDays)) days", rule: true)
            if specs.setup {
                HStack(alignment: .firstTextBaseline, spacing: T.Step.s12) {
                    Text("Claude doesn't save plan limits on your Mac. Once Dashbar reads them from Claude Code's status line, it keeps their history here.")
                        .font(T.Font.l2).foregroundStyle(T.text2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: T.Step.s8)
                    SettingsButton(tab: .claudeLimits) { Text("Settings…") }
                        .buttonStyle(.link).font(T.Font.l2Medium)
                }
                .padding(.vertical, T.Step.s4)
            }
            // Two to a row: Claude beside Codex, an account beside the next.
            let pairs = stride(from: 0, to: specs.blocks.count, by: 2).map { Array(specs.blocks[$0..<min($0 + 2, specs.blocks.count)]) }
            ForEach(Array(pairs.enumerated()), id: \.offset) { i, pair in
                HStack(alignment: .top, spacing: UI.Instrument.Page.columnGap) {
                    // A block on its own (one tool, or the last of an odd number) takes the whole width, its 5-hour
                    // and weekly limits side by side, rather than leave the right column empty.
                    ForEach(pair) {
                        HistoryPlanBlockView(spec: $0, rangeDays: range, wide: pair.count == 1)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
                .padding(.top, i == 0 ? T.Step.s4 : UI.Instrument.Page.runwayGap + T.Step.s8)
            }
        }
    }

    // MARK: Projects and models

    private func ranks(_ ledgers: [Ledger]) -> some View {
        HStack(alignment: .top, spacing: UI.Instrument.Page.columnGap) {
            HistoryRankTable(title: "Projects", rows: projectRows(ledgers))
                .frame(maxWidth: .infinity, alignment: .topLeading)
            HistoryRankTable(title: "Models", rows: modelRows(ledgers))
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    /// Top projects over the range, every tool's tokens together; the glyph is the tool that did most of them.
    private func projectRows(_ ledgers: [Ledger]) -> [HistoryRankTable.Row] {
        var tokens: [String: Int] = [:]
        var cost: [String: Double] = [:]
        var lead: [String: (InstrumentTool, Int)] = [:]
        for l in ledgers {
            for p in l.history.ranks(days: range).projects {
                tokens[p.name, default: 0] += p.value
                if l.priced, let c = p.cost { cost[p.name, default: 0] += c }
                if p.value > lead[p.name]?.1 ?? -1 { lead[p.name] = (l.tool, p.value) }
            }
        }
        return tokens.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(6).map { name, value in
            HistoryRankTable.Row(name: name, tool: lead[name]?.0 ?? .claude, tokens: value,
                                 cost: cost[name].map(UsageRules.estimate) ?? "—")
        }
    }

    private func modelRows(_ ledgers: [Ledger]) -> [HistoryRankTable.Row] {
        ledgers.flatMap { l in
            l.history.ranks(days: range).models.map { m in
                HistoryRankTable.Row(name: m.name, tool: l.tool, tokens: m.value,
                                     cost: m.cost.map(UsageRules.estimate) ?? (l.priced ? "no price" : "by plan"))
            }
        }
        .sorted { $0.tokens > $1.tokens }.prefix(6).map { $0 }
    }

    private func footnote(_ ledgers: [Ledger]) -> some View {
        let has = { (t: InstrumentTool) in ledgers.contains { $0.tool == t } }
        // Copilot's models aren't unpriced, they're plan-billed: the footnote says so on its own.
        let unpriced = Array(Set(ledgers.filter(\.priced).flatMap { $0.history.ranks(days: range).unpriced })).sorted()
        return Text("Costs are estimates of what these tokens would cost on the pay-as-you-go API, at list prices from \(Pricing.asOf). "
                    + "On a Claude, ChatGPT or Google AI plan you pay the plan's price, not this."
                    + (has(.google) ? " Antigravity CLI costs are its own estimates." : "")
                    + (has(.opencode) ? " OpenCode's own costs are used where it recorded them." : "")
                    + (has(.copilot) ? " GitHub Copilot is billed by your plan's premium requests, not by token, so its tokens carry no cost here." : "")
                    + (unpriced.isEmpty ? "" : " No price is known for \(unpriced.joined(separator: ", ")), so its tokens are left out of the cost.")
                    + " Dashbar reads the last \(UsageHistory.days) days of logs and keeps totals by day, project and model, not by session.")
            .font(T.Font.l2).foregroundStyle(T.text3)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 7 days | 30 days: 22 tall, a strong hairline round it, the chosen one filled. Only the ranges the data fills.
struct HistoryRangeControl: View {
    @Binding var days: Int
    var offered = HistoryRange.offered()

    var body: some View {
        HStack(spacing: 0) {
            ForEach(offered, id: \.self) { d in
                Button { days = d } label: {
                    Text("\(d) days").font(T.Font.l2).foregroundStyle(d == days ? T.text : T.text2)
                        .padding(.horizontal, UI.Instrument.Page.rangeSegment)
                        .frame(maxHeight: .infinity)
                        .background(RoundedRectangle(cornerRadius: UI.Instrument.Page.rangeRadius - T.Step.s2, style: .continuous)
                            .fill(d == days ? T.fillPress : Color.clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Last \(d) days")
                .accessibilityAddTraits(d == days ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(T.Step.s2)
        .frame(height: UI.Instrument.Page.rangeHeight)
        .overlay(RoundedRectangle(cornerRadius: UI.Instrument.Page.rangeRadius, style: .continuous).stroke(T.hairStrong, lineWidth: T.hairline))
        .fixedSize()
    }
}

// MARK: - Per day

/// Tokens per day, stacked by tool (the first at the bottom), under a dotted line at a round daily figure; the
/// estimated cost as a trace below; dates under that. A click picks a day, ← and → move it while the chart has the
/// keyboard, Esc goes back to the whole range. Other days dim while one is picked.
private struct HistoryDayChart: View {
    /// Newest first.
    let days: [ReadoutRules.HistoryInput.Day]
    let colors: [Color]
    @Binding var selected: Int?
    @FocusState private var focused: Bool

    var body: some View {
        let top = days.map(\.total).max() ?? 0
        let scale = HistoryRange.niceScale(top)
        let costs = days.reversed().map(\.cost)
        let topCost = costs.max() ?? 0
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                GeometryReader { g in
                    Canvas { ctx, size in draw(&ctx, size, scale: scale) }
                        .contentShape(Rectangle())
                        .onTapGesture { p in
                            let i = index(at: p.x, width: g.size.width)
                            selected = selected == i ? nil : i
                            focused = true
                        }
                }
                Text("\(Fmt.tokens(scale)) a day").font(T.Font.l1).foregroundStyle(T.text3)
                    .padding(.top, T.Step.s2)
                    .allowsHitTesting(false)
            }
            .frame(height: UI.Instrument.Page.dayChart)
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .onKeyPress(.leftArrow) { selected = min((selected ?? -1) + 1, days.count - 1); return .handled }
            .onKeyPress(.rightArrow) { selected = selected.map { max($0 - 1, 0) } ?? 0; return .handled }
            .onKeyPress(.escape) {
                guard selected != nil else { return .ignored }
                selected = nil
                return .handled
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Tokens per day, last \(days.count) days")
            .accessibilityValue(selected.flatMap { $0 < days.count ? spoken(days[$0], index: $0) : nil } ?? "No day picked")
            .accessibilityAdjustableAction { dir in
                switch dir {
                case .increment: selected = selected.map { max($0 - 1, 0) } ?? 0
                case .decrement: selected = min((selected ?? -1) + 1, days.count - 1)
                @unknown default: break
                }
            }
            if topCost > 0 {
                HStack {
                    Text("Estimated cost at API prices")
                    Spacer(minLength: T.Step.s8)
                    Text("top " + UsageRules.estimate(topCost) + " a day")
                }
                .font(T.Font.l1).foregroundStyle(T.text3).lineLimit(1)
                .frame(height: T.Size.l1Line + T.Step.s4, alignment: .bottom)
                .accessibilityHidden(true)
                GeometryReader { g in   // half a day's pitch in from each side: the points sit over the bars
                    Trace(values: costs, range: 0...topCost, color: T.text2, lineWidth: T.hairline)
                        .padding(.horizontal, g.size.width / CGFloat(max(days.count, 1)) / 2)
                }
                    .frame(height: UI.Instrument.Page.costTrace)
                    .accessibilityHidden(true)
            }
            dateAxis
        }
    }

    private func x(_ i: Int, width: CGFloat) -> CGFloat {
        let pitch = width / CGFloat(max(days.count, 1))
        return pitch * (CGFloat(days.count - 1 - i) + 0.5)
    }

    private func index(at x: CGFloat, width: CGFloat) -> Int {
        let pitch = width / CGFloat(max(days.count, 1))
        let fromLeft = min(max(Int(x / pitch), 0), days.count - 1)
        return days.count - 1 - fromLeft
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, scale: Int) {
        let top = T.Size.l1Line + T.Step.s4
        let h = size.height - top
        let pitch = size.width / CGFloat(max(days.count, 1))
        let bar = days.count <= 7 ? pitch * 0.56 : max(T.Step.s2, min(pitch * 0.5, T.Step.s6))
        // The round daily figure, dotted; the baseline, a hairline.
        var dots = Path()
        dots.move(to: CGPoint(x: 0, y: top))
        dots.addLine(to: CGPoint(x: size.width, y: top))
        ctx.stroke(dots, with: .color(T.hairStrong), style: StrokeStyle(lineWidth: T.hairline, dash: T.Runway.capDash))
        ctx.fill(Path(CGRect(x: 0, y: size.height - T.hairline, width: size.width, height: T.hairline)), with: .color(T.hairStrong))
        for (i, d) in days.enumerated() {
            let cx = x(i, width: size.width)
            if selected == i {
                ctx.fill(Path(roundedRect: CGRect(x: cx - pitch / 2, y: 0, width: pitch, height: size.height),
                              cornerRadius: T.Radius.command), with: .color(T.fillPress))
            }
            var y = size.height - T.hairline
            for (j, t) in d.tools.enumerated() where t.tokens > 0 {
                let segment = max(T.hairline, h * CGFloat(t.tokens) / CGFloat(max(scale, 1)))
                if y < size.height - T.hairline { y -= T.hairline }   // a hairline's gap between tools
                let rect = CGRect(x: cx - bar / 2, y: y - segment, width: bar, height: segment)
                let color = j < colors.count ? colors[j] : T.other
                ctx.fill(Path(rect), with: .color(color.opacity(selected == nil || selected == i ? 1 : T.Opacity.stale)))
                y -= segment
            }
        }
    }

    /// Dates under the days: every day at 7 ("Fri 27", "Today"), a date a week apart at 30.
    private var dateAxis: some View {
        let fmt = ReadoutFormat.current
        return GeometryReader { g in
            ZStack(alignment: .topLeading) {
                ForEach(Array(days.indices), id: \.self) { i in
                    if let label = label(i, fmt: fmt) {
                        Text(label).font(T.Font.l1).foregroundStyle(selected == i ? T.text : T.text3).fixedSize()
                            .position(x: x(i, width: g.size.width), y: UI.Instrument.Page.axis / 2)
                    }
                }
            }
        }
        .frame(height: UI.Instrument.Page.axis + T.Step.s4)
        .accessibilityHidden(true)
    }

    private func label(_ i: Int, fmt: ReadoutFormat) -> String? {
        let d = days[i].date
        if days.count <= 7 {
            return i == 0 ? "Today" : d.formatted(.dateTime.weekday(.abbreviated).day())
        }
        return i > 0 && i % 7 == 2 ? fmt.dayMonth(d) : nil
    }

    private func spoken(_ d: ReadoutRules.HistoryInput.Day, index: Int) -> String {
        let when = index == 0 ? "Today" : ReadoutFormat.current.weekdayDayMonth(d.date)
        let parts = d.tools.filter { $0.tokens > 0 }.map { "\($0.name) \(Fmt.tokens($0.tokens))" }
        return InstrumentSpeech.expand(([when, "\(Fmt.tokens(d.total)) tokens"] + parts + [UsageRules.estimate(d.cost)]).joined(separator: ", "))
    }
}

/// The days of the range, newest first: each tool's tokens, the total, the estimated cost and a share line against
/// the busiest day. A click picks the day, as on the chart.
private struct HistoryDaysTable: View {
    let days: [ReadoutRules.HistoryInput.Day]
    let ledgers: [HistoryPage.Ledger]
    @Binding var selected: Int?

    var body: some View {
        let top = days.map(\.total).max() ?? 0
        VStack(alignment: .leading, spacing: 0) {
            GroupHeading(title: "Days", count: days.filter { $0.total > 0 }.count, column: "newest first")
            WindowColumnHeader {
                Text("Day").frame(width: UI.Instrument.Page.dayColumn, alignment: .leading)
                ForEach(ledgers, id: \.name) { l in
                    Text(l.name).frame(width: UI.Instrument.Page.figureColumn + T.Step.s24, alignment: .trailing)
                }
                Spacer(minLength: T.Step.s8)
                Text("Total").frame(width: UI.Instrument.Page.figureColumn, alignment: .trailing)
                Text("Est. cost").frame(width: UI.Instrument.Page.figureColumn, alignment: .trailing)
                Color.clear.frame(width: UI.Instrument.Page.shareLine + T.Step.s12, height: 1)
            }
            ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                if i > 0 { Hairline() }
                row(i, d, top: top)
            }
        }
    }

    private func row(_ i: Int, _ d: ReadoutRules.HistoryInput.Day, top: Int) -> some View {
        Button { selected = selected == i ? nil : i } label: {
            HStack(spacing: 0) {
                Text(i == 0 ? "Today" : ReadoutFormat.current.weekdayDayMonth(d.date)).font(T.Font.l3)
                    .foregroundStyle(d.total > 0 ? T.text : T.text3)
                    .frame(width: UI.Instrument.Page.dayColumn, alignment: .leading)
                ForEach(Array(d.tools.enumerated()), id: \.offset) { _, t in
                    Text(t.tokens > 0 ? Fmt.tokens(t.tokens) : "—").font(T.Font.f1).foregroundStyle(t.tokens > 0 ? T.text2 : T.text3)
                        .frame(width: UI.Instrument.Page.figureColumn + T.Step.s24, alignment: .trailing)
                }
                Spacer(minLength: T.Step.s8)
                Text(d.total > 0 ? Fmt.tokens(d.total) : "—").font(T.Font.f1).foregroundStyle(d.total > 0 ? T.text : T.text3)
                    .frame(width: UI.Instrument.Page.figureColumn, alignment: .trailing)
                Text(d.cost > 0 ? UsageRules.estimate(d.cost) : "—").font(T.Font.f1).foregroundStyle(d.cost > 0 ? T.text2 : T.text3)
                    .frame(width: UI.Instrument.Page.figureColumn, alignment: .trailing)
                HistoryShareLine(fraction: top > 0 ? Double(d.total) / Double(top) : 0)
                    .padding(.leading, T.Step.s12)
            }
            .lineLimit(1)
            .frame(height: T.Row.oneLine)
            .background(RoundedRectangle(cornerRadius: T.Radius.rowHover, style: .continuous)
                .fill(selected == i ? T.fillPress : Color.clear).padding(.horizontal, -T.Row.hoverInset))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(InstrumentSpeech.expand("\(i == 0 ? "Today" : ReadoutFormat.current.weekdayDayMonth(d.date)), \(Fmt.tokens(d.total)) tokens, \(UsageRules.estimate(d.cost))"))
        .accessibilityAddTraits(selected == i ? [.isButton, .isSelected] : .isButton)
    }
}

/// A 64-wide, 2-tall share line: a hairline track, the share filled in secondary.
private struct HistoryShareLine: View {
    let fraction: Double
    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(T.hairStrong).frame(height: T.hairline)
            Capsule().fill(T.text2).frame(width: UI.Instrument.Page.shareLine * min(max(fraction, 0), 1), height: UI.Instrument.Page.shareLineHeight)
        }
        .frame(width: UI.Instrument.Page.shareLine, alignment: .leading)
        .accessibilityHidden(true)
    }
}

/// Projects or Models over the range: the tool's glyph, the name, a share line, tokens and estimated cost.
private struct HistoryRankTable: View {
    struct Row: Identifiable {
        var id: String { name }
        let name: String
        let tool: InstrumentTool
        let tokens: Int
        let cost: String
    }
    let title: String
    let rows: [Row]

    var body: some View {
        let top = rows.first?.tokens ?? 0
        VStack(alignment: .leading, spacing: 0) {
            GroupHeading(title: title, column: "tokens · est. cost", rule: true)
            if rows.isEmpty {
                Text("None in this range.").font(T.Font.l2).foregroundStyle(T.text3).frame(height: T.Row.oneLine)
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                if i > 0 { Hairline() }
                HStack(spacing: 0) {
                    ToolGlyph(tool: r.tool).frame(width: T.Row.glyph, alignment: .leading)
                    Text(r.name).font(T.Font.l3).foregroundStyle(T.text).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HistoryShareLine(fraction: top > 0 ? Double(r.tokens) / Double(top) : 0)
                    Text(Fmt.tokens(r.tokens)).font(T.Font.f1).foregroundStyle(T.text)
                        .frame(width: UI.Instrument.Page.figureColumn, alignment: .trailing)
                    Text(r.cost).font(r.cost.first == "\u{2248}" ? T.Font.f1 : T.Font.l2).foregroundStyle(T.text2)
                        .frame(width: UI.Instrument.Page.figureColumn, alignment: .trailing)
                }
                .lineLimit(1)
                .frame(height: T.Row.oneLine)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(InstrumentSpeech.expand("\(r.name), \(Fmt.tokens(r.tokens)) tokens, \(r.cost)"))
            }
        }
    }
}

// MARK: - Plan limits

/// One block of plan limits: a tool, or one account or model group of it. `id` is the panel's key for the same limits
/// (`UsagePanelModel`), so a runway's verdict here is the one the Usage tab shows (`UsageVerdictMemory`).
struct HistoryPlanBlock: Identifiable {
    let id: String
    let provider: PlanHistory.Provider
    let tool: InstrumentTool
    /// The plan history's account key (nil: the default account).
    var account: String? = nil
    /// The account's or model group's name, where there is more than one.
    var label: String? = nil
    var plan: String? = nil
    var limits: [RateLimit] = []
    /// The names the Usage tab gives the limits ("Gemini · Weekly"), where they differ from the limit's own.
    var labels: [String]? = nil
    var staleSince: Date? = nil

    /// The blocks in order (Claude, its accounts, Codex and its accounts, Antigravity's groups), and whether Claude's
    /// plan limits still need setting up.
    @MainActor static func blocks(store: Store, settings: AppSettings) -> (setup: Bool, blocks: [HistoryPlanBlock]) {
        var out: [HistoryPlanBlock] = []
        var setup = false
        let windows = store.planHistory.windows()
        if settings.showsClaudeLimits || windows.contains(where: { $0.series.provider == .claude }) {
            let plan = store.claudePlan
            out.append(HistoryPlanBlock(id: "claude", provider: .claude, tool: .claude, label: store.defaultAccountLabel(.claude),
                                        plan: plan?.plan, limits: settings.showsClaudeLimits && plan?.problem == nil ? plan?.limits ?? [] : [],
                                        staleSince: plan?.stale != nil ? plan?.fetchedAt : nil))
        } else {
            setup = true
        }
        for a in store.claudeAccountLimits {
            out.append(HistoryPlanBlock(id: "claude:" + a.path, provider: .claude, tool: .claude, account: AgentAccounts.hash(a.path),
                                        label: a.label, plan: a.plan, limits: a.problem == nil ? a.limits : []))
        }
        if store.codex.found || !store.codexLimits.isEmpty {
            if store.codexAccountLimits.isEmpty {
                out.append(HistoryPlanBlock(id: "codex", provider: .codex, tool: .codex, label: store.defaultAccountLabel(.codex),
                                            limits: store.codexLimits))
            } else {
                let keys = store.historyAccounts(.codex)   // as the Usage tab finds them: nil is the default
                for a in store.codexAccountLimits {
                    let key = keys.first { $0.label == a.label }?.key
                    if key != nil && !settings.visibility.shows(.codex) { continue }
                    out.append(HistoryPlanBlock(id: "codex:" + a.path, provider: .codex, tool: .codex, account: key,
                                                label: a.label, limits: a.limits))
                }
            }
        }
        if settings.visibility.shows(.google) {
            let ag = store.antigravityLimits
            for h in store.historyAccounts(.antigravity) {
                if let ag, let g = ag.groups.first(where: { AntigravityLimits.historyKey($0.key) == h.key }) {
                    out.append(HistoryPlanBlock(id: "google:" + g.key, provider: .antigravity, tool: .google, account: h.key, label: g.name,
                                                limits: ag.problem == nil ? g.limits : [], labels: g.limits.map { ag.shownLabel($0, in: g) }))
                } else {
                    out.append(HistoryPlanBlock(id: "google-earlier:" + h.key, provider: .antigravity, tool: .google, account: h.key, label: h.label))
                }
            }
        }
        return (setup, out)
    }
}

/// A block's heading (glyph, tool, account, plan), then its 5-hour runway above its weekly one, `Page.runwayGap` apart:
/// at least twice any gap inside one runway (`T.Runway.gap`, and the peaks' 4 above), so each limit reads as one group.
private struct HistoryPlanBlockView: View {
    @EnvironmentObject var store: Store
    let spec: HistoryPlanBlock
    let rangeDays: Int
    /// Alone on its row: the limits side by side.
    var wide = false

    var body: some View {
        // Follows the clock, as the panel's runways do: now, the forecast and the even pace move between readings.
        TimelineView(.periodic(from: .now, by: 30)) { ctx in content(now: ctx.date) }
    }

    private func content(now: Date) -> some View {
        let kinds = PlanHistory.Kind.allCases.filter { kind in
            limit(kind) != nil || !store.planHistory.samples(of: series(kind)).isEmpty
                || store.planHistory.windows().contains { $0.series == series(kind) }
        }
        return VStack(alignment: .leading, spacing: T.Step.s6) {
            HStack(spacing: T.Step.s6) {
                ToolGlyph(tool: spec.tool)
                Text(spec.provider.title).font(T.Font.l3Bold).foregroundStyle(T.text)
                if let label = spec.label { Text(label).font(T.Font.l3).foregroundStyle(T.text2) }
                if let plan = spec.plan { Text(plan).font(T.Font.l3).foregroundStyle(T.text2) }
            }
            .lineLimit(1)
            .frame(height: UI.Instrument.Page.toolHeading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if kinds.isEmpty {
                Text(spec.provider.noReadingYet).font(T.Font.l2).foregroundStyle(T.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if wide {
                HStack(alignment: .top, spacing: UI.Instrument.Page.columnGap) {
                    ForEach(kinds, id: \.self) { window($0, now: now).frame(maxWidth: .infinity, alignment: .topLeading) }
                    if kinds.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                }
            } else {
                VStack(alignment: .leading, spacing: UI.Instrument.Page.runwayGap) {
                    ForEach(kinds, id: \.self) { window($0, now: now) }
                }
            }
        }
    }

    private func window(_ kind: PlanHistory.Kind, now: Date) -> some View {
        HistoryWindowView(series: series(kind), limit: limit(kind)?.limit,
                          label: limit(kind)?.limit.label ?? RateLimit.name(window: kind.length),
                          verdictKey: spec.id + "|" + (limit(kind)?.label ?? ""), staleSince: spec.staleSince, tool: spec.tool,
                          rangeDays: rangeDays, now: now)
    }

    private func series(_ kind: PlanHistory.Kind) -> PlanHistory.Series { PlanHistory.Series(spec.provider, kind, account: spec.account) }

    private func limit(_ kind: PlanHistory.Kind) -> (limit: RateLimit, label: String)? {
        guard let i = spec.limits.firstIndex(where: { PlanHistory.kind(of: $0) == kind }) else { return nil }
        let l = spec.limits[i]
        return (l, spec.labels.map { i < $0.count ? $0[i] : l.label } ?? l.label)
    }
}

/// One limit: its name, how much is used and when it resets; the runway against the even pace; the verdict (the
/// Usage tab's) with where the even pace is now; the pace or today's share; then how full each past window got.
private struct HistoryWindowView: View {
    @EnvironmentObject var store: Store
    let series: PlanHistory.Series
    let limit: RateLimit?
    /// The window's own name ("5-hour"); the block's heading already names the account or model group.
    let label: String
    /// The Usage tab's key for this limit (its block's key and the limit's name there), so both ask
    /// `UsageVerdictMemory` the same question.
    let verdictKey: String
    let staleSince: Date?
    let tool: InstrumentTool
    let rangeDays: Int
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: T.Runway.gap) {
            if let limit {
                current(limit)
            } else {
                Text(label).font(T.Font.l3).foregroundStyle(T.text).frame(height: T.Runway.titleHeight)
                Text(series.provider.noReadingYet).font(T.Font.l2).foregroundStyle(T.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            peaks
        }
    }

    // MARK: Current window

    @ViewBuilder private func current(_ limit: RateLimit) -> some View {
        let model = UsageVerdictMemory.shared.model(verdictKey, limit: limit,
                                                    readings: store.planHistory.current(series, now: now), now: now, staleSince: staleSince)
        let used = Int(min(max(limit.usedPercent, 0), 100).rounded())
        let tone: RunwayTone = model.map { $0.staleSince != nil ? .stale : $0.isUsedUp ? .bad : $0.isRunningOut ? .warn : .normal }
            ?? (used >= 100 ? .bad : .normal)
        let resetWords = model.map(\.resetText).flatMap { $0.isEmpty ? nil : $0 } ?? limit.resetsAt.map { Fmt.resets($0, now: now) } ?? ""
        let pace = limit.pace(now: now)
        HStack(spacing: T.Step.s8) {
            Text(label).font(T.Font.l3).foregroundStyle(T.text)
            Spacer(minLength: T.Step.s8)
            (Text("\(used)%").font(T.Font.f1Bold).foregroundStyle(tone == .bad ? T.red : tone == .warn ? T.amber : T.text)
             + Text(" used").font(T.Font.l2).foregroundStyle(T.text2)
             + Text(resetWords.isEmpty ? "" : " · " + resetWords).font(T.Font.l2).foregroundStyle(T.text3))
                .fixedSize()
        }
        .lineLimit(1)
        .frame(height: T.Runway.titleHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(InstrumentSpeech.expand("\(label), \(used)% used" + (resetWords.isEmpty ? "" : ", " + resetWords)))
        if let m = model {
            runway(m)
            HistoryWindowAxis(limit: limit, kind: series.kind)
            RunwayVerdict(lead: m.verdictLead, rest: m.verdictRest,
                          reset: limit.expectedPercent(now: now).map { "Even pace: \(Int($0.rounded()))% by now" } ?? "", tone: tone)
                .accessibilityElement(children: .combine)
        } else {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(T.hairStrong).frame(height: T.Runway.line)
                    Capsule().fill(used >= 100 ? T.red : tool.color)
                        .frame(width: g.size.width * LimitBar.shownFraction(Double(used)), height: T.Runway.line)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: UI.Instrument.Page.historyRunway)
            .accessibilityHidden(true)
            if let credits = limit.credits?.text {
                Text(credits).font(T.Font.l2).foregroundStyle(T.text3).frame(height: T.Runway.verdictHeight)
            }
        }
        secondLine(limit, pace: pace)
    }

    private func runway(_ m: RunwayModel) -> some View {
        let state: RunwayState
        var forecast: Double?
        switch m.verdict {
        case .onCourse: state = .onCourse; forecast = m.forecastEnd?.y
        case .runsOut: state = .runsOutEarly(at: m.forecastEnd?.x ?? 1)
        case .tooEarly: state = .tooEarly
        case .usedUp: state = .usedUp(since: m.usedUpAt ?? m.current.x)
        }
        return Runway(points: m.points.map { RunwayPoint(elapsed: $0.x, used: $0.y) }, now: m.current.x, forecast: forecast,
                      color: tool.color, state: state, stale: m.staleSince != nil, dayTicks: m.dayTicks, today: m.today,
                      accessibilityText: InstrumentSpeech.expand("\(label) so far, \(m.usedText), \(m.verdictText)"),
                      height: UI.Instrument.Page.historyRunway, evenPace: true)
    }

    /// A weekly limit says today's share; a 5-hour one its pace in words.
    @ViewBuilder private func secondLine(_ limit: RateLimit, pace: RateLimit.Pace?) -> some View {
        let share = series.kind == .weekly && TodayShare.applies(to: limit)
            ? TodayShare.compute(limit, samples: store.planHistory.samples(of: series), now: now) : nil
        let color = pace.map(Self.color) ?? T.text2
        if let share {
            Text(share.caption(pace: pace, now: now)).font(T.Font.l2).foregroundStyle(share.over ? T.amber : color)
                .lineLimit(1).frame(height: T.Size.l2Line)
                .help(share.help)
                .accessibilityLabel(share.spoken + (pace.map { ", " + TodayShare.paceTail($0, now: now) } ?? ""))
        } else if case .runsOut = pace {
            // The verdict above already says when it runs out: the line keeps its height so the columns stay level.
            Color.clear.frame(height: T.Size.l2Line).accessibilityHidden(true)
        } else if let pace {
            Text(LimitBar.text(pace)).font(T.Font.l2).foregroundStyle(color).lineLimit(1).frame(height: T.Size.l2Line)
        }
    }

    /// Running out is worth knowing soon (amber); used up is a problem (red).
    static func color(_ pace: RateLimit.Pace) -> Color {
        switch pace {
        case .runsOut: return T.amber
        case .usedUp: return T.red
        default: return T.text2
        }
    }

    // MARK: Past windows

    private var peaks: some View {
        let since = now.addingTimeInterval(-Double(rangeDays) * 86400)
        let past = store.planHistory.windows().filter { $0.series == series && $0.end <= now && $0.end >= since }
        let summary = store.planHistory.summary(series, days: Double(rangeDays), now: now)
        return VStack(alignment: .leading, spacing: 0) {
            Text("Peak of each window, last \(rangeDays) days").font(T.Font.l2).foregroundStyle(T.text3)
                .frame(height: T.Size.l2Line, alignment: .bottom)
            if past.isEmpty {
                Text("Past windows appear here as they reset. Dashbar started keeping them when you turned on plan limits.")
                    .font(T.Font.l2).foregroundStyle(T.text3)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Canvas { ctx, size in draw(&ctx, size, past: past, since: since) }
                    .frame(height: UI.Instrument.Page.peaks)
                    .accessibilityElement()
                    .accessibilityLabel("Peaks of past \(label) windows")
                    .accessibilityValue(summary.words.map(\.text).joined())
                HistoryDateAxis(since: since, now: now, days: rangeDays)
                summaryLine(summary)
            }
        }
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, past: [PlanHistory.Window], since: Date) {
        var dots = Path()
        dots.move(to: CGPoint(x: 0, y: 0))
        dots.addLine(to: CGPoint(x: size.width, y: 0))
        ctx.stroke(dots, with: .color(T.hairStrong), style: StrokeStyle(lineWidth: T.hairline, dash: T.Runway.capDash))
        ctx.fill(Path(CGRect(x: 0, y: size.height - T.hairline, width: size.width, height: T.hairline)), with: .color(T.hairStrong))
        let span = now.timeIntervalSince(since)
        let width = series.kind == .fiveHour ? T.Step.s2 : T.Step.s4
        for w in past {
            let x = size.width * CGFloat(w.end.timeIntervalSince(since) / span)
            let h = max(T.hairline * 2, (size.height - T.hairline) * CGFloat(min(max(w.peak, 0), 100) / 100))
            let color = w.hitLimit ? T.red : w.nearLimit ? T.amber : tool.color
            ctx.fill(Path(CGRect(x: min(max(x - width / 2, 0), size.width - width), y: size.height - T.hairline - h, width: width, height: h)),
                     with: .color(color))
        }
    }

    private func summaryLine(_ s: PlanHistory.Summary) -> some View {
        s.words.reduce(Text("")) { text, w in
            text + Text(w.text).foregroundStyle(w.tone == .problem ? T.red : w.tone == .attention ? T.amber : T.text2)
        }
        .font(T.Font.l2).monospacedDigit()
        .lineLimit(1)
        .frame(height: T.Size.l2Line)
    }
}

/// Under a runway: whole hours across a 5-hour window, weekdays (at midday) across a weekly one. Labels too near an
/// edge to fit are left out.
private struct HistoryWindowAxis: View {
    let limit: RateLimit
    let kind: PlanHistory.Kind

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                ForEach(ticks, id: \.0) { f, text in
                    if f > 0.05 && f < 0.95 {
                        // Under the runway's plot, which starts after its scale gutter.
                        Text(text).font(T.Font.l1).foregroundStyle(T.text3).fixedSize()
                            .position(x: T.Runway.scaleGutter + (g.size.width - T.Runway.scaleGutter) * f,
                                      y: UI.Instrument.Page.axis / 2)
                    }
                }
            }
        }
        .frame(height: UI.Instrument.Page.axis)
        .accessibilityHidden(true)
    }

    private var ticks: [(Double, String)] {
        guard let end = limit.resetsAt else { return [] }
        let length = limit.window ?? kind.length
        let start = end.addingTimeInterval(-length)
        let cal = Calendar.current
        var out: [(Double, String)] = []
        if length <= 86400 {
            var t = cal.dateInterval(of: .hour, for: start)?.end ?? start
            while t < end {
                out.append((t.timeIntervalSince(start) / length, ReadoutFormat.current.time(t)))
                t = t.addingTimeInterval(3600)
            }
        } else {
            var day = cal.startOfDay(for: start)
            while day < end {
                let mid = day.addingTimeInterval(43200)
                if mid > start { out.append((mid.timeIntervalSince(start) / length, mid.formatted(.dateTime.weekday(.abbreviated)))) }
                day = cal.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
            }
        }
        return out
    }
}

/// Dates under a peaks strip: every day over 7 days, a week apart over 30.
private struct HistoryDateAxis: View {
    let since: Date
    let now: Date
    let days: Int

    var body: some View {
        let span = now.timeIntervalSince(since)
        let marks: [Date] = stride(from: days <= 7 ? 1 : 7, to: days, by: days <= 7 ? 1 : 7).map {
            Calendar.current.startOfDay(for: now.addingTimeInterval(-Double($0) * 86400))
        }
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                ForEach(marks, id: \.self) { d in
                    let f = d.timeIntervalSince(since) / span
                    if f > 0.06 && f < 0.94 {
                        Text(ReadoutFormat.current.dayMonth(d)).font(T.Font.l1).foregroundStyle(T.text3).fixedSize()
                            .position(x: g.size.width * f, y: UI.Instrument.Page.axis / 2)
                    }
                }
            }
        }
        .frame(height: UI.Instrument.Page.axis + T.Step.s2)
        .accessibilityHidden(true)
    }
}

extension PlanHistory.Provider {
    var title: String {
        switch self { case .claude: return "Claude"; case .codex: return "Codex"; case .antigravity: return "Antigravity" }
    }
    var icon: String {
        switch self { case .claude: return "asterisk"; case .codex: return "chevron.left.forwardslash.chevron.right"; case .antigravity: return UI.googleSymbol }
    }
    var tint: Color {
        switch self { case .claude: return UI.claude; case .codex: return UI.codex; case .antigravity: return UI.google }
    }
    /// Under a window with no reading yet: when one arrives.
    var noReadingYet: String {
        switch self {
        case .claude: return "No reading for this window yet. One arrives with your next Claude Code reply."
        case .codex: return "No reading for this window yet. One arrives with your next Codex session."
        case .antigravity: return "No reading for this window yet. One arrives with your next Antigravity CLI session."
        }
    }
}
