import SwiftUI
import AppKit

// MARK: - Instrument: the panel's shared parts
//
// The panel's "Instrument" design: no cards, hairlines and alignment do the grouping. Every tab opens with a
// `ReadoutView`, lists are hairline tables of `InstrumentRow`s under `GroupHeading`s, and plan limits are `RunwayBlock`s.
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

    /// A countdown (a value with tenths, "0:24") is minutes and seconds, said as such, never as a time of day; spans
    /// written short ("37m", "4m 10s") are spelled out.
    var spoken: String {
        let figure = dim != nil ? InstrumentSpeech.countdown(value) : InstrumentSpeech.expand(value + (unit.map { " " + $0 } ?? ""))
        return [figure, InstrumentSpeech.expand((captionLead ?? "") + caption)]
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// One of the readout's four cells: a label over a value.
struct ReadoutCell: Hashable {
    var label: String
    var value: String
    /// After the value, tertiary and smaller: "s" in "35 s", "%" in "12%" (tight; see `UnitGap`).
    var unit: String? = nil
    /// A tool glyph before the value ("✳ Claude · Opus").
    var tool: InstrumentTool? = nil
    /// The value's colour when it isn't primary: `UI.Instrument.link` for a port.
    var color: Color? = nil
    /// After the value and unit, tertiary at l2 (the window's cells): "since 13:40", "of 30".
    var note: String? = nil
    /// What VoiceOver says for the label when the drawn one leans on the glyph ("Antigravity Weekly" for "Weekly").
    var spokenLabel: String? = nil
}

/// The top of every tab: a sentence of at most two lines (first primary, second secondary), a large figure beside it,
/// an optional band (the countdown ruler or a trace), and up to four cells split by hairlines. 114 tall without a
/// band, 149 with one.
struct ReadoutView<Band: View>: View {
    var first: String
    var second: String? = nil
    /// On "needs you" the sentence breaks after the verb: line one is `first` (the workspace name, which truncates)
    /// followed by `firstKeep` (" wants", which never does), line two is `second`.
    var firstKeep: String? = nil
    var figure: ReadoutFigure
    var tone: ReadoutTone = .plain
    var cells: [ReadoutCell] = []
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
                band()
                    .frame(height: T.Readout.bandHeight)
                    .padding(.top, T.Readout.bandGap)
            }
            if !cells.isEmpty {
                ReadoutCells(cells: cells)
                    .padding(.top, T.Readout.cellsGap)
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
         tone: ReadoutTone = .plain, cells: [ReadoutCell] = []) {
        self.init(first: first, second: second, firstKeep: firstKeep, figure: figure, tone: tone, cells: cells) { EmptyView() }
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
                        // A long label ("Antigravity weekly") scales down a little before it truncates.
                        Text(cell.label).font(T.Font.l1).foregroundStyle(T.text3).lineLimit(1)
                            .minimumScaleFactor(T.Readout.labelMinScale)
                            .fixedSize(horizontal: false, vertical: true)   // scaled for width only, never for its line box
                            .frame(height: T.Size.l1Line)
                        Spacer(minLength: 0)
                        HStack(spacing: 0) {
                            if let tool = cell.tool {
                                ToolGlyph(tool: tool, size: T.Size.cellGlyph).padding(.trailing, T.Step.s4)
                            }
                            Text(cell.value).font(T.Font.f1).foregroundStyle(cell.color ?? T.text)
                                .lineLimit(1).truncationMode(.tail).layoutPriority(1)
                            if let unit = cell.unit {
                                Text(unit).font(T.Font.l2).foregroundStyle(T.text3).padding(.leading, UnitGap.padding(unit))
                                    .lineLimit(1).fixedSize()
                            }
                            if let note = cell.note {
                                Text(note).font(T.Font.l2).monospacedDigit().foregroundStyle(T.text3)
                                    .padding(.leading, T.Step.s8).lineLimit(1).truncationMode(.tail)
                            }
                        }
                        .frame(height: T.Size.f1Line)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The same room before the next cell's divider as after this one's: nothing runs into it.
                    .padding(.trailing, i < cells.count - 1 ? T.Readout.cellInset : 0)
                }
                .frame(height: T.Readout.cellHeight)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([cell.spokenLabel ?? cell.label, cell.value + (cell.unit.map { " " + $0 } ?? ""), cell.note.map(InstrumentSpeech.expand)]
                    .compactMap { $0 }.joined(separator: ", "))
            }
        }
    }
}

extension UI.Instrument.Readout {
    /// The least a readout cell's label scales to before it truncates.
    static let labelMinScale: CGFloat = 0.85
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
/// pages use. The figure's emphasised lead, the tone and the cells are mapped once here.
struct RulesReadout<Band: View>: View {
    /// What a cell's note becomes: appended to the value (the panel's narrow cells), the value's quiet unit (the window's
    /// Overview), its own tertiary text after the unit (the window's other pages), or left out.
    enum Notes { case appended, unit, separate, dropped }

    let readout: Readout
    /// The trace's start tag, and what VoiceOver hears for it.
    var bandLabel = ""
    var bandSpoken = ""
    /// Overview: "billing-api wants" / "to run a command." — the name gives way, the verb never does.
    var keepsVerb = false
    var notes: Notes = .appended
    /// The hairline that tops the table under the readout.
    var hairline = true
    /// A band of the page's own instead of the readout's (the workspace page's CPU trace over its own range).
    @ViewBuilder var band: () -> Band

    var body: some View {
        VStack(spacing: 0) {
            if Band.self != EmptyView.self {
                ReadoutView(first: first, second: second, firstKeep: keep, figure: figure, tone: tone, cells: cells, band: band)
            } else {
                switch readout.band {
                case .cpuTrace(let values)?:
                    ReadoutView(first: first, second: second, firstKeep: keep, figure: figure, tone: tone, cells: cells) {
                        TraceBand(values: values, range: 0...1, startLabel: bandLabel, accessibilityText: bandSpoken)
                    }
                case .countdown(let waited, let total, let end)?:
                    ReadoutView(first: first, second: second, firstKeep: keep, figure: figure, tone: tone, cells: cells) {
                        CountdownRuler(waited: waited, total: total, endLabel: end)
                    }
                case nil:
                    ReadoutView(first: first, second: second, firstKeep: keep, figure: figure, tone: tone, cells: cells)
                }
            }
            if hairline { Hairline() }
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
                             caption: lead.map { String(f.caption.dropFirst($0.count)) } ?? f.caption, captionLead: lead)
    }

    private var tone: ReadoutTone { ReadoutTone(readout.figure.tone) }

    private var cells: [ReadoutCell] {
        readout.cells.map { c in
            var cell = ReadoutCell(label: c.label, value: c.value, unit: c.unit, tool: c.tool.flatMap(InstrumentTool.init(rawValue:)),
                                   color: c.isLink ? T.link : nil, spokenLabel: c.spokenLabel)
            switch notes {
            case .appended: if let n = c.note { cell.value += " " + n }
            case .unit: if c.unit == nil, let n = c.note { cell.unit = n } else { cell.note = c.note }
            case .separate: cell.note = c.note
            case .dropped: break
            }
            return cell
        }
    }
}

extension RulesReadout where Band == EmptyView {
    init(readout: Readout, bandLabel: String = "", bandSpoken: String = "", keepsVerb: Bool = false,
         notes: Notes = .appended, hairline: Bool = true) {
        self.init(readout: readout, bandLabel: bandLabel, bandSpoken: bandSpoken, keepsVerb: keepsVerb, notes: notes,
                  hairline: hairline) { EmptyView() }
    }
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
    /// heading or row `Readout.below` under the readout's hairline (the panel's content has 12 above it already). Every
    /// tab's body uses it.
    func instrumentTabBody() -> some View {
        padding(.horizontal, UI.Instrument.gutter - UI.gutter).padding(.top, T.Readout.below - UI.Space.m)
    }

    /// The hairline over a heading that follows other content, `Group.above` over the heading: the space between groups.
    @ViewBuilder func headingRule(_ shown: Bool = true) -> some View {
        if shown {
            padding(.top, T.Group.above).overlay(alignment: .top) { Hairline() }
        } else {
            self
        }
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

// MARK: Countdown ruler

/// The ticked ruler under a readout while something needs you: "asked" at the left, "times out at 1:00" at the right,
/// 60 ticks over the minute the prompt waits (a major every 10), the elapsed part hatched, and an amber playhead
/// labelled "now". Only for a prompt with a timeout.
struct CountdownRuler: View {
    /// Seconds since the prompt was asked.
    let waited: TimeInterval
    /// Seconds from asked to timeout.
    let total: TimeInterval
    /// "times out at 1:00".
    let endLabel: String
    var startLabel = "asked"
    var nowLabel = "now"
    var tone: Color = T.amber

    private var fraction: CGFloat { total > 0 ? CGFloat(min(1, max(0, waited / total))) : 0 }

    /// A tag's width at l1, to tell when two would touch.
    private static func width(_ s: String, bold: Bool = false) -> CGFloat {
        let font = NSFont.systemFont(ofSize: T.Size.l1, weight: bold ? .semibold : .regular)
        return (s as NSString).size(withAttributes: [.font: font]).width
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let px = fraction * w
            // "now" wins where the tags would touch: the end tags give way to it.
            let nowHalf = Self.width(nowLabel, bold: true) / 2 + T.Step.s6
            ZStack(alignment: .topLeading) {
                Text(startLabel).font(T.Font.l1).foregroundStyle(T.text3)
                    .opacity(px - nowHalf < Self.width(startLabel) ? 0 : 1)
                Text(endLabel).font(T.Font.l1).foregroundStyle(T.text3)
                    .frame(width: w, alignment: .trailing)
                    .opacity(px + nowHalf > w - Self.width(endLabel) ? 0 : 1)
                NowTag(text: nowLabel, x: px, width: w, color: tone)
                Canvas { ctx, size in
                    let h = size.height - 2   // 14: the ticks' height; the baseline sits under it
                    Hatch.fill(CGRect(x: 0, y: 0, width: px, height: h), in: &ctx, color: T.hatch)
                    let n = T.Readout.rulerTicks
                    for i in 0...n {
                        let x = min(size.width - 0.5, max(0.5, CGFloat(i) / CGFloat(n) * size.width))
                        let major = i % T.Readout.rulerMajorEvery == 0
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: h - (major ? T.Readout.rulerMajor : T.Readout.rulerMinor)))
                        p.addLine(to: CGPoint(x: x, y: h))
                        ctx.stroke(p, with: .color(T.tick.opacity(major ? 1 : T.Opacity.minorTick)), lineWidth: T.hairline)
                    }
                    var base = Path()
                    base.move(to: CGPoint(x: 0, y: h + 0.5))
                    base.addLine(to: CGPoint(x: size.width, y: h + 0.5))
                    ctx.stroke(base, with: .color(T.hair), lineWidth: T.hairline)
                    let head = CGRect(x: px - T.Readout.playhead / 2, y: -1, width: T.Readout.playhead, height: h + 1)
                    ctx.fill(Path(roundedRect: head, cornerRadius: T.Readout.playhead / 2), with: .color(tone))
                }
                .frame(height: T.Readout.bandHeight - T.Readout.bandTags)
                .offset(y: T.Readout.bandTags)
            }
        }
        .frame(height: T.Readout.bandHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Asked \(InstrumentSpeech.seconds(waited)) ago, \(endLabel), \(InstrumentSpeech.seconds(total - waited)) left")
    }
}

/// A tag centred over `x`, kept inside the band.
private struct NowTag: View {
    let text: String
    let x: CGFloat
    let width: CGFloat
    let color: Color
    var body: some View {
        Text(text).font(T.Font.l1).fontWeight(.semibold).foregroundStyle(color).fixedSize()
            .alignmentGuide(.leading) { d in
                let left = min(max(0, x - d.width / 2), max(0, width - d.width))
                return -left
            }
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
    /// A hairline along the bottom.
    var baseline = false

    var body: some View {
        Canvas { ctx, size in
            if baseline {
                var b = Path()
                b.move(to: CGPoint(x: 0, y: size.height + 0.5))
                b.addLine(to: CGPoint(x: size.width, y: size.height + 0.5))
                ctx.stroke(b, with: .color(T.hair), lineWidth: T.hairline)
            }
            guard values.count > 1 else { return }
            let lo = range?.lowerBound ?? (values.min() ?? 0)
            let hi = range?.upperBound ?? (values.max() ?? 1)
            let span = max(hi - lo, .ulpOfOne)
            let inset = endDot ? T.Runway.dot : lineWidth / 2
            func point(_ i: Int) -> CGPoint {
                let v = min(max(values[i], lo), hi)
                return CGPoint(x: CGFloat(i) / CGFloat(values.count - 1) * size.width,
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

/// A trace as a readout band: tags above ("CPU, 2 min ago" … "now"), the line under them.
struct TraceBand: View {
    let values: [Double]
    var range: ClosedRange<Double>? = nil
    let startLabel: String
    var endLabel = "now"
    /// What VoiceOver hears: "CPU over the last two minutes, now 34%".
    var accessibilityText: String

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(startLabel)
                Spacer(minLength: T.Step.s8)
                Text(endLabel)
            }
            .font(T.Font.l1).foregroundStyle(T.text3)
            .frame(height: T.Readout.bandTags, alignment: .top)
            Trace(values: values, range: range, endDot: true, baseline: true)
        }
        .frame(height: T.Readout.bandHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }
}

// MARK: Group heading

/// The state a group of rows is in: its word is amber for "Needs you", green for "Working", secondary otherwise.
enum GroupTone: Hashable {
    case needsYou, working, plain
    var color: Color {
        switch self {
        case .needsYou: return T.amber
        case .working: return T.green
        case .plain: return T.text2
        }
    }
}

/// "Working 2 … running for": the state in words in its colour, the count, and a column note on the right. 22 tall.
/// `rule` draws the hairline above it (every group but the first under a readout).
struct GroupHeading: View {
    let title: String
    var count: Int? = nil
    var tone: GroupTone = .plain
    var column: String? = nil
    var rule = false

    var body: some View {
        HStack(spacing: T.Group.gap) {
            Text(title).font(T.Font.l2Bold).foregroundStyle(tone.color)
            if let count { Text(verbatim: "\(count)").font(T.Font.l2).monospacedDigit().foregroundStyle(T.text3) }
            Spacer(minLength: T.Step.s8)
            if let column { Text(column).font(T.Font.l1).foregroundStyle(T.text3) }
        }
        .lineLimit(1)
        .frame(height: T.Group.height)
        .headingRule(rule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, count.map(String.init), column].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isHeader)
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

/// A key glyph and a word: "⏎ open", "1–5 tabs". The key is secondary, the word tertiary, both l1.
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
        .accessibilityLabel("\(Self.spoken(key)), \(word)")
    }

    static func spoken(_ key: String) -> String {
        switch key {
        case "⏎": return "Return"
        case "⌫": return "Delete"
        case "↑↓": return "Up and down arrows"
        case "←→": return "Left and right arrows"
        case "⌘K": return "Command K"
        case "⌘O": return "Command O"
        case "1–5": return "1 to 5"
        default: return key
        }
    }
}

/// Key hints in a row, 10 apart; those that don't fit are left out from the end.
struct KeyHintBar: View {
    let hints: [KeyHint]
    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Array(stride(from: hints.count, through: 0, by: -1)), id: \.self) { n in
                HStack(spacing: T.hintGap) { ForEach(hints.prefix(n), id: \.self) { $0 } }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Keys")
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

// MARK: Table row

/// What sits in a row's glyph column.
enum RowGlyph {
    case none
    /// A tool's glyph in its colour.
    case tool(InstrumentTool)
    /// A neutral SF Symbol in tertiary.
    case symbol(String)
    /// Anything else (a checkbox, an app icon).
    case custom(AnyView)
}

/// A row's caption: the text truncates first; `plus` (green, "+3" subagents) and `tail` ("· Sonnet · 34%") never do.
struct RowCaption {
    var text: String
    var plus: String? = nil
    var tail: String? = nil
    /// A folder kind or command: SF Mono at l1.
    var mono = false
}

/// The table row. Columns: number 24 · glyph 18 · title (flexible) · trailing (min 56, 8 before it). Two lines (41)
/// with a caption, one line (24) without. Hover, keyboard selection or an open row show the fill, and swap the trailing
/// value for the quick actions; on a touch Mac the actions sit under the caption at 30 pt and the value stays.
struct InstrumentRow: View {
    var number: Int? = nil
    var glyph: RowGlyph = .none
    let title: String
    /// Secondary text on the title's line, after it ("Sonnet", "python jupyter-lab").
    var inline: String? = nil
    /// Links on the title's line after `inline` (ports): any view, usually `PortLink`s.
    var inlineLinks: AnyView? = nil
    var caption: RowCaption? = nil
    /// The right-aligned figure: "4:09", "412 MB".
    var value: String? = nil
    var valueColor: Color? = nil
    /// A chevron after the title, turned down while `isOpen`.
    var chevron = false
    var isOpen = false
    /// Keyboard selection: the fill and a thin link ring.
    var isSelected = false
    /// One line (24) without a caption, regular weight and secondary title; set to override.
    var compact: Bool? = nil
    /// Quick actions, shown on hover, selection or while open (always on touch).
    var actions: AnyView? = nil
    /// Under the row, indented to the glyph column: a prompt, or an open row's detail.
    var below: AnyView? = nil
    /// Overrides what VoiceOver says for the row.
    var accessibilityText: String? = nil
    var action: (() -> Void)? = nil

    @Environment(\.touchFriendly) private var touch
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hover = false

    /// The trailing value's drawn width (f1, monospaced digits), so the caption stops at its left edge. Measured from
    /// the font rather than read back from layout, so the first frame (and an offline render) is already right.
    private var valueWidth: CGFloat {
        let font = NSFont.monospacedDigitSystemFont(ofSize: T.Size.f1, weight: .regular)
        return ceil(((value ?? "") as NSString).size(withAttributes: [.font: font]).width)
    }

    @State private var actionsWidth: CGFloat = 0
    private var isCompact: Bool { compact ?? (caption == nil) }
    private var showsActions: Bool { actions != nil && (touch || hover || isSelected || isOpen) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            main
            if let below {
                below.padding(.leading, T.Row.belowIndent)
            }
        }
    }

    private var main: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(number.map { String(format: "%02d", $0) } ?? "")
                .font(T.Font.l1Mono).foregroundStyle(T.text3)
                .frame(width: T.Row.number, height: T.Size.l3Line, alignment: .leading)
                .accessibilityHidden(true)
            glyphView
                .frame(width: T.Row.glyph, height: T.Size.l3Line, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                // The value sits on the title's line only: the caption under it runs on to the value's own left edge,
                // not to the trailing column's 56-point minimum.
                HStack(alignment: .top, spacing: 0) {
                    fittedTitleLine.frame(height: T.Size.l3Line).frame(maxWidth: .infinity, alignment: .leading)
                    trailing
                }
                if let caption {
                    captionLine(caption).frame(height: T.Size.l2Line)
                        .padding(.trailing, (value ?? "").isEmpty ? 0 : valueWidth + T.Row.trailingLead)
                }
                if touch, let actions {
                    HStack(spacing: T.IconButton.spacing) { actions }
                        .frame(minHeight: TouchSize.target)
                        .padding(.leading, -T.Step.s4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, isCompact ? T.Row.compactVertical : T.Row.vertical)
        .background {
            RoundedRectangle(cornerRadius: T.Radius.rowHover, style: .continuous)
                .fill(hover || isOpen || isSelected ? T.fillHover : Color.clear)
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: T.Radius.rowHover, style: .continuous)
                            .strokeBorder(T.link.opacity(T.Opacity.selectionRing), lineWidth: T.FocusRing.rowWidth)
                    }
                }
                .padding(.horizontal, -T.Row.hoverInset)
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { action?() }
        .help(title)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText ?? spoken)
        .accessibilityAddTraits(action != nil ? .isButton : [])
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction { action?() }
    }

    private var spoken: String {
        [title, inline, caption.map { [$0.text, $0.plus, $0.tail].compactMap { $0 }.joined(separator: " ") }, value]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    @ViewBuilder private var glyphView: some View {
        switch glyph {
        case .none: Color.clear
        case .tool(let tool): ToolGlyph(tool: tool)
        case .symbol(let name):
            Image(systemName: name).font(.system(size: T.Size.glyph)).foregroundStyle(T.text3)
                .frame(width: T.Size.glyph, height: T.Size.glyph).accessibilityHidden(true)
        case .custom(let view): view
        }
    }

    private func titleLine(links: Bool, inline showsInline: Bool) -> some View {
        // Without the links, the "·" that led up to them goes too.
        let inline = showsInline ? (links ? inline : inline.map { $0.hasSuffix(" ·") ? String($0.dropLast(2)) : $0 }) : nil
        return HStack(spacing: T.Row.titleGap) {
            Text(title)
                .font(isCompact ? T.Font.l3 : T.Font.l3Medium)
                .foregroundStyle(isCompact ? T.text2 : T.text)
                .lineLimit(1).truncationMode(.middle)
                .layoutPriority(1)
            if let inline {
                // Short (a model, a command): kept whole, so the title is what gives way.
                Text(inline).font(T.Font.l2).foregroundStyle(T.text3).lineLimit(1).fixedSize()
            }
            if links, let inlineLinks { inlineLinks.fixedSize() }
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: T.Size.chevron, weight: .semibold))
                    .foregroundStyle(T.text3)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: isOpen)
                    .accessibilityHidden(true)
            }
        }
    }

    private func captionLine(_ c: RowCaption) -> some View {
        HStack(spacing: T.Row.captionGap) {
            Text(c.text)
                .font(c.mono ? T.Font.l1Mono : T.Font.l2)
                .foregroundStyle(T.text2)
                .lineLimit(1).truncationMode(.tail)
            if let plus = c.plus { Text(plus).font(T.Font.l2).foregroundStyle(T.green).fixedSize() }
            if let tail = c.tail { Text(tail).font(T.Font.l2).foregroundStyle(T.text3).fixedSize() }
        }
    }

    /// How far the quick actions reach left of the trailing column, over the title line.
    private var actionsReach: CGFloat {
        guard showsActions, !touch else { return 0 }
        return max(0, actionsWidth - T.Row.actionsOverhang - max(valueWidth, T.Row.trailingMin) - T.Row.trailingLead)
    }

    /// The title line gives way to the quick actions instead of running under them: with room it is whole; else it
    /// drops its links (the ports, which the actions offer too), then its inline words, and last the title cuts short.
    @ViewBuilder private var fittedTitleLine: some View {
        if actionsReach > 0 {
            ViewThatFits(in: .horizontal) {
                titleLine(links: true, inline: true)
                titleLine(links: false, inline: true)
                titleLine(links: false, inline: false)
            }
            .padding(.trailing, actionsReach + T.Step.s8)
        } else {
            titleLine(links: true, inline: true)
        }
    }

    private var trailing: some View {
        Text(value ?? "")
            .font(T.Font.f1)
            .foregroundStyle(valueColor ?? (isCompact ? T.text3 : T.text2))
            .lineLimit(1)
            .opacity(showsActions && !touch ? 0 : 1)
            .frame(minWidth: T.Row.trailingMin, alignment: .trailing)
            .frame(height: T.Size.l3Line)
            .padding(.leading, T.Row.trailingLead)
            .overlay(alignment: .trailing) {
                if !touch, let actions {
                    // No patch behind the actions: the panel's real ground isn't always `T.panel`, so a painted one showed
                    // as a box on the row's fill. The title line makes room for them instead (`fittedTitleLine`).
                    HStack(spacing: T.IconButton.spacing) { actions }
                        .fixedSize()   // wider than the value it covers: never squeezed to its width
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { actionsWidth = $0 }
                        .offset(x: T.Row.actionsOverhang)
                        .opacity(showsActions ? 1 : 0)
                        .allowsHitTesting(showsActions)
                        .accessibilityHidden(!showsActions)
                }
            }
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
/// the plot, where they would cover the line, the now marker or the forecast: History's "100%" and "50%" sit in a
/// gutter left of it.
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
    /// What VoiceOver hears when the drawing is used on its own (a `RunwayBlock` says it for the whole block).
    var accessibilityText: String? = nil
    /// The drawing's height: 20 in the panel; the window's History draws 32.
    var height: CGFloat = T.Runway.height
    /// History only: the even pace (a dotted diagonal from 0 at the start to 100% at the reset), a 50% hairline, and
    /// "100%" / "50%" in a gutter left of the plot (`T.Runway.scaleGutter` wide; the axis under it starts there too).
    var evenPace = false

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
        // The plot: right of History's scale gutter, else the whole width.
        let x0: CGFloat = evenPace ? T.Runway.scaleGutter : 0
        func x(_ f: Double) -> CGFloat { x0 + CGFloat(min(max(f, 0), 1)) * (w - x0) }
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
        // either side of it. History has its gutter instead.
        var capStart = x0
        if !evenPace {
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
            capStart = labelX + s.width + T.Runway.scaleGap
        }
        line(CGPoint(x: capStart, y: top + 0.5), CGPoint(x: w, y: top + 0.5), T.text3, T.hairline, dash: T.Runway.capDash)
        line(CGPoint(x: x0, y: h - 0.5), CGPoint(x: w, y: h - 0.5), T.hairStrong, T.hairline)
        if evenPace {
            line(CGPoint(x: x0, y: y(0.5) + 0.5), CGPoint(x: w, y: y(0.5) + 0.5), T.hair, T.hairline)
            line(CGPoint(x: x0, y: y(0)), CGPoint(x: w, y: top), T.text3, T.hairline, dash: T.Runway.capDash)
            // In the gutter, right-aligned, each centred on its line (100% kept inside the top).
            for (p, label) in [(1.0, "100%"), (0.5, "50%")] {
                let text = ctx.resolve(Text(label).font(T.Font.axis).foregroundColor(T.text3))
                let s = text.measure(in: size)
                let mid = min(max(y(p) + 0.5, s.height / 2), h - s.height / 2)
                ctx.draw(text, in: CGRect(x: x0 - T.Runway.scaleGap - s.width, y: mid - s.height / 2, width: s.width, height: s.height))
            }
        }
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

/// The name row over a runway (18 tall): glyph, tool name, the window in secondary; on the right "55% used".
struct RunwayTitle: View {
    var tool: InstrumentTool? = nil
    /// "Claude"; nil shows only the window (Usage, under the tool's own heading).
    var name: String? = nil
    /// "5-hour", "Weekly".
    let window: String
    let usedPercent: Int
    var tone: RunwayTone = .normal

    var body: some View {
        HStack(spacing: T.Step.s8) {
            HStack(spacing: T.Step.s6) {
                if let tool { ToolGlyph(tool: tool) }
                if let name {
                    Text(name).foregroundStyle(T.text)
                    Text(window).foregroundStyle(T.text2)
                } else {
                    Text(window).foregroundStyle(T.text)
                }
            }
            .font(T.Font.l3)
            .lineLimit(1)
            Spacer(minLength: 0)
            (Text("\(usedPercent)%").font(T.Font.f1Bold).foregroundStyle(figureColor)
             + Text(" used").font(T.Font.l2).foregroundStyle(T.text2))
                .lineLimit(1)
                .fixedSize()
        }
        .frame(height: T.Runway.titleHeight)
    }

    private var figureColor: Color {
        switch tone {
        case .warn: return T.amber
        case .bad: return T.red
        case .normal, .stale: return T.text
        }
    }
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

/// A whole runway: title, drawing and words (59 tall), one VoiceOver element that reads as "Claude 5-hour, 55% used,
/// on course, about 88% at reset, resets 16:43, in 2 hours 11 minutes".
struct RunwayBlock: View {
    let title: RunwayTitle
    let runway: Runway
    let verdict: RunwayVerdict

    var body: some View {
        VStack(alignment: .leading, spacing: T.Runway.gap) {
            title
            runway
            verdict
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    var spoken: String {
        let who = [title.name ?? title.tool?.name, title.window].compactMap { $0 }.joined(separator: " ")
        let rest = verdict.rest.trimmingCharacters(in: CharacterSet(charactersIn: " ·,"))
        var words = ["\(who), \(title.usedPercent)% used", verdict.lead.lowercased()]
        if !rest.isEmpty { words.append(rest) }
        if !verdict.reset.isEmpty { words.append(verdict.reset) }
        if runway.stale { words.append("as of the last reading") }
        return InstrumentSpeech.expand(words.joined(separator: ", "))
    }
}
