import Foundation

/// Where an application's window is on the screen, measured by hit tests
/// that keep only which process answers each point: read only, nothing
/// sent, nothing of another process kept.
///
/// A device's accessibility gives an application in a window smaller than
/// the screen (an iPad's Windowed Apps or Stage Manager, a portrait-only app
/// on the iPhone Duo's inner display) frames in the window's own
/// coordinates and does not say where the window is. Before this an iPad's
/// windowed app was refused (2026-11-29), and on the Duo an app beside the
/// centre was taken for a centred letterbox and its press refused with the
/// device's bare error 8 (2026-12-01). A container hit (client type 2)
/// answers the process that owns a point; the application's window is the
/// region where its own process answers. One point inside it is found, then
/// each of its four edges by halving the distance to the screen's edge, and
/// the region's size must be that of one of the application's own windows,
/// or the place is not taken.
enum WindowPlace {
    /// How close each edge is found, in points.
    static let precision = 0.25
    /// How far the region measured may differ from a window's size.
    static let sizeTolerance = 1.5
    /// Columns and rows of the grid searched for a point inside the window.
    static let grid = (columns: 8, rows: 6)

    /// The application's window, or why its place was not taken.
    /// `answers` is the process a container hit at an interface point
    /// answers, nil when the device refuses the point.
    static func measure(pid: Int32, bounds: AccessibilityDisplay.Bounds, windowSizes: [(width: Double, height: Double)],
                        answers: (Double, Double) throws -> Int32?) throws -> ApplicationWindow {
        guard !windowSizes.isEmpty else { return .unplaced("the application's root lists no window at its origin") }
        let maxX = bounds.x + bounds.width, maxY = bounds.y + bounds.height
        // A point inside: the display's centre, then the grid's cell centres.
        var candidates = [(bounds.x + bounds.width / 2, bounds.y + bounds.height / 2)]
        for row in 0..<grid.rows {
            for column in 0..<grid.columns {
                candidates.append((bounds.x + (Double(column) + 0.5) * bounds.width / Double(grid.columns),
                                   bounds.y + (Double(row) + 0.5) * bounds.height / Double(grid.rows)))
            }
        }
        var inside: (Double, Double)?
        for point in candidates where try answers(point.0, point.1) == pid {
            inside = point
            break
        }
        guard let (px, py) = inside else {
            return .unplaced("no hit test across the screen answered the application, so its window was not found")
        }
        // A point nobody answers counts with the window: an iPad window's
        // top bar (its window controls) refused every container hit on an
        // iPad simulator (2026-12-01), where the screen outside the window
        // answered SpringBoard. A region widened by a refused area outside
        // the window fails the size check below and is not taken.
        func own(_ x: Double, _ y: Double) throws -> Bool {
            let answer = try answers(x, y)
            return answer == nil || answer == pid
        }
        // The edge between an inside coordinate and the screen's edge: the
        // boundary point, or the screen's edge when the window reaches it.
        func edge(from start: Double, to limit: Double, at fixed: Double, horizontal: Bool) throws -> Double {
            func probe(_ value: Double) throws -> Bool { horizontal ? try own(value, fixed) : try own(fixed, value) }
            // The last point on the screen, half a point in from its edge.
            let last = limit > start ? limit - 0.5 : limit + 0.5
            if try probe(last) { return limit }
            var inner = start, outer = last
            while abs(outer - inner) > precision {
                let middle = (inner + outer) / 2
                if try probe(middle) { inner = middle } else { outer = middle }
            }
            return (inner + outer) / 2
        }
        let left = try edge(from: px, to: bounds.x, at: py, horizontal: true)
        let right = try edge(from: px, to: maxX, at: py, horizontal: true)
        let top = try edge(from: py, to: bounds.y, at: px, horizontal: false)
        let bottom = try edge(from: py, to: maxY, at: px, horizontal: false)
        let width = right - left, height = bottom - top
        guard let size = windowSizes.first(where: { abs($0.width - width) <= sizeTolerance && abs($0.height - height) <= sizeTolerance }) else {
            return .unplaced("hit tests outline a region of \(round(width)) x \(round(height)) points answered by the application, "
                + "and no window of the application has that size; another window may cover part of it")
        }
        // The window's size is its own; its corner is the measured one, kept
        // on the screen, to a quarter of a point.
        func quarter(_ value: Double) -> Double { (value * 4).rounded() / 4 }
        let x = min(max(quarter(left), bounds.x), maxX - size.width)
        let y = min(max(quarter(top), bounds.y), maxY - size.height)
        return .placed(AccessibilitySnapshot.Frame(x: x, y: y, width: size.width, height: size.height))
    }

    private static func round(_ value: Double) -> Double { (value * 10).rounded() / 10 }
}
