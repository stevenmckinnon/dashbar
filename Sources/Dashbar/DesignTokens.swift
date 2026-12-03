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
    /// Search field sits `gutter` inside the panel edge.
    static let fieldRadius: CGFloat = 8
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
        /// Where a row's title starts, from the card's content edge; dividers between rows start here.
        static let textInset: CGFloat = leading + leadingGap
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
        static let dotGap: CGFloat = 5
    }

    /// The panel's header: brand mark, title, status pills and buttons.
    enum Header {
        /// Between the header's items (and the filter field's).
        static let spacing: CGFloat = 7
        static let brandMark: CGFloat = 18
    }

    /// The tab bar's track and its selected pill (concentric: the track's radius is the pill's plus `inset`).
    enum TabTrack {
        static let inset: CGFloat = 3
        static let vertical: CGFloat = 6
    }

    /// The filter field in the bottom bar.
    enum Field {
        static let horizontal: CGFloat = 10
        static let vertical: CGFloat = 7
        static let keyCapHorizontal: CGFloat = 5
        static let keyCapVertical: CGFloat = 1.5
    }

    /// Quiet neutral fills and strokes for chrome (never for data or status).
    /// The tab track and an unfocused field.
    static let fillTrack = Color.primary.opacity(0.05)
    /// The selected tab, the "Local" pill.
    static let fillSelected = Color.primary.opacity(0.10)
    /// A key cap's outline (⌘K).
    static let strokeKeyCap = Color.primary.opacity(0.15)
    /// A key cap's corner.
    static let keyCapRadius: CGFloat = 4
    /// A hairline divider's opacity, between rows and above the bottom bar.
    static let dividerOpacity = 0.5

    /// Claude brand only (icons, charts of Claude's data). Never used for status.
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)
    /// Claude's colour for meter fills: a deeper step in light mode so the fill keeps 3:1 against `track`
    /// (#C2603F, about 3.3:1); dark mode is `claude` itself.
    static let claudeFill = Color(light: .init(hex: 0xC2603F), dark: .init(red: 0.85, green: 0.47, blue: 0.34, alpha: 1))
    /// Codex's teal. Light mode takes a deeper step (#0F8296, about 3.6:1 on `track`, 4.3:1 on the card), since the
    /// system teal measures near 2:1 there; dark mode is the system teal.
    static let codex = Color(light: .init(hex: 0x0F8296), dark: .systemTeal)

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
    static let textSuccess = Color(light: .init(hex: 0x1A7F37), dark: .init(hex: 0x3FD06A))   // 5.1 / 7.1 — "working"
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

extension Color {
    /// A colour that follows the appearance it is rendered in.
    init(light: NSColor, dark: NSColor) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// The panel's pages. Overview is what you glance at; the rest is detail, one tab each.
