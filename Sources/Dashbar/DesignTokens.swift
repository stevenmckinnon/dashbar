import SwiftUI
import AppKit

// MARK: - Design tokens

enum UI {
    static let panelWidth: CGFloat = 420
    static let gutter: CGFloat = 12
    static let gap: CGFloat = 8
    static let cardPadding: CGFloat = 12
    /// Inner surfaces (rows, buttons, mini stats). Cards are concentric: inner + padding.
    static let innerRadius: CGFloat = 6
    static let cardRadius: CGFloat = innerRadius + cardPadding
    static let rowHover = 0.06
    static let buttonHover = 0.10
    /// Three equal columns across the panel.
    static let column: CGFloat = (panelWidth - 2 * gutter - 2 * gap) / 3
    /// Two equal columns across the panel.
    static let half: CGFloat = (panelWidth - 2 * gutter - gap) / 2

    /// The spacing scale: every gap and inset in a view comes from here (or from a token built on it).
    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
    }

    /// The panel's two edges. Surfaces (the tab track, cards, the filter field) and the header's controls sit on
    /// `gutter`; text inside a card, and the section label above it, start at `contentInset`.
    static let contentInset: CGFloat = gutter + cardPadding
    /// From one section's card to the next section's label: larger than `labelGap`, so a label reads with its card.
    static let sectionGap: CGFloat = Space.l
    /// From a section label to the top of its card.
    static let labelGap: CGFloat = 6
    /// Between blocks inside one card (a list and its footnote, a heading and its rows).
    static let cardStack: CGFloat = Space.s

    /// One row anatomy for every list: a leading slot, a title over a caption, a trailing value, then a chevron or actions.
    enum Row {
        /// The leading slot (monogram, symbol, app icon). Wider content (a port pill) may grow it.
        static let leading: CGFloat = 28
        /// The leading slot of a compact one-line row (`ListRow`'s `compact`): an app icon in a table.
        static let compactLeading: CGFloat = 20
        /// From the leading slot to the title.
        static let leadingGap: CGFloat = 10
        /// Above and below a row's content.
        static let vertical: CGFloat = 6
        /// How far the hover fill reaches past the content on each side, into the card's padding.
        static let bleed: CGFloat = 6
        /// Between the title and the caption.
        static let lineSpacing: CGFloat = Space.xxs
        /// Between the text, the trailing value, and the chevron or actions.
        static let trailingGap: CGFloat = Space.s
        /// A disclosure or forward chevron's width, so trailing values line up whether a row has one or not.
        static let chevron: CGFloat = 10
    }

    /// The header's status pills and the "Local" marker.
    enum Pill {
        static let horizontal: CGFloat = Space.s
        static let vertical: CGFloat = 3
    }

    /// The panel's header: brand mark, title, status pills and buttons.
    enum Header {
        /// Between the header's items (and the filter field's).
        static let spacing: CGFloat = 7
    }

    /// The filter field in the bottom bar.
    enum Field {
        static let horizontal: CGFloat = 10
        static let vertical: CGFloat = 7
    }

    /// A hairline divider's opacity, between rows and above the bottom bar.
    static let dividerOpacity = 0.5

    // One colour per tool, everywhere (panel, window, island, Settings, onboarding): the Instrument values below.
    /// Claude brand only (icons, charts of Claude's data). Never used for status.
    static let claude = Instrument.claude
    /// Claude's colour for meter fills (the same colour: #C2603F light keeps 3:1 against `track`).
    static let claudeFill = Instrument.claude
    /// Codex's teal: #0F7A8C light (4.8:1 on the light panel as text), #40C8E0 dark.
    static let codex = Instrument.codex

    // Data colours. Colour carries meaning: an agent's colour for that agent's data, status colours for thresholds,
    // blue (`textInfo`) only for links and other interactive text. Everything else is neutral.
    /// The empty part of a meter: neutral, so the fill alone carries the colour.
    static let track = Color(light: .init(white: 0, alpha: 0.08), dark: .init(white: 1, alpha: 0.12))
    /// Past samples and neutral fills in small charts.
    static let dataPast = Color(light: .init(white: 0, alpha: 0.36), dark: .init(white: 1, alpha: 0.34))
    /// A neutral meter fill (context while it's fine, disk, battery, CPU share): 3:1 on `track` in both modes.
    static let meterFill = Color(light: .init(white: 0, alpha: 0.45), dark: .init(white: 1, alpha: 0.50))
    /// The latest sample in a small chart.
    static let dataNow = Color(light: .init(white: 0, alpha: 0.78), dark: .init(white: 1, alpha: 0.88))

    // Text roles. Each light/dark pair measures ≥ 4.5:1 on the card surface.
    static let textSecondary = Color(light: .init(white: 0, alpha: 0.58), dark: .init(white: 1, alpha: 0.55)) // 5.3 / 5.4
    static let textSuccess = Instrument.green   // 5.5 on the light panel / 9.5 on the dark — "working"
    static let textInfo = Color(light: .init(hex: 0x0B5CD5), dark: .init(hex: 0x80BBFF))      // 5.0 / 5.2 — links and interactive text only
    static let textDanger = Color(light: .init(hex: 0xC4320A), dark: .init(hex: 0xFF6B5E))    // 5.5 / 5.1 — context nearly full, errors
    static let textAttention = Color(light: .init(hex: 0x8A5C00), dark: .init(hex: 0xE3B341)) // 5.2 / 7.4 — needs attention soon
    /// Green: an agent is working (status dots, the "working" pill and its tint).
    static let working = Color.green
    /// Amber: something needs your attention soon (an agent waiting for you, a limit on course to run out).
    /// Kept apart from Claude's coral and the problem red.
    static let attention = Color(light: .init(hex: 0xBF8700), dark: .init(hex: 0xE3B341))

    /// Type scale: six sizes, each with one job.
    enum Size {
        static let micro: CGFloat = 10    // axis labels, overlines, key caps
        static let caption: CGFloat = 11  // metadata, footnotes, badges
        static let body: CGFloat = 12     // row titles, card titles
        static let emphasis: CGFloat = 13 // workspace names, search
        static let title: CGFloat = 14    // panel title, Now card name
        static let numeral: CGFloat = 22  // tile and widget figures
    }
}

// MARK: - Instrument tokens

/// The panel's "Instrument" design: one flat surface, no cards, hairlines and alignment do the grouping. Every value
/// here comes from the Spec in the design mock (`dashbar-design/instrument/panel.html`). The tokens above stay for the
/// screens that still use them (the island, Settings, onboarding, the window and the old tabs).
extension UI {
    enum Instrument {
        // Layout
        /// The panel's side gutter: content is `panelWidth - 2 * gutter` (388) wide.
        static let gutter: CGFloat = 16
        static let contentWidth: CGFloat = UI.panelWidth - 2 * gutter
        /// The panel is never taller than this: header, tabs, the fixed top and footer hold, the body between scrolls.
        static let panelCap: CGFloat = 760
        static let headerHeight: CGFloat = 40
        static let tabRowHeight: CGFloat = 28
        static let footerHeight: CGFloat = 36
        /// Above the footer's hairline.
        static let footerGap: CGFloat = 4
        /// Clean-up's move bar, pinned between the list and the footer: one pill with room above and below, and the
        /// same height for a two-line question, so the bar never changes size between its states.
        static let moveBarHeight: CGFloat = Pill.height + 2 * Step.s8
        /// Between a header's or footer's items.
        static let barGap: CGFloat = 10
        /// Between a footer's key hints.
        static let hintGap: CGFloat = 10
        /// From a key glyph to its word in a key hint.
        static let hintKeyGap: CGFloat = 3

        /// The spacing scale: 2, 4, 6, 8, 10, 12, 16 (the gutter), 24.
        enum Step {
            static let s2: CGFloat = 2
            static let s4: CGFloat = 4
            static let s6: CGFloat = 6
            static let s8: CGFloat = 8
            static let s10: CGFloat = 10
            static let s12: CGFloat = 12
            static let s16: CGFloat = 16
            static let s20: CGFloat = 20
            static let s24: CGFloat = 24
        }

        /// Type sizes (points) and their line boxes.
        enum Size {
            /// l1: meta labels, axis labels, row numbers (mono), key hints, column notes, figure captions.
            static let l1: CGFloat = 10
            static let l1Line: CGFloat = 12
            /// l2: captions, tabs, buttons, commands (mono), verdicts, detail lines.
            static let l2: CGFloat = 11
            static let l2Line: CGFloat = 15
            /// l3: names, row titles, tool names, the brand.
            static let l3: CGFloat = 13
            static let l3Line: CGFloat = 18
            /// The readout sentence: two lines at most.
            static let say: CGFloat = 19
            static let sayLine: CGFloat = 24
            static let sayTracking: CGFloat = -0.012 * say
            /// f1: every measured value, monospaced digits.
            static let f1: CGFloat = 13
            static let f1Line: CGFloat = 17
            /// f2: the readout figure, Light.
            static let f2: CGFloat = 44
            static let f2Line: CGFloat = 42
            static let f2Tracking: CGFloat = -0.02 * f2
            /// The figure's unit (GB, %, M).
            static let unit: CGFloat = 22
            /// Labels beside a drawing (History's runway scale, "100%" and "50%").
            static let axis: CGFloat = 9.5
            /// A tool glyph in a row or a runway title.
            static let glyph: CGFloat = 12
            /// A tool glyph inside a readout cell.
            static let cellGlyph: CGFloat = 11
            /// A row's or a heading's chevron.
            static let chevron: CGFloat = 8
        }

        /// Fonts built from `Size`. Measured values always use monospaced digits.
        enum Font {
            static let l1 = SwiftUI.Font.system(size: Size.l1)
            static let l1Mono = SwiftUI.Font.system(size: Size.l1, design: .monospaced)
            static let l2 = SwiftUI.Font.system(size: Size.l2)
            static let l2Medium = SwiftUI.Font.system(size: Size.l2, weight: .medium)
            static let l2Bold = SwiftUI.Font.system(size: Size.l2, weight: .semibold)
            static let l2Mono = SwiftUI.Font.system(size: Size.l2, design: .monospaced)
            static let l3 = SwiftUI.Font.system(size: Size.l3)
            static let l3Medium = SwiftUI.Font.system(size: Size.l3, weight: .medium)
            static let l3Bold = SwiftUI.Font.system(size: Size.l3, weight: .semibold)
            static let say = SwiftUI.Font.system(size: Size.say, weight: .medium)
            static let f1 = SwiftUI.Font.system(size: Size.f1).monospacedDigit()
            static let f1Bold = SwiftUI.Font.system(size: Size.f1, weight: .semibold).monospacedDigit()
            static let f2 = SwiftUI.Font.system(size: Size.f2, weight: .light).monospacedDigit()
            static let unit = SwiftUI.Font.system(size: Size.unit, weight: .light)
            static let axis = SwiftUI.Font.system(size: Size.axis)
        }

        /// Opacities applied to a colour that is already a token.
        enum Opacity {
            /// The figure's tenths.
            static let figureDim = 0.32
            /// The figure's unit.
            static let figureUnit = 0.7
            /// A stale runway's drawing.
            static let stale = 0.45
            /// Where a limit is heading by its reset, past the part already used.
            static let forecast = 0.32
            /// A minor tick on the countdown ruler.
            static let minorTick = 0.6
            /// A keyboard-selected row's ring (of `link`).
            static let selectionRing = 0.7
            /// The key glyph on a filled pill (of the panel colour).
            static let pillKey = 0.62
            /// A filled pill under the pointer.
            static let pillHover = 0.86
            /// A danger pill's fill under the pointer, and its outline (of `red`).
            static let dangerHover = 0.1
            static let dangerStroke = 0.55
        }

        /// The readout every tab opens with.
        enum Readout {
            /// Above the sentence.
            static let top: CGFloat = 10
            /// From the cells (or the band, or the sentence) to the hairline under the readout: wider than any gap
            /// inside it, so the readout reads as one block.
            static let bottom: CGFloat = 16
            /// From the readout's hairline to the first heading's or row's frame: with the line's own room the text sits
            /// 12 under the hairline.
            static let below: CGFloat = 8
            /// Between the sentence and the figure.
            static let columnGap: CGFloat = 14
            static let topMinHeight: CGFloat = 54
            static let sentenceTop: CGFloat = 3
            static let captionHeight: CGFloat = 12
            /// Above a band (the countdown ruler or a trace).
            static let bandGap: CGFloat = 8
            static let bandHeight: CGFloat = 27
            /// The band's tags ("asked", "now") above its drawing.
            static let bandTags: CGFloat = 11
            /// Above the four cells.
            static let cellsGap: CGFloat = 10
            static let cellHeight: CGFloat = 30
            static let cellInset: CGFloat = 10
            /// The first cell's share against the others' 1.
            static let firstCellWeight: CGFloat = 1.2
            /// The countdown ruler's ticks: one per second of a minute, a major every 10.
            static let rulerTicks = 60
            static let rulerMajorEvery = 10
            static let rulerMajor: CGFloat = 9
            static let rulerMinor: CGFloat = 4
            static let playhead: CGFloat = 2
        }

        /// Group headings over a table's rows.
        enum Group {
            static let height: CGFloat = 22
            static let gap: CGFloat = 6
            /// Under a group's last row.
            static let bottom: CGFloat = 4
            /// Between the hairline over a heading that follows other content and the heading's frame: with the
            /// heading's own room its text sits 16 under the hairline. Rows inside a group are 8 apart text to text, so
            /// groups stand at least twice as far apart as the rows in them.
            static let above: CGFloat = 12
        }

        /// The table row: number 24 · glyph 18 · title (flexible) · trailing (min 56, 8 before it).
        enum Row {
            static let number: CGFloat = 24
            static let glyph: CGFloat = 18
            static let trailingMin: CGFloat = 56
            static let trailingLead: CGFloat = 8
            /// Above and below a two-line row's content (4 + 18 + 15 + 4 = 41).
            static let vertical: CGFloat = 4
            /// Above and below a one-line row's content (3 + 18 + 3 = 24).
            static let compactVertical: CGFloat = 3
            static let twoLine: CGFloat = 41
            static let oneLine: CGFloat = 24
            /// Between the title, its inline detail and the chevron.
            static let titleGap: CGFloat = 6
            /// Between a caption's parts.
            static let captionGap: CGFloat = 4
            /// How far the hover fill reaches past the content on each side.
            static let hoverInset: CGFloat = 8
            /// A prompt under a row starts under the glyph.
            static let belowIndent: CGFloat = number
            /// Detail lines of an open row: 22 tall, indented 42, with a tree line.
            static let detailLine: CGFloat = 22
            static let detailIndent: CGFloat = 42
            /// Where quick actions sit past the trailing edge (they overhang it a little, as in the mock).
            static let actionsOverhang: CGFloat = 4
            /// A prompt block under its row: above it, and under it before the next row or hairline.
            static let promptTop: CGFloat = 8
            static let promptBottom: CGFloat = 12
        }

        /// Plan limits as runways: title 18, 3, drawing 20, 3, verdict 15 (59), 10 apart.
        enum Runway {
            static let titleHeight: CGFloat = 18
            static let gap: CGFloat = 3
            static let height: CGFloat = 20
            static let verdictHeight: CGFloat = 15
            /// Between stacked runway blocks (a verdict line and the next limit's title): twice the 3 inside a block
            /// and more.
            static let spacing: CGFloat = 16
            static let line: CGFloat = 1.5
            static let dot: CGFloat = 2.5
            static let dash: [CGFloat] = [3, 3]
            static let capDash: [CGFloat] = [1, 3]
            static let endTick: CGFloat = 8
            static let dayTick: CGFloat = 5
            /// From the 100% line to the top of the drawing, and the baseline's room at the bottom.
            static let topRoom: CGFloat = 3
            /// From the word "100%" to the plot.
            static let scaleGap: CGFloat = 4
        }

        /// Icon buttons (header, footer, row quick actions).
        enum IconButton {
            static let size: CGFloat = 24
            static let glyph: CGFloat = 12
            /// The header's and footer's glyphs.
            static let barGlyph: CGFloat = 14
            static let radius: CGFloat = 6
            /// Between quick actions.
            static let spacing: CGFloat = 1
        }

        /// Pills: Allow once, Deny, Open session, the Local marker.
        enum Pill {
            static let height: CGFloat = 24
            static let horizontal: CGFloat = 10
            static let textHorizontal: CGFloat = 6
            static let keyGap: CGFloat = 6
            static let localHorizontal: CGFloat = 6
            static let localVertical: CGFloat = 1
        }

        /// Corner radii.
        enum Radius {
            static let panel: CGFloat = 14
            static let rowHover: CGFloat = 7
            static let command: CGFloat = 6
            static let checkbox: CGFloat = 4
        }

        /// The hairline and its strong form (outlines, the 100% line, axes).
        static let hairline: CGFloat = 1
        /// The tab's underline: 16 wide, 1.5 tall, under the selected tab's word.
        static let underlineWidth: CGFloat = 16
        static let underlineHeight: CGFloat = 1.5
        /// The hatch: 45°, 1 pt lines, 4 pt apart.
        static let hatchLine: CGFloat = 1
        static let hatchPitch: CGFloat = 4

        /// The ring round the prompt that the keys answer: 2 pt of link blue, 5 outside the block, radius 10.
        enum FocusRing {
            static let width: CGFloat = 2
            static let outset: CGFloat = 5
            static let radius: CGFloat = 10
            /// A keyboard-selected row's ring.
            static let rowWidth: CGFloat = 1.5
        }

        // Colours (dark / light), each from the Spec. Text roles are solid colours with 4.5:1 or better on `panel`.
        static let panel = Color(light: .init(hex: 0xFAFAF8), dark: .init(hex: 0x0F0F10))
        static let text = Color(light: .init(hex: 0x141414), dark: .init(hex: 0xF2F2F0))
        static let text2 = Color(light: .init(hex: 0x4B4B48), dark: .init(hex: 0xB6B6B1))
        static let text3 = Color(light: .init(hex: 0x6B6B67), dark: .init(hex: 0x8D8D89))
        static let hair = Color(light: .init(white: 0, alpha: 0.12), dark: .init(white: 1, alpha: 0.13))
        static let hairStrong = Color(light: .init(white: 0, alpha: 0.22), dark: .init(white: 1, alpha: 0.24))
        static let fillHover = Color(light: .init(white: 0, alpha: 0.04), dark: .init(white: 1, alpha: 0.05))
        static let fillPress = Color(light: .init(white: 0, alpha: 0.075), dark: .init(white: 1, alpha: 0.09))
        /// The inset fill behind a command.
        static let inset = Color(light: .init(white: 0, alpha: 0.045), dark: .init(white: 1, alpha: 0.055))
        /// Working. #167534 light (the mock's darker step): #1A7F37 measured 4.45:1 on the window's sidebar and 4.3:1 on
        /// the Settings window's surface; this one is 5.5:1 on the panel, 5.1:1 on the sidebar.
        static let green = Color(light: .init(hex: 0x167534), dark: .init(hex: 0x3FD06A))
        static let amber = Color(light: .init(hex: 0x8A5C00), dark: .init(hex: 0xE3B341))
        static let red = Color(light: .init(hex: 0xC4320A), dark: .init(hex: 0xFF6B5E))
        static let claude = Color(light: .init(hex: 0xC2603F), dark: .init(hex: 0xD97857))
        static let codex = Color(light: .init(hex: 0x0F7A8C), dark: .init(hex: 0x40C8E0))
        static let google = Color(light: .init(hex: 0x5856D6), dark: .init(hex: 0x7D7AFF))
        /// OpenCode, GitHub Copilot and servers without an agent.
        static let other = Color(light: .init(hex: 0x6E6E73), dark: .init(hex: 0x98989D))
        /// Links (ports) and the focus ring only.
        static let link = Color(light: .init(hex: 0x0B5CD5), dark: .init(hex: 0x80BBFF))
        /// The hatch over elapsed time: 22% of the text colour.
        static let hatch = Color(light: .init(hex: 0x111111, alpha: 0.22), dark: .init(hex: 0xF2F2F0, alpha: 0.22))
        /// The red hatch where a limit runs out: 55% of red.
        static let hatchRed = Color(light: .init(hex: 0xC4320A, alpha: 0.55), dark: .init(hex: 0xFF6B5E, alpha: 0.55))
        /// Ruler ticks.
        static let tick = Color(light: .init(hex: 0x111111, alpha: 0.42), dark: .init(hex: 0xF2F2F0, alpha: 0.42))
        /// A runway's "now" line.
        static let nowLine = Color(light: .init(hex: 0x111111, alpha: 0.45), dark: .init(hex: 0xF2F2F0, alpha: 0.5))
    }
}

extension UI.Instrument {
    /// The Dashbar window (the mock's window Spec). It adds no type, colour, hairline or radius of the panel's beyond the
    /// page title and the sidebar's surface: every other value is a width, a height or a placement.
    enum Window {
        /// 1,100 × 760 opened; never smaller than 980 × 640.
        static let size = CGSize(width: 1100, height: 760)
        static let minimum = CGSize(width: 980, height: 640)
        static let sidebarWidth: CGFloat = 220
        /// Where the toolbar's first control starts while the sidebar is collapsed: past the traffic lights.
        static let trafficLights: CGFloat = 84
        /// The toolbar, and the traffic lights' row above the sidebar's filter.
        static let toolbarHeight: CGFloat = 52
        /// The page's side margin (the panel's gutter is 16).
        static let margin: CGFloat = 24
        /// From the readout's hairline to what follows it on a workspace's page (the action row's pills).
        static let belowReadout: CGFloat = 24
        /// The page title: the macOS window-title size, the only new type size.
        static let title: CGFloat = 15
        static let titleFont = SwiftUI.Font.system(size: title, weight: .semibold)
        /// Pages whose content is one list keep it to this width; the readout above runs the page's width.
        static let column: CGFloat = 720
        /// The widest the page's content gets on a very wide window.
        static let pageMax: CGFloat = 1240

        // The sidebar
        /// One step off the page surface.
        static let sidebar = Color(light: .init(hex: 0xF1F0EC), dark: .init(hex: 0x19191B))
        static let sidebarRow: CGFloat = 28
        static let sidebarInset: CGFloat = 10
        static let sidebarRowPadding: CGFloat = 8
        static let sidebarRadius: CGFloat = 6
        static let sidebarIcon: CGFloat = 14
        static let stateDot: CGFloat = 6
        static let filterHeight: CGFloat = 28
        /// Above a sidebar section's label.
        static let sectionTop: CGFloat = 16
        static let footerHeight: CGFloat = 44

        // The Overview table
        static let columnHeader: CGFloat = 22
        static let columnGap: CGFloat = 8
        static let agentColumn: CGFloat = 84
        static let forColumn: CGFloat = 64
        static let contextColumn: CGFloat = 64
        static let subagentsColumn: CGFloat = 72
        static let serverColumn: CGFloat = 64
        static let cpuColumn: CGFloat = 52
        static let memoryColumn: CGFloat = 72
        static let energyColumn: CGFloat = 60
        /// The least the Workspace column keeps before Energy, then CPU, give way.
        static let workspaceMin: CGFloat = 180
        /// The context column's small level line.
        static let contextLine: CGFloat = 40
        static let contextLineHeight: CGFloat = 2
        /// A prompt under its row starts this far in, past the number and the glyph.
        static let promptIndent: CGFloat = 42

        // Under the table
        /// Between the plan limits' columns, and between them and Today.
        static let lowerGap: CGFloat = 24
        static let todayWidth: CGFloat = 232
        /// The narrowest a compact runway gets before Plan limits drops to one column.
        static let runwayMin: CGFloat = 264
        static let todayLine: CGFloat = 24

    }

    /// The window's workspace and History pages (the mock's window Spec): widths, heights and gaps only.
    enum Page {
        /// Between side-by-side columns (the workspace page's lower band, History's Claude | Codex).
        static let columnGap: CGFloat = Step.s24
        /// Column headers over the window's tables.
        static let columnHeader: CGFloat = 22
        /// The workspace page's sessions table: Agent, Context and For.
        static let agentColumn: CGFloat = 168
        static let contextColumn: CGFloat = 64
        static let forColumn: CGFloat = 64
        /// Between table columns.
        static let columnSpacing: CGFloat = Step.s8
        /// A session's context bar under its percentage.
        static let contextBar = CGSize(width: 24, height: 2)
        /// A subagent's state square, and its tree line's inset.
        static let subagentMark: CGFloat = 5
        /// The corner of a subagent's state square.
        static let subagentCorner: CGFloat = 1
        /// The action row under the workspace readout.
        static let actionRow: CGFloat = 36
        static let actionGlyph: CGFloat = 12
        /// Processes: the CPU level line, CPU %, memory.
        static let levelLine: CGFloat = 48
        static let cpuColumn: CGFloat = 56
        static let memoryColumn: CGFloat = 72
        /// A small trace in a 24-tall line (the workspace's memory and energy).
        static let lineTrace = CGSize(width: 64, height: 12)
        /// A calm page (History): between its sections, and a one-line row in one.
        static let sectionGap: CGFloat = 40
        static let calmRow: CGFloat = 30
        /// History: the per-day chart, its date axis, a limit's line, its strip of peaks and its verdict, a share line.
        static let dayChart: CGFloat = 150
        static let axis: CGFloat = 15
        static let limitRow: CGFloat = 38
        static let limitStrip = CGSize(width: 280, height: 24)
        static let limitVerdict: CGFloat = 150
        static let shareLine: CGFloat = 64
        static let shareLineHeight: CGFloat = 2
        /// Usage: a limit's bar, its percentage, when it resets, the widest its name gets, and the chart it opens.
        static let limitBar: CGFloat = 6
        static let limitPercent: CGFloat = 40
        static let limitReset: CGFloat = 176
        static let limitName: CGFloat = 240
        static let limitChart: CGFloat = 64
        /// The range control: 22 tall, radius 6, a strong hairline.
        static let rangeHeight: CGFloat = 22
        static let rangeRadius: CGFloat = 6
        static let rangeSegment: CGFloat = 9
        /// History's day table and ranks: figure columns, the day column.
        static let figureColumn: CGFloat = 72
        static let dayColumn: CGFloat = 88
    }
}

extension UI.Instrument {
    /// The Usage tab's own sizes (from the mock's Spec, "Usage").
    enum Usage {
        /// A tool's heading row.
        static let headingHeight: CGFloat = 26
        /// The Experimental tag.
        static let tagHorizontal: CGFloat = 7
        static let tagVertical: CGFloat = 1
        /// A limit without a window (Claude's extra usage): its plain meter's box.
        static let plainMeter: CGFloat = 6
        /// The by-hour strip in a Today fold, and its widest bar.
        static let hourStrip: CGFloat = 28
        static let hourBar: CGFloat = 8
    }
}

extension UI.Instrument {
    /// The System tab's metric rows: the small drawing in each, 64 × 18, as the mock draws it.
    enum Metric {
        static let width: CGFloat = 64
        static let height: CGFloat = 18
    }
}

extension Color {
    /// A colour that follows the appearance it is rendered in.
    init(light: NSColor, dark: NSColor) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

/// The panel's pages. Overview is what you glance at; the rest is detail, one tab each.
