import SwiftUI

private typealias T = UI.Instrument
private typealias P = UI.Instrument.Page
private typealias W = UsageRules.PageWords

/// The window's Usage page: will a limit run out, and where did the tokens go?
///
/// From the top: the readout (`ReadoutRules.usagePage`), one line per plan limit (a click opens its runway and forecast),
/// projects and models with every tool's tokens together over the chosen range, then each tool's own figures behind a
/// click. Limits are always the current window; the range only changes the readout's total and what is under it. The
/// menu bar panel's Usage tab keeps its own layout (`UsagePanel`) and shares the figures, the notes and the range.
struct UsagePage: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var antigravity = AntigravitySettings.shared
    @AppStorage(CostLine.showKey) private var showCost = true
    @AppStorage(UsagePeriod.storageKey) private var periodRaw = UsagePeriod.today.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The limit whose runway is open. A render opens one with `DASHBAR_USAGE_LIMIT="claude|5-hour"`.
    @State private var openLimit: String? = ProcessInfo.processInfo.environment["DASHBAR_USAGE_LIMIT"]
    /// The limit the arrow keys are on.
    @State private var selected: String?
    /// The limits at 0% of a long list, shown.
    @State private var showsUnused = false
    /// Each tool's figures, open. A render opens them with `DASHBAR_USAGE_TOOLS=1`.
    @State private var showsTools = ProcessInfo.processInfo.environment["DASHBAR_USAGE_TOOLS"] != nil
    /// The widest limit's name: every bar starts after it.
    @State private var nameColumn: CGFloat = 0

    var body: some View {
        let period = UsagePeriod.shown(periodRaw)
        let installed = antigravity.status.isInstalled
        SurfaceClock(by: 30) { ctx in
            let blocks = UsagePanelModel.blocks(store: store, settings: settings, antigravityInstalled: installed, period: period, now: ctx.date)
            let services = store.usageServices(settings: settings, antigravityInstalled: installed)
            VStack(alignment: .leading, spacing: P.sectionGap) {
                VStack(alignment: .leading, spacing: 0) {
                    if let warning = store.formatWarning {
                        NoticeBanner(text: warning, dismiss: nil).padding(.bottom, T.Step.s12)
                    }
                    RulesReadout(readout: UsagePanelModel.readout(store: store, settings: settings, antigravityInstalled: installed,
                                                                  showCost: showCost, period: period, page: true, now: ctx.date),
                                 hairline: false)
                        .padding(.horizontal, -T.gutter)
                    let limited = blocks.filter { !$0.inline }
                    if limited.isEmpty {
                        whereItWent(services, period: period).padding(.top, T.Step.s12)
                    } else {
                        limits(limited, now: ctx.date).padding(.top, T.Step.s12)
                    }
                }
                if blocks.contains(where: { !$0.inline }) { whereItWent(services, period: period) }
                eachTool(blocks.filter { $0.opens && $0.usage.totals.total > 0 }, now: ctx.date)
            }
            .background { keys(blocks.filter { !$0.inline }.flatMap(shownRows).filter { $0.model != nil }.map(\.id)) }
        }
    }

    // MARK: Limits

    /// Two or more limits at 0% in a tool's long list (Antigravity's) fold into one line, as in the panel.
    private func foldedLabels(_ b: UsageBlock) -> Set<String> { Set(RateLimit.fold(b.rows.map(\.limit)).folded.map(\.label)) }

    private func shownRows(_ b: UsageBlock) -> [UsageLimitRow] {
        let folded = foldedLabels(b)
        return b.rows.filter { showsUnused || !folded.contains($0.limit.label) }
    }

    private func limits(_ blocks: [UsageBlock], now: Date) -> some View {
        let unused = blocks.reduce(0) { $0 + foldedLabels($1).count }
        return VStack(alignment: .leading, spacing: T.Step.s4) {
            HStack(spacing: T.Step.s8) {
                PageHeading(title: W.limits)
                if blocks.contains(where: \.busy) { ProgressView().controlSize(.mini).accessibilityLabel("Loading plan limits") }
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(blocks) { b in
                    if b.rows.isEmpty {
                        // Something to set up, wait for or fix: always in view, after the tool it is about.
                        HStack(alignment: .firstTextBaseline, spacing: T.Step.s16) {
                            LimitName(tool: b.tool, account: b.account, limit: nil)
                            UsageLimitsArea(block: b, now: now, notesOnly: true)
                        }
                        .frame(minHeight: P.limitRow)
                    } else {
                        ForEach(shownRows(b)) { row in
                            UsageLimitLine(block: b, row: row, now: now, nameColumn: min(nameColumn, P.limitName),
                                           isOpen: openLimit == row.id, isSelected: selected == row.id) { toggle(row.id) }
                        }
                        UsageLimitsArea(block: b, now: now, notesOnly: true)
                    }
                }
            }
            if unused > 0 {
                Disclosure(title: showsUnused ? "Show fewer" : "\(unused) more at 0%", isOpen: showsUnused) { showsUnused.toggle() }
            }
        }
        .onPreferenceChange(UsageNameWidth.self) { nameColumn = $0 }
    }

    private func toggle(_ id: String) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { openLimit = openLimit == id ? nil : id }
        selected = id
    }

    // MARK: Where it went

    private func whereItWent(_ services: [ServiceUsage], period: UsagePeriod) -> some View {
        let used = services.filter { $0.summary.found && $0.summary.warning == nil }
        let ranges = used.map { ($0.summary.period(period), !$0.planBilled) }
        let projects = UsageRules.merged(ranges.map { ($0.0.allProjects.isEmpty ? $0.0.projects : $0.0.allProjects, $0.1) })
        let models = UsageRules.merged(ranges.map { (RankList.shortModels($0.0.allModels.isEmpty ? $0.0.models : $0.0.allModels), $0.1) })
        let unpriced = Array(Set(ranges.filter(\.1).flatMap(\.0.unpriced))).sorted()
        let loading = services.contains(where: \.loading)
        return VStack(alignment: .leading, spacing: T.Step.s12) {
            HStack(spacing: T.Step.s12) {
                PageHeading(title: W.whereItWent)
                Spacer(minLength: T.Step.s8)
                PageRangeControl(options: UsagePeriod.allCases,
                                 selection: Binding(get: { period }, set: { periodRaw = $0.rawValue }),
                                 label: { $0 == .today ? "Today" : "\($0.days) days" }, spoken: UsageRules.rangeLead)
            }
            // What can't be counted is never a quiet zero. The page's top already shows the first warning.
            ForEach(services.filter { $0.summary.warning != nil && $0.summary.warning != store.formatWarning }) { s in
                UsageNote(text: s.summary.warning ?? "", symbol: "exclamationmark.triangle.fill", problem: true)
            }
            ForEach(services.filter { $0.unknownNote != nil }) { s in
                UsageNote(text: "\(s.name): \(s.unknownNote ?? "")", symbol: "questionmark.circle")
            }
            if loading {
                HStack(spacing: T.Step.s8) {
                    ProgressView().controlSize(.small)
                    Text(W.scanning).font(T.Font.l3).foregroundStyle(T.text2)
                }
            } else if projects.isEmpty && models.isEmpty {
                Text(used.isEmpty ? "No transcripts found" : period.noUsage).font(T.Font.l3).foregroundStyle(T.text2)
            } else {
                HStack(alignment: .top, spacing: P.sectionGap) {
                    PageRankTable(title: W.projects, quiet: true, rows: rows(projects, namesPrice: false))
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    PageRankTable(title: W.models, quiet: true, rows: rows(models, namesPrice: true))
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                if showCost && !unpriced.isEmpty {
                    Text("No price is known for \(unpriced.joined(separator: ", ")), so its tokens are left out of the cost.")
                        .font(T.Font.l2).foregroundStyle(T.text2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func rows(_ ranks: [UsageRules.MergedRank], namesPrice: Bool) -> [PageRankTable.Row] {
        ranks.prefix(6).map { r in
            let cost = !showCost || (r.cost == nil && !namesPrice) ? nil : ReadoutRules.historyCost(r.cost, priced: r.priced)
            return PageRankTable.Row(name: r.name, tokens: r.tokens, cost: cost)
        }
    }

    // MARK: Each tool

    @ViewBuilder private func eachTool(_ blocks: [UsageBlock], now: Date) -> some View {
        if !blocks.isEmpty {
            VStack(alignment: .leading, spacing: T.Step.s16) {
                Disclosure(title: showsTools ? W.hideTools : W.eachTool, isOpen: showsTools) { showsTools.toggle() }
                if showsTools {
                    ForEach(blocks) { b in
                        VStack(alignment: .leading, spacing: T.Step.s4) {
                            HStack(spacing: T.Step.s6) {
                                ToolGlyph(tool: b.tool)
                                Text(b.service.name).font(T.Font.l3Bold).foregroundStyle(T.text)
                                Text([b.account, b.plan].compactMap { $0 }.joined(separator: " · ")).font(T.Font.l3).foregroundStyle(T.text2)
                                Spacer(minLength: T.Step.s8)
                                Text(figures(b)).font(T.Font.f1).foregroundStyle(T.text2)
                            }
                            .lineLimit(1)
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isHeader)
                            UsageTodayFold(block: withoutLimits(b), now: now, showCost: showCost)
                        }
                    }
                    if showCost {
                        Text(CostLine.help(note: nil, missing: [])).font(T.Font.l2).foregroundStyle(T.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    /// Today's share of a weekly limit is under that limit here, not in the tool's figures.
    private func withoutLimits(_ b: UsageBlock) -> UsageBlock { var b = b; b.rows = []; return b }

    private func figures(_ b: UsageBlock) -> String {
        let i = b.period.rawValue
        let premium = b.service.premiumRequests.flatMap { $0.indices.contains(i) ? $0[i] : nil }
        return [Fmt.tokens(b.usage.totals.total), UsageRules.todayTail(cost: b.usage.cost, showCost: showCost, planBilled: b.service.planBilled, premium: premium)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Keys

    /// As on the panel's Usage tab: ← → step the range, ↑ ↓ move through the limits, ⏎ opens one. Each row and range is
    /// a button of its own for the keyboard and VoiceOver, so these stay out of both.
    private func keys(_ stops: [String]) -> some View {
        Group {
            Button("") { move(-1, stops) }.keyboardShortcut(.upArrow, modifiers: [])
            Button("") { move(1, stops) }.keyboardShortcut(.downArrow, modifiers: [])
            Button("") { step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("") { step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("") { if let s = selected, stops.contains(s) { toggle(s) } else { selected = stops.first } }
                .keyboardShortcut(.return, modifiers: [])
        }
        .opacity(0)
        .focusable(false)
        .accessibilityHidden(true)
    }

    private func step(_ by: Int) { periodRaw = UsageRules.step(UsagePeriod.shown(periodRaw), by: by).rawValue }

    private func move(_ by: Int, _ stops: [String]) {
        guard !stops.isEmpty else { return }
        guard let s = selected, let i = stops.firstIndex(of: s) else { selected = by > 0 ? stops.first : stops.last; return }
        selected = stops[min(max(0, i + by), stops.count - 1)]
    }
}

/// "Claude  Work · 5-hour": the tool in primary, the rest quieter.
private struct LimitName: View {
    let tool: InstrumentTool
    let account: String?
    let limit: String?

    var body: some View {
        HStack(spacing: T.Step.s6) {
            Text(tool.name).foregroundStyle(T.text).fixedSize()
            Text([account, limit].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(T.text2)
        }
        .font(T.Font.l3)
        .lineLimit(1)
    }
}

/// A plan limit in one line, on Usage and Overview: its name, how much is used with where it is heading by the reset
/// behind it, the percentage, and when it resets or runs out.
struct LimitLine: View {
    let tool: InstrumentTool
    let account: String?
    let label: String
    let limit: RateLimit
    let model: RunwayModel?
    let now: Date
    /// The widest name on the page (`UsageNameWidth`): every bar starts after it.
    let nameColumn: CGFloat
    let isLit: Bool
    var note: String? = nil

    private var stale: Bool { model?.staleSince != nil }
    private var percent: Int { Int(max(0, limit.usedPercent).rounded()) }

    var body: some View {
        let words = UsageRules.limitWords(limit, verdict: model?.verdict, now: now)
        return HStack(spacing: T.Step.s16) {
            LimitName(tool: tool, account: account, limit: label)
                .frame(maxWidth: P.limitName, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
                .background { GeometryReader { g in Color.clear.preference(key: UsageNameWidth.self, value: g.size.width) } }
                .frame(width: nameColumn > 0 ? nameColumn : nil, alignment: .leading)
            Canvas { ctx, size in draw(&ctx, size) }.frame(height: P.limitBar).opacity(stale ? T.Opacity.stale : 1)
            Text("\(percent)%").foregroundStyle(T.text).frame(width: P.limitPercent, alignment: .trailing)
            Text(words.text)
                .foregroundStyle(words.tone == .problem ? T.red : words.tone == .attention ? T.amber : T.text2)
                .frame(width: P.limitReset, alignment: .trailing)
        }
        .font(T.Font.l3).monospacedDigit().lineLimit(1)
        .frame(height: P.limitRow)
        .background {
            RoundedRectangle(cornerRadius: T.Radius.rowHover, style: .continuous)
                .fill(isLit ? T.fillHover : Color.clear)
                .padding(.horizontal, -T.Row.hoverInset)
        }
        .contentShape(Rectangle())
        .help([model.map { $0.verdictText }, LimitBar.sourceNote(limit), note]
            .compactMap { $0 }.joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(InstrumentSpeech.expand([tool.name, account, label, "\(percent)% used", model?.verdictLead, words.text]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")))
    }

    /// The track is the whole limit: solid to what is used, faint on to the reset's forecast (amber if it runs out).
    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        func bar(_ f: Double, _ color: Color) {
            guard f > 0 else { return }
            ctx.fill(Path(CGRect(x: 0, y: 0, width: size.width * min(f, 1), height: size.height)), with: .color(color))
        }
        ctx.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2))
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(T.hair))
        if let end = model?.forecastEnd {
            bar(end.y, (model?.isRunningOut == true ? T.amber : tool.color).opacity(T.Opacity.forecast))
        }
        let used = limit.usedPercent
        bar(LimitBar.shownFraction(used), used >= 100 ? T.red : tool.color)
    }
}

/// One plan limit's line (`LimitLine`). A click opens the runway: how it was used, and the forecast in words.
private struct UsageLimitLine: View {
    let block: UsageBlock
    let row: UsageLimitRow
    let now: Date
    let nameColumn: CGFloat
    let isOpen: Bool
    let isSelected: Bool
    let toggle: () -> Void
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if row.model == nil {
                line   // no window, so nothing to forecast or open
            } else {
                Button(action: toggle) { line }
                    .buttonStyle(PressStyle())
                    .onHover { hover = $0 }
                    .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
                    .accessibilityHint(isOpen ? "Hides the forecast" : "Shows how it was used and the forecast")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            if isOpen, let m = row.model { detail(m).transition(.opacity) }
        }
    }

    private var line: some View {
        LimitLine(tool: block.tool, account: block.account, label: row.label, limit: row.limit, model: row.model, now: now,
                  nameColumn: nameColumn, isLit: hover || isSelected, note: block.badge == nil ? nil : InstrumentTag.experimental)
    }

    private func detail(_ m: RunwayModel) -> some View {
        VStack(alignment: .leading, spacing: T.Step.s6) {
            UsageRunwayView.drawing(m, color: block.tool.color, height: P.limitChart)
            UsageRunwayView.verdict(m)
            if let share = row.share {
                Text(UsageRules.shareLine(share, pace: row.limit.pace(now: now), limit: row.label, now: now))
                    .font(T.Font.l2).foregroundStyle(T.text3).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                    .help(share.help)
                    .accessibilityLabel(share.spoken)
            }
        }
        .padding(.top, T.Step.s4)
        .padding(.bottom, T.Step.s16)
    }
}

/// "Show each tool ›": opens what is under it.
struct Disclosure: View {
    let title: String
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: T.Step.s6) {
                Text(title).font(T.Font.l3)
                Image(systemName: isOpen ? "chevron.up" : "chevron.right").font(T.Font.l1).accessibilityHidden(true)
            }
            .foregroundStyle(T.text2)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
    }
}
