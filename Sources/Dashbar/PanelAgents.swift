import SwiftUI
import Charts
import AppKit

// MARK: - Usage tab

/// One tool on the Usage tab, as its card shows it. Built from the store by `Store.usageServices`.
struct ServiceUsage: Identifiable {
    let service: UsageRules.Service
    var id: UsageRules.Service { service }
    /// "Claude Code", "Codex", "Antigravity · Gemini CLI".
    let name: String
    /// The plan, when the tool's title names it: "Max 5x", Antigravity's tier.
    var plan: String? = nil
    /// "Claude Code · Max 5x", "Codex", "Antigravity · Gemini CLI".
    var title: String { ([name, plan] as [String?]).compactMap { $0 }.joined(separator: " · ") }
    let icon: String
    /// The glyph's colour, and the fill for the card's meters and bars.
    let tint: Color
    let fill: Color
    let summary: UsageSummary
    var loading = false
    /// Each account's share, listed only with more than one account.
    var accounts: [AccountUsage] = []
    /// Added to the cost's explanation (Antigravity's own estimates).
    var costNote: String? = nil
    /// Every limit the card's rows show, across accounts.
    var limits: [RateLimit] = []
    /// Something the card must say, so it never folds (`UsageRules.Digest.hasNotice`).
    var hasNotice = false
    /// A small label after the title: "Experimental" for Claude's plan limits read from the endpoint.
    var badge: String? = nil
    /// Billed by a plan, not by token (Copilot): no cost is shown or estimated, and no "no price for" line.
    var planBilled = false
    /// Premium requests in each period, for a tool that counts them (Copilot), by `UsagePeriod.rawValue`.
    var premiumRequests: [Double]? = nil
    /// A line under the figures saying when they arrive ("Updated when a session ends").
    var caption: String? = nil
    /// Why some usage can't be known (sessions with no log), shown instead of a quiet zero.
    var unknownNote: String? = nil
    /// Plan limits are loading.
    var busy = false

    func digest(_ period: UsagePeriod) -> UsageRules.Digest {
        let usage = summary.period(period)
        return UsageRules.Digest(service: service, limits: limits, tokens: summary.found ? usage.totals.total : 0,
                                 cost: summary.found ? usage.cost : 0, hasNotice: hasNotice)
    }
}

extension Store {
    /// The tools the Usage tab has a card for, in Claude Code, Codex, Google, opencode, Copilot order (`UsageRules.order`
    /// sorts them). Claude Code always has one; the others only for someone who uses them and hasn't switched them off.
    func usageServices(settings: AppSettings, antigravityInstalled: Bool) -> [ServiceUsage] {
        let shows = settings.visibility
        let oneAccount = claudePlanLabel == nil && claudeAccountLimits.isEmpty
        let experimental = claudePlan.map { $0.source == .endpoint } ?? (!settings.claudeStatusLine && settings.claudeLimits)
        var out = [ServiceUsage(
            service: .claude,
            name: "Claude Code", plan: oneAccount ? claudePlan?.plan : nil,
            icon: UI.claudeSymbol, tint: UI.claude, fill: UI.claudeFill, summary: claude, loading: usageLoading,
            accounts: claudeAccountUsage,
            limits: (settings.showsClaudeLimits && claudePlan?.problem == nil ? claudePlan?.limits ?? [] : [])
                + claudeAccountLimits.filter { $0.problem == nil }.flatMap(\.limits),
            hasNotice: usageLoading || claude.warning != nil || !claude.found || !settings.showsClaudeLimits
                || claudePlan?.problem != nil || claudeAccountLimits.contains { $0.problem != nil },
            badge: oneAccount && settings.showsClaudeLimits && experimental ? "Experimental" : nil,
            busy: oneAccount && settings.claudeLimits && claudePlanLoading)]
        if shows.shows(.codex), codex.found || !codexAccountLimits.isEmpty {
            out.append(ServiceUsage(
                service: .codex, name: "Codex", icon: UI.codexSymbol, tint: UI.codex, fill: UI.codex,
                summary: codex, accounts: codexAccountUsage,
                limits: codexAccountLimits.isEmpty ? codexLimits : codexAccountLimits.flatMap(\.limits),
                hasNotice: codex.warning != nil))
        }
        // Only for someone with Google's tools: their transcripts, or the Antigravity CLI's bridge or a reading it left.
        if shows.shows(.google), google.found || antigravityLimits != nil || antigravityInstalled {
            let name = google.found ? GoogleUsage.title(googleSources) : GoogleUsage.antigravityTitle
            // The plan tier names Antigravity's plan, so it joins the title only when the card is Antigravity's alone.
            let tier = GoogleUsage.isAntigravityAlone(name) ? antigravityLimits?.planTier : nil
            out.append(ServiceUsage(
                service: .google, name: name, plan: tier,
                icon: UI.googleSymbol, tint: UI.google, fill: UI.google, summary: google,
                costNote: GoogleUsage.costNote(googleSources),
                limits: antigravityLimits?.problem == nil ? antigravityLimits?.flattened ?? [] : [],
                hasNotice: google.warning != nil || antigravityLimits?.problem != nil))
        }
        // Only for someone with opencode's database. No limits: it runs on the user's own providers.
        if shows.shows(.opencode), opencode.found {
            out.append(ServiceUsage(
                service: .opencode, name: "OpenCode", icon: UI.openCodeSymbol, tint: UI.neutralTool, fill: UI.neutralTool,
                summary: opencode, costNote: OpenCodeUsageText.costNote, hasNotice: opencode.warning != nil))
        }
        // Only for someone with Copilot's session logs (the CLI, its agent in VS Code, the Copilot app). No limits: its premium-request allowance lives on GitHub,
        // which Dashbar never asks. Tokens arrive when a session ends, as Copilot writes them only then.
        if shows.shows(.copilot), copilot.shows {
            out.append(ServiceUsage(
                service: .copilot, name: CopilotCLI.displayName, icon: UI.copilotSymbol, tint: UI.neutralTool,
                fill: UI.neutralTool, summary: copilot.summary, costNote: CopilotUsageText.costNote,
                hasNotice: copilot.summary.warning != nil || copilot.unknownSessions > 0,
                planBilled: true, premiumRequests: UsagePeriod.allCases.map { copilot.premium($0) },
                caption: CopilotUsageText.caption, unknownNote: CopilotUsageText.unknown(copilot.unknownSessions)))
        }
        return out
    }
}

/// The Usage tab, in the panel and the window: a headline across tools with the period choice beside it, then one
/// section per tool, the one closest to running out first (`UsageRules`).
struct UsageTab: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var antigravity = AntigravitySettings.shared
    @AppStorage(UsagePeriod.storageKey) private var periodRaw = UsagePeriod.today.rawValue
    @AppStorage(CostLine.showKey) private var showCost = true
    /// The window: two columns when there's room, and each card lists its workspaces and models.
    var wide = false

    var body: some View {
        let period = UsagePeriod.shown(periodRaw)
        let now = Date()
        let services = store.usageServices(settings: settings, antigravityInstalled: antigravity.status.isInstalled)
        let digests = UsageRules.order(services.map { $0.digest(period) }, now: now)
        let ordered = digests.compactMap { d in services.first { $0.service == d.service } }
        let idle = Set(digests.filter(UsageRules.isIdle).map(\.service))
        // Which ticks the bars draw: the even pace, or on weekly rows today's share.
        let marks = ordered.filter { !idle.contains($0.service) }.flatMap { service in
            let history = store.shareHistory(for: service.service)
            return service.limits.map { l in
                (service: service.service, pace: l.paceMark(now: now) != nil,
                 share: history[l.label].flatMap { TodayShare.compute(l, samples: $0, now: now) } != nil)
            }
        }
        let key = LimitsKey(pace: marks.contains { !$0.share && $0.pace }, share: marks.contains { $0.share })
        // The key sits once, at the foot of the first limits that draw a tick: beside the first ticks you read.
        let keyed = marks.first { $0.share || $0.pace }?.service
        VStack(alignment: .leading, spacing: UI.sectionGap) {
            headline(period: period, digests: digests)
            if wide && ordered.count > 1 {
                // Two columns when both fit at the panel's width or more; cards alternate so the first two sit side by side.
                let left = ordered.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
                let right = ordered.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: UI.Space.m) {
                        VStack(spacing: UI.sectionGap) { cards(left, period: period, idle: idle, key: key, keyed: keyed) }.frame(minWidth: 400)
                        VStack(spacing: UI.sectionGap) { cards(right, period: period, idle: idle, key: key, keyed: keyed) }.frame(minWidth: 400)
                    }
                    VStack(spacing: UI.sectionGap) { cards(ordered, period: period, idle: idle, key: key, keyed: keyed) }
                }
            } else {
                cards(ordered, period: period, idle: idle, key: key, keyed: keyed)
            }
        }
    }

    private func cards(_ list: [ServiceUsage], period: UsagePeriod, idle: Set<UsageRules.Service>,
                       key: LimitsKey, keyed: UsageRules.Service?) -> some View {
        ForEach(list) {
            ServiceUsageCard(service: $0, period: period, idle: idle.contains($0.service), detailed: wide,
                             key: $0.service == keyed ? key : nil)
        }
    }

    /// The tab's headline: with two or more tools in use, their total tokens and estimated cost for the period (with
    /// one, the card below already says it), and at the right the period choice that drives every figure on the tab.
    private func headline(period: UsagePeriod, digests: [UsageRules.Digest]) -> some View {
        HStack(alignment: .center, spacing: UI.Space.m) {
            if UsageRules.showsSummary(digests) {
                let totals = UsageRules.totals(digests)
                VStack(alignment: .leading, spacing: UI.Space.xxs) {
                    HStack(alignment: .firstTextBaseline, spacing: UI.Space.xs) {
                        Text(Fmt.tokens(totals.tokens))
                            .font(.system(size: UI.Size.numeral, weight: .semibold, design: .rounded).monospacedDigit())
                        Text("tokens \(period.span)").font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                    }
                    // The cost, then how many tools: "across 2 tools", or "2 tools" when a large cost leaves less room.
                    ViewThatFits(in: .horizontal) {
                        summaryLine(cost: totals.cost, tools: "across \(totals.tools) tools")
                        summaryLine(cost: totals.cost, tools: "\(totals.tools) tools")
                    }
                }
                .lineLimit(1)
                .layoutPriority(1)   // the figures take the room before the spacer does
                .help(CostLine.help(note: nil, missing: []))
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: UI.Space.s)
            Picker("Period", selection: $periodRaw) {
                ForEach(UsagePeriod.allCases) { Text($0.short).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 132)
            .help("The span every figure on this tab shows: today, the last 7 days or the last 14")
            .accessibilityLabel("Period")
        }
        .padding(.horizontal, UI.cardPadding)
    }

    /// "≈ $59.09 at API prices · across 2 tools" under the headline's figure.
    private func summaryLine(cost: Double, tools: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: UI.Space.xs) {
            if showCost && cost > 0 {
                Text(UsageRules.estimate(cost))
                    .font(.system(size: UI.Size.body, weight: .semibold).monospacedDigit())
                Text("at API prices ·").foregroundStyle(UI.textSecondary)
            }
            Text(tools).foregroundStyle(UI.textSecondary)
        }
        .font(.system(size: UI.Size.caption))
        .fixedSize()
    }
}

/// The key to the ticks on limit bars, shown once under the first limits that draw one: the even pace, and on weekly
/// bars today's share.
struct LimitsKey: View {
    var pace = false
    var share = false
    var isEmpty: Bool { !pace && !share }
    var body: some View {
        HStack(spacing: UI.Space.m) {
            if pace { PaceKey() }
            if share { TodayShareKey() }
        }
    }
}

/// One tool's section: its label (the tool, its plan, any badge, and a way to History) above a card holding two
/// groups, its plan limits, then the period's tokens with a chart and where they went. An idle tool (no usage in the
/// period, no limits) folds to the label alone, which says so.
struct ServiceUsageCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var antigravity = AntigravitySettings.shared
    let service: ServiceUsage
    let period: UsagePeriod
    var idle = false
    /// The window: the period's workspaces and models too.
    var detailed = false
    /// The ticks' key, on the one card that carries it.
    var key: LimitsKey? = nil
    @AppStorage(CostLine.showKey) private var showCost = true

    var body: some View {
        let limits = ServiceLimits.shows(service, store: store, antigravityInstalled: antigravity.status.isInstalled)
        let usage = service.service == .claude || service.summary.found || service.summary.warning != nil
            || service.unknownNote != nil
        VStack(alignment: .leading, spacing: UI.labelGap) {
            header
            if !idle && (limits || usage) {
                VStack(alignment: .leading, spacing: 0) {
                    if limits {
                        VStack(alignment: .leading, spacing: UI.cardStack) {
                            ServiceLimits(service: service)
                            if let key, !key.isEmpty { key.padding(.top, UI.Space.xxs) }
                        }
                    }
                    if limits && usage {
                        // Limits, then the period's tokens: two groups with a hairline between them.
                        Divider().opacity(UI.dividerOpacity).padding(.vertical, UI.Space.m)
                    }
                    if usage { tokens }
                }
                .padding(UI.cardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .surface()
            }
        }
    }

    /// The section's label. It opens the History page, as the card's title row always has.
    private var header: some View {
        Button { AppWindow.shared.show(store: store, page: .history) } label: {
            SectionHeader(title: service.title, symbol: service.icon, tint: service.tint,
                          trailing: idle ? period.noUsage : nil) {
                HStack(spacing: UI.Space.s) {
                    if let badge = service.badge { ExperimentalBadge(text: badge) }
                    if service.busy { ProgressView().controlSize(.mini) }
                    Image(systemName: "chevron.right").font(.system(size: UI.Size.micro, weight: .semibold))
                        .foregroundStyle(UI.textSecondary)
                        .frame(width: UI.Row.chevron)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help("Open History: 30 days of usage and how full each plan window got")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([service.title, service.badge, idle ? period.noUsage : nil] as [String?]).compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Opens the History page")
        .accessibilityAddTraits([.isHeader, .isButton])   // the headings rotor still jumps between tools
    }

    @ViewBuilder private var tokens: some View {
        let summary = service.summary
        if service.loading {
            HStack(spacing: UI.Space.s) {
                ProgressView().controlSize(.small)
                Text("Scanning transcripts…").font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let warning = summary.warning {
            // Never a quiet zero: say the figure is unknown, with the reason in the tooltip.
            HStack(alignment: .top, spacing: UI.Space.xs + UI.Space.xxs) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(UI.textDanger).accessibilityHidden(true)
                Text("Usage unknown: Dashbar can't read this tool's logs. Check for a Dashbar update.").fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: UI.Size.caption))
            .help(warning)
            .accessibilityElement(children: .combine)
            .accessibilityHint(warning)
        } else if !summary.found {
            if let note = service.unknownNote { UnknownUsageNote(text: note) } else { EmptyRow(text: "No transcripts found") }
        } else {
            let usage = summary.period(period)
            VStack(alignment: .leading, spacing: UI.Space.m) {
                headline(usage)
                VStack(alignment: .leading, spacing: UI.Space.xs) {
                    Text(period == .today ? "By hour, last 24 hours · \(Self.sessions(summary.sessions24))" : "By day, last \(period.days) days")
                        .font(.system(size: UI.Size.caption).monospacedDigit()).foregroundStyle(UI.textSecondary)
                    if period == .today {
                        HourBars(points: summary.last24, tint: service.fill)
                    } else {
                        DayBars(points: Array(summary.last14.suffix(period.days)), tint: service.fill, height: 40, stretch: true,
                                label: "\(service.title) tokens by day, last \(period.days) days")
                    }
                }
                // Where the tokens went, then the notes that go with them: quiet captions on one rhythm.
                VStack(alignment: .leading, spacing: UI.Space.xs) {
                    Text(Self.split(usage.totals))
                        .lineLimit(1).minimumScaleFactor(0.9)
                        .help("Input, output, and cache reads and writes, which together make the total")
                    if usage.subagentTokens > 0 { SubagentShare(usage: usage, showCost: showCost) }
                    if let premium = service.premiumRequests, premium.indices.contains(period.rawValue),
                       let line = CopilotUsageText.premiumLine(premium[period.rawValue], period: period) {
                        Text(line).help(service.costNote ?? "")
                    }
                    if let caption = service.caption {
                        Text(caption).fixedSize(horizontal: false, vertical: true)
                    }
                    if let note = service.unknownNote { UnknownUsageNote(text: note) }
                    if showCost && !service.planBilled && usage.totals.total > 0 && !usage.unpriced.isEmpty {
                        Text("No price for \(usage.unpriced.joined(separator: ", ")), so it's left out of the cost")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .font(.system(size: UI.Size.caption).monospacedDigit())
                .foregroundStyle(UI.textSecondary)
                if detailed && !usage.projects.isEmpty {
                    HStack(alignment: .top, spacing: UI.Space.l) {
                        RankList(title: "Workspaces", items: usage.projects, tint: service.fill, showCost: showCost)
                        RankList(title: "Models", items: RankList.shortModels(usage.models), tint: service.fill, showCost: showCost)
                    }
                }
                if service.accounts.count > 1 {
                    RankList(title: "Accounts", items: Self.byAccount(service.accounts, period), tint: service.fill, showCost: showCost)
                }
            }
        }
    }

    /// "153M tokens today" with the estimated cost on the right.
    private func headline(_ usage: PeriodUsage) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: UI.Space.xs) {
            Text(Fmt.tokens(usage.totals.total))
                .font(.system(size: UI.Size.numeral, weight: .semibold, design: .rounded).monospacedDigit()).lineLimit(1)
            Text("tokens \(period.span)").font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                .fixedSize()
            Spacer(minLength: UI.Space.s)
            if showCost && usage.cost > 0 {
                Text(UsageRules.estimate(usage.cost)).font(.system(size: UI.Size.body, weight: .semibold).monospacedDigit())
                Text("at API prices").font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary).fixedSize()
            }
        }
        .help(service.planBilled ? service.costNote ?? "" : showCost ? CostLine.help(note: service.costNote, missing: usage.unpriced) : "")
        .accessibilityElement(children: .combine)
    }

    /// "In 1.2M · Out 640K · Cache read 148M · Cache write 2.9M": the total's parts on one line.
    static func split(_ t: TokenTotals) -> String {
        "In \(Fmt.tokens(t.input)) · Out \(Fmt.tokens(t.output)) · Cache read \(Fmt.tokens(t.cacheRead)) · Cache write \(Fmt.tokens(t.cacheWrite))"
    }

    static func sessions(_ n: Int) -> String { n == 1 ? "1 session" : "\(n) sessions" }

    /// Each account's tokens (and cost) for the period, largest first.
    static func byAccount(_ accounts: [AccountUsage], _ period: UsagePeriod) -> [Ranked] {
        accounts.map { a in
            let usage = a.summary.period(period)
            return Ranked(name: a.label, value: usage.totals.total, cost: usage.cost > 0 ? usage.cost : nil)
        }
        .sorted { ($0.value, $1.name) > ($1.value, $0.name) }
    }
}

/// Tokens by hour over the last 24 hours: the current hour in the tool's colour and earlier ones neutral, as the day
/// bars draw today against earlier days.
struct HourBars: View {
    let points: [HourPoint]
    let tint: Color

    var body: some View {
        let peak = Double(points.map(\.tokens).max() ?? 0)
        Chart(points) { p in
            BarMark(x: .value("Hour", p.date, unit: .hour),
                    yStart: .value("Base", 0),
                    yEnd: .value("Tokens", max(Double(p.tokens), peak * 0.035)))
                .foregroundStyle(p.tokens == 0 ? Color.primary.opacity(0.1) : (p.isNow ? tint : UI.dataPast))
                .cornerRadius(2)
        }
        .chartYScale(domain: 0...max(peak, 1))
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                AxisValueLabel(format: .dateTime.hour(.defaultDigits(amPM: .abbreviated))).font(.system(size: UI.Size.micro))
            }
        }
        .frame(height: 56)
        .accessibilityLabel("Tokens by hour, last 24 hours")
    }
}

/// The period's estimated cost at API list prices. Neutral on purpose: it is an estimate, not a bill or a warning.
enum CostLine {
    static let showKey = "showCost"

    /// The tooltip on every cost figure.
    static func help(note: String?, missing: [String]) -> String {
        "An estimate of what these tokens would cost on the pay-as-you-go API, at list prices from \(Pricing.asOf). "
            + "On a Claude, ChatGPT or Google AI plan you pay the plan's price, not this."
            + (missing.isEmpty ? "" : " Usage on models without a known price is left out.")
            + (note.map { " " + $0 } ?? "")
    }
}

struct ExperimentalBadge: View {
    var text = "Experimental"
    var body: some View {
        Text(text).font(.system(size: UI.Size.micro, weight: .semibold))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
            .foregroundStyle(UI.textSecondary)
    }
}

/// "Of which subagents 41M · ≈ $12 · 27%": their share, already inside the totals above.
struct SubagentShare: View {
    let usage: PeriodUsage
    let showCost: Bool

    var body: some View {
        let share = Int((Double(usage.subagentTokens) / Double(max(usage.totals.total, 1)) * 100).rounded())
        HStack(spacing: UI.Space.xs + UI.Space.xxs) {
            Image(systemName: "arrow.triangle.branch").font(.system(size: UI.Size.micro, weight: .semibold)).accessibilityHidden(true)
            Text(([("Of which subagents " + Fmt.tokens(usage.subagentTokens)),
                   showCost && usage.subagentCost > 0 ? UsageRules.estimate(usage.subagentCost) : nil,
                   "\(share)%"] as [String?]).compactMap { $0 }.joined(separator: " · "))
                .monospacedDigit()
            Spacer(minLength: 0)
        }
        .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
        .help("Tokens used by subagents (Agent and Task tool runs). They are part of the totals above, counted once, "
              + "in the project each subagent worked in.")
        .accessibilityElement(children: .combine)
    }
}

struct RankList: View {
    /// Models under their short names (`Fmt.shortModel`). Names that become the same ("… (Thinking)" and the plain
    /// one) are added together, largest first, so a row is never listed twice.
    static func shortModels(_ items: [Ranked]) -> [Ranked] {
        var order: [String] = []
        var merged: [String: (value: Int, cost: Double?)] = [:]
        for item in items {
            let name = Fmt.shortModel(item.name)
            if let m = merged[name] {
                let cost: Double? = (m.cost == nil && item.cost == nil) ? nil : (m.cost ?? 0) + (item.cost ?? 0)
                merged[name] = (m.value + item.value, cost)
            } else {
                order.append(name)
                merged[name] = (item.value, item.cost)
            }
        }
        return order.map { Ranked(name: $0, value: merged[$0]!.value, cost: merged[$0]!.cost) }.sorted { $0.value > $1.value }
    }

    let title: String
    let items: [Ranked]
    let tint: Color
    var showCost = false
    var body: some View {
        let maxV = Double(items.first?.value ?? 1)
        VStack(alignment: .leading, spacing: UI.Space.xs) {
            Text(title).font(.system(size: UI.Size.caption, weight: .semibold)).foregroundStyle(UI.textSecondary)
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: UI.Space.xxs) {
                    HStack {
                        Text(item.name).font(.system(size: UI.Size.caption)).lineLimit(1)
                            .minimumScaleFactor(0.85).truncationMode(.middle).help(item.name)
                        Spacer(minLength: UI.Space.xs)
                        Text(Fmt.tokens(item.value) + (showCost ? item.cost.map { " \u{00B7} " + UsageRules.estimate($0) } ?? "" : ""))
                            .font(.system(size: UI.Size.caption).monospacedDigit()).foregroundStyle(UI.textSecondary)
                            .fixedSize()
                    }
                    GeometryReader { g in
                        Capsule().fill(tint.opacity(0.6))
                            .frame(width: max(3, g.size.width * Double(item.value) / max(maxV, 1)))
                    }
                    .frame(height: 3)
                    .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)   // one stop: the name with its figure
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LimitBar: View {
    let limit: RateLimit
    let tint: Color
    /// The weekly series' readings behind today's share (`Store.shareHistory`); nil for a row without one.
    var samples: [PlanHistory.Sample]? = nil
    /// The countdown, the pace line and the mark follow the clock, not the reading: a limit can sit at the same percent
    /// for hours, and nothing else would redraw the row (issue #3). Same 30-second tick as the Overview's plan strip.
    var body: some View {
        SurfaceClock(by: 30) { ctx in row(now: ctx.date) }
    }

    private func row(now: Date) -> some View {
        let used = min(max(limit.usedPercent, 0), 100)
        let pace = limit.pace(now: now)
        // A weekly row shows today's share instead of the even pace: its tick and its caption.
        let share = samples.flatMap { TodayShare.compute(limit, samples: $0, now: now) }
        // The even-pace mark only where there's a pace reading to go with it (never on a row whose caption is hidden).
        let mark = share == nil ? limit.paceMark(now: now) : nil
        let fillState = Self.fillState(used: used, pace: pace)
        return VStack(alignment: .leading, spacing: UI.Space.xxs) {
            // Name and reset on one line, the percentage at the right; then the bar, then its caption.
            HStack(alignment: .firstTextBaseline, spacing: UI.Space.s) {
                Text(limit.label).font(.system(size: UI.Size.body, weight: .semibold))
                if let r = limit.resetsAt {
                    Text(Fmt.resets(r, now: now))
                        .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                } else if let credits = limit.credits {
                    Text(credits.text)
                        .font(.system(size: UI.Size.caption).monospacedDigit()).foregroundStyle(UI.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: UI.Space.s)
                Text(Fmt.usedPercent(limit.usedPercent))
                    .font(.system(size: UI.Size.body, weight: .semibold).monospacedDigit())
                    .foregroundStyle(used >= 90 ? UI.textDanger : Color.primary)
                    .fixedSize()
            }
            .lineLimit(1)
            .padding(.bottom, UI.Space.xxs)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(UI.track).frame(height: 6)
                    // Drawn from the figure as shown, so "0% used" draws nothing and "1% used" a sliver.
                    let width = Meter.width(Self.shownFraction(limit.usedPercent), in: g.size.width, minimum: 3)
                    if let share, fillState == .normal, share.usedToday > 0 {
                        // Up to midnight in the fill colour, today's part lighter. Amber or red draw whole, as before.
                        ZStack(alignment: .leading) {
                            Rectangle().fill(tint.opacity(TodayShareKey.todayOpacity))
                            Rectangle().fill(tint).frame(width: min(width, g.size.width * share.startOfDay / 100))
                        }
                        .frame(width: width, height: 6)
                        .clipShape(Capsule())
                    } else {
                        Capsule().fill(Self.fill(used: used, pace: pace, tint: tint))
                            .frame(width: width, height: 6)
                    }
                    // Where usage would be if spread evenly over the window, or where today's share ends.
                    if let at = share?.mark ?? mark {
                        Capsule().fill(share == nil ? PaceKey.color : TodayShareKey.color)
                            .frame(width: 2, height: 10)
                            .offset(x: min(g.size.width - 2, max(0, g.size.width * at / 100 - 1)))
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 10)
            if let share {
                Text(share.caption(pace: pace, now: now))
                    .font(.system(size: UI.Size.caption))
                    .foregroundStyle(pace.map(Self.color) ?? UI.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            } else if let pace {
                Text(Self.text(pace))
                    .font(.system(size: UI.Size.caption))
                    .foregroundStyle(Self.color(pace))
            }
        }
        .help(([share?.help, mark.map { "The mark shows where an even pace would be by now: \(Int($0.rounded()))% used." },
                Self.sourceNote(limit)] as [String?]).compactMap { $0 }.joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel(share: share, pace: pace, now: now))
        .accessibilityValue(mark.map { "Even pace would be \(Int($0.rounded())) percent by now" } ?? "")
        .accessibilityHint(Self.sourceNote(limit) ?? "")
    }

    private func spokenLabel(share: TodayShare?, pace: RateLimit.Pace?, now: Date) -> String {
        var label = "\(limit.label) limit, \(Int(max(0, limit.usedPercent).rounded())) percent used"
        if let credits = limit.credits { label += ", " + credits.text }
        if let share {
            label += ". " + share.spoken
            if let pace { label += ", " + TodayShare.paceTail(pace, now: now) }
        } else if let pace {
            label += ". " + Self.text(pace)
        }
        return label
    }

    /// The share the fill draws: the percentage as the row prints it, so the bar and the figure agree.
    static func shownFraction(_ usedPercent: Double) -> Double {
        Double(Int(min(max(usedPercent, 0), 100).rounded())) / 100
    }

    /// The fill follows the colour rules: red once a limit is (nearly) used up, amber while it's on course to run
    /// out before it resets, otherwise the agent's own colour.
    static func fill(used: Double, pace: RateLimit.Pace?, tint: Color) -> Color {
        switch fillState(used: used, pace: pace) {
        case .problem: return UI.textDanger
        case .attention: return UI.attention
        case .normal: return tint
        }
    }

    enum FillState: Equatable { case normal, attention, problem }

    static func fillState(used: Double, pace: RateLimit.Pace?) -> FillState {
        if used >= 90 || pace == .usedUp { return .problem }
        if case .runsOut? = pace { return .attention }
        return .normal
    }

    /// The provider's own name for a limit whose label was made from it: "Reported as gemini-argon-wtu-weekly".
    static func sourceNote(_ limit: RateLimit) -> String? {
        limit.source.map { "Reported as \($0)" }
    }

    /// A forecast of running out is a heads-up (amber); only a limit that's actually used up is a problem (red).
    static func color(_ pace: RateLimit.Pace) -> Color {
        switch pace {
        case .usedUp: return UI.textDanger
        case .runsOut: return UI.textAttention
        case .under, .onPace: return UI.textSecondary
        }
    }

    static func text(_ pace: RateLimit.Pace) -> String {
        switch pace {
        case .under: return "At this rate, plenty left when it resets"
        case .onPace: return "At this rate, lasts until it resets"
        case .usedUp: return "Used up until it resets"
        case .runsOut(let date):
            let when = Calendar.current.isDateInToday(date)
                ? "at " + date.formatted(date: .omitted, time: .shortened)
                : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
            return "At this rate, runs out \(when)"
        }
    }
}

/// One tool's limit rows. In a list of more than three, two or more at 0% used fold into a quiet "N more at 0%" line that opens to show them, so the
/// card leads with the limits in use; the tightest limit always keeps its row (`RateLimit.fold`).
struct LimitList: View {
    let limits: [RateLimit]
    let tint: Color
    /// Each weekly row's readings, by label, for its today's share (`Store.shareHistory`).
    var history: [String: [PlanHistory.Sample]] = [:]
    @State private var expanded = false

    var body: some View {
        let fold = RateLimit.fold(limits)
        // Rows sit apart from each other while each pace caption stays tight under its own bar.
        VStack(alignment: .leading, spacing: UI.Space.m) {
            ForEach(expanded ? limits : fold.shown) { LimitBar(limit: $0, tint: tint, samples: history[$0.label]) }
            if !fold.folded.isEmpty {
                Button { expanded.toggle() } label: {
                    HStack(spacing: 3) {
                        Text(expanded ? "Show fewer" : "\(fold.folded.count) more at 0%")
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: UI.Size.micro - 1, weight: .semibold))
                    }
                    .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .help(expanded ? "Hide the limits at 0% used" : fold.folded.map(\.label).joined(separator: ", "))
            }
        }
    }
}

/// The key to the mark on limit bars: a tick, then "even pace". Shown once on the Usage tab (`LimitsKey`), under the first limits that draw it.
struct PaceKey: View {
    static let color = Color.primary.opacity(0.55)
    var body: some View {
        HStack(spacing: UI.Space.xs) {
            Capsule().fill(Self.color).frame(width: 2, height: 9)
            Text("even pace").font(.system(size: UI.Size.micro)).foregroundStyle(UI.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("The tick on each bar marks an even pace")
        .help("The tick on a bar shows where usage would be by now if it were spread evenly until the reset.")
    }
}

/// The key to the today's share tick on weekly bars. Shown beside the even-pace key when a bar draws it.
struct TodayShareKey: View {
    /// Full text colour, so it reads apart from the even-pace mark's grey (`PaceKey.color`).
    static let color = Color.primary
    /// Today's part of a weekly bar's fill: lighter than the rest, still clear on the dark track.
    static let todayOpacity = 0.5
    var body: some View {
        HStack(spacing: UI.Space.xs) {
            Capsule().fill(Self.color).frame(width: 2, height: 9)
            Text("today's share").font(.system(size: UI.Size.micro)).foregroundStyle(UI.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("The tick on a weekly bar marks how far today's share goes")
        .help("On a weekly bar, the tick shows how far today's share goes: what was left at midnight, spread evenly over the days until it resets. The lighter part of the fill is what today has used.")
    }
}

// MARK: - Plan limits (inside each tool's card)

/// Wording shared by the Usage cards and the Overview's plan limits strip.
enum PlanLimitsText {
    /// Under limits kept from an earlier reading: "Updated 2m ago · trying again in 3m".
    static func staleLine(fetched: Date, retryAt: Date?, now: Date) -> String {
        let updated = "Updated \(Fmt.ago(fetched, now: now)) ago"
        guard let retryAt else { return updated }
        return updated + (retryAt > now ? " · trying again in \(countdown(retryAt.timeIntervalSince(now)))" : " · refreshing…")
    }

    /// "45s" under a minute, then the usual "4m", "1h 5m".
    static func countdown(_ seconds: TimeInterval) -> String {
        seconds < 60 ? "\(max(1, Int(seconds.rounded(.up))))s" : Fmt.duration(seconds)
    }
}

/// A tool's plan limit rows in its Usage card, with the notes that go with them: setup, problems, the reading's age.
/// With more than one account, each account's rows sit under its name.
struct ServiceLimits: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var antigravity = AntigravitySettings.shared
    let service: ServiceUsage

    /// Whether `body` draws anything for this tool, so its card knows whether it has a limits group at all.
    @MainActor static func shows(_ service: ServiceUsage, store: Store, antigravityInstalled: Bool) -> Bool {
        switch service.service {
        case .claude: return true
        case .codex: return !store.codexAccountLimits.isEmpty || store.codex.found
        case .google: return store.antigravityLimits != nil || antigravityInstalled
        case .opencode, .copilot: return false
        }
    }

    var body: some View {
        switch service.service {
        case .claude:
            VStack(alignment: .leading, spacing: UI.Space.l) {
                ClaudeLimitsSection()
                ForEach(store.claudeAccountLimits) { ClaudeAccountLimitsView(account: $0) }
            }
        case .codex:
            if !store.codexAccountLimits.isEmpty {
                VStack(alignment: .leading, spacing: UI.Space.l) {
                    ForEach(store.codexAccountLimits) { CodexLimitsSection(label: $0.label, limits: $0.limits, history: store.shareHistory(codexAccount: $0)) }
                }
            } else if store.codex.found {
                CodexLimitsSection(label: nil, limits: store.codexLimits, history: store.shareHistory(store.codexLimits, provider: .codex, account: nil))
            }
        case .google:
            // Only for someone with the Antigravity CLI's bridge added, or a reading it left.
            if store.antigravityLimits != nil || antigravity.status.isInstalled {
                // Under "Antigravity · Gemini CLI" the rows say whose limits they are; an Antigravity card already does.
                AntigravityLimitsBlock(limits: store.antigravityLimits, connected: antigravity.status.isInstalled,
                                       showsHeader: !GoogleUsage.isAntigravityAlone(service.name))
            }
        case .opencode:
            EmptyView()   // no plan limits: opencode runs on the user's own providers
        case .copilot:
            EmptyView()   // its premium-request allowance is only on GitHub, which Dashbar doesn't ask
        }
    }
}

/// An account's name over its limit rows, with more than one account: "Work · Max 5x".
struct LimitsSubheader: View {
    let text: String
    var badge: String? = nil
    var busy = false

    var body: some View {
        HStack(spacing: UI.Space.xs + UI.Space.xxs) {
            Text(text).font(.system(size: UI.Size.emphasis, weight: .semibold)).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            if let badge { ExperimentalBadge(text: badge) }
            Spacer(minLength: 4)
            if busy { ProgressView().controlSize(.mini) }
        }
    }
}

/// Claude's limits (the default account's), or why there are none yet.
struct ClaudeLimitsSection: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: UI.cardStack) {
            // With one account the card's title names the plan and carries the badge; with more, the account does.
            if let label = store.claudePlanLabel {
                let experimental = store.claudePlan.map { $0.source == .endpoint } ?? (!settings.claudeStatusLine && settings.claudeLimits)
                LimitsSubheader(text: ([label, store.claudePlan?.plan] as [String?]).compactMap { $0 }.joined(separator: " · "),
                                badge: settings.showsClaudeLimits && experimental ? "Experimental" : nil,
                                busy: settings.claudeLimits && store.claudePlanLoading)
            }
            content
        }
    }

    @ViewBuilder private var content: some View {
        if !settings.showsClaudeLimits {
            HStack(alignment: .firstTextBaseline) {
                Text("Claude doesn't save plan limits on your Mac. Dashbar can read them from Claude Code's status line.")
                    .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                SettingsButton(tab: .claudeLimits) { Text("Settings…") }
                    .help("Opens Settings at Integrations, where Claude plan limits are set up")
                    .buttonStyle(.link).font(.system(size: UI.Size.caption, weight: .medium))
            }
        } else if let problem = store.claudePlan?.problem {
            // A temporary wait (rate limited, server trouble, offline) gets a quiet clock and a countdown under
            // the message; a problem the user has to fix keeps the red triangle and its action on the right.
            let waiting = store.claudePlan?.transient == true
            HStack(alignment: .top, spacing: UI.Space.xs + UI.Space.xxs) {
                Image(systemName: waiting ? "clock" : "exclamationmark.triangle.fill")
                    .foregroundStyle(waiting ? AnyShapeStyle(UI.textSecondary) : AnyShapeStyle(UI.textDanger))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(problem).fixedSize(horizontal: false, vertical: true)
                    if waiting, let retryAt = store.claudePlanRetryAt {
                        SurfaceClock(by: 1) { ctx in
                            Text(retryAt > ctx.date ? "Trying again in \(PlanLimitsText.countdown(retryAt.timeIntervalSince(ctx.date)))"
                                                    : "Trying again…")
                                .monospacedDigit().foregroundStyle(UI.textSecondary)
                        }
                    }
                }
                .font(.system(size: UI.Size.caption))
                Spacer(minLength: 4)
                if store.claudeSigningIn {
                    HStack(spacing: UI.Space.xs) { ProgressView().controlSize(.mini); Text("Refreshing…").font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary) }
                } else if store.claudePlan?.needsSignIn == true {
                    Button("Refresh") { store.refreshClaudeSignIn() }
                        .buttonStyle(.link).font(.system(size: UI.Size.caption, weight: .medium))
                        .help("Runs Claude Code once in the background, which refreshes its sign-in. Uses a few thousand tokens.")
                } else if !waiting {
                    Button("Retry") { store.refreshClaudePlan(force: true) }
                        .buttonStyle(.link).font(.system(size: UI.Size.caption, weight: .medium))
                }
            }
        } else if let limits = store.claudePlan?.limits, !limits.isEmpty {
            LimitList(limits: limits, tint: UI.claudeFill, history: store.shareHistory(limits, provider: .claude, account: nil))
            if let stale = store.claudePlan?.stale, let fetched = store.claudePlan?.fetchedAt {
                // Worked out live, so "2m ago" keeps counting and the countdown says when it will refresh.
                SurfaceClock(by: 1) { ctx in
                    HStack(spacing: UI.Space.xs + UI.Space.xxs) {
                        Image(systemName: "clock").accessibilityHidden(true)
                        Text(PlanLimitsText.staleLine(fetched: fetched, retryAt: store.claudePlanRetryAt, now: ctx.date))
                            .monospacedDigit().lineLimit(1)
                    }
                }
                .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                .help(stale.explanation)
            } else if store.claudePlan?.source == .statusLine, let fetched = store.claudePlan?.fetchedAt {
                SurfaceClock(by: 30) { ctx in
                    if let line = ClaudeStatusLine.ageLine(writtenAt: fetched, now: ctx.date) {
                        HStack(spacing: UI.Space.xs + UI.Space.xxs) {
                            Image(systemName: "clock").accessibilityHidden(true)
                            Text(line).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                    }
                }
            }
        } else if settings.claudeStatusLine && !store.claudePlanLoading {
            Text("Limits appear after your next Claude Code reply.")
                .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Loading plan limits…").font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
        }
    }
}

/// One Codex account's limits; `label` names the account when there is more than one.
struct CodexLimitsSection: View {
    let label: String?
    let limits: [RateLimit]
    var history: [String: [PlanHistory.Sample]] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: UI.cardStack) {
            if let label { LimitsSubheader(text: label) }
            if limits.isEmpty {
                Text("Codex hasn't reported limits yet. They appear after your next Codex session.")
                    .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LimitList(limits: limits, tint: UI.codex, history: history)
            }
        }
    }
}

/// Another Claude Code account's limits, from its own status line bridge (Settings → Accounts adds it).
struct ClaudeAccountLimitsView: View {
    @EnvironmentObject var store: Store
    let account: AccountLimits

    var body: some View {
        VStack(alignment: .leading, spacing: UI.cardStack) {
            LimitsSubheader(text: ([account.label, account.plan] as [String?]).compactMap { $0 }.joined(separator: " · "))
            if let problem = account.problem {
                HStack(alignment: .top, spacing: UI.Space.xs + UI.Space.xxs) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(UI.textDanger).accessibilityHidden(true)
                    Text(problem).fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: UI.Size.caption))
            } else if !account.limits.isEmpty {
                LimitList(limits: account.limits, tint: UI.claudeFill, history: store.shareHistory(claudeAccount: account))
                if let fetched = account.fetchedAt {
                    SurfaceClock(by: 30) { ctx in
                        if let line = ClaudeStatusLine.ageLine(writtenAt: fetched, now: ctx.date) {
                            HStack(spacing: UI.Space.xs + UI.Space.xxs) {
                                Image(systemName: "clock").accessibilityHidden(true)
                                Text(line).fixedSize(horizontal: false, vertical: true)
                            }
                            .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                        }
                    }
                }
            } else if account.connected {
                Text("Limits appear after this account's next Claude Code reply.")
                    .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text("Add Dashbar to this account's status line to see its limits.")
                        .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    SettingsButton(tab: .otherAccounts) { Text("Settings…") }
                        .buttonStyle(.link).font(.system(size: UI.Size.caption, weight: .medium))
                }
            }
        }
    }
}

/// Wording for GitHub Copilot CLI's Usage card.
enum CopilotUsageText {
    static let caption = "Updated as Copilot works; totals are confirmed when a session ends."
    /// In its Today fold, why there is no cost (the whole story is `costNote`, its tooltip).
    static let noCost = "No cost: GitHub Copilot is billed by plan, and its quota needs GitHub's API."
    static let costNote = "GitHub Copilot is billed by your plan's premium requests, not by token, so Dashbar shows no cost "
        + "for it. Tokens come from each model call as Copilot logs it, replaced by the session's own totals when it ends. Premium requests are Copilot's own count, saved when each session ends. Your plan's allowance is only on GitHub."

    /// "12 premium requests today", "1 premium request in 7 days", "2.5 premium requests …". Nil for none: Copilot
    /// saves the count only when a session ends, so mid-session a zero means "not known yet", never "none used".
    static func premiumLine(_ n: Double, period: UsagePeriod) -> String? {
        guard n > 0 else { return nil }
        let figure = n == n.rounded() ? String(Int(n)) : String(format: "%.1f", n)
        return "\(figure) premium request\(n == 1 ? "" : "s") \(period.span)"
    }

    /// Nil with none.
    static func unknown(_ sessions: Int) -> String? {
        guard sessions > 0 else { return nil }
        return sessions == 1
            ? "Usage unknown for 1 session: Copilot saved no event log for it."
            : "Usage unknown for \(sessions) sessions: Copilot saved no event log for them."
    }
}

/// A line saying some usage can't be known, never a quiet zero.
struct UnknownUsageNote: View {
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: UI.Space.xs + UI.Space.xxs) {
            Image(systemName: "questionmark.circle").foregroundStyle(UI.textSecondary).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: UI.Size.caption))
        .foregroundStyle(UI.textSecondary)
        .accessibilityElement(children: .combine)
    }
}

/// Wording for opencode's Usage card.
enum OpenCodeUsageText {
    static let costNote = "OpenCode's own cost is used where it recorded one; otherwise list prices, and models without a known price are left out."
}

// MARK: - Usage in the panel (Instrument)
//
// The panel's Usage tab: the readout fixed above the scroll (`UsageReadout`) with the range row under it (Today, 7d,
// 14d: `UsageRangeControl`, the same stored choice as the window's picker), then one block per tool, split by
// hairlines, in `UsageRules.order`: a heading row, a runway per plan limit, and one "Today" row ("Last 7 days" for a
// longer range) that folds everything about the range (`UsageTodayFold`). The runways never follow the range. One
// tool's row is open at a time. A tool with no limits block carries its row in its heading row; a tool unused in the
// range folds to its heading. With more than one account, each account is a block
// of its own, labelled. The window's page is `UsagePage`.

private typealias IU = UI.Instrument

/// The verdict each runway showed last, so a held "runs out" waits out the margin instead of flipping on one reading
/// (`RunwayModel.make(previous:)`). Shared by the readout and the list, which ask with the same inputs.
@MainActor final class UsageVerdictMemory {
    static let shared = UsageVerdictMemory()
    private var last: [String: RunwayModel.Verdict] = [:]

    func model(_ key: String, limit: RateLimit, readings: [PlanHistory.Sample], now: Date, staleSince: Date?) -> RunwayModel? {
        let m = RunwayModel.make(limit: limit, readings: readings, now: now, previous: last[key], staleSince: staleSince)
        last[key] = m?.verdict
        return m
    }
}

/// One limit under a tool's heading: a runway where it has a window, today's plain form where it doesn't.
struct UsageLimitRow: Identifiable {
    let id: String
    let limit: RateLimit
    /// "5-hour", "Weekly", "Gemini · Weekly".
    let label: String
    let model: RunwayModel?
    /// Today's share of a weekly limit, shown in the tool's Today fold.
    let share: TodayShare?
}

/// One block on the panel's Usage tab: a tool, or one account of it.
struct UsageBlock: Identifiable {
    /// What explains the block's limits, and the lines that go with them.
    enum Limits {
        /// No plan limits at all (OpenCode, GitHub Copilot).
        case none
        /// The default Claude account's.
        case claude
        case claudeAccount(AccountLimits)
        case codex
        case google
    }

    static let codexWaiting = "Codex hasn't reported limits yet. They appear after your next Codex session."

    let id: String
    let service: ServiceUsage
    let tool: InstrumentTool
    /// The account's name, with more than one account.
    var account: String? = nil
    var plan: String? = nil
    var badge: String? = nil
    var busy = false
    var kind: Limits = .none
    var rows: [UsageLimitRow] = []
    /// The day this block's Today row tells.
    let summary: UsageSummary
    /// Nothing today, no limits, nothing to say: the heading alone.
    var idle = false
    /// Why there are no limits, in the heading's tooltip, when that isn't worth a line of its own.
    var note: String? = nil

    /// No limits block: the heading row carries the Today row.
    var inline: Bool {
        if idle { return true }
        if case .none = kind { return rows.isEmpty }
        return false
    }

    /// The range its row and fold tell (the tab's range control). Its limits never follow it.
    var period: UsagePeriod = .today

    /// The Today row opens: there are figures to show.
    var opens: Bool { !idle && !service.loading && summary.found && summary.warning == nil }

    /// The range's figures.
    var usage: PeriodUsage { summary.period(period) }
}

extension UsagePeriod {
    /// `DASHBAR_USAGE_RANGE=today|7d|14d` picks the Usage range in a `--demo` render, in memory only (nothing saved).
    static var demo: UsagePeriod? {
        guard CommandLine.arguments.contains("--demo"),
              let raw = ProcessInfo.processInfo.environment["DASHBAR_USAGE_RANGE"]?.lowercased() else { return nil }
        return allCases.first { $0.short.lowercased() == raw }
    }

    /// The range the Usage tab shows: the saved choice, or the demo's.
    static func shown(_ raw: Int) -> UsagePeriod { demo ?? UsagePeriod(rawValue: raw) ?? .today }
}

@MainActor enum UsagePanelModel {
    /// The tab's blocks, in order, with each limit's runway as of `now`.
    /// The range orders the tools and folds the idle ones, as the cards did; the runways stay the current window.
    static func blocks(store: Store, settings: AppSettings, antigravityInstalled: Bool, period: UsagePeriod = .today,
                       now: Date) -> [UsageBlock] {
        let services = store.usageServices(settings: settings, antigravityInstalled: antigravityInstalled)
        let digests = UsageRules.order(services.map { $0.digest(period) }, now: now)
        return digests.flatMap { d -> [UsageBlock] in
            guard let s = services.first(where: { $0.service == d.service }) else { return [] }
            return blocks(for: s, idle: UsageRules.isIdle(d), store: store, settings: settings,
                          antigravityInstalled: antigravityInstalled, now: now)
                .map { var b = $0; b.period = period; return b }
        }
    }

    private static func rows(_ limits: [RateLimit], key: String, provider: PlanHistory.Provider, account: String?,
                             labels: [String]? = nil, staleSince: Date? = nil, store: Store, now: Date) -> [UsageLimitRow] {
        limits.enumerated().map { i, l in
            let label = labels?[i] ?? l.label
            let kind = PlanHistory.kind(of: l)
            let readings = kind.map { store.planHistory.current(PlanHistory.Series(provider, $0, account: account), now: now) } ?? []
            let id = key + "|" + label
            let share = kind == .weekly && TodayShare.applies(to: l)
                ? TodayShare.compute(l, samples: store.planHistory.samples(of: PlanHistory.Series(provider, .weekly, account: account)), now: now)
                : nil
            return UsageLimitRow(id: id, limit: l, label: label,
                                 model: UsageVerdictMemory.shared.model(id, limit: l, readings: readings, now: now, staleSince: staleSince),
                                 share: share)
        }
    }

    /// An account's day, by its label; with no record of it, an empty day (never another account's figures).
    private static func usage(_ label: String?, in accounts: [AccountUsage], fallback: UsageSummary) -> UsageSummary {
        guard let label, !accounts.isEmpty else { return fallback }
        return accounts.first { $0.label == label }?.summary ?? UsageSummary(found: fallback.found)
    }

    private static func blocks(for s: ServiceUsage, idle: Bool, store: Store, settings: AppSettings,
                               antigravityInstalled: Bool, now: Date) -> [UsageBlock] {
        switch s.service {
        case .claude:
            let plan = store.claudePlan
            let stale = plan?.stale != nil ? plan?.fetchedAt : nil
            let defaultRows = settings.showsClaudeLimits && plan?.problem == nil
                ? rows(plan?.limits ?? [], key: "claude", provider: .claude, account: nil, staleSince: stale, store: store, now: now) : []
            // Something to say about Claude's limits: rows, a setup step, a problem, a reading on its way. With nothing
            // (no limits reported and none loading) the heading carries its Today row, with no empty frame.
            let says = !defaultRows.isEmpty || !settings.showsClaudeLimits || plan?.problem != nil || store.claudePlanLoading
                || settings.claudeStatusLine
            let multi = store.claudePlanLabel != nil || !store.claudeAccountLimits.isEmpty
            guard multi else {
                return [UsageBlock(id: "claude", service: s, tool: .claude, plan: s.plan, badge: says ? s.badge : nil, busy: s.busy,
                                   kind: says ? .claude : .none, rows: defaultRows, summary: s.summary, idle: idle)]
            }
            let experimental = plan.map { $0.source == .endpoint } ?? (!settings.claudeStatusLine && settings.claudeLimits)
            var out = [UsageBlock(id: "claude", service: s, tool: .claude, account: store.claudePlanLabel, plan: plan?.plan,
                                  badge: says && settings.showsClaudeLimits && experimental ? "Experimental" : nil,
                                  busy: settings.claudeLimits && store.claudePlanLoading, kind: says ? .claude : .none, rows: defaultRows,
                                  summary: usage(store.claudePlanLabel, in: s.accounts, fallback: s.summary))]
            for a in store.claudeAccountLimits {
                let key = "claude:" + a.path
                out.append(UsageBlock(id: key, service: s, tool: .claude, account: a.label, plan: a.plan, kind: .claudeAccount(a),
                                      rows: a.problem == nil ? rows(a.limits, key: key, provider: .claude, account: AgentAccounts.hash(a.path), store: store, now: now) : [],
                                      summary: usage(a.label, in: s.accounts, fallback: s.summary)))
            }
            return out
        case .codex:
            if !store.codexAccountLimits.isEmpty {
                let keys = store.historyAccounts(.codex)
                return store.codexAccountLimits.map { a in
                    let key = "codex:" + a.path
                    return UsageBlock(id: key, service: s, tool: .codex, account: a.label, kind: a.limits.isEmpty ? .none : .codex,
                                      rows: rows(a.limits, key: key, provider: .codex, account: keys.first { $0.label == a.label }?.key, store: store, now: now),
                                      summary: usage(a.label, in: s.accounts, fallback: s.summary), idle: idle,
                                      note: a.limits.isEmpty ? UsageBlock.codexWaiting : nil)
                }
            }
            // No limits reported yet: heading and Today row only, the reason in the heading's tooltip.
            let empty = store.codexLimits.isEmpty
            return [UsageBlock(id: "codex", service: s, tool: .codex, kind: empty ? .none : .codex,
                               rows: rows(store.codexLimits, key: "codex", provider: .codex, account: nil, store: store, now: now),
                               summary: s.summary, idle: idle, note: empty && store.codex.found ? UsageBlock.codexWaiting : nil)]
        case .google:
            var r: [UsageLimitRow] = []
            if let ag = store.antigravityLimits, ag.problem == nil {
                for g in ag.groups {
                    r += rows(g.limits, key: "google:" + g.key, provider: .antigravity, account: AntigravityLimits.historyKey(g.key),
                              labels: g.limits.map { ag.shownLabel($0, in: g) }, store: store, now: now)
                }
            }
            let shows = store.antigravityLimits != nil || antigravityInstalled
            // Every block's heading is one line: name, account, plan. Antigravity's plan tier joins it here too, where
            // the card is also Gemini CLI's (no second heading line).
            return [UsageBlock(id: "google", service: s, tool: .google, plan: s.plan ?? store.antigravityLimits?.planTier,
                               kind: shows ? .google : .none, rows: r, summary: s.summary, idle: idle)]
        case .opencode:
            return [UsageBlock(id: "opencode", service: s, tool: .opencode, summary: s.summary, idle: idle)]
        case .copilot:
            return [UsageBlock(id: "copilot", service: s, tool: .copilot, summary: s.summary, idle: idle)]
        }
    }

    /// Whose limits the readout's sentence names ("Claude's 5-hour runs out early").
    private static func limitOwner(_ tool: InstrumentTool) -> String {
        tool.name
    }

    /// The readout, from the same runways the list draws.
    static func readout(store: Store, settings: AppSettings, antigravityInstalled: Bool, showCost: Bool,
                        period: UsagePeriod = .today, page: Bool = false, now: Date) -> Readout {
        let services = store.usageServices(settings: settings, antigravityInstalled: antigravityInstalled)
        let limits = blocks(store: store, settings: settings, antigravityInstalled: antigravityInstalled, period: period, now: now).flatMap { b in
            b.rows.compactMap { r in
                // The window's own name ("Weekly", not "Gemini · Weekly"), so the sentence stays short.
                r.model.map { ReadoutRules.UsageInput.Limit(tool: limitOwner(b.tool), window: r.limit.label, verdict: $0.verdict, resetsAt: r.limit.resetsAt) }
            }
        }
        let tools = services.map { s -> UsageRules.ToolToday in
            let range = s.summary.period(period)
            guard s.summary.found else { return UsageRules.ToolToday(name: tool(s.service).name) }
            return UsageRules.ToolToday(name: tool(s.service).name, tokens: range.totals.total, cost: s.planBilled ? 0 : range.cost,
                                        sessions: s.summary.sessionsToday, subagentTokens: range.subagentTokens,
                                        hours: s.summary.last24, days: s.summary.last14)
        }
        let input = UsageRules.readoutInput(tools: tools, limits: limits, showCost: showCost, now: now, period: period)
        return page ? ReadoutRules.usagePage(input, now: now) : ReadoutRules.usage(input, now: now)
    }

    static func tool(_ s: UsageRules.Service) -> InstrumentTool {
        switch s {
        case .claude: return .claude
        case .codex: return .codex
        case .google: return .google
        case .opencode: return .opencode
        case .copilot: return .copilot
        }
    }
}

/// The Usage tab's readout, held above the scroll: the sentence, the range's tokens, and cost, sessions, subagents and
/// the busiest hour (for a longer range: per day and the busiest day); then the range control's row.
struct UsageReadout: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var antigravity = AntigravitySettings.shared
    @AppStorage(CostLine.showKey) private var showCost = true
    /// The range, shared with the window's Usage page (`UsageTab`) and the list below.
    @AppStorage(UsagePeriod.storageKey) private var periodRaw = UsagePeriod.today.rawValue

    var body: some View {
        let period = UsagePeriod.shown(periodRaw)
        VStack(spacing: 0) {
            SurfaceClock(by: 30) { ctx in
                let r = UsagePanelModel.readout(store: store, settings: settings, antigravityInstalled: antigravity.status.isInstalled,
                                                showCost: showCost, period: period, now: ctx.date)
                RulesReadout(readout: r, notes: .dropped, hairline: false)
            }
            // "Tokens and cost for" with the range at the right, on a hairline row of its own above the first tool (a
            // group heading's height). With Claude, Codex and one grey tool the tab stays within 700. The chosen range's
            // underline sits on the first tool's hairline, as the tab bar's does on its own.
            HStack(spacing: IU.Step.s8) {
                Text(UsageRules.rangeLabel).font(IU.Font.l2).foregroundStyle(IU.text3).lineLimit(1)
                    .accessibilityHidden(true)
                Spacer(minLength: IU.Step.s8)
                UsageRangeControl(selection: Binding(get: { period }, set: { periodRaw = $0.rawValue }))
            }
            .frame(height: IU.Group.height)
            .padding(.horizontal, IU.gutter)
            .overlay(alignment: .top) { Hairline() }
        }
    }
}

/// The range: "Today  7d  14d" as text, the chosen one primary with the tab bar's short underline, the others
/// secondary. Each segment is a button (Tab reaches them with keyboard navigation on); ← and → step through them on the
/// Usage tab (`UsagePanel`). VoiceOver reads one adjustable element, "Range", with the range as its value.
struct UsageRangeControl: View {
    @Binding var selection: UsagePeriod
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var underline

    var body: some View {
        HStack(spacing: IU.Step.s10) {
            ForEach(UsagePeriod.allCases) { p in
                Segment(period: p, selected: p == selection, underline: underline) { pick(p) }
            }
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Range")
        .accessibilityValue(UsageRules.rangeLead(selection))
        .accessibilityHint("Tokens and cost on this tab cover this range. Plan limits always show the current window.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: pick(UsageRules.step(selection, by: 1))
            case .decrement: pick(UsageRules.step(selection, by: -1))
            @unknown default: break
            }
        }
    }

    private func pick(_ p: UsagePeriod) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.26)) { selection = p }
    }

    private struct Segment: View {
        let period: UsagePeriod
        let selected: Bool
        let underline: Namespace.ID
        let action: () -> Void
        @State private var hover = false

        var body: some View {
            Button(action: action) {
                Text(period.short)
                    .font(selected ? IU.Font.l2Medium : IU.Font.l2)
                    .foregroundStyle(selected || hover ? IU.text : IU.text2)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                        if selected {
                            Capsule().fill(IU.text)
                                .frame(width: IU.underlineWidth, height: IU.underlineHeight)
                                .matchedGeometryEffect(id: "range", in: underline)
                                .offset(y: IU.underlineHeight / 2)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .onHover { hover = $0 }
            .help("Tokens and cost for \(UsageRules.rangeLead(period).lowercased()) (← →). Plan limits always show the current window.")
        }
    }
}

/// The Usage tab's body in the panel: one block per tool (or account), split by hairlines.
struct UsagePanel: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var antigravity = AntigravitySettings.shared
    @AppStorage(CostLine.showKey) private var showCost = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The range the rows tell, chosen in the readout's range row (`UsageRangeControl`).
    @AppStorage(UsagePeriod.storageKey) private var periodRaw = UsagePeriod.today.rawValue
    /// The block whose Today is open; all start folded. `DASHBAR_USAGE_OPEN=claude` opens one in a `--demo` render.
    @State private var open: String? = UsagePanel.demoOpen
    /// The Today row the arrow keys are on.
    @State private var selected: String?
    /// The widest name among headings that carry their Today row: each such row starts there, so they line up.
    @State private var nameColumn: CGFloat = 0

    static var demoOpen: String? {
        CommandLine.arguments.contains("--demo") ? ProcessInfo.processInfo.environment["DASHBAR_USAGE_OPEN"] : nil
    }

    var body: some View {
        let period = UsagePeriod.shown(periodRaw)
        SurfaceClock(by: 30) { ctx in
            let blocks = UsagePanelModel.blocks(store: store, settings: settings,
                                                antigravityInstalled: antigravity.status.isInstalled, period: period, now: ctx.date)
            let stops = blocks.filter(\.opens).map(\.id)
            // The way to History sits on every heading with room for it; a heading that carries its Today row has none,
            // unless no heading on the tab has room (then the first keeps it).
            let roomy = blocks.contains { !$0.inline }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(blocks) { b in
                    // With no heading roomy enough, the first keeps the way to History and the others keep its slot
                    // empty, so their chevrons stand in one column.
                    UsageToolBlock(block: b, now: ctx.date, showCost: showCost, isOpen: open == b.id && b.opens,
                                   isSelected: selected == b.id, showsHistory: !b.inline || (!roomy && b.id == blocks.first?.id),
                                   keepsHistorySlot: !roomy, nameColumn: nameColumn) {
                        toggle(b.id)
                    }
                }
            }
            .onPreferenceChange(UsageNameWidth.self) { nameColumn = $0 }
            .background { keys(stops) }
        }
    }

    private func toggle(_ id: String) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
            open = open == id ? nil : id
        }
        selected = id
    }

    /// ↑↓ move between Today rows, ⏎ opens or closes the selected one, ← → step the range (only on this tab: nothing
    /// else in the panel uses them). Invisible, out of the Tab order and away from VoiceOver (each row is a button of
    /// its own, and the range control is adjustable).
    private func keys(_ stops: [String]) -> some View {
        Group {
            Button("") { move(-1, stops) }.keyboardShortcut(.upArrow, modifiers: [])
            Button("") { move(1, stops) }.keyboardShortcut(.downArrow, modifiers: [])
            Button("") { stepRange(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("") { stepRange(1) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("") {
                if let s = selected, stops.contains(s) { toggle(s) } else { selected = stops.first }
            }
            .keyboardShortcut(.return, modifiers: [])
        }
        .opacity(0)
        .focusable(false)
        .accessibilityHidden(true)
    }

    private func stepRange(_ by: Int) {
        let next = UsageRules.step(UsagePeriod.shown(periodRaw), by: by)
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.26)) { periodRaw = next.rawValue }
    }

    private func move(_ by: Int, _ stops: [String]) {
        guard !stops.isEmpty else { return }
        guard let s = selected, let i = stops.firstIndex(of: s) else { selected = by > 0 ? stops.first : stops.last; return }
        selected = stops[min(max(0, i + by), stops.count - 1)]
    }
}

/// One tool's block: heading, limits, the Today row and, when open, its fold.
struct UsageToolBlock: View {
    @EnvironmentObject var store: Store
    let block: UsageBlock
    let now: Date
    let showCost: Bool
    let isOpen: Bool
    let isSelected: Bool
    var showsHistory = true
    /// Without the way to History, keep its room (the tab's other headings have it in the same place).
    var keepsHistorySlot = false
    /// Where a heading's own Today row starts, past the widest such name on the tab (`UsageNameWidth`).
    var nameColumn: CGFloat = 0
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading
            if !block.inline {
                UsageLimitsArea(block: block, now: now)
                UsageTodayRow(block: block, showCost: showCost, isOpen: isOpen, isSelected: isSelected, toggle: toggle)
                    .padding(.top, IU.Step.s4)
            }
            if isOpen {
                UsageTodayFold(block: block, now: now, showCost: showCost)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, IU.gutter)
        .padding(.bottom, IU.Step.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .headingRule()
    }

    /// 26 tall: glyph, name, account, plan; then the Experimental tag, or (with no limits block) the Today row; and
    /// the way to History.
    private var heading: some View {
        HStack(spacing: IU.Step.s6) {
            ToolGlyph(tool: block.tool)
            HStack(spacing: IU.Step.s6) {
                Text(block.service.name).font(IU.Font.l3Bold).foregroundStyle(IU.text).layoutPriority(1)
                if let account = block.account { Text(account).font(IU.Font.l3).foregroundStyle(IU.text2) }
                if let plan = block.plan { Text(plan).font(IU.Font.l3).foregroundStyle(IU.text2) }
            }
            .lineLimit(1)
            .fixedSize(horizontal: block.inline && !block.idle, vertical: false)
            .background {
                if block.inline && !block.idle {
                    GeometryReader { g in Color.clear.preference(key: UsageNameWidth.self, value: g.size.width) }
                }
            }
            .frame(minWidth: block.inline && !block.idle ? nameColumn : nil, alignment: .leading)
            .help(block.note ?? "")
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityHint(block.note ?? "")
            if block.idle {
                Spacer(minLength: IU.Step.s8)
                Text(block.period.noUsage).font(IU.Font.l2).foregroundStyle(IU.text3).lineLimit(1).fixedSize()
            } else if block.inline {
                UsageTodayRow(block: block, showCost: showCost, isOpen: isOpen, isSelected: isSelected, toggle: toggle)
                    .padding(.leading, IU.Step.s8)
            } else {
                Spacer(minLength: IU.Step.s8)
                if let badge = block.badge { InstrumentTag(text: badge) }
                if block.busy { ProgressView().controlSize(.mini).accessibilityLabel("Loading plan limits") }
            }
            if showsHistory || keepsHistorySlot {
                InstrumentIconButton(symbol: "arrow.up.right", help: "Open History: 30 days of usage and how full each plan window got") {
                    AppWindow.shared.show(store: store, page: .history)
                }
                .padding(.trailing, -IU.Step.s6)
                .opacity(showsHistory ? 1 : 0)
                .allowsHitTesting(showsHistory)
                .accessibilityHidden(!showsHistory)
            }
        }
        .frame(height: IU.Usage.headingHeight)
    }
}

/// The widest name on the Usage tab among headings that carry their Today row.
struct UsageNameWidth: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// "Experimental": a small outlined tag after a tool's name.
struct InstrumentTag: View {
    static let experimental = "Experimental. Read from Anthropic with Claude Code's sign-in, through an undocumented request that may stop working. Claude Code's status line, in Settings → Integrations, is the steadier source."
    let text: String
    var body: some View {
        Text(text).font(IU.Font.l1).foregroundStyle(IU.text2)
            .padding(.horizontal, IU.Usage.tagHorizontal).padding(.vertical, IU.Usage.tagVertical)
            .overlay(Capsule().strokeBorder(IU.hairStrong, lineWidth: IU.hairline))
            .lineLimit(1)
            .fixedSize()
            .help(Self.experimental)
    }
}

/// A block's limits: the runways, with the lines that explain them (setup, problems, an earlier reading, its age).
struct UsageLimitsArea: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var antigravity = AntigravitySettings.shared
    let block: UsageBlock
    let now: Date
    /// Only the lines, no runways: the window's page draws the limits its own way.
    var notesOnly = false
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: IU.Runway.spacing) {
            above
            if !block.rows.isEmpty && !notesOnly { runways }
            below
        }
    }

    @ViewBuilder private var runways: some View {
        // A long list (Antigravity's) folds two or more at 0% into one line, as the cards did (`RateLimit.fold`).
        let fold = RateLimit.fold(block.rows.map(\.limit))
        let folded = Set(fold.folded.map(\.label))
        ForEach(block.rows.filter { expanded || !folded.contains($0.limit.label) }) { UsageRunwayView(row: $0, tool: block.tool, now: now) }
        if !fold.folded.isEmpty {
            Button { expanded.toggle() } label: {
                HStack(spacing: IU.Step.s4) {
                    Text(expanded ? "Show fewer" : "\(fold.folded.count) more at 0%")
                    Image(systemName: "chevron.right").font(.system(size: IU.Size.chevron, weight: .semibold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .font(IU.Font.l2).foregroundStyle(IU.text3)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .help(expanded ? "Hide the limits at 0% used" : fold.folded.map(\.label).joined(separator: ", "))
        }
    }

    /// Lines under the heading, before the runways.
    @ViewBuilder private var above: some View {
        switch block.kind {
        case .claude:
            if !block.rows.isEmpty, let stale = store.claudePlan?.stale, let fetched = store.claudePlan?.fetchedAt {
                // Worked out live, so the countdown says when it will refresh.
                SurfaceClock(by: 1) { ctx in
                    UsageNote(text: UsageRules.staleLine(fetched: fetched, stale: stale, retryAt: store.claudePlanRetryAt, now: ctx.date),
                              emphasis: true)
                }
                .help(stale.explanation)
            }
        default:
            EmptyView()
        }
    }

    /// Lines after the runways, or in their place.
    @ViewBuilder private var below: some View {
        switch block.kind {
        case .none:
            EmptyView()
        case .claude:
            claudeNotes
        case .claudeAccount(let a):
            if let problem = a.problem {
                UsageNote(text: problem, symbol: "exclamationmark.triangle.fill", problem: true)
            } else if !a.limits.isEmpty {
                if let fetched = a.fetchedAt { ageLine { ClaudeStatusLine.ageLine(writtenAt: fetched, now: $0) } }
            } else if a.connected {
                UsageNote(text: "Limits appear after this account's next Claude Code reply.")
            } else {
                HStack(alignment: .firstTextBaseline, spacing: IU.Step.s6) {
                    UsageNote(text: "Add Dashbar to this account's status line to see its limits.")
                    SettingsButton(tab: .otherAccounts) { Text("Settings…") }
                        .buttonStyle(.link).font(IU.Font.l2Medium)
                }
            }
        case .codex:
            EmptyView()
        case .google:
            if let problem = store.antigravityLimits?.problem {
                UsageNote(text: problem, symbol: "exclamationmark.triangle.fill", problem: true)
            } else if let limits = store.antigravityLimits, !limits.isEmpty {
                if let fetched = limits.fetchedAt { ageLine { AntigravityLimitsBlock.ageLine(writtenAt: fetched, now: $0) } }
            } else if antigravity.status.isInstalled {
                UsageNote(text: "Limits appear after your next Antigravity CLI session.")
            } else {
                UsageNote(text: "No limits reported yet.")
            }
        }
    }

    @ViewBuilder private var claudeNotes: some View {
        if !settings.showsClaudeLimits {
            HStack(alignment: .firstTextBaseline, spacing: IU.Step.s6) {
                UsageNote(text: "Claude doesn't save plan limits on your Mac. Dashbar can read them from Claude Code's status line.")
                SettingsButton(tab: .claudeLimits) { Text("Settings…") }
                    .help("Opens Settings at Integrations, where Claude plan limits are set up")
                    .buttonStyle(.link).font(IU.Font.l2Medium)
            }
        } else if let problem = store.claudePlan?.problem {
            // A temporary wait (rate limited, server trouble, offline) gets a quiet clock and a countdown; a problem the
            // user has to fix keeps the red triangle and its action on the right.
            let waiting = store.claudePlan?.transient == true
            HStack(alignment: .top, spacing: IU.Step.s6) {
                VStack(alignment: .leading, spacing: IU.Step.s2) {
                    UsageNote(text: problem, symbol: waiting ? "clock" : "exclamationmark.triangle.fill", problem: !waiting)
                    if waiting, let retryAt = store.claudePlanRetryAt {
                        SurfaceClock(by: 1) { ctx in
                            UsageNote(text: retryAt > ctx.date ? "Trying again in \(PlanLimitsText.countdown(retryAt.timeIntervalSince(ctx.date)))"
                                                               : "Trying again…")
                        }
                    }
                }
                Spacer(minLength: IU.Step.s4)
                if store.claudeSigningIn {
                    HStack(spacing: IU.Step.s4) { ProgressView().controlSize(.mini); UsageNote(text: "Refreshing…").fixedSize() }
                } else if store.claudePlan?.needsSignIn == true {
                    Button("Refresh") { store.refreshClaudeSignIn() }
                        .buttonStyle(.link).font(IU.Font.l2Medium)
                        .help("Runs Claude Code once in the background, which refreshes its sign-in. Uses a few thousand tokens.")
                } else if !waiting {
                    Button("Retry") { store.refreshClaudePlan(force: true) }
                        .buttonStyle(.link).font(IU.Font.l2Medium)
                }
            }
        } else if !block.rows.isEmpty {
            if store.claudePlan?.stale == nil, store.claudePlan?.source == .statusLine, let fetched = store.claudePlan?.fetchedAt {
                ageLine { ClaudeStatusLine.ageLine(writtenAt: fetched, now: $0) }
            }
        } else if settings.claudeStatusLine && !store.claudePlanLoading {
            UsageNote(text: "Limits appear after your next Claude Code reply.")
        } else {
            UsageNote(text: "Loading plan limits…")
        }
    }

    /// "Updated 25m ago · …", on the tab's 30-second clock; nothing (and no gap) while the reading is recent.
    @ViewBuilder private func ageLine(_ line: (Date) -> String?) -> some View {
        if let text = line(now) { UsageNote(text: text, symbol: "clock") }
    }
}

/// A line of words in a tool's block: secondary l2, optionally after a glyph; red with a problem.
struct UsageNote: View {
    let text: String
    var symbol: String? = nil
    var problem = false
    /// The words before the first " · " in primary ("As of 14:02 · Claude is rate limiting the check").
    var emphasis = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: IU.Step.s6) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: IU.Size.l1))
                    .foregroundStyle(problem ? IU.red : IU.text3).accessibilityHidden(true)
            }
            words.fixedSize(horizontal: false, vertical: true)
        }
        .font(IU.Font.l2)
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var words: Text {
        if problem { return Text(text).foregroundColor(IU.red) }
        if emphasis, let dot = text.range(of: " · ") {
            return Text(text[..<dot.lowerBound]).fontWeight(.medium).foregroundColor(IU.text)
                + Text(text[dot.lowerBound...]).foregroundColor(IU.text2)
        }
        return Text(text).foregroundColor(emphasis ? IU.text : IU.text2)
    }
}

/// One limit: a runway where it has a window and a reset, else today's form (its name, a plain meter, and what it
/// says: the reset or the money behind it).
struct UsageRunwayView: View {
    let row: UsageLimitRow
    let tool: InstrumentTool
    let now: Date

    var body: some View {
        Group {
            if let m = row.model { runway(m) } else { plain }
        }
        .help(LimitBar.sourceNote(row.limit) ?? "")
    }

    private static func tone(_ m: RunwayModel) -> RunwayTone {
        m.staleSince != nil ? .stale : m.isUsedUp ? .bad : m.isRunningOut ? .warn : .normal
    }

    static func verdict(_ m: RunwayModel) -> RunwayVerdict {
        RunwayVerdict(lead: m.verdictLead, rest: m.verdictRest, reset: m.resetText, tone: tone(m))
    }

    static func drawing(_ m: RunwayModel, color: Color, height: CGFloat = IU.Runway.height) -> Runway {
        let state: RunwayState
        var forecast: Double?
        switch m.verdict {
        case .onCourse: state = .onCourse; forecast = m.forecastEnd?.y
        case .runsOut: state = .runsOutEarly(at: m.forecastEnd?.x ?? 1)
        case .tooEarly: state = .tooEarly
        case .usedUp: state = .usedUp(since: m.usedUpAt ?? m.current.x)
        }
        return Runway(points: m.points.map { RunwayPoint(elapsed: $0.x, used: $0.y) }, now: m.current.x, forecast: forecast,
                      color: color, state: state, stale: m.staleSince != nil, dayTicks: m.dayTicks, today: m.today, height: height)
    }

    private func runway(_ m: RunwayModel) -> some View {
        let tone = Self.tone(m)
        return RunwayBlock(
            title: RunwayTitle(window: row.label, usedPercent: Int(max(0, row.limit.usedPercent).rounded()),
                               tone: tone == .stale ? .normal : tone),
            runway: Self.drawing(m, color: tool.color),
            verdict: Self.verdict(m))
    }

    private var plain: some View {
        let used = min(max(row.limit.usedPercent, 0), 100)
        let words = row.limit.credits?.text ?? row.limit.resetsAt.map { Fmt.resets($0, now: now) } ?? ""
        return VStack(alignment: .leading, spacing: IU.Runway.gap) {
            RunwayTitle(window: row.label, usedPercent: Int(used.rounded()), tone: used >= 100 ? .bad : .normal)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(IU.hairStrong).frame(height: IU.Runway.line)
                    Capsule().fill(used >= 100 ? IU.red : tool.color)
                        .frame(width: g.size.width * LimitBar.shownFraction(used), height: IU.Runway.line)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: IU.Usage.plainMeter)
            if !words.isEmpty {
                Text(words).font(IU.Font.l2).foregroundStyle(IU.text3).lineLimit(1).frame(height: IU.Runway.verdictHeight)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.label), \(Int(used.rounded())) percent used\(words.isEmpty ? "" : ", " + InstrumentSpeech.expand(words))")
    }
}

/// "Today · 153M tokens · about $56 ›": opens the tool's day. While the figures can't be shown it says why instead.
struct UsageTodayRow: View {
    let block: UsageBlock
    let showCost: Bool
    let isOpen: Bool
    let isSelected: Bool
    let toggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hover = false

    var body: some View {
        let s = block.service
        let summary = block.summary
        Group {
            if s.loading {
                HStack(spacing: IU.Step.s6) {
                    ProgressView().controlSize(.mini)
                    UsageNote(text: "Scanning transcripts…")
                }
            } else if let warning = summary.warning {
                // Never a quiet zero: the figure is unknown, with the reason in the tooltip.
                UsageNote(text: "Usage unknown: Dashbar can't read this tool's logs. Check for a Dashbar update.", symbol: "exclamationmark.triangle.fill", problem: true)
                    .help(warning)
                    .accessibilityHint(warning)
            } else if !summary.found {
                if let note = s.unknownNote { UsageNote(text: note, symbol: "questionmark.circle") } else { UsageNote(text: "No transcripts found") }
            } else {
                button
            }
        }
        .frame(minHeight: IU.Row.oneLine)
    }

    private var tail: String? {
        let i = block.period.rawValue
        let premium = block.service.premiumRequests.flatMap { $0.indices.contains(i) ? $0[i] : nil }
        return UsageRules.todayTail(cost: block.usage.cost, showCost: showCost, planBilled: block.service.planBilled, premium: premium)
    }

    private var words: Text {
        var t = Text(UsageRules.rangeLead(block.period)).fontWeight(.medium).foregroundColor(IU.text)
            + Text(" · ").foregroundColor(IU.text2)
            + Text(Fmt.tokens(block.usage.totals.total)).fontWeight(.medium).foregroundColor(IU.text)
            + Text(" tokens").foregroundColor(IU.text2)
        if let tail, let space = tail.firstIndex(of: " ") {
            // The tail's figure in primary: "about $56", "14 premium requests".
            if tail.hasPrefix("about ") {
                t = t + Text(" · about ").foregroundColor(IU.text2)
                    + Text(tail[tail.index(after: space)...]).fontWeight(.medium).foregroundColor(IU.text)
            } else {
                t = t + Text(" · ").foregroundColor(IU.text2) + Text(tail[..<space]).fontWeight(.medium).foregroundColor(IU.text)
                    + Text(tail[space...]).foregroundColor(IU.text2)
            }
        }
        return t
    }

    private var help: String {
        let s = block.service
        if s.planBilled { return s.costNote ?? "" }
        return showCost ? CostLine.help(note: s.costNote, missing: block.usage.unpriced) : ""
    }

    private var button: some View {
        Button(action: toggle) {
            HStack(spacing: IU.Step.s6) {
                words.font(IU.Font.l2).monospacedDigit().lineLimit(1).truncationMode(.tail)
                Spacer(minLength: IU.Step.s4)
                Image(systemName: "chevron.right")
                    .font(.system(size: IU.Size.chevron, weight: .semibold))
                    .foregroundStyle(IU.text3)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: isOpen)
                    .accessibilityHidden(true)
            }
            .frame(height: IU.Row.oneLine)
            .background {
                RoundedRectangle(cornerRadius: IU.Radius.rowHover, style: .continuous)
                    .fill(hover || isSelected ? IU.fillHover : Color.clear)
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: IU.Radius.rowHover, style: .continuous)
                                .strokeBorder(IU.link.opacity(IU.Opacity.selectionRing), lineWidth: IU.FocusRing.rowWidth)
                        }
                    }
                    .padding(.horizontal, -IU.Row.hoverInset)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(InstrumentSpeech.expand([UsageRules.rangeLead(block.period), Fmt.tokens(block.usage.totals.total) + " tokens", tail]
            .compactMap { $0 }.joined(separator: ", ")))
        .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
        .accessibilityHint(UsageRules.rowHint(block.period, isOpen: isOpen))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Everything the tool's card showed about the range: models with their cost, tokens by hour (Today) or by day (7d,
/// 14d), in and out and cache, subagents' share, today's share of each weekly limit (always today's: it belongs to the
/// limit), and the notes that go with the figures.
struct UsageTodayFold: View {
    let block: UsageBlock
    let now: Date
    let showCost: Bool

    var body: some View {
        let s = block.service
        let day = block.usage
        let costs = showCost && !s.planBilled
        let models = RankList.shortModels(day.models)
        VStack(alignment: .leading, spacing: IU.Step.s6) {
            if !models.isEmpty {
                Self.modelsLine(models, costs: costs)
                    .font(IU.Font.l2).monospacedDigit()
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Models: " + models.map { "\($0.name) \(Fmt.tokens($0.value))" }.joined(separator: ", "))
            }
            if block.period == .today, !block.summary.last24.isEmpty {
                VStack(alignment: .leading, spacing: IU.Step.s2) {
                    Text(UsageRules.chartTitle(.today, sessions24: block.summary.sessions24))
                        .font(IU.Font.l1).foregroundStyle(IU.text3).monospacedDigit()
                    UsageHourStrip(points: block.summary.last24, color: block.tool.color)
                }
            } else if block.period != .today, !block.summary.last14.isEmpty {
                VStack(alignment: .leading, spacing: IU.Step.s2) {
                    Text(UsageRules.chartTitle(block.period, sessions24: block.summary.sessions24))
                        .font(IU.Font.l1).foregroundStyle(IU.text3).monospacedDigit()
                    UsageDayStrip(points: Array(block.summary.last14.suffix(block.period.days)), color: block.tool.color)
                }
            }
            ReadoutCells(cells: [ReadoutCell(label: "In", value: Fmt.tokens(day.totals.input)),
                                 ReadoutCell(label: "Out", value: Fmt.tokens(day.totals.output)),
                                 ReadoutCell(label: "Cache read", value: Fmt.tokens(day.totals.cacheRead)),
                                 ReadoutCell(label: "Cache write", value: Fmt.tokens(day.totals.cacheWrite))])
                .help("Input, output, and cache reads and writes, which together make the total")
            if day.subagentTokens > 0 {
                let share = Int((Double(day.subagentTokens) / Double(max(day.totals.total, 1)) * 100).rounded())
                HStack(spacing: IU.Step.s6) {
                    Image(systemName: "arrow.triangle.branch").font(.system(size: IU.Size.l1, weight: .semibold))
                        .foregroundStyle(IU.text3).accessibilityHidden(true)
                    Text((["Of which subagents " + Fmt.tokens(day.subagentTokens),
                           showCost && day.subagentCost > 0 ? UsageRules.estimate(day.subagentCost) : nil,
                           "\(share)%"] as [String?]).compactMap { $0 }.joined(separator: " · "))
                        .font(IU.Font.l2).foregroundStyle(IU.text2).monospacedDigit()
                }
                .help("Tokens used by subagents (Agent and Task tool runs). They are part of the totals above, counted once, "
                      + "in the project each subagent worked in.")
                .accessibilityElement(children: .combine)
            }
            ForEach(block.rows.filter { $0.share != nil }) { r in
                if let share = r.share {
                    Text(UsageRules.shareLine(share, pace: r.limit.pace(now: now), limit: r.label, now: now))
                        .font(IU.Font.l2).foregroundStyle(IU.text3).monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                        .help(share.help)
                        .accessibilityLabel(share.spoken)
                }
            }
            if s.planBilled {
                note(CopilotUsageText.noCost).help(s.costNote ?? "")
            } else if let costNote = s.costNote, showCost {
                note(costNote)
            }
            if let caption = s.caption { note(caption) }
            if let why = block.note { note(why) }
            if let unknown = s.unknownNote { UsageNote(text: unknown, symbol: "questionmark.circle") }
            if costs && day.totals.total > 0 && !day.unpriced.isEmpty {
                note("No price for \(day.unpriced.joined(separator: ", ")), so it's left out of the cost")
            }
        }
        .padding(.vertical, IU.Step.s4)
        .accessibilityElement(children: .contain)
    }

    /// "Opus 98M ≈ $41.20 · Sonnet 55M ≈ $15.29": names and tokens secondary, costs tertiary.
    static func modelsLine(_ models: [Ranked], costs: Bool) -> Text {
        var t = Text("")
        for (i, m) in models.enumerated() {
            if i > 0 { t = t + Text("  ·  ").foregroundColor(IU.text3) }
            t = t + Text("\(m.name) \(Fmt.tokens(m.value))").foregroundColor(IU.text2)
            if costs, let cost = m.cost { t = t + Text(" " + UsageRules.estimate(cost)).foregroundColor(IU.text3) }
        }
        return t
    }

    private func note(_ text: String) -> some View {
        Text(text).font(IU.Font.l2).foregroundStyle(IU.text3).fixedSize(horizontal: false, vertical: true)
    }
}

/// Tokens by hour over the last 24 hours: the current hour in the tool's colour, earlier ones tertiary, an empty hour
/// left blank over the baseline; labels every six hours, the last one "now".
struct UsageHourStrip: View {
    let points: [HourPoint]
    let color: Color

    var body: some View {
        UsageBarStrip(bars: points.map { ($0.tokens, $0.isNow) }, color: color, labelEvery: 6) { i in
            i == points.count - 1 ? "now" : ReadoutFormat.current.time(points[i].date)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tokens by hour, last 24 hours, \(Fmt.tokens(points.last?.tokens ?? 0)) this hour")
    }
}

/// Tokens by day over the range (7 or 14 days), drawn as the hour strip is: today in the tool's colour, earlier days
/// tertiary; weekday labels (every day for 7, every other for 14), the last one "today".
struct UsageDayStrip: View {
    let points: [DayPoint]
    let color: Color

    var body: some View {
        UsageBarStrip(bars: points.map { ($0.tokens, $0.isToday) }, color: color, labelEvery: points.count > 7 ? 2 : 1) { i in
            i == points.count - 1 ? "today" : ReadoutFormat.current.weekday(points[i].date)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tokens by day, last \(points.count) days, \(Fmt.tokens(points.last?.tokens ?? 0)) today")
    }
}

/// The bars under a fold's chart title: one per hour or day, the current one in the tool's colour, an empty one left
/// blank over the baseline, a label every `labelEvery` bars counted back from the last.
private struct UsageBarStrip: View {
    let bars: [(tokens: Int, isNow: Bool)]
    let color: Color
    let labelEvery: Int
    let label: (Int) -> String

    var body: some View {
        let points = bars
        let peak = Double(points.map(\.tokens).max() ?? 0)
        let n = points.count
        VStack(spacing: IU.Step.s2) {
            Canvas { ctx, size in
                let pitch = size.width / CGFloat(max(n, 1))
                let bar = min(IU.Usage.hourBar, pitch * 0.5)
                var base = Path()
                base.move(to: CGPoint(x: 0, y: size.height - 0.5))
                base.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
                ctx.stroke(base, with: .color(IU.hairStrong), lineWidth: IU.hairline)
                for (i, p) in points.enumerated() where p.tokens > 0 {
                    let x = (CGFloat(i) + 0.5) * pitch
                    let h = max(IU.hairline, CGFloat(Double(p.tokens) / max(peak, 1)) * (size.height - IU.Runway.topRoom))
                    ctx.fill(Path(CGRect(x: x - bar / 2, y: size.height - 1 - h, width: bar, height: h)),
                             with: .color(p.isNow ? color : IU.text3))
                }
            }
            .frame(height: IU.Usage.hourStrip)
            GeometryReader { g in
                let pitch = g.size.width / CGFloat(max(n, 1))
                ForEach(0..<n, id: \.self) { i in
                    if (n - 1 - i) % labelEvery == 0 {
                        Text(label(i))
                            .font(IU.Font.l1).foregroundStyle(IU.text3).fixedSize()
                            .position(x: min(g.size.width - IU.Step.s10, max(IU.Step.s12, (CGFloat(i) + 0.5) * pitch)),
                                      y: IU.Size.l1Line / 2)
                    }
                }
            }
            .frame(height: IU.Size.l1Line)
        }
    }
}
