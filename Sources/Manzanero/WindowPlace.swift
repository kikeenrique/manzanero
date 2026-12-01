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
/// answers the process that owns a point; the application's window is a
/// region where its own process answers. A point of the application is
/// found, then the region's top straight above it, its sides on a row under
/// that top, and its bottom, each edge by halving the distance to the
/// screen's edge; the region must have the width of one of the
/// application's own windows and at least its height, or it is not taken
/// and the next region of the application is tried.
///
/// Measured against an iPad simulator's SpringBoard card on 2026-12-01 (to
/// the point, in portrait, after a move and in landscape) and on the iPad
/// mini (the window at (369, 84), where the probe's own touch readout had
/// put it on 2026-11-28).
enum WindowPlace {
    /// How close each edge is found, in points.
    static let precision = 0.25
    /// How far the region measured may differ from a window's size: a split
    /// view pane on the iPhone Duo read 467.0 x 666.9 at (1.1, 1.0) for a
    /// 469 x 669 window at its corner (2026-12-01), a point in on each side.
    static let sizeTolerance = 3.0
    /// How far under the region's top its sides are read, in turn: below an
    /// iPad window's top bar and controls, above a docked keyboard.
    static let sideRowDepths = [48.0, 96, 144, 192]
    /// Columns and rows of the grid searched for a point of the application.
    static let grid = (columns: 8, rows: 6)
    /// How many of the application's regions are read before giving up.
    static let maximumRegions = 4

    /// The application's window, or why its place was not taken.
    /// `answers` is the process a container hit at an interface point
    /// answers, nil when the device refuses the point.
    static func measure(pid: Int32, bounds: AccessibilityDisplay.Bounds, windowSizes: [(width: Double, height: Double)],
                        answers: (Double, Double) throws -> Int32?) throws -> ApplicationWindow {
        guard !windowSizes.isEmpty else { return .unplaced("the application's root lists no window at its origin") }
        let maxX = bounds.x + bounds.width, maxY = bounds.y + bounds.height
        // Points of the application: the display's centre, then the grid's
        // cell centres, row by row from the top.
        var candidates = [(bounds.x + bounds.width / 2, bounds.y + bounds.height / 2)]
        for row in 0..<grid.rows {
            for column in 0..<grid.columns {
                candidates.append((bounds.x + (Double(column) + 0.5) * bounds.width / Double(grid.columns),
                                   bounds.y + (Double(row) + 0.5) * bounds.height / Double(grid.rows)))
            }
        }
        // A point nobody answers counts with the application: an iPad
        // window's top bar refused every container hit on an iPad simulator
        // (2026-12-01), where the screen outside the window answered
        // SpringBoard. A region widened by a refused area outside the window
        // fails the width check and is not taken.
        func own(_ x: Double, _ y: Double) throws -> Bool {
            let answer = try answers(x, y)
            return answer == nil || answer == pid
        }
        // The edge between a coordinate of the region and the screen's edge:
        // the boundary, or the screen's edge when the region reaches it.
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
        var regions: [AccessibilitySnapshot.Frame] = []
        var found = false
        for (px, py) in candidates {
            guard regions.count < maximumRegions else { break }
            // Not inside a region already read, and the application's own.
            guard !regions.contains(where: { px >= $0.x && px < $0.x + $0.width && py >= $0.y && py < $0.y + $0.height }),
                  try answers(px, py) == pid else { continue }
            found = true
            switch try region(from: (px, py), bounds: bounds, maxX: maxX, maxY: maxY, windowSizes: windowSizes, own: own, edge: edge) {
            case .window(let frame): return .placed(frame)
            case .other(let frame): regions.append(frame)
            }
        }
        guard found else { return .unplaced("no hit test across the screen answered the application, so its window was not found") }
        let read = regions.map { "\(round($0.width)) x \(round($0.height)) at (\(round($0.x)), \(round($0.y)))" }.joined(separator: "; ")
        return .unplaced("hit tests found no region of the application with the size of one of its windows (read: \(read)); another window may cover part of it")
    }

    private enum Region {
        case window(AccessibilitySnapshot.Frame)
        case other(AccessibilitySnapshot.Frame)
    }

    /// The region of the application around one of its points: its top
    /// straight above the point; its sides on the first row under that top
    /// whose width is a window's (on the iPad mini a row 48 points down
    /// still crossed the window's controls, which another process answers,
    /// and a row through the docked keyboard, the application's own, reads
    /// the screen's width); its bottom. A region at least as tall as a
    /// window of its width is that window, with the application's own area
    /// below it (the keyboard).
    private static func region(from point: (Double, Double), bounds: AccessibilityDisplay.Bounds, maxX: Double, maxY: Double,
                               windowSizes: [(width: Double, height: Double)], own: (Double, Double) throws -> Bool,
                               edge: (Double, Double, Double, Bool) throws -> Double) throws -> Region {
        let (px, py) = point
        let top = try edge(py, bounds.y, px, false)
        var sides: (left: Double, right: Double, row: Double)?
        var first: (left: Double, right: Double)?
        for depth in sideRowDepths {
            let row = top + depth
            guard row < maxY, try own(px, row) else { continue }
            let left = try edge(px, bounds.x, row, true)
            let right = try edge(px, maxX, row, true)
            if first == nil { first = (left, right) }
            if windowSizes.contains(where: { abs($0.width - (right - left)) <= sizeTolerance }) {
                sides = (left, right, row)
                break
            }
        }
        guard let (left, right, row) = sides else {
            // The region read, for the refusal and so its points are not tried again.
            let (left, right) = try first ?? (edge(px, bounds.x, py, true), edge(px, maxX, py, true))
            let bottom = try edge(py, maxY, px, false)
            return .other(AccessibilitySnapshot.Frame(x: left, y: top, width: right - left, height: bottom - top))
        }
        let bottom = try edge(row, maxY, px, false)
        let width = right - left, height = bottom - top
        let sameWidth = windowSizes.filter { abs($0.width - width) <= sizeTolerance }
        guard let size = sameWidth.first(where: { abs($0.height - height) <= sizeTolerance })
                ?? sameWidth.filter({ height > $0.height + sizeTolerance }).max(by: { $0.height < $1.height }) else {
            return .other(AccessibilitySnapshot.Frame(x: left, y: top, width: width, height: height))
        }
        // The window's size is its own; it is centred on the region read,
        // so an even border another process answers on each side (a split
        // view pane's) cancels out; a region taller than the window keeps
        // its top. Kept on the screen, to a quarter of a point.
        func quarter(_ value: Double) -> Double { (value * 4).rounded() / 4 }
        let centredTop = abs(height - size.height) <= sizeTolerance ? top - (size.height - height) / 2 : top
        let x = min(max(quarter(left - (size.width - width) / 2), bounds.x), maxX - size.width)
        let y = min(max(quarter(centredTop), bounds.y), maxY - size.height)
        return .window(AccessibilitySnapshot.Frame(x: x, y: y, width: size.width, height: size.height))
    }

    private static func round(_ value: Double) -> Double { (value * 10).rounded() / 10 }
}
