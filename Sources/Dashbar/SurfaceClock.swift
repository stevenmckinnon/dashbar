import SwiftUI

// The panel's and the window's clocks. MenuBarExtra keeps its panel's views alive after it closes, so a plain
// TimelineView went on laying the closed panel out every second for as long as Dashbar ran.

extension EnvironmentValues {
    /// Whether the window these views are in is on screen. The panel and the window set it at their root
    /// (`WindowVisibilityReader`); anywhere else (the island, offline snapshots) it stays true.
    @Entry var surfaceVisible = true
}

/// `TimelineView(.periodic(from: .now, by:))` that stops while its window is off screen, and shows the current time
/// again as soon as it is back.
struct SurfaceClock<Content: View>: View {
    @Environment(\.surfaceVisible) private var visible
    let interval: TimeInterval
    let content: (SurfaceTick) -> Content

    init(by interval: TimeInterval, @ViewBuilder content: @escaping (SurfaceTick) -> Content) {
        self.interval = interval
        self.content = content
    }

    var body: some View {
        TimelineView(SurfaceSchedule(interval: interval, running: visible)) { content(SurfaceTick(date: $0.date)) }
    }
}

/// What a `SurfaceClock` hands its content, as `TimelineView` does its context.
struct SurfaceTick { let date: Date }

/// Every `interval` from now while running; the present moment and nothing after it while not.
struct SurfaceSchedule: TimelineSchedule {
    let interval: TimeInterval
    let running: Bool

    func entries(from start: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        var next: Date? = start
        return AnyIterator {
            defer { next = running ? next?.addingTimeInterval(interval) : nil }
            return next
        }
    }
}
