import SwiftUI
import AppKit

private typealias T = UI.Instrument

// MARK: - The System tab (Instrument)

/// The System tab's readout: CPU now, traced over the last two minutes, and whether memory is under pressure.
struct SystemReadout: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        let s = store.system
        let trace = ReadoutRules.cpuTrace(store.history.cpu, interval: settings.refreshSeconds)
        let input = ReadoutRules.SystemInput(cpu: s.cpu, cpuUser: s.cpuUser, cpuSystem: s.cpuSystem, cores: s.cores,
                                             load1: s.load.first ?? 0, uptime: s.uptime, pressure: s.pressure,
                                             cpuTrace: trace.values)
        RulesReadout(readout: ReadoutRules.system(input), bandLabel: trace.startLabel,
                     bandSpoken: ReadoutRules.cpuTraceSpoken(trace.startLabel, now: s.cpu))
    }
}

/// One row per figure (Memory, Network, GPU, Disk, Battery), each with a small trace or level line and the figure on
/// the right, then the busiest apps with their share of all CPU.
struct SystemTab: View {
    @EnvironmentObject var store: Store
    let query: String

    var body: some View {
        let rows = ReadoutRules.systemRows(store.system, history: store.history)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                if i > 0 { Hairline() }
                MetricRow(line: row)
            }
            BusiestTable(apps: store.topApps, query: query)
        }
    }
}

/// A metric: its name (and a quiet note) over a caption, the drawing, the figure with its unit over a word. 41 tall.
private struct MetricRow: View {
    let line: ReadoutRules.MetricLine

    var body: some View {
        HStack(alignment: .center, spacing: T.Step.s12) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: T.Row.titleGap) {
                    Text(line.title).font(T.Font.l3Medium).foregroundStyle(T.text)
                    if let inline = line.inline { Text(inline).font(T.Font.l2).foregroundStyle(T.text3) }
                }
                .lineLimit(1)
                .frame(height: T.Size.l3Line)
                Text(line.caption).font(T.Font.l2).foregroundStyle(T.text2).lineLimit(1)
                    .frame(height: T.Size.l2Line)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            viz.frame(width: UI.Instrument.Metric.width, height: UI.Instrument.Metric.height)
            VStack(alignment: .trailing, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(line.value).font(T.Font.f1).foregroundStyle(color)
                    if let unit = line.unit {
                        Text(unit).font(T.Font.l1).foregroundStyle(T.text3).padding(.leading, UnitGap.padding(unit))
                    }
                }
                .frame(height: T.Size.l3Line)
                Text(line.sub ?? "").font(T.Font.l1).foregroundStyle(T.text3)
                    .frame(height: T.Size.l2Line)
            }
            .lineLimit(1)
            .fixedSize()
            .frame(minWidth: T.Row.trailingMin, alignment: .trailing)
        }
        .padding(.vertical, T.Row.vertical)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.spoken)
    }

    private var color: Color {
        switch line.tone {
        case .problem: return T.red
        case .needsYou: return T.amber
        case .working: return T.green
        case .neutral: return T.text
        }
    }

    @ViewBuilder private var viz: some View {
        switch line.viz {
        case .trace(let values):
            Trace(values: values, range: 0...max(values.max() ?? 0, .ulpOfOne), color: T.text2, baseline: true)
        case .level(let f):
            LevelLine(fraction: f, color: line.tone == .problem ? T.red : T.text2)
        case .none:
            Color.clear
        }
    }
}

/// A share as a line: the hairline track, the share drawn over it.
private struct LevelLine: View {
    let fraction: Double
    var color: Color = T.text2

    var body: some View {
        Canvas { ctx, size in
            let y = size.height / 2
            var track = Path()
            track.move(to: CGPoint(x: 1, y: y)); track.addLine(to: CGPoint(x: size.width - 1, y: y))
            ctx.stroke(track, with: .color(T.hairStrong), style: StrokeStyle(lineWidth: T.Runway.line, lineCap: .round))
            let f = CGFloat(min(max(fraction, 0), 1))
            guard f > 0 else { return }
            var on = Path()
            on.move(to: CGPoint(x: 1, y: y)); on.addLine(to: CGPoint(x: 1 + f * (size.width - 2), y: y))
            ctx.stroke(on, with: .color(color), style: StrokeStyle(lineWidth: T.Runway.line, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

/// "Busiest right now": each app's icon and name, its share as a level line (against the busiest), and the figure.
private struct BusiestTable: View {
    let apps: [AppUsage]
    let query: String
    private typealias SW = ReadoutRules.SystemWords

    var body: some View {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let shown = q.isEmpty ? apps : apps.filter { $0.name.lowercased().contains(q) }
        let peak = max(shown.first?.cpu ?? 0, 0.01)
        VStack(alignment: .leading, spacing: 0) {
            GroupHeading(title: SW.busiest, column: SW.busiestColumn, rule: true)
            if apps.isEmpty || shown.isEmpty {
                Text(apps.isEmpty ? SW.measuring : ReadoutRules.noMatch("apps", query: query))
                    .font(T.Font.l2).foregroundStyle(T.text2)
                    .frame(height: T.Row.oneLine, alignment: .leading)
            } else {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, app in
                    HStack(spacing: 0) {
                        Text(String(format: "%02d", i + 1)).font(T.Font.l1Mono).foregroundStyle(T.text3)
                            .frame(width: T.Row.number, alignment: .leading)
                        AppIcon(path: app.appPath, size: T.Size.glyph)
                            .frame(width: T.Row.glyph, alignment: .leading)
                        Text(app.name).font(T.Font.l3).foregroundStyle(T.text2).lineLimit(1).truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        LevelLine(fraction: app.cpu / peak).frame(width: UI.Instrument.Metric.width, height: UI.Instrument.Metric.height)
                        Text(SW.share(app.cpu)).font(T.Font.f1).foregroundStyle(T.text2)
                            .frame(minWidth: T.Row.trailingMin, alignment: .trailing)
                            .padding(.leading, T.Row.trailingLead)
                    }
                    .frame(height: T.Size.l3Line)
                    .padding(.vertical, T.Row.compactVertical)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(app.name), \(SW.share(app.cpu)) of CPU")
                }
            }
        }
        .padding(.bottom, T.Group.bottom)
    }
}

// MARK: - System tab (the old grid, still used by the Dashbar window)

/// The Mac at a glance, in a grid of two: CPU and Memory, Network and GPU, Disk and Battery, each a label above a small
/// surface (its figure, recent samples, then its details), and below them the busiest apps. Compact enough to read
/// without scrolling far, and every figure the tab has always shown is still here.
struct SystemPage: View {
    @EnvironmentObject var store: Store
    let query: String

    var body: some View {
        let s = store.system
        let h = store.history
        VStack(spacing: UI.sectionGap) {
            MetricPair {
                MetricCard(title: "CPU", trailing: s.chip,
                           value: Self.percent(s.cpu), unit: "%", note: "of \(s.cores) cores",
                           spoken: "\(Self.percent(s.cpu)) percent of \(s.cores) cores") {
                    BarHistory(values: h.cpu, maxValue: 1, label: "CPU, last \(h.cpu.count) samples", framed: false)
                    StatRow([("User", "\(Self.percent(s.cpuUser))%"),
                             ("System", "\(Self.percent(s.cpuSystem))%"),
                             ("Load", String(format: "%.2f", s.load[0])),
                             ("Uptime", Fmt.ago(Date().addingTimeInterval(-s.uptime)))])
                }
                let (used, usedUnit) = Fmt.bytesSplit(s.memUsed, style: .memory)
                MetricCard(title: "Memory", trailing: "in use of \(Fmt.bytes(s.memTotal))",
                           value: used, unit: usedUnit, spoken: "\(used) \(usedUnit) in use of \(Fmt.bytes(s.memTotal))",
                           badge: PressureBadge(pressure: s.pressure)) {
                    BarHistory(values: h.memory, maxValue: 1, label: "Memory, last \(h.memory.count) samples", framed: false)
                    StatRow([("App", Fmt.bytes(s.memApp)), ("Wired", Fmt.bytes(s.memWired)),
                             ("Compressed", Fmt.bytes(s.memCompressed))] + (s.swapUsed > 0 ? [("Swap", Fmt.bytes(s.swapUsed))] : []))
                }
            }
            MetricPair {
                let (down, downUnit) = Self.split(Fmt.rate(s.netDown))
                MetricCard(title: "Network", trailing: nil, value: down, unit: downUnit, note: "down",
                           spoken: "Download \(down) \(downUnit)") {
                    BarHistory(values: h.down, maxValue: nil, label: "Download, last \(h.down.count) samples", framed: false)
                    StatRow([("Upload", Fmt.rate(s.netUp)), ("Peak download", Fmt.rate(h.down.max() ?? 0))])
                }
                if let gpu = s.gpu {
                    MetricCard(title: "GPU", trailing: s.chip, value: Self.percent(gpu), unit: "%",
                               spoken: "\(Self.percent(gpu)) percent") {
                        BarHistory(values: h.gpu, maxValue: 1, label: "GPU, last \(h.gpu.count) samples", framed: false)
                        StatRow([("Average", "\(Self.percent(h.gpu.reduce(0, +) / Double(max(h.gpu.count, 1))))%"),
                                 ("Peak", "\(Self.percent(h.gpu.max() ?? 0))%")])
                    }
                }
            }
            if s.diskTotal > 0 || s.battery != nil {
                MetricPair {
                    if s.diskTotal > 0 {
                        // The figure is the free space, so the bar fills the free share, as Battery's fills the charge left.
                        let free = Double(s.diskFree) / Double(s.diskTotal)
                        let (value, unit) = Self.split(Fmt.driveBytes(s.diskFree))
                        MiniMetric(title: "Disk", tint: free < 0.10 ? UI.textDanger : UI.meterFill,
                                   value: value, unit: unit + " free",
                                   fraction: free, detail: "of \(Fmt.driveBytes(s.diskTotal))",
                                   spokenValue: "\(Fmt.driveBytes(s.diskFree)) free of \(Fmt.driveBytes(s.diskTotal))")
                    }
                    if let b = s.battery {
                        MiniMetric(title: s.charging ? "Battery · charging" : "Battery",
                                   tint: b < 20 && !s.charging ? UI.textDanger : UI.meterFill,
                                   value: "\(b)", unit: "%", fraction: Double(b) / 100,
                                   detail: s.batteryMinutes.map { Fmt.minutes($0) + (s.charging ? " to full" : " left") }
                                       ?? (s.onAC ? "On power" : "Estimating…"))
                    }
                }
            }
            BusiestApps(apps: store.topApps, query: query)
        }
    }
}

extension SystemPage {
    /// "421 GB" → ("421", "GB").
    static func split(_ s: String) -> (String, String) {
        let parts = s.split(separator: " ", maxSplits: 1)
        return (String(parts.first ?? ""), parts.count > 1 ? String(parts[1]) : "")
    }

    /// 0.342 → "34".
    static func percent(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))" }
}

/// Two tiles side by side at the same height (the taller one's); one tile alone takes the whole width.
private struct MetricPair<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(alignment: .top, spacing: UI.gap) { content }
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// One system figure as a section: its label (with the hardware it measures at the right) above a surface holding the
/// figure, its recent samples and its details (`content`). Fills its row's height, so tiles side by side line up.
struct MetricCard<Badge: View, Content: View>: View {
    let title: String
    let trailing: String?
    let value: String
    let unit: String
    /// A quiet word after the unit ("down").
    var note: String?
    /// The figure as VoiceOver reads it.
    let spoken: String
    var badge: Badge
    @ViewBuilder var content: Content

    init(title: String, trailing: String?, value: String, unit: String, note: String? = nil, spoken: String,
         badge: Badge = EmptyView(), @ViewBuilder content: () -> Content) {
        self.title = title; self.trailing = trailing; self.value = value; self.unit = unit
        self.note = note; self.spoken = spoken; self.badge = badge; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: UI.labelGap) {
            SectionHeader(title: title, trailing: trailing)
            VStack(alignment: .leading, spacing: UI.cardStack) {
                HStack(alignment: .center, spacing: UI.Space.s) {
                    MetricFigure(value: value, unit: unit, note: note)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(title)
                        .accessibilityValue(spoken)
                    Spacer(minLength: 0)
                    badge
                }
                content
            }
            .padding(UI.cardPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .surface()
        }
        .frame(minWidth: 0, maxWidth: .infinity)   // equal halves, whatever each label's length
    }
}

/// A figure in the tile style: the number large, its unit (and a note) small beside it on the same baseline.
private struct MetricFigure: View {
    let value: String
    let unit: String
    var note: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(value).font(.system(size: UI.Size.numeral, weight: .semibold, design: .rounded).monospacedDigit())
            Text(unit).font(.system(size: UI.Size.caption, weight: .semibold)).foregroundStyle(UI.textSecondary)
                .padding(.leading, UnitGap.isTight(unit) ? 0 : UI.Space.xs)   // "55%" tight, "7.0 GB" spaced
            if let note {
                Text(note).font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary).padding(.leading, UI.Space.xs)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// Memory pressure with an icon and a word, so it never relies on colour alone.
struct PressureBadge: View {
    let pressure: MemoryPressure
    var body: some View {
        let (symbol, color): (String, Color) = {
            switch pressure {
            // Green is for working agents, so a normal reading stays neutral; amber is "soon", red a real problem.
            case .normal: return ("checkmark", UI.textSecondary)
            case .warning: return ("exclamationmark", UI.textAttention)
            case .critical: return ("exclamationmark.triangle.fill", UI.textDanger)
            }
        }()
        Label(pressure.label, systemImage: symbol)
            .font(.system(size: UI.Size.caption, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, UI.Pill.horizontal).padding(.vertical, UI.Pill.vertical)
            .background(Capsule().fill(pressure == .warning ? UI.attention.opacity(0.16) : pressure == .normal ? Color.primary.opacity(0.07) : color.opacity(0.14)))
            .fixedSize()
            .help("Memory pressure: how hard macOS is working to find free memory. Normal is fine even when usage looks high.")
            .accessibilityLabel("Memory pressure \(pressure.label)")
    }
}

/// A tile's details as a short table: the name at the left, its value at the right in monospaced digits.
struct StatRow: View {
    let items: [(String, String)]
    init(_ items: [(String, String)]) { self.items = items }
    var body: some View {
        VStack(alignment: .leading, spacing: UI.Space.xxs) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: UI.Space.s) {
                    Text(item.0).foregroundStyle(UI.textSecondary)
                    Spacer(minLength: 0)
                    Text(item.1).fontWeight(.semibold).monospacedDigit()
                }
                .font(.system(size: UI.Size.caption))
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Recent samples as small vertical bars, newest on the right and darkest; empty slots show as faint stubs.
/// Neutral: a system figure isn't an agent's, so it takes no colour.
struct BarHistory: View {
    let values: [Double]
    /// Fixed scale (e.g. 1 for percentages); nil scales to the largest value shown.
    let maxValue: Double?
    let label: String
    var height: CGFloat = 24
    /// Drawn on its own quiet well; off where the chart already sits on a tile's surface.
    var framed = true

    var body: some View {
        let n = SystemHistory.length
        let peak = maxValue ?? max(values.max() ?? 0, 1)
        GeometryReader { g in
            let spacing: CGFloat = UI.Space.xxs
            let w = max(1, (g.size.width - spacing * CGFloat(n - 1)) / CGFloat(n))
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(0..<n, id: \.self) { i in
                    let index = i - (n - values.count)
                    let v = index >= 0 ? values[index] : 0
                    RoundedRectangle(cornerRadius: min(1.5, w / 2))
                        .fill(index >= 0 ? (i == n - 1 ? UI.dataNow : UI.dataPast) : Color.primary.opacity(0.06))
                        .frame(width: w, height: index >= 0 ? max(2, height * min(v / peak, 1)) : 2)
                }
            }
            .frame(height: height, alignment: .bottom)
        }
        .frame(height: height)
        .padding(.horizontal, framed ? UI.Space.s : 0).padding(.vertical, framed ? UI.Space.xs + UI.Space.xxs : 0)
        .background(RoundedRectangle(cornerRadius: UI.innerRadius, style: .continuous).fill(Color.primary.opacity(framed ? 0.04 : 0)))
        .accessibilityElement()
        .accessibilityLabel(label)
    }
}

/// Disk or battery: a label above a surface with the figure, a note at the right ("of 994 GB", "5h 20m left") and a
/// meter. `tint` is the meter's fill: neutral, red when nearly out.
struct MiniMetric: View {
    let title: String
    var icon: String? = nil
    let tint: Color
    let value: String
    let unit: String
    let fraction: Double
    let detail: String
    /// What VoiceOver reads as the value; by default the figure and its unit.
    var spokenValue: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: UI.labelGap) {
            SectionHeader(title: title)
            VStack(alignment: .leading, spacing: UI.cardStack) {
                HStack(alignment: .firstTextBaseline, spacing: UI.Space.s) {
                    MetricFigure(value: value, unit: unit)
                    Spacer(minLength: 0)
                    Text(detail).font(.system(size: UI.Size.caption).monospacedDigit()).foregroundStyle(UI.textSecondary)
                        .lineLimit(1)
                }
                MetricMeter(fraction: fraction, tint: tint)
            }
            .padding(UI.cardPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .surface()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue((spokenValue ?? "\(value) \(unit)") + ", " + detail)
        }
        .frame(minWidth: 0, maxWidth: .infinity)   // equal halves beside the other tile
    }
}

/// A thin neutral meter on the track colour.
private struct MetricMeter: View {
    let fraction: Double
    var tint: Color = UI.meterFill
    static let thickness: CGFloat = 5
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(UI.track)
                Capsule().fill(tint).frame(width: Meter.width(fraction, in: g.size.width, minimum: 3))
            }
        }
        .frame(height: Self.thickness)
        .accessibilityHidden(true)
    }
}

/// The apps using the most CPU right now, as `ListRow`s: the app's icon, its name, and its share of all CPU as a meter
/// (scaled to the busiest) and a figure.
struct BusiestApps: View {
    let apps: [AppUsage]
    let query: String
    /// The meter's length, so the figures line up down the list.
    private static let meterWidth: CGFloat = 64

    var body: some View {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let shown = q.isEmpty ? apps : apps.filter { $0.name.lowercased().contains(q) }
        let peak = max(shown.first?.cpu ?? 0, 0.01)
        Card(title: "Busiest right now", count: nil, trailing: "share of all CPU") {
            if apps.isEmpty {
                EmptyRow(text: "Measuring… this fills in after a few seconds.")
            } else if shown.isEmpty {
                EmptyRow(text: "No busy apps match “\(query)”")
            } else {
                VStack(spacing: 0) {
                    ForEach(shown) { app in
                        ListRow(title: app.name, caption: nil, hovers: false, compact: true) {
                            AppIcon(path: app.appPath, size: UI.Row.compactLeading)
                        } trailing: {
                            HStack(spacing: UI.Space.s) {
                                MetricMeter(fraction: app.cpu / peak).frame(width: Self.meterWidth)
                                Text(String(format: "%.1f%%", app.cpu * 100))
                                    .font(.system(size: UI.Size.body, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(.primary)
                                    .frame(minWidth: UI.Row.leading + UI.Space.l, alignment: .trailing)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(String(format: "%@, %.1f percent of CPU", app.name, app.cpu * 100))
                    }
                }
            }
        }
    }
}

/// The app's own icon when it lives in a bundle, a terminal glyph for command-line tools.
struct AppIcon: View {
    let path: String?
    var size: CGFloat = 20
    private static var cache: [String: NSImage] = [:]

    var body: some View {
        Group {
            if let path {
                Image(nsImage: Self.icon(for: path)).resizable()
            } else {
                // Inset like an app icon's own artwork, so the glyph's tile sits with the icons around it.
                Image(systemName: "terminal").font(.system(size: UI.Size.caption, weight: .semibold))
                    .foregroundStyle(UI.textSecondary)
                    .frame(width: size * 0.82, height: size * 0.82)
                    .background(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous).fill(Color.primary.opacity(0.08)))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static func icon(for path: String) -> NSImage {
        if let hit = cache[path] { return hit }
        var image = NSWorkspace.shared.icon(forFile: path)
        // App icons can carry high dynamic range. On screen that's fine, but in a `--snapshot` picture one icon turns
        // the whole PNG into 16-bit PQ (HDR), which viewers and web pages show washed out. Snapshots draw a flat copy.
        if CommandLine.arguments.contains("--snapshot") { image = standardRange(image) }
        cache[path] = image
        return image
    }

    /// The icon redrawn into an 8-bit sRGB bitmap, at 64 px (drawn at 20 pt, 2x).
    private static func standardRange(_ icon: NSImage) -> NSImage {
        let px = 64
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?
                .retagging(with: .sRGB),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return icon }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        icon.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        let flat = NSImage(size: NSSize(width: 20, height: 20))
        flat.addRepresentation(rep)
        return flat
    }
}
