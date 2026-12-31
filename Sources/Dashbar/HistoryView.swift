import SwiftUI

private typealias T = UI.Instrument
private typealias W = ReadoutRules.HistoryWords

/// The window's History page: where the last 7 or 30 days of usage went, and how close each plan limit came.
/// Everything comes from what Dashbar already keeps: the usage scan's day ledger (30 days) and the plan history it
/// records (90 days of window summaries). What is happening now (live limits, forecasts) is the Usage page's.
///
/// From the top: the readout (`ReadoutRules.history`), the per-day chart stacked by tool (a day can be picked by a click
/// or ← → on the chart, Esc for the whole range), one line per limit, Projects and Models, then every day behind a click.
struct HistoryPage: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    /// 7 or 30 days: only the ranges the kept data fills (`HistoryRange`). A render picks one with
    /// `DASHBAR_HISTORY_RANGE`.
    @State private var range = HistoryRange.clamp(Int(ProcessInfo.processInfo.environment["DASHBAR_HISTORY_RANGE"] ?? "") ?? 30)
    /// The picked day, an index into the days (newest first), or nil for the whole range. A render picks one with
    /// `DASHBAR_HISTORY_DAY`.
    @State private var selected: Int? = Int(ProcessInfo.processInfo.environment["DASHBAR_HISTORY_DAY"] ?? "")
    /// The daily table, open. A render opens it with `DASHBAR_HISTORY_DAYS=1`.
    @State private var showsDays = ProcessInfo.processInfo.environment["DASHBAR_HISTORY_DAYS"] != nil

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
        let hasUsage = !store.usageLoading && shown.contains { $0.total > 0 }
        VStack(alignment: .leading, spacing: UI.Instrument.Page.sectionGap) {
            VStack(alignment: .leading, spacing: 0) {
                if let warning = store.formatWarning {
                    NoticeBanner(text: warning, dismiss: nil).padding(.bottom, T.Step.s12)
                }
                RulesReadout(readout: readout(days)).padding(.horizontal, -T.gutter)
                perDay(shown, ledgers: ledgers, hasUsage: hasUsage)
            }
            limits
            if hasUsage {
                ranks(ledgers)
                everyDay(shown, ledgers: ledgers)
            }
        }
        .onChange(of: range) { _, _ in selected = nil }
    }

    // MARK: Readout and chart

    private func readout(_ days: [ReadoutRules.HistoryInput.Day]) -> Readout {
        if store.usageLoading {
            return Readout(sentence: .init(line1: "Reading the last \(UsageHistory.days) days of logs…", line2: ""),
                           figure: .init(value: "—", caption: "tokens", tone: .neutral))
        }
        return ReadoutRules.history(.init(rangeDays: range, days: days, selected: selected))
    }

    private func perDay(_ days: [ReadoutRules.HistoryInput.Day], ledgers: [Ledger], hasUsage: Bool) -> some View {
        VStack(alignment: .leading, spacing: T.Step.s8) {
            HStack(spacing: T.Step.s12) {
                PageHeading(title: W.perDay)
                Spacer(minLength: T.Step.s8)
                if selected != nil {
                    Button(W.allDays) { selected = nil }.buttonStyle(.link).font(T.Font.l2Medium)
                }
                PageRangeControl(options: HistoryRange.offered(), selection: $range, label: { "\($0) days" }, spoken: { "Last \($0) days" })
            }
            if store.usageLoading {
                HStack(spacing: T.Step.s8) {
                    ProgressView().controlSize(.small)
                    Text("Scanning transcripts…").font(T.Font.l3).foregroundStyle(T.text2)
                }
                .frame(height: UI.Instrument.Page.dayChart)
            } else if hasUsage {
                HistoryDayChart(days: days, colors: ledgers.map(\.color), selected: $selected)
                let named = ReadoutRules.historyKey(days).map { ledgers[$0] }
                if !named.isEmpty { key(named) }
            }
        }
        .padding(.top, T.Step.s12)
    }

    private func key(_ ledgers: [Ledger]) -> some View {
        HStack(spacing: T.Step.s16) {
            ForEach(ledgers, id: \.name) { l in
                HStack(spacing: T.Step.s6) {
                    RoundedRectangle(cornerRadius: T.Step.s2, style: .continuous).fill(l.color)
                        .frame(width: T.Step.s8, height: T.Step.s8)
                    Text(l.name).font(T.Font.l2).foregroundStyle(T.text2)
                }
            }
        }
        .accessibilityHidden(true)
        .lineLimit(1)
        .frame(height: UI.Instrument.Page.denseRow)
    }

    // MARK: Limits

    private struct LimitLine: Identifiable {
        let id: String
        let limit: HistoryLimit
        let kind: PlanHistory.Kind
        let closeness: PlanHistory.Closeness
        let summary: PlanHistory.Summary
    }

    private func limitLines(_ limits: [HistoryLimit], now: Date) -> [LimitLine] {
        limits.flatMap { l in
            PlanHistory.Kind.allCases.compactMap { kind in
                let series = PlanHistory.Series(l.provider, kind, account: l.account)
                return store.planHistory.closeness(series, days: Double(range), now: now).map {
                    LimitLine(id: series.key, limit: l, kind: kind, closeness: $0,
                              summary: store.planHistory.summary(series, days: Double(range), now: now))
                }
            }
        }
    }

    @ViewBuilder private var limits: some View {
        let now = Date()
        let (setup, all) = HistoryLimit.all(store: store, settings: settings)
        let lines = limitLines(all, now: now)
        if setup || !all.isEmpty {
            VStack(alignment: .leading, spacing: T.Step.s4) {
                PageHeading(title: W.limits)
                ForEach(lines) { HistoryLimitRow(limit: $0.limit, kind: $0.kind, closeness: $0.closeness, summary: $0.summary, days: range, now: now) }
                if setup {
                    HStack(alignment: .firstTextBaseline, spacing: T.Step.s12) {
                        Text(W.setup).font(T.Font.l3).foregroundStyle(T.text2).fixedSize(horizontal: false, vertical: true)
                        SettingsButton(tab: .claudeLimits) { Text("Settings…") }.buttonStyle(.link).font(T.Font.l3)
                    }
                } else if lines.isEmpty {
                    Text(W.noLimits).font(T.Font.l3).foregroundStyle(T.text2)
                }
            }
        }
    }

    // MARK: Projects and models

    private func ranks(_ ledgers: [Ledger]) -> some View {
        // Copilot's models aren't unpriced, they're plan-billed: their hover says so.
        let unpriced = Array(Set(ledgers.filter(\.priced).flatMap { $0.history.ranks(days: range).unpriced })).sorted()
        return VStack(alignment: .leading, spacing: T.Step.s12) {
            HStack(alignment: .top, spacing: UI.Instrument.Page.sectionGap) {
                PageRankTable(title: W.projects, rows: projectRows(ledgers))
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                PageRankTable(title: W.models, rows: modelRows(ledgers))
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            if !unpriced.isEmpty {
                Text("No price is known for \(unpriced.joined(separator: ", ")), so its tokens are left out of the cost.")
                    .font(T.Font.l2).foregroundStyle(T.text2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Top projects over the range, every tool's tokens together.
    private func projectRows(_ ledgers: [Ledger]) -> [PageRankTable.Row] {
        var tokens: [String: Int] = [:]
        var cost: [String: Double] = [:]
        for l in ledgers {
            for p in l.history.ranks(days: range).projects {
                tokens[p.name, default: 0] += p.value
                if l.priced, let c = p.cost { cost[p.name, default: 0] += c }
            }
        }
        return tokens.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(6).map { name, value in
            PageRankTable.Row(name: name, tokens: value, cost: cost[name].map { ReadoutRules.historyCost($0, priced: true) })
        }
    }

    private func modelRows(_ ledgers: [Ledger]) -> [PageRankTable.Row] {
        ledgers.flatMap { l in
            l.history.ranks(days: range).models.map { m in
                PageRankTable.Row(name: m.name, tokens: m.value, cost: ReadoutRules.historyCost(m.cost, priced: l.priced))
            }
        }
        .sorted { $0.tokens > $1.tokens }.prefix(6).map { $0 }
    }

    // MARK: Every day

    private func everyDay(_ days: [ReadoutRules.HistoryInput.Day], ledgers: [Ledger]) -> some View {
        VStack(alignment: .leading, spacing: T.Step.s12) {
            Disclosure(title: showsDays ? W.hideDays : W.everyDay, isOpen: showsDays) { showsDays.toggle() }
            if showsDays {
                HistoryDaysTable(days: days, ledgers: ledgers,
                                 shown: ledgers.indices.filter { i in days.contains { $0.tools[i].tokens > 0 } }, selected: $selected)
                footnote(ledgers)
            }
        }
    }

    private func footnote(_ ledgers: [Ledger]) -> some View {
        let has = { (t: InstrumentTool) in ledgers.contains { $0.tool == t } }
        return Text("Costs are estimates of what these tokens would cost on the pay-as-you-go API, at list prices from \(Pricing.asOf). "
                    + "On a Claude, ChatGPT or Google AI plan you pay the plan's price, not this."
                    + (has(.google) ? " Antigravity CLI costs are its own estimates." : "")
                    + (has(.opencode) ? " OpenCode's own costs are used where it recorded them." : "")
                    + (has(.copilot) ? " GitHub Copilot is billed by your plan's premium requests, not by token, so its tokens carry no cost here." : "")
                    + " Dashbar reads the last \(UsageHistory.days) days of logs and keeps totals by day, project and model, not by session.")
            .font(T.Font.l2).foregroundStyle(T.text3)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A calm page's range, "7 days | 30 days": 22 tall, a strong hairline round it, the chosen one filled.
struct PageRangeControl<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let label: (Value) -> String
    /// As VoiceOver says it: "Last 7 days".
    let spoken: (Value) -> String

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { v in
                Button { selection = v } label: {
                    Text(label(v)).font(T.Font.l2).foregroundStyle(v == selection ? T.text : T.text2)
                        .padding(.horizontal, UI.Instrument.Page.rangeSegment)
                        .frame(maxHeight: .infinity)
                        .background(RoundedRectangle(cornerRadius: UI.Instrument.Page.rangeRadius - T.Step.s2, style: .continuous)
                            .fill(v == selection ? T.fillPress : Color.clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(spoken(v))
                .accessibilityAddTraits(v == selection ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(T.Step.s2)
        .frame(height: UI.Instrument.Page.rangeHeight)
        .overlay(RoundedRectangle(cornerRadius: UI.Instrument.Page.rangeRadius, style: .continuous).stroke(T.hairStrong, lineWidth: T.hairline))
        .fixedSize()
    }
}

// MARK: - Per day

/// Tokens per day, stacked by tool (the first at the bottom), with dates under the bars. A click picks a day, ← and →
/// move it while the chart has the keyboard, Esc goes back to the whole range. Other days dim while one is picked.
private struct HistoryDayChart: View {
    /// Newest first.
    let days: [ReadoutRules.HistoryInput.Day]
    let colors: [Color]
    @Binding var selected: Int?
    @FocusState private var focused: Bool

    var body: some View {
        let top = days.map(\.total).max() ?? 0
        VStack(alignment: .leading, spacing: 0) {
            GeometryReader { g in
                Canvas { ctx, size in draw(&ctx, size, top: top) }
                    .contentShape(Rectangle())
                    .onTapGesture { p in
                        let i = index(at: p.x, width: g.size.width)
                        selected = selected == i ? nil : i
                        focused = true
                    }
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

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, top: Int) {
        let h = size.height - T.hairline
        let pitch = size.width / CGFloat(max(days.count, 1))
        let bar = days.count <= 7 ? pitch * 0.56 : max(T.Step.s2, min(pitch * 0.5, T.Step.s6))
        // The round daily figure, dotted; the baseline, a hairline.
        ctx.fill(Path(CGRect(x: 0, y: size.height - T.hairline, width: size.width, height: T.hairline)), with: .color(T.hairStrong))
        for (i, d) in days.enumerated() {
            let cx = x(i, width: size.width)
            if selected == i {
                ctx.fill(Path(roundedRect: CGRect(x: cx - pitch / 2, y: 0, width: pitch, height: size.height),
                              cornerRadius: T.Radius.command), with: .color(T.fillPress))
            }
            var y = size.height - T.hairline
            for (j, t) in d.tools.enumerated() where t.tokens > 0 {
                let segment = max(T.hairline, h * CGFloat(t.tokens) / CGFloat(max(top, 1)))
                if y < size.height - T.hairline { y -= T.hairline }   // a hairline's gap between tools
                let rect = CGRect(x: cx - bar / 2, y: y - segment, width: bar, height: segment)
                let color = j < colors.count ? colors[j] : T.other
                ctx.fill(Path(rect), with: .color(color.opacity(selected == nil || selected == i ? 1 : T.Opacity.stale)))
                y -= segment
            }
        }
    }

    /// Dates under the days: every day at 7 ("Fri 27", "Today"), a date a week apart and "Today" at 30.
    private var dateAxis: some View {
        let fmt = ReadoutFormat.current
        return GeometryReader { g in
            ZStack(alignment: .topLeading) {
                ForEach(Array(days.indices), id: \.self) { i in
                    if let label = label(i, fmt: fmt) {
                        Text(label).font(T.Font.l2).foregroundStyle(selected == i ? T.text : T.text3).fixedSize()
                            .position(x: min(x(i, width: g.size.width), g.size.width - T.Step.s16), y: UI.Instrument.Page.axis / 2)   // "Today" stays inside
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
        if i == 0 { return "Today" }
        return i > 2 && i % 7 == 2 ? fmt.dayMonth(d) : nil   // 2 days ago would run into "Today"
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
    /// The tools with any use in the range (indexes into `ledgers`): the rest get no column.
    let shown: [Int]
    @Binding var selected: Int?

    var body: some View {
        let top = days.map(\.total).max() ?? 0
        VStack(alignment: .leading, spacing: 0) {
            WindowColumnHeader {
                Text("Day").frame(width: UI.Instrument.Page.dayColumn, alignment: .leading)
                ForEach(shown, id: \.self) { i in
                    Text(ledgers[i].name).padding(.leading, T.Step.s12).frame(width: UI.Instrument.Page.figureColumn + T.Step.s24, alignment: .trailing)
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
                ForEach(shown, id: \.self) { j in
                    let t = d.tools[j]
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
            .frame(height: UI.Instrument.Page.denseRow)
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

/// Projects or Models over a calm page's range: the name and its tokens, with the estimated cost on hover.
struct PageRankTable: View {
    struct Row: Identifiable {
        var id: String { name }
        let name: String
        let tokens: Int
        /// "≈ $461 at API prices"; nil when nothing is known.
        let cost: String?
    }
    let title: String
    /// Under a heading of the page's own, so this one is quieter (Usage).
    var quiet = false
    let rows: [Row]

    var body: some View {
        VStack(alignment: .leading, spacing: T.Step.s4) {
            if quiet {
                Text(title).font(T.Font.l2).foregroundStyle(T.text2).accessibilityAddTraits(.isHeader)
            } else {
                PageHeading(title: title)
            }
            ForEach(rows) { r in
                HStack(spacing: T.Step.s12) {
                    Text(r.name).font(T.Font.l3).foregroundStyle(T.text).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Text(Fmt.tokens(r.tokens)).font(T.Font.f1).foregroundStyle(T.text2).fixedSize()
                }
                .lineLimit(1)
                .frame(height: UI.Instrument.Page.calmRow)
                .contentShape(Rectangle())
                .help(r.cost ?? "")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(InstrumentSpeech.expand([r.name, "\(Fmt.tokens(r.tokens)) tokens", r.cost].compactMap { $0 }.joined(separator: ", ")))
            }
        }
    }
}

// MARK: - Limits

/// A tool's plan, or one account or model group of it, whose windows Dashbar keeps.
struct HistoryLimit {
    let provider: PlanHistory.Provider
    let tool: InstrumentTool
    /// The plan history's account key (nil: the default account).
    var account: String? = nil
    /// The account's or model group's name, where there is more than one.
    var label: String? = nil

    /// In order: Claude, its accounts, Codex and its accounts, Antigravity's groups; and whether Claude's plan limits
    /// still need setting up.
    @MainActor static func all(store: Store, settings: AppSettings) -> (setup: Bool, limits: [HistoryLimit]) {
        var out: [HistoryLimit] = []
        let keptClaude = store.planHistory.windows().contains { $0.series.provider == .claude }
        let setup = !settings.showsClaudeLimits && !keptClaude
        if !setup { out.append(HistoryLimit(provider: .claude, tool: .claude, label: store.defaultAccountLabel(.claude))) }
        for a in store.claudeAccountLimits {
            out.append(HistoryLimit(provider: .claude, tool: .claude, account: AgentAccounts.hash(a.path), label: a.label))
        }
        if store.codex.found || !store.codexLimits.isEmpty {
            if store.codexAccountLimits.isEmpty {
                out.append(HistoryLimit(provider: .codex, tool: .codex, label: store.defaultAccountLabel(.codex)))
            } else {
                let keys = store.historyAccounts(.codex)   // as the Usage tab finds them: nil is the default
                for a in store.codexAccountLimits {
                    let key = keys.first { $0.label == a.label }?.key
                    if key != nil && !settings.visibility.shows(.codex) { continue }
                    out.append(HistoryLimit(provider: .codex, tool: .codex, account: key, label: a.label))
                }
            }
        }
        if settings.visibility.shows(.google) {
            for h in store.historyAccounts(.antigravity) {
                let group = store.antigravityLimits?.groups.first { AntigravityLimits.historyKey($0.key) == h.key }
                out.append(HistoryLimit(provider: .antigravity, tool: .google, account: h.key, label: group?.name ?? h.label))
            }
        }
        return (setup, out)
    }
}

/// One limit over the range: its name, the peak of each window, and how close it came.
private struct HistoryLimitRow: View {
    let limit: HistoryLimit
    let kind: PlanHistory.Kind
    let closeness: PlanHistory.Closeness
    /// The finished windows' counts, for the hover.
    let summary: PlanHistory.Summary
    let days: Int
    let now: Date

    private var window: String { RateLimit.name(window: kind.length) }

    var body: some View {
        let words = closeness.words
        let detail = summary.count > 0 ? summary.words.map(\.text).joined() : ""
        HStack(spacing: T.Step.s16) {
            HStack(spacing: T.Step.s6) {
                Text(limit.provider.title).foregroundStyle(T.text)
                Text([limit.label, window].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(T.text2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Canvas { ctx, size in draw(&ctx, size) }
                .frame(width: UI.Instrument.Page.limitStrip.width, height: UI.Instrument.Page.limitStrip.height)
            Text(words.text).foregroundStyle(words.tone == .problem ? T.red : words.tone == .attention ? T.amber : T.text2)
                .frame(width: UI.Instrument.Page.limitVerdict, alignment: .trailing)
        }
        .font(T.Font.l3).monospacedDigit().lineLimit(1)
        .frame(height: UI.Instrument.Page.limitRow)
        .contentShape(Rectangle())
        .help(detail)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([limit.provider.title, limit.label, window, words.text].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(detail)
    }

    /// A bar per window, where it ended (the one in progress at the right edge), its height the most it was used.
    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        ctx.fill(Path(CGRect(x: 0, y: size.height - T.hairline, width: size.width, height: T.hairline)), with: .color(T.hairStrong))
        let since = now.addingTimeInterval(-Double(days) * 86400)
        let width = kind == .fiveHour ? T.Step.s2 : T.Step.s6
        for w in closeness.windows {
            let x = size.width * CGFloat(min(w.end, now).timeIntervalSince(since) / now.timeIntervalSince(since))
            let h = max(T.hairline * 2, (size.height - T.hairline) * CGFloat(min(max(w.peak, 0), 100) / 100))
            ctx.fill(Path(CGRect(x: min(max(x - width / 2, 0), size.width - width), y: size.height - T.hairline - h, width: width, height: h)),
                     with: .color(w.hitLimit ? T.red : w.nearLimit ? T.amber : limit.tool.color))
        }
    }
}

extension PlanHistory.Provider {
    var title: String {
        switch self { case .claude: return "Claude"; case .codex: return "Codex"; case .antigravity: return "Antigravity" }
    }
}
