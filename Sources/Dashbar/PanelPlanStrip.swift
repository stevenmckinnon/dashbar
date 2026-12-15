import SwiftUI
import AppKit

private typealias T = UI.Instrument

// MARK: - Plan limits under the Overview table: will I run out?

/// One account's limit as Overview shows it: its tightest limit (`PlanStrip.tightest`, the rule the strip always had),
/// or a note when there is nothing to draw (a wait, something to fix).
struct OverviewLimitRow: Identifiable {
    enum Note: Equatable {
        /// A wait that clears by itself (rate limited, offline), with when Dashbar tries again.
        case waiting(String, retryAt: Date?)
        /// Something the user has to fix (a sign-in).
        case problem(String)
    }
    let id: String
    let tool: InstrumentTool
    /// "Claude", "Claude · Work", "Codex", "Antigravity": the tool's name, the account's after it.
    let name: String
    /// "Claude", "Codex": what the readout's cells call it.
    let toolName: String
    let limit: RateLimit?
    /// The plan history series its readings are kept under, when it has one.
    let series: PlanHistory.Series?
    var note: Note? = nil
    /// The reading is an earlier one kept through a refused check: the drawing fades, the words dim.
    var stale = false

    @MainActor static func rows(_ store: Store) -> [OverviewLimitRow] {
        let settings = AppSettings.shared
        var out: [OverviewLimitRow] = []
        func series(_ p: PlanHistory.Provider, _ l: RateLimit, account: String?) -> PlanHistory.Series? {
            PlanHistory.kind(of: l).map { PlanHistory.Series(p, $0, account: account) }
        }
        let claudeName = ["Claude", store.claudePlanLabel].compactMap { $0 }.joined(separator: " · ")
        if settings.showsClaudeLimits, let plan = store.claudePlan {
            if let problem = plan.problem {
                out.append(.init(id: "claude", tool: .claude, name: claudeName, toolName: "Claude", limit: nil, series: nil,
                                 note: plan.transient ? .waiting(problem, retryAt: store.claudePlanRetryAt) : .problem(problem)))
            } else if let l = PlanStrip.tightest(plan.limits) {
                out.append(.init(id: "claude", tool: .claude, name: claudeName, toolName: "Claude", limit: l,
                                 series: series(.claude, l, account: nil), stale: plan.stale != nil))
            }
        }
        for a in store.claudeAccountLimits where a.problem == nil {
            if let l = PlanStrip.tightest(a.limits) {
                out.append(.init(id: "claude:" + a.path, tool: .claude, name: "Claude · " + a.label, toolName: "Claude", limit: l,
                                 series: series(.claude, l, account: AgentAccounts.hash(a.path))))
            }
        }
        if !store.codexAccountLimits.isEmpty {
            let keys = store.historyAccounts(.codex)
            for a in store.codexAccountLimits {
                if let l = PlanStrip.tightest(a.limits) {
                    out.append(.init(id: "codex:" + a.path, tool: .codex, name: "Codex · " + a.label, toolName: "Codex", limit: l,
                                     series: series(.codex, l, account: keys.first { $0.label == a.label }?.key)))
                }
            }
        } else if store.codex.found, let l = PlanStrip.tightest(store.codexLimits) {
            out.append(.init(id: "codex", tool: .codex, name: "Codex", toolName: "Codex", limit: l, series: series(.codex, l, account: nil)))
        }
        if let ag = store.antigravityLimits, ag.problem == nil, let l = PlanStrip.tightest(ag.flattened) {
            let group = ag.groups.first { g in g.limits.contains { ag.shownLabel($0, in: g) == l.label } }
            out.append(.init(id: "antigravity", tool: .google, name: "Antigravity", toolName: "Antigravity", limit: l,
                             series: group.flatMap { series(.antigravity, l, account: AntigravityLimits.historyKey($0.key)) }))
        }
        return out
    }

    /// Its runway now, keeping the verdict it showed last (`OverviewVerdicts`) so "runs out" doesn't flip on one reading.
    @MainActor func runway(_ store: Store, now: Date) -> RunwayModel? {
        guard let limit else { return nil }
        let readings = series.map { store.planHistory.current($0, now: now) } ?? []
        let model = RunwayModel.make(limit: limit, readings: readings, now: now, previous: OverviewVerdicts.last[id],
                                     staleSince: stale ? store.claudePlan?.fetchedAt : nil)
        OverviewVerdicts.last[id] = model?.verdict
        return model
    }
}

/// The verdict each limit showed last, kept across renders (a plain cache: changing it never redraws anything).
@MainActor enum OverviewVerdicts {
    static var last: [String: RunwayModel.Verdict] = [:]
}

/// "Plan limits" with "Usage ›" on the right, then a runway per account. Nothing at all when no tool reports limits.
struct OverviewPlanLimits: View {
    @EnvironmentObject var store: Store
    let openUsage: () -> Void

    var body: some View {
        let rows = OverviewLimitRow.rows(store)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                heading
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    VStack(alignment: .leading, spacing: T.Runway.spacing) {
                        if let fetched = store.claudePlan?.fetchedAt, let stale = store.claudePlan?.stale,
                           rows.contains(where: \.stale) {
                            Text(RunwayModel.staleLine(asOf: fetched, reason: OverviewRules.staleReason(rateLimited: stale == .rateLimited)))
                                .font(T.Font.l2).foregroundStyle(T.text2).lineLimit(1)
                                .help(stale.explanation)
                        }
                        ForEach(rows) { row in OverviewLimitView(row: row, now: ctx.date) }
                    }
                }
                .padding(.top, T.Step.s2)
            }
            .padding(.bottom, T.Step.s4)
            .headingRule()
        }
    }

    private var heading: some View {
        HStack(spacing: T.Group.gap) {
            Text("Plan limits").font(T.Font.l2Bold).foregroundStyle(T.text2)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: T.Step.s8)
            UsageLink(action: openUsage)
        }
        .frame(height: T.Group.height)
    }
}

/// "Usage ›": opens the Usage tab.
private struct UsageLink: View {
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text("Usage ›").font(T.Font.l2).foregroundStyle(hover ? T.text : T.text2)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help("Show every limit and your usage (2 or ⌘2)")
        .accessibilityLabel("Usage")
        .accessibilityHint("Shows every plan limit and your usage")
    }
}

/// One account's runway, or its note. The Dashbar window's Overview draws its runways with it too.
struct OverviewLimitView: View {
    @EnvironmentObject var store: Store
    let row: OverviewLimitRow
    let now: Date
    /// The window's narrower columns: the reset said shorter (`ReadoutRules.compactReset`).
    var compact = false

    var body: some View {
        if let limit = row.limit {
            if let m = row.runway(store, now: now).map({ shortened($0, limit) }) {
                RunwayBlock(title: RunwayTitle(tool: row.tool, name: row.name, window: PlanStrip.shortLabel(limit),
                                               usedPercent: Int(max(0, limit.usedPercent).rounded()), tone: tone(m)),
                            runway: Runway(points: m.points.map { RunwayPoint(elapsed: $0.x, used: $0.y) }, now: m.current.x,
                                           forecast: m.forecastEnd?.y, color: row.tool.color, state: state(m),
                                           stale: m.staleSince != nil, dayTicks: m.dayTicks),
                            verdict: RunwayVerdict(lead: m.verdictLead, rest: m.verdictRest, reset: m.resetText, tone: tone(m)))
                    .help([limit.label, LimitBar.sourceNote(limit)].compactMap { $0 }.joined(separator: "\n"))
            } else {
                // No window or reset to draw against (Claude's extra usage): the figure alone.
                RunwayTitle(tool: row.tool, name: row.name, window: PlanStrip.shortLabel(limit),
                            usedPercent: Int(max(0, limit.usedPercent).rounded()))
                    .accessibilityElement(children: .combine)
            }
        } else if let note = row.note {
            noteView(note)
        }
    }

    private func shortened(_ m: RunwayModel, _ limit: RateLimit) -> RunwayModel {
        guard compact else { return m }
        var m = m
        m.resetText = ReadoutRules.compactReset(m.resetText, resetsAt: limit.resetsAt, now: now)
        return m
    }

    private func tone(_ m: RunwayModel) -> RunwayTone {
        if m.staleSince != nil { return .stale }
        switch m.verdict {
        case .usedUp: return .bad
        case .runsOut: return .warn
        case .onCourse, .tooEarly: return .normal
        }
    }

    private func state(_ m: RunwayModel) -> RunwayState {
        switch m.verdict {
        case .onCourse: return .onCourse
        case .tooEarly: return .tooEarly
        case .usedUp: return .usedUp(since: m.usedUpAt ?? m.current.x)
        case .runsOut:
            return .runsOutEarly(at: m.forecastEnd?.x ?? 1)
        }
    }

    /// A note's first sentence, with its full stop.
    static func firstSentence(_ text: String) -> String {
        guard let end = text.range(of: ". ") else { return text }
        return String(text[..<end.lowerBound]) + "."
    }

    @ViewBuilder private func noteView(_ note: OverviewLimitRow.Note) -> some View {
        VStack(alignment: .leading, spacing: T.Runway.gap) {
            HStack(spacing: T.Step.s6) {
                ToolGlyph(tool: row.tool)
                Text(row.name).font(T.Font.l3).foregroundStyle(T.text).lineLimit(1)
            }
            .frame(height: T.Runway.titleHeight)
            switch note {
            case .waiting(let message, let retryAt):
                // Two lines at most, where the runway would be: what's happening and when it tries again. The rest of
                // the explanation is in the tooltip.
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let retry = retryAt.map { $0 > ctx.date ? "Trying again in \(PlanLimitsText.countdown($0.timeIntervalSince(ctx.date)))." : "Trying again…" }
                    Text([Self.firstSentence(message), retry].compactMap { $0 }.joined(separator: " "))
                        .font(T.Font.l2).monospacedDigit().foregroundStyle(T.text2)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .help(message)
            case .problem(let message):
                HStack(alignment: .firstTextBaseline, spacing: T.Step.s6) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: T.Size.l1)).foregroundStyle(T.red)
                        .accessibilityHidden(true)
                    Text(message).font(T.Font.l2).foregroundStyle(T.text2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
