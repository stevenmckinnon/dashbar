import SwiftUI
import AppKit

// MARK: - Instrument: the panel's shared parts
//
// The panel's "Instrument" design: no cards; space and alignment do the grouping. Every tab opens with a `ReadoutView`,
// lists are `PanelRow`s under `PanelHeading`s, and a plan limit is a bar (`ForecastBar`) that opens its `Runway`.
// Each part takes plain values (strings, numbers, colours, closures) and reads no store, so tabs, the gallery
// (`--snapshot out.png --demo --gallery`) and tests can build them from anything. Sizes and colours come from
// `UI.Instrument` only. Nothing here animates unless it must, and nothing animates under Reduce Motion.

private typealias T = UI.Instrument

// MARK: Tools

/// The tools a row or runway can belong to, each with its glyph and colour. Colour carries meaning: orange is
/// Claude, teal Codex, indigo Google's agents, grey everything else (OpenCode, GitHub Copilot, servers).
enum InstrumentTool: String, CaseIterable, Hashable {
    case claude, codex, google, opencode, copilot, server

    var symbol: String {
        switch self {
        case .claude: return UI.claudeSymbol
        case .codex: return UI.codexSymbol
        case .google: return UI.googleSymbol
        case .opencode: return UI.openCodeSymbol
        case .copilot: return UI.copilotSymbol
        case .server: return "server.rack"
        }
    }

    var color: Color {
        switch self {
        case .claude: return T.claude
        case .codex: return T.codex
        case .google: return T.google
        case .opencode, .copilot, .server: return T.other
        }
    }

    /// The name people read (VoiceOver, tooltips).
    var name: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .google: return "Antigravity"   // the Gemini CLI moved to Antigravity CLI in June 2026
        case .opencode: return "OpenCode"
        case .copilot: return "GitHub Copilot"
        case .server: return "Server"
        }
    }
}

/// A tool's glyph in its colour, 12 pt by default.
struct ToolGlyph: View {
    let tool: InstrumentTool
    var size: CGFloat = T.Size.glyph
    var body: some View {
        Group {
            if let mark = ToolMark(symbolName: tool.symbol) {
                ToolMarkView(mark: mark, size: size)
            } else {
                // Scaled to fit the square, so a wide symbol never spills into the title.
                Image(systemName: tool.symbol)
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.semibold)
                    .frame(width: size, height: size)
            }
        }
        .foregroundStyle(tool.color)
        .accessibilityHidden(true)
    }
}

// MARK: Hairline

/// A 1 pt line: `hair` between rows and groups, `strong` for outlines and axes. Horizontal fills the width; vertical
/// fills the height.
struct Hairline: View {
    var strong = false
    var axis: Axis = .horizontal
    var body: some View {
        Rectangle()
            .fill(strong ? T.hairStrong : T.hair)
            .frame(width: axis == .vertical ? T.hairline : nil, height: axis == .horizontal ? T.hairline : nil)
            .accessibilityHidden(true)
    }
}

// MARK: Words for VoiceOver

enum InstrumentSpeech {
    /// "resets 16:43 · in 2h 11m" → "resets 16:43, in 2 hours 11 minutes": abbreviations a screen reader would
    /// read letter by letter, spelled out. An estimate's "≈ $56" is said "about $56".
    static func expand(_ s: String) -> String {
        var out = s.replacingOccurrences(of: " · ", with: ", ").replacingOccurrences(of: "·", with: ",")
            .replacingOccurrences(of: "\u{2248} ", with: "about ")
        for (unit, one, many) in [("h", "hour", "hours"), ("m", "minute", "minutes"), ("s", "second", "seconds"), ("d", "day", "days")] {
            let pattern = "\\b(\\d+)\(unit)\\b"
            guard let re = try? NSRegularExpression(pattern: pattern) else { continue }
            let ns = out as NSString
            var result = ""
            var last = 0
            for m in re.matches(in: out, range: NSRange(location: 0, length: ns.length)) {
                result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                let n = ns.substring(with: m.range(at: 1))
                result += "\(n) \(n == "1" ? one : many)"
                last = m.range.location + m.range.length
            }
            result += ns.substring(from: last)
            out = result
        }
        return out
    }

    /// An estimated cost as VoiceOver says it: `UsageRules.estimate`'s figure with "about" for "≈" ("about $56").
    static func estimate(_ cost: Double) -> String {
        expand(UsageRules.estimate(cost))
    }

    /// 34 → "34 seconds", 130 → "2 minutes 10 seconds".
    static func seconds(_ t: TimeInterval) -> String {
        let s = max(0, Int(t.rounded(.down)))
        let m = s / 60, r = s % 60
        func unit(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")" }
        if m == 0 { return unit(r, "second") }
        return r == 0 ? unit(m, "minute") : "\(unit(m, "minute")) \(unit(r, "second"))"
    }

    /// "4:10" → "4 minutes 10 seconds", "1:02:07" → "62 minutes 7 seconds": a running clock as `Words.clock` writes it.
    static func countdown(_ clock: String) -> String {
        let parts = clock.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2, parts.count == clock.split(separator: ":").count else { return clock }
        return seconds(TimeInterval(parts.reduce(0) { $0 * 60 + $1 }))
    }
}

// MARK: ReadoutView

/// The figure's state colour: amber when something needs you (or a limit is running out), green while working,
/// primary otherwise.
enum ReadoutTone: Hashable {
    case needsYou, working, plain

    var color: Color {
        switch self {
        case .needsYou: return T.amber
        case .working: return T.green
        case .plain: return T.text
        }
    }
}

/// How a unit drawn small after its figure meets it: a percent sign sits tight ("55%"), as it does in every sentence
/// ("55% used"); a word or a symbol for a quantity keeps a small gap ("3 running", "7.0 GB", "35 s").
enum UnitGap {
    static func isTight(_ unit: String) -> Bool { unit.trimmingCharacters(in: .whitespaces).hasPrefix("%") }

    /// The space before the unit in a laid-out row: none for "%", `Step.s2` for the rest.
    static func padding(_ unit: String) -> CGFloat { isTight(unit) ? 0 : T.Step.s2 }

    /// The unit as text to join after the figure in one `Text`: "%" as it is, anything else after a thin space.
    static func joined(_ unit: String?) -> String {
        guard let unit = unit?.trimmingCharacters(in: .whitespaces), !unit.isEmpty else { return "" }
        return isTight(unit) ? unit : "\u{2009}" + unit
    }
}

/// The readout's large figure: "0:24" with ".8" dimmed, or "7" with the unit "GB", and a caption under it.
struct ReadoutFigure: Hashable {
    var value: String
    /// Drawn at 32% after the value (tenths of a second).
    var dim: String? = nil
    /// Drawn at 22 pt and 70% after the value ("GB", "%", "M").
    var unit: String? = nil
    /// Under the figure, tertiary: "left to answer".
    var caption: String = ""
    /// Before the caption, secondary and medium: "storefront-web" in "storefront-web, the longest".
    var captionLead: String? = nil
    /// More about it, when it is pointed at.
    var detail: String? = nil

    /// A countdown (a value with tenths, "0:24") is minutes and seconds, said as such, never as a time of day; spans
    /// written short ("37m", "4m 10s") are spelled out.
    var spoken: String {
        let figure = dim != nil ? InstrumentSpeech.countdown(value) : InstrumentSpeech.expand(value + (unit.map { " " + $0 } ?? ""))
        return [figure, InstrumentSpeech.expand((captionLead ?? "") + caption)]
            .filter { !$0.isEmpty }.joined(separator: " ") + (detail.map { ", " + InstrumentSpeech.expand($0) } ?? "")
    }
}

/// A small labelled figure: a label over a value.
struct ReadoutCell: Hashable {
    var label: String
    var value: String
}

/// The top of every tab: a sentence of at most two lines (first primary, second secondary), a large figure beside it,
/// and an optional band under them (the countdown bar or the CPU trace).
struct ReadoutView<Band: View>: View {
    var first: String
    var second: String? = nil
    /// On "needs you" the sentence breaks after the verb: line one is `first` (the workspace name, which truncates)
    /// followed by `firstKeep` (" wants", which never does), line two is `second`.
    var firstKeep: String? = nil
    var figure: ReadoutFigure
    var tone: ReadoutTone = .plain
    @ViewBuilder var band: () -> Band

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: T.Readout.columnGap) {
                sentence
                    .padding(.top, T.Readout.sentenceTop)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ReadoutFigureView(figure: figure, tone: tone)
                    .fixedSize()
            }
            .frame(minHeight: T.Readout.topMinHeight, alignment: .top)
            if Band.self != EmptyView.self {
                band().padding(.top, T.Readout.bandGap)
            }
        }
        .padding(.top, T.Readout.top)
        .padding(.bottom, T.Readout.bottom)
        .padding(.horizontal, T.gutter)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var sentence: some View {
        if let firstKeep {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text(first).lineLimit(1).truncationMode(.tail)
                    Text(firstKeep).lineLimit(1).fixedSize()
                }
                .foregroundStyle(T.text)
                .frame(height: T.Size.sayLine)
                if let second {
                    Text(second).lineLimit(1).foregroundStyle(T.text2).frame(height: T.Size.sayLine)
                }
            }
            .font(T.Font.say)
            .tracking(T.Size.sayTracking)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(first + firstKeep + (second.map { " " + $0 } ?? ""))
        } else {
            (Text(first).foregroundStyle(T.text)
             + Text(second.map { "\n" + $0 } ?? "").foregroundStyle(T.text2))
                .font(T.Font.say)
                .tracking(T.Size.sayTracking)
                .lineSpacing(T.Size.sayLine - T.Size.say - 4)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(first + (second.map { " " + $0 } ?? ""))
        }
    }
}

extension ReadoutView where Band == EmptyView {
    init(first: String, second: String? = nil, firstKeep: String? = nil, figure: ReadoutFigure,
         tone: ReadoutTone = .plain) {
        self.init(first: first, second: second, firstKeep: firstKeep, figure: figure, tone: tone) { EmptyView() }
    }
}

/// The readout's figure and its caption, right-aligned.
struct ReadoutFigureView: View {
    let figure: ReadoutFigure
    var tone: ReadoutTone = .plain

    var body: some View {
        let c = tone.color
        VStack(alignment: .trailing, spacing: 0) {
            (Text(figure.value).foregroundStyle(c)
             + Text(figure.dim ?? "").foregroundStyle(c.opacity(T.Opacity.figureDim))
             + Text(UnitGap.joined(figure.unit)).font(T.Font.unit).tracking(0)
                .foregroundStyle(c.opacity(T.Opacity.figureUnit)))
                .font(T.Font.f2)
                .tracking(T.Size.f2Tracking)
                .lineLimit(1)
                .frame(height: T.Size.f2Line)
            (Text(figure.captionLead ?? "").fontWeight(.medium).foregroundStyle(T.text2)
             + Text(figure.caption).foregroundStyle(T.text3))
                .font(T.Font.l1)
                .lineLimit(1)
                .frame(height: T.Readout.captionHeight)
        }
        .help(figure.detail ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(figure.spoken)
    }
}

/// Up to four cells, label over value, split by hairlines; the first is 1.2 times as wide as the others.
struct ReadoutCells: View {
    let cells: [ReadoutCell]

    var body: some View {
        WeightedColumns(weights: cells.indices.map { $0 == 0 ? T.Readout.firstCellWeight : 1 }) {
            ForEach(Array(cells.enumerated()), id: \.offset) { i, cell in
                HStack(spacing: 0) {
                    if i > 0 { Hairline(axis: .vertical).padding(.trailing, T.Readout.cellInset) }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(cell.label).font(T.Font.l1).foregroundStyle(T.text3).lineLimit(1)
                            .frame(height: T.Size.l1Line)
                        Spacer(minLength: 0)
                        Text(cell.value).font(T.Font.f1).foregroundStyle(T.text).lineLimit(1)
                            .frame(height: T.Size.f1Line)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The same room before the next cell's divider as after this one's: nothing runs into it.
                    .padding(.trailing, i < cells.count - 1 ? T.Readout.cellInset : 0)
                }
                .frame(height: T.Readout.cellHeight)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(cell.label), \(cell.value)")
            }
        }
    }
}

/// Lays its children out side by side with widths in proportion to `weights`.
struct WeightedColumns: Layout {
    var weights: [CGFloat]

    private func widths(_ total: CGFloat, count: Int) -> [CGFloat] {
        let w = (0..<count).map { $0 < weights.count ? weights[$0] : 1 }
        let sum = w.reduce(0, +)
        return w.map { sum > 0 ? total * $0 / sum : 0 }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? T.contentWidth
        let ws = widths(width, count: subviews.count)
        let height = zip(subviews, ws).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: proposal.height)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (sub, w) in zip(subviews, widths(bounds.width, count: subviews.count)) {
            sub.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: w, height: bounds.height))
            x += w
        }
    }
}

// MARK: RulesReadout

/// Every readout drawn from its rules' `Readout` (`ReadoutRules`): the one wrapper the panel's five tabs and the window's
/// pages use. The figure's emphasised lead and its tone are mapped once here.
struct RulesReadout: View {
    let readout: Readout
    /// What the trace covers: what pointing at it says, and what VoiceOver hears.
    var bandLabel = ""
    var bandSpoken = ""
    /// Overview: "billing-api wants" / "to run a command." — the name gives way, the verb never does.
    var keepsVerb = false

    var body: some View {
        switch readout.band {
        case .cpuTrace(let values)?:
            ReadoutView(first: first, second: second, firstKeep: keep, figure: figure, tone: tone) {
                Trace(values: values, range: 0...1, endDot: true)
                    .frame(height: T.Readout.trace)
                    .contentShape(Rectangle())
                    .help(bandLabel)
                    .accessibilityElement()
                    .accessibilityHidden(false)
                    .accessibilityLabel(bandSpoken)
            }
        case .countdown(let waited, let total, let end)?:
            ReadoutView(first: first, second: second, firstKeep: keep, figure: figure, tone: tone) {
                CountdownBar(waited: waited, total: total, endLabel: end)
            }
        case nil:
            ReadoutView(first: first, second: second, firstKeep: keep, figure: figure, tone: tone)
        }
    }

    private var split: Range<String.Index>? {
        let s = readout.sentence
        return keepsVerb && !s.line1.hasSuffix(".") && !s.line2.isEmpty ? s.line1.range(of: " ", options: .backwards) : nil
    }
    private var first: String { split.map { String(readout.sentence.line1[..<$0.lowerBound]) } ?? readout.sentence.line1 }
    private var keep: String? { split.map { String(readout.sentence.line1[$0.lowerBound...]) } }
    private var second: String? { readout.sentence.line2.isEmpty ? nil : readout.sentence.line2 }

    private var figure: ReadoutFigure {
        let f = readout.figure
        let lead = f.emphasis.flatMap { e in f.caption.hasPrefix(e) ? e : nil }
        return ReadoutFigure(value: f.value, dim: f.tenths, unit: f.unit,
                             caption: lead.map { String(f.caption.dropFirst($0.count)) } ?? f.caption, captionLead: lead,
                             detail: f.detail)
    }

    private var tone: ReadoutTone { ReadoutTone(readout.figure.tone) }

}

extension ReadoutTone {
    /// A rules tone as the figure's colour: a problem reads in words, so its figure stays plain.
    init(_ t: Readout.Tone) {
        switch t {
        case .needsYou: self = .needsYou
        case .working: self = .working
        case .neutral, .problem: self = .plain
        }
    }
}

extension View {
    /// An Instrument tab's body inside the panel's scroll area: the Instrument gutter (16, not the old 12), and its first
    /// heading or row `Readout.below` under the readout (the panel's content has 12 above it already).
    func instrumentTabBody() -> some View {
        padding(.horizontal, UI.Instrument.gutter - UI.gutter).padding(.top, T.Readout.below - UI.Space.m)
    }
}

// MARK: Hatch

enum Hatch {
    /// 45° lines, 1 pt, 4 pt apart, clipped to `rect`.
    static func fill(_ rect: CGRect, in context: inout GraphicsContext, color: Color) {
        guard rect.width > 0, rect.height > 0 else { return }
        var ctx = context
        ctx.clip(to: Path(rect))
        var path = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += T.hatchPitch
        }
        ctx.stroke(path, with: .color(color), lineWidth: T.hatchLine)
    }
}

// MARK: Countdown

/// The bar under the readout while a prompt waits: amber for the time gone, the track for what is left. Only for a prompt
/// with a timeout.
struct CountdownBar: View {
    /// Seconds since the prompt was asked.
    let waited: TimeInterval
    /// Seconds from asked to when Dashbar stops waiting.
    let total: TimeInterval
    /// "then in the session": what happens then.
    let endLabel: String

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(T.hair)
                Rectangle().fill(T.amber).frame(width: g.size.width * (total > 0 ? min(1, max(0, waited / total)) : 0))
            }
        }
        .clipShape(Capsule())
        .frame(height: T.Readout.countdown)
        .help("When the time is up, answer it in its session")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Asked \(InstrumentSpeech.seconds(waited)) ago, \(endLabel), \(InstrumentSpeech.seconds(total - waited)) left")
    }
}

// MARK: Trace

/// A small line sparkline from `values`, scaled to `range` (or the values' own span). 1.5 pt, secondary by default.
struct Trace: View {
    let values: [Double]
    var range: ClosedRange<Double>? = nil
    var color: Color = T.text2
    var lineWidth: CGFloat = T.Runway.line
    /// A dot on the latest value.
    var endDot = false
    /// Room kept after the latest value, so its dot is drawn whole.
    var endInset: CGFloat = 0

    var body: some View {
        Canvas { ctx, size in
            guard values.count > 1 else { return }
            let lo = range?.lowerBound ?? (values.min() ?? 0)
            let hi = range?.upperBound ?? (values.max() ?? 1)
            let span = max(hi - lo, .ulpOfOne)
            let inset = endDot ? T.Runway.dot : lineWidth / 2
            func point(_ i: Int) -> CGPoint {
                let v = min(max(values[i], lo), hi)
                return CGPoint(x: CGFloat(i) / CGFloat(values.count - 1) * (size.width - endInset),
                               y: inset + (1 - CGFloat((v - lo) / span)) * (size.height - 2 * inset))
            }
            var p = Path()
            p.move(to: point(0))
            for i in 1..<values.count { p.addLine(to: point(i)) }
            ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            if endDot {
                let e = point(values.count - 1)
                let r = T.Runway.dot
                ctx.fill(Path(ellipseIn: CGRect(x: e.x - r, y: e.y - r, width: 2 * r, height: 2 * r)), with: .color(T.text))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Headings

/// A section's heading on a calm page: the space above it separates it, so it needs no hairline or column note.
struct PageHeading: View {
    let title: String
    var color: Color = T.text
    var body: some View {
        Text(title).font(T.Font.l3Bold).foregroundStyle(color).lineLimit(1).accessibilityAddTraits(.isHeader)
    }
}

/// A group's heading in the panel, 18 tall: its words (amber for Needs you, green for Working), and one quiet control on
/// the right when the group has one.
struct PanelHeading<Trailing: View>: View {
    let title: String
    var color: Color = T.text
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: T.Step.s8) {
            PageHeading(title: title, color: color)
            Spacer(minLength: T.Step.s8)
            trailing()
        }
        .frame(height: T.Panel.heading)
        .padding(.bottom, T.Panel.headingBelow)
    }
}

extension PanelHeading where Trailing == EmptyView {
    init(title: String, color: Color = T.text) { self.init(title: title, color: color) { EmptyView() } }
}

/// A quiet word that goes somewhere or does something: "Usage ›", "Select all".
struct QuietLink: View {
    let title: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title).font(T.Font.l2).foregroundStyle(hover ? T.text : T.text2)
                .touchTarget()
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(title.replacingOccurrences(of: " ›", with: ""))
        .accessibilityHint(help)
    }
}

// MARK: Buttons and pills

/// A 24-point icon button: glyph 12 (14 in the header and footer), radius 6, a 30-point hit area on touch.
struct InstrumentIconButton: View {
    let symbol: String
    let help: String
    var glyph: CGFloat = T.IconButton.glyph
    /// Drawn pressed: the header's play button while paused.
    var pressed = false
    /// Secondary for row actions; the header and footer use tertiary.
    var color: Color = T.text2
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: glyph, weight: .medium))
                .foregroundStyle(hover || pressed ? T.text : color)
                .frame(width: T.IconButton.size, height: T.IconButton.size)
                .background(RoundedRectangle(cornerRadius: T.IconButton.radius, style: .continuous)
                    .fill(pressed ? T.fillPress : hover ? T.fillHover : Color.clear))
                .touchTarget()
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(pressed ? .isSelected : [])
    }
}

/// A port as a link ("localhost:4000" in words to VoiceOver), blue: the only blue text in the panel.
struct PortLink: View {
    let port: Int
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(verbatim: ":\(port)").font(T.Font.l2).monospacedDigit().foregroundStyle(T.link)
                .padding(.horizontal, T.Step.s4)
                .frame(height: T.IconButton.size)
                .background(RoundedRectangle(cornerRadius: T.IconButton.radius, style: .continuous)
                    .fill(hover ? T.fillPress : Color.clear))
                .touchTarget()
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .linkPointer()
        .help("Open localhost:\(port)")
        .accessibilityLabel("Open localhost \(port)")
    }
}

/// Allow once (filled), Deny (outline), Open session (text), Move to Trash (danger). The key glyph, when given,
/// sits 6 after the word in tertiary.
struct InstrumentPill: View {
    enum Style: Hashable { case filled, outline, text, danger }
    let title: String
    var key: String? = nil
    var style: Style = .outline
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: T.Pill.keyGap) {
                Text(title).font(style == .filled || style == .danger ? T.Font.l2Bold : T.Font.l2)
                if let key { Text(key).font(T.Font.l1).foregroundStyle(keyColor) }
            }
            .foregroundStyle(textColor)
            .padding(.horizontal, style == .text ? T.Pill.textHorizontal : T.Pill.horizontal)
            .frame(height: T.Pill.height)
            // Circular ends: a hosted (layer-backed) render draws a continuous capsule's outline with flat stubs at
            // its ends, which read as the pill being clipped.
            .background(Capsule(style: .circular).fill(fill))
            .overlay(Capsule(style: .circular).strokeBorder(stroke, lineWidth: T.hairline))
            .touchTarget()
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .fixedSize()
        .accessibilityLabel(title)
    }

    private var textColor: Color {
        switch style {
        case .filled: return T.panel
        case .outline: return T.text
        case .text: return hover ? T.text : T.text2
        case .danger: return T.red
        }
    }
    private var keyColor: Color { style == .filled ? T.panel.opacity(T.Opacity.pillKey) : T.text3 }
    private var fill: Color {
        switch style {
        case .filled: return hover ? T.text.opacity(T.Opacity.pillHover) : T.text
        case .outline, .text: return hover ? T.fillHover : .clear
        case .danger: return hover ? T.red.opacity(T.Opacity.dangerHover) : .clear
        }
    }
    private var stroke: Color {
        switch style {
        case .filled, .text: return .clear
        case .outline: return hover ? T.text3 : T.hairStrong
        case .danger: return T.red.opacity(T.Opacity.dangerStroke)
        }
    }
}

// MARK: Key hints

/// A key glyph and a word, where a key needs saying ("esc clears", beside the filter). The key is secondary, the word
/// tertiary, both l1.
struct KeyHint: View, Hashable {
    let key: String
    let word: String

    var body: some View {
        HStack(spacing: T.hintKeyGap) {
            Text(key).foregroundStyle(T.text2)
            Text(word).foregroundStyle(T.text3)
        }
        .font(T.Font.l1)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(key), \(word)")
    }
}

// MARK: Prompt focus ring

/// The ring round the prompt the keys answer: 2 pt link blue, 5 outside the block, radius 10. Drawn only when two or
/// more prompts wait (a single prompt is the ringed one without a ring).
struct PromptFocusRing: View {
    var body: some View {
        RoundedRectangle(cornerRadius: T.FocusRing.radius, style: .continuous)
            .strokeBorder(T.link, lineWidth: T.FocusRing.width)
            .accessibilityHidden(true)
    }
}

extension View {
    /// Draws `PromptFocusRing` round this view when `shown`.
    func promptFocusRing(_ shown: Bool) -> some View {
        overlay {
            if shown { PromptFocusRing().padding(-T.FocusRing.outset).allowsHitTesting(false) }
        }
    }
}

// MARK: Rows

/// What sits at a row's start.
enum RowGlyph {
    case none
    /// A tool's glyph in its colour.
    case tool(InstrumentTool)
    /// Anything else (a tick box, an app icon).
    case custom(AnyView)
}

/// The fill behind a row the pointer or the keyboard is on, 8 past its content; the ring only for the keyboard.
struct RowFill: View {
    let shown: Bool
    var ringed = false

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

/// The panel's row: a glyph, a name, its ports, one quiet word, and its figure on the right. One line (32), or two (46)
/// with `caption` under the name for an agent that is working or waiting. What else is known (`detail`) shows while the
/// pointer or the keyboard is on the row, or it is open; a touch Mac has no hover to wait for, so it always shows there.
struct PanelRow: View {
    /// A session's title, which truncates, and what must not be cut short ("· 3 subagents").
    struct Caption {
        var text: String
        var tail: String? = nil
    }

    var glyph: RowGlyph = .none
    let title: String
    /// After the name: ports, usually.
    var links: AnyView? = nil
    /// One quiet word or two after it: "barely used", "node_modules · in use".
    var quiet: String? = nil
    var caption: Caption? = nil
    /// Shown while the row is pointed at, selected or open.
    var detail: AnyView? = nil
    /// Shown in its place the rest of the time (a context window filling up).
    var note: AnyView? = nil
    /// Before the figure: a small trace.
    var drawing: AnyView? = nil
    var value: String? = nil
    var valueColor: Color = T.text2
    var valueWidth: CGFloat = T.Panel.value
    var isOpen = false
    /// The keyboard is on it.
    var isSelected = false
    /// Under the row, in line with its name: a prompt, a question, what a click opened.
    var below: AnyView? = nil
    /// What VoiceOver says for the row.
    let spoken: String
    /// A click opens it, rather than doing something else (ticking a folder).
    var expands = true
    /// Nil for a row with nothing to open.
    var action: (() -> Void)? = nil

    @Environment(\.touchFriendly) private var touch
    @State private var hover = false

    /// A render shows one row as if the pointer were on it with `DASHBAR_PANEL_ROW="docs-site"`.
    private static let pointed = CommandLine.arguments.contains("--demo") ? ProcessInfo.processInfo.environment["DASHBAR_PANEL_ROW"] : nil

    private var isLit: Bool { hover || isSelected || isOpen || Self.pointed == title }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            main
            if let below { below.padding(.leading, indent) }
        }
    }

    private var indent: CGFloat { if case .none = glyph { return 0 }; return T.Panel.indent }

    private var main: some View {
        HStack(alignment: .top, spacing: T.Step.s8) {
            glyphView
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: T.Step.s8) {
                    // The ports sit closer to the name than their own hover fill's room would put them.
                    HStack(spacing: T.Step.s4) {
                        Text(title).font(caption == nil ? T.Font.l3 : T.Font.l3Medium).foregroundStyle(T.text)
                            .lineLimit(1).truncationMode(.middle)
                        if let links { links.fixedSize() }
                    }
                    .layoutPriority(1)
                    if let quiet { Text(quiet).font(T.Font.l2).foregroundStyle(T.text2).lineLimit(1).truncationMode(.tail) }
                    Spacer(minLength: 0)
                    if caption == nil { extra.layoutPriority(0.5) }   // the quiet word gives way first
                    if let drawing { drawing }
                    if let value {
                        Text(value).font(T.Font.f1).foregroundStyle(valueColor).lineLimit(1).fixedSize()
                            .frame(minWidth: valueWidth, alignment: .trailing)
                    }
                }
                .frame(height: T.Size.l3Line)
                if let caption {
                    HStack(spacing: T.Row.captionGap) {
                        Text(caption.text).lineLimit(1).truncationMode(.tail)
                        if let tail = caption.tail { Text(tail).fixedSize() }
                        Spacer(minLength: T.Step.s8)
                        extra
                    }
                    .font(T.Font.l2).foregroundStyle(T.text2)
                    .frame(height: T.Size.l2Line)
                }
            }
        }
        .frame(height: caption == nil ? T.Panel.row : T.Panel.twoLineRow)
        .background { RowFill(shown: isLit, ringed: isSelected) }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { action?() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spoken)
        .accessibilityValue(action == nil || !expands ? "" : isOpen ? "Expanded" : "Collapsed")
        .accessibilityAddTraits(action != nil ? .isButton : [])
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction { action?() }
    }

    @ViewBuilder private var glyphView: some View {
        switch glyph {
        case .none: EmptyView()
        case .tool(let tool): ToolGlyph(tool: tool).frame(width: T.Size.glyph, height: T.Size.l3Line)
        case .custom(let view): view.frame(width: T.Size.glyph, height: T.Size.l3Line)
        }
    }

    @ViewBuilder private var extra: some View {
        if isLit || touch {
            if let detail { detail } else { note }
        } else {
            note
        }
    }
}

/// A row's hover words: "Opus · context 12%", "up 52m".
struct RowDetail: View {
    let text: String
    var body: some View {
        Text(text).font(T.Font.l2).monospacedDigit().foregroundStyle(T.text2).lineLimit(1).truncationMode(.tail)
    }
}

/// Up to three ports as links, then "+9".
struct PortLinks: View {
    let ports: [Int]
    var body: some View {
        let p = OverviewRules.shownPorts(ports)
        HStack(spacing: 0) {
            ForEach(p.shown, id: \.self) { port in PortLink(port: port) { Launcher.browse(port: port) } }
            if p.more > 0 {
                Text(verbatim: "+\(p.more)").font(T.Font.l2).monospacedDigit().foregroundStyle(T.text2)
                    .help("Ports " + ports.map { ":\($0)" }.joined(separator: ", "))
                    .accessibilityLabel("and \(p.more) more ports")
            }
        }
    }
}

// MARK: Plan limits as bars

/// A limit as a bar: the track is the whole limit, solid to what is used, faint on to where it is heading at its reset
/// (amber if it runs out first), red once used up.
struct ForecastBar: View {
    let used: Double
    let model: RunwayModel?
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            func bar(_ f: Double, _ color: Color) {
                guard f > 0 else { return }
                ctx.fill(Path(CGRect(x: 0, y: 0, width: size.width * min(f, 1), height: size.height)), with: .color(color))
            }
            ctx.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2))
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(T.hair))
            if let end = model?.forecastEnd {
                bar(end.y, (model?.isRunningOut == true ? T.amber : color).opacity(T.Opacity.forecast))
            }
            bar(LimitBar.shownFraction(used), used >= 100 ? T.red : color)
        }
        .frame(height: T.Page.limitBar)
        .opacity(model?.staleSince != nil ? T.Opacity.stale : 1)
    }
}

/// One plan limit in the panel: its tool and window, its bar, how much is used and when it resets (or, in amber, when it
/// runs out). A click opens how it was used and the forecast.
struct PanelLimitLine: View {
    let tool: InstrumentTool
    let account: String?
    let label: String
    let limit: RateLimit
    let model: RunwayModel?
    let now: Date
    let columns: Columns
    let isOpen: Bool
    var isSelected = false
    /// Today's share of it, under the forecast (Usage).
    var share: TodayShare? = nil
    /// Added to what pointing at it says.
    var note: String? = nil
    let toggle: () -> Void
    @State private var hover = false

    /// The name and the words columns, as wide as the widest in the list so every bar starts and ends together. Measured
    /// from the font, so the first frame is already right.
    struct Columns: Equatable {
        var name = T.Panel.limitName
        var words = T.Panel.limitReset

        static func fitting(_ lines: [(tool: InstrumentTool, account: String?, label: String, words: String)]) -> Columns {
            func width(_ s: String, _ size: CGFloat) -> CGFloat {
                ceil((s as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)]).width)
            }
            var c = Columns()
            for l in lines {
                let names = names(l.tool, l.account, l.label)
                c.name = max(c.name, width(names.lead, T.Size.l3) + T.Step.s6 + width(names.rest, T.Size.l3))
                c.words = max(c.words, width(l.words, T.Size.l2))
            }
            let fixed = T.Panel.indent + T.Panel.limitBarLeast + T.Panel.limitPercent + 3 * T.Step.s8
            c.name = min(c.name, T.contentWidth - fixed - c.words)
            return c
        }
    }

    /// What the line is called: "Claude" and "Work · 5-hour". A limit of one of a tool's model groups goes by the group's
    /// name ("Gemini", "Weekly"), beside the tool's glyph: with the tool's name too, the window would be cut off.
    static func names(_ tool: InstrumentTool, _ account: String?, _ label: String) -> (lead: String, rest: String) {
        if let dot = label.range(of: " · ") { return (String(label[..<dot.lowerBound]), String(label[dot.upperBound...])) }
        return (tool.name, [account, label].compactMap { $0 }.joined(separator: " · "))
    }

    private var percent: Int { Int(max(0, limit.usedPercent).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model == nil {
                line   // no window, so nothing to forecast or open
            } else {
                Button(action: toggle) { line }
                    .buttonStyle(PressStyle())
                    .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
                    .accessibilityHint(isOpen ? "Hides the forecast" : "Shows how it was used and the forecast")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            if isOpen, let model { chart(model).transition(.opacity) }
        }
    }

    private var line: some View {
        let words = UsageRules.shortLimitWords(limit, verdict: model?.verdict, now: now)
        let names = Self.names(tool, account, label)
        return HStack(spacing: T.Step.s8) {
            ToolGlyph(tool: tool)
            HStack(spacing: T.Step.s6) {
                Text(names.lead).foregroundStyle(T.text).fixedSize()
                Text(names.rest).foregroundStyle(T.text2)
            }
            .frame(width: columns.name, alignment: .leading)
            ForecastBar(used: limit.usedPercent, model: model, color: tool.color)
            Text("\(percent)%").foregroundStyle(T.text).frame(width: T.Panel.limitPercent, alignment: .trailing)
            Text(words.text).font(T.Font.l2)
                .foregroundStyle(words.tone == .problem ? T.red : words.tone == .attention ? T.amber : T.text2)
                .frame(width: columns.words, alignment: .trailing)
        }
        .font(T.Font.l3).monospacedDigit().lineLimit(1)
        .frame(height: T.Panel.row)
        .background { RowFill(shown: hover || isSelected || isOpen, ringed: isSelected) }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .help([names.lead == tool.name ? nil : tool.name, model.map { $0.verdictText }, LimitBar.sourceNote(limit), note].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(InstrumentSpeech.expand([tool.name, account, label, "\(percent)% used", model?.verdictText ?? words.text]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")))
    }

    private func chart(_ m: RunwayModel) -> some View {
        VStack(alignment: .leading, spacing: T.Step.s4) {
            UsageRunwayView.drawing(m, color: tool.color, height: T.Panel.limitChart)
            UsageRunwayView.verdict(m)
            if let share {
                Text(UsageRules.shareLine(share, pace: limit.pace(now: now), limit: label, now: now))
                    .font(T.Font.l2).foregroundStyle(T.text2).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                    .help(share.help)
                    .accessibilityLabel(share.spoken)
            }
        }
        .padding(.top, T.Step.s4)
        .padding(.bottom, T.Step.s10)
    }
}

// MARK: Runway

/// One sample of a limit: how far through its window, and how much of the limit was used then (both 0…1).
struct RunwayPoint: Hashable {
    var elapsed: Double
    var used: Double
}

/// What a limit is on course for.
enum RunwayState: Hashable {
    /// The forecast stays under 100% to the reset.
    case onCourse
    /// The forecast reaches 100% at `at` (a fraction of the window; 1 when it is about the reset). The time is said in
    /// the words under the drawing, never inside it.
    case runsOutEarly(at: Double)
    /// Under a quarter of the window gone: the used line only, no forecast.
    case tooEarly
    /// The limit reached 100% at `since` (a fraction of the window) and holds until the reset.
    case usedUp(since: Double)
}

/// A limit drawn to its reset (the drawing alone, 20 tall): a dotted 100% line, the used-so-far line in the tool's
/// colour, a now line with a dot, and the forecast at the current pace as a dashed line to the reset with an end
/// tick. Running out early: the dash stops at 100%, a red mark stands there and the rest is hatched red. Used up: a
/// red line along 100% from when it was hit and red hatch to the reset. Stale: 45% opacity. No words are drawn inside
/// the plot, where they would cover the line, the now marker or the forecast.
struct Runway: View {
    /// The used line, oldest first.
    let points: [RunwayPoint]
    /// Where now is in the window (0…1).
    let now: Double
    /// The share used at the reset at the current pace (may be over 1); nil draws no forecast.
    var forecast: Double? = nil
    let color: Color
    var state: RunwayState = .onCourse
    var stale = false
    /// Day boundaries inside the window (weekly limits), as fractions.
    var dayTicks: [Double] = []
    /// Today's span inside the window, shaded (Usage's weekly runways).
    var today: ClosedRange<Double>? = nil
    /// Taller where a page opens one limit's drawing.
    var height: CGFloat = T.Runway.height
    /// What VoiceOver hears for the drawing; nil when the line above it has said it.
    var accessibilityText: String? = nil

    private var used: Double { points.last?.used ?? 0 }

    var body: some View {
        Canvas { ctx, size in draw(&ctx, size) }
            .frame(height: height)
            .opacity(stale ? T.Opacity.stale : 1)
            .accessibilityElement()
            .accessibilityLabel(accessibilityText ?? "")
            .accessibilityHidden(accessibilityText == nil)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        func x(_ f: Double) -> CGFloat { CGFloat(min(max(f, 0), 1)) * w }
        func y(_ p: Double) -> CGFloat { h - 1 - CGFloat(min(max(p, 0), 1)) * (h - T.Runway.topRoom - 1) }
        let top = y(1)
        func line(_ a: CGPoint, _ b: CGPoint, _ c: Color, _ width: CGFloat, dash: [CGFloat] = []) {
            var p = Path(); p.move(to: a); p.addLine(to: b)
            ctx.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: width, lineCap: dash.isEmpty ? .round : .butt, dash: dash))
        }
        if let today {
            ctx.fill(Path(CGRect(x: x(today.lowerBound), y: 0, width: x(today.upperBound) - x(today.lowerBound), height: h - 1)),
                     with: .color(T.inset))
        }
        // The panel names the dotted line where it starts, so the height reads as the share used. The line there is
        // always low (a window starts near 0), so the word has the corner to itself, unless now is still in that corner
        // (just after a reset): then the word stands right of the now line and its dot, and the dotted line runs on
        // either side of it.
        let text = ctx.resolve(Text("100%").font(T.Font.axis).foregroundColor(T.text3))
        let s = text.measure(in: size)
        let mid = max(top + 0.5, s.height / 2)
        let clear = x(now) + T.Runway.dot + T.Runway.scaleGap
        let labelX: CGFloat = x(now) - T.Runway.dot < s.width + T.Runway.scaleGap ? clear : 0
        ctx.draw(text, in: CGRect(x: labelX, y: mid - s.height / 2, width: s.width, height: s.height))
        if labelX > 0, labelX - T.Runway.scaleGap > 0 {
            line(CGPoint(x: 0, y: top + 0.5), CGPoint(x: labelX - T.Runway.scaleGap, y: top + 0.5), T.text3, T.hairline,
                 dash: T.Runway.capDash)
        }
        let capStart = labelX + s.width + T.Runway.scaleGap
        line(CGPoint(x: capStart, y: top + 0.5), CGPoint(x: w, y: top + 0.5), T.text3, T.hairline, dash: T.Runway.capDash)
        line(CGPoint(x: 0, y: h - 0.5), CGPoint(x: w, y: h - 0.5), T.hairStrong, T.hairline)
        for d in dayTicks where d > 0 && d < 1 {
            line(CGPoint(x: x(d), y: h - T.Runway.dayTick), CGPoint(x: x(d), y: h), T.hairStrong, T.hairline)
        }
        if points.count > 1 {
            var p = Path()
            p.move(to: CGPoint(x: x(points[0].elapsed), y: y(points[0].used)))
            for pt in points.dropFirst() { p.addLine(to: CGPoint(x: x(pt.elapsed), y: y(pt.used))) }
            ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: T.Runway.line, lineCap: .round, lineJoin: .round))
        }
        let xn = x(now)
        switch state {
        case .usedUp(let since):
            let xh = x(since)
            Hatch.fill(CGRect(x: xh, y: top, width: w - xh, height: h - 1 - top), in: &ctx, color: T.hatchRed)
            line(CGPoint(x: xh, y: top), CGPoint(x: xn, y: top), T.red, T.Runway.line)
        case .tooEarly:
            break
        case .runsOutEarly(let at):
            // The mark stands whole inside the drawing, even at the reset, where there is nothing left to hatch.
            let xo = min(x(at), w - T.Runway.line / 2)
            if xo < w - T.Runway.line {
                Hatch.fill(CGRect(x: xo, y: top, width: w - xo, height: h - 1 - top), in: &ctx, color: T.hatchRed)
            }
            line(CGPoint(x: xn, y: y(used)), CGPoint(x: xo, y: top), color, T.Runway.line, dash: T.Runway.dash)
            line(CGPoint(x: xo, y: 0), CGPoint(x: xo, y: h), T.red, T.Runway.line)
        case .onCourse:
            if let forecast {
                line(CGPoint(x: xn, y: y(used)), CGPoint(x: w - 1, y: y(forecast)), color, T.Runway.line, dash: T.Runway.dash)
                line(CGPoint(x: w - 0.75, y: y(forecast) - T.Runway.endTick / 2), CGPoint(x: w - 0.75, y: y(forecast) + T.Runway.endTick / 2),
                     color, T.Runway.line)
            }
        }
        line(CGPoint(x: xn, y: 0), CGPoint(x: xn, y: h), T.nowLine, T.hairline)
        let r = T.Runway.dot
        let isUsedUp: Bool = { if case .usedUp = state { return true }; return false }()
        ctx.fill(Path(ellipseIn: CGRect(x: xn - r, y: y(used) - r, width: 2 * r, height: 2 * r)), with: .color(isUsedUp ? T.red : color))
    }
}

/// How a runway's words read: normal (the verdict's lead primary), running out (amber), used up (red), stale
/// (tertiary).
enum RunwayTone: Hashable {
    case normal, warn, bad, stale
}

/// The words under a runway (15 tall): the verdict on the left ("On course" · "about 88% at reset"), the reset on the
/// right in tertiary. Where the whole verdict and the reset don't fit on one line the verdict's rest is left out and
/// the lead stands alone; the reset is never cut.
struct RunwayVerdict: View {
    /// "On course", "Runs out at 16:03", "Runs out about when it resets", "Too early to forecast", "Used up".
    let lead: String
    /// " · about 88% at reset", " · 40m before reset", " · resets in 4h 12m".
    var rest: String = ""
    /// "resets 16:43 · in 2h 11m"; empty when the verdict already says it.
    var reset: String = ""
    var tone: RunwayTone = .normal

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(rest: rest, whole: true)
            row(rest: "", whole: false)
        }
        .font(T.Font.l2)
        .frame(height: T.Runway.verdictHeight)
    }

    /// `whole`: the verdict at its full width, so `ViewThatFits` passes over this row when it would be cut.
    private func row(rest: String, whole: Bool) -> some View {
        HStack(spacing: T.Step.s8) {
            (Text(lead).fontWeight(tone == .normal ? .medium : tone == .stale ? .regular : .semibold).foregroundStyle(leadColor)
             + Text(rest).foregroundStyle(restColor))
                .lineLimit(1)
                .fixedSize(horizontal: whole, vertical: false)
            Spacer(minLength: 0)
            Text(reset).foregroundStyle(T.text3).lineLimit(1).fixedSize()
        }
    }

    private var leadColor: Color {
        switch tone {
        case .normal: return T.text
        case .warn: return T.amber
        case .bad: return T.red
        case .stale: return T.text3
        }
    }
    private var restColor: Color {
        switch tone {
        case .normal: return T.text2
        case .warn: return T.amber
        case .bad: return T.red
        case .stale: return T.text3
        }
    }
}
