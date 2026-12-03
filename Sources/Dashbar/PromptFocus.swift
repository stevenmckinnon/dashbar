import Foundation

/// Which prompt is "ringed" (the one Return and Delete act on) and what each key does. Pure: the view feeds it the
/// prompts, the order of its stops and the keys pressed, and performs the action it returns.
///
/// Rules:
/// - The ring starts on the oldest answerable prompt (the oldest question when none can be answered here).
/// - It moves only by ↑ ↓ (through rows and prompts in page order) or a click. A prompt that arrives later never takes it.
/// - Return allows once and Delete denies, only the ringed prompt, and only while the keyboard is on it or on nothing
///   else (a focused row opens on Return). Nothing happens on a question, with nothing ringed, or while a text field
///   has focus.
/// - A command shown cut short must be expanded before it can be allowed: the first activation expands it.
/// - After an answer the ring goes to the oldest prompt left, and focus follows it.
/// - With exactly one prompt, that prompt counts as ringed.
/// - It never approves by itself and returns at most one answer per key press. A prompt must have been on screen for
///   `settle` before a key answers it, and keys rest for `afterAnswer` once one is answered, so a double press or a prompt
///   arriving under a key press never answers anything.
struct PromptFocus: Equatable {
    struct Prompt: Equatable {
        var id: String
        var asked: Date
        /// A permission prompt Dashbar can answer; false for a question (needs input in the session).
        var answerable: Bool
        /// Its command is shown cut short (over 100 characters, two lines and an ellipsis).
        var clamped = false
    }

    /// The most of a command shown before it is cut short: 100 characters, or two lines.
    static let clampCharacters = 100
    static let clampLines = 2

    /// Whether a command (or path, or request) is shown cut short until expanded: over 100 characters or two lines.
    static func clamps(_ text: String) -> Bool {
        text.count > clampCharacters || text.components(separatedBy: "\n").count > clampLines
    }

    /// The toggle on the reason line of a cut-short command: "Show all 180" (characters), or "Show all 23 lines".
    static func showAllTitle(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n").count
        return lines > clampLines ? "Show all \(lines) lines" : "Show all \(text.count)"
    }

    /// A keyboard stop, in page order: a workspace row (or the Idle fold row), or a prompt.
    enum Stop: Equatable {
        case row(String)
        case prompt(String)
    }

    enum Key: Equatable { case up, down, returnKey, delete }

    enum Action: Equatable {
        case none
        /// The keyboard moved (the view focuses `cursor` and scrolls it into view).
        case moved
        case openRow(String)
        /// Show the whole command; the next activation allows.
        case expand(String)
        case allow(String)
        case deny(String)
    }

    /// The prompts, oldest first.
    private(set) var prompts: [Prompt] = []
    private(set) var ringed: String?
    /// Where the keyboard is: a row, a prompt, or nil (the panel itself).
    private(set) var cursor: Stop?
    private(set) var expanded: Set<String> = []
    private var seen: [String: Date] = [:]
    private var answered: Set<String> = []
    private var restUntil: Date = .distantPast

    /// How long a prompt must have been on screen before a key answers it.
    static let settle: TimeInterval = 0.5
    /// How long keys rest after an answer.
    static let afterAnswer: TimeInterval = 0.4

    init(prompts: [Prompt] = [], now: Date) {
        update(prompts: prompts, now: now)
        if let r = ringed { cursor = .prompt(r) }
    }

    /// The ring is drawn only when two or more prompts wait; one prompt is ringed without one.
    var drawsRing: Bool { prompts.count > 1 }

    /// The prompt Return and Delete act on: the ringed one (with exactly one prompt, that one).
    var target: Prompt? {
        if prompts.count == 1 { return prompts[0] }
        return prompts.first { $0.id == ringed }
    }

    func isRinged(_ id: String) -> Bool { target?.id == id }
    /// Only the ringed prompt's buttons show ⏎, ⌫ and ⌘O.
    func showsKeyHints(_ id: String) -> Bool { isRinged(id) }
    func isExpanded(_ id: String) -> Bool { expanded.contains(id) }

    private static func start(_ ps: [Prompt]) -> String? { (ps.first(where: \.answerable) ?? ps.first)?.id }

    /// The prompts now waiting. New ones join in age order and never take the ring; a ring whose prompt has gone moves
    /// to the oldest left (and the keyboard follows when it was on that prompt).
    mutating func update(prompts new: [Prompt], now: Date) {
        let live = new.filter { !answered.contains($0.id) }
        prompts = live.sorted { ($0.asked, $0.id) < ($1.asked, $1.id) }
        let ids = Set(prompts.map(\.id))
        for p in prompts where seen[p.id] == nil { seen[p.id] = now }
        seen = seen.filter { ids.contains($0.key) }
        answered = answered.filter { id in new.contains { $0.id == id } }
        expanded = expanded.intersection(ids)
        if let r = ringed, ids.contains(r) { return }
        ringed = Self.start(prompts)
        // The keyboard moves only off a prompt that has gone; an arriving prompt never takes it.
        if case .prompt(let c)? = cursor, !ids.contains(c) { cursor = ringed.map(Stop.prompt) }
    }

    /// A key press. `stops` are the keyboard stops in page order; `textFieldFocused` when the filter has the keyboard.
    mutating func press(_ key: Key, stops: [Stop], textFieldFocused: Bool, now: Date) -> Action {
        if textFieldFocused { return .none }
        switch key {
        case .up, .down:
            guard !stops.isEmpty else { return .none }
            let i = cursor.flatMap { stops.firstIndex(of: $0) }
            let j: Int
            if let i { j = max(0, min(stops.count - 1, i + (key == .down ? 1 : -1))) }
            else { j = key == .down ? 0 : stops.count - 1 }
            cursor = stops[j]
            if case .prompt(let id) = stops[j] { ringed = id }
            return .moved
        case .returnKey:
            if case .row(let id)? = cursor { return .openRow(id) }
            guard let p = keyTarget(now: now) else { return .none }
            return activateAllow(p.id, now: now)
        case .delete:
            if case .row? = cursor { return .none }
            guard let p = keyTarget(now: now) else { return .none }
            return answer(p.id, .deny(p.id), now: now)
        }
    }

    /// The prompt a key may act on now: ringed, answerable, settled, and keys not resting.
    private func keyTarget(now: Date) -> Prompt? {
        guard now >= restUntil, let p = target, p.answerable,
              let shown = seen[p.id], now.timeIntervalSince(shown) >= Self.settle else { return nil }
        return p
    }

    /// A click anywhere in a prompt rings it and takes the keyboard there.
    mutating func click(prompt id: String) {
        guard prompts.contains(where: { $0.id == id }) else { return }
        ringed = id
        cursor = .prompt(id)
    }

    /// A click on (or keyboard focus moving to) a row: the ring stays where it was.
    mutating func focus(row id: String) { cursor = .row(id) }

    /// Allow once, by Return or the button: a cut-short command expands first (and is ringed), the next activation allows.
    mutating func activateAllow(_ id: String, now: Date) -> Action {
        guard let p = prompts.first(where: { $0.id == id }), p.answerable else { return .none }
        if p.clamped && !expanded.contains(id) {
            expanded.insert(id)
            ringed = id
            cursor = .prompt(id)
            return .expand(id)
        }
        return answer(id, .allow(id), now: now)
    }

    /// "Show all" on a cut-short command: shows the whole of it (so the next Allow answers) and rings that prompt.
    mutating func expand(_ id: String) {
        guard prompts.contains(where: { $0.id == id }) else { return }
        expanded.insert(id)
        ringed = id
        cursor = .prompt(id)
    }

    /// Deny, by the button.
    mutating func activateDeny(_ id: String, now: Date) -> Action {
        guard let p = prompts.first(where: { $0.id == id }), p.answerable else { return .none }
        return answer(id, .deny(id), now: now)
    }

    /// Records an answer: the prompt leaves, the ring goes to the oldest left, and focus follows it.
    private mutating func answer(_ id: String, _ action: Action, now: Date) -> Action {
        answered.insert(id)
        let followed = cursor == nil || cursor == .prompt(id) || ringed.map { cursor == .prompt($0) } ?? false
        prompts.removeAll { $0.id == id }
        expanded.remove(id)
        if ringed == id || !prompts.contains(where: { $0.id == ringed }) { ringed = Self.start(prompts) }
        if followed { cursor = ringed.map(Stop.prompt) }
        restUntil = now.addingTimeInterval(Self.afterAnswer)
        return action
    }
}
