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
    /// Points down a region short of a window's height at which the
    /// application's own element is asked for, to read the window's top.
    static let offsetSamples = 6
    /// How far below the screen's top a region's top may be and still be
    /// the status bar's bottom rather than the window's (32 points on the
    /// iPad mini).
    static let hiddenTopBand = 40.0
    /// How far left of the middle the second column of samples is, as a
    /// share of the region's width: a tenth in from its left edge.
    static let offsetLeftShare = 0.4

    /// `element`, when given, is a plain hit test at an interface point that
    /// answers the frame, in the window's own coordinates, of the
    /// application's element there (nil for another process's, or one the
    /// snapshot does not list). It reads where a window is when its top or
    /// bottom is hidden: a window dragged to the top-left went under the
    /// status bar on the iPad mini (2026-12-01), which answers with another
    /// process, so the region read was 32 points short of the window and its
    /// content began 22 points down, neither at the screen's top nor at the
    /// region's.
    /// The grid's cell centres, row by row from the top, the points the
    /// window search tries after the display's centre.
    static func gridPoints(_ bounds: AccessibilityDisplay.Bounds) -> [(Double, Double)] {
        (0..<grid.rows).flatMap { row in
            (0..<grid.columns).map { column in
                (bounds.x + (Double(column) + 0.5) * bounds.width / Double(grid.columns),
                 bounds.y + (Double(row) + 0.5) * bounds.height / Double(grid.rows))
            }
        }
    }

    /// Whether a container hit at one of the grid's points answers `pid`,
    /// stopping at the first that does: an application the device names
    /// frontmost that no point of the display reaches is not on it (the
    /// iPhone Duo's inner display, 2026-12-02). The display's centre is not
    /// asked, since the selection asks it first.
    static func reaches(pid: Int32, bounds: AccessibilityDisplay.Bounds, answers: (Double, Double) throws -> Int32?) throws -> Bool {
        for (x, y) in gridPoints(bounds) where try answers(x, y) == pid { return true }
        return false
    }

    static func measure(pid: Int32, bounds: AccessibilityDisplay.Bounds, windowSizes: [(width: Double, height: Double)],
                        answers: (Double, Double) throws -> Int32?,
                        element: ((Double, Double) throws -> AccessibilitySnapshot.Frame?)? = nil) throws -> ApplicationWindow {
        guard !windowSizes.isEmpty else { return .unplaced("the application's root lists no window at its origin") }
        let maxX = bounds.x + bounds.width, maxY = bounds.y + bounds.height
        // Points of the application: the display's centre, then the grid's
        // cell centres, row by row from the top.
        let candidates = [(bounds.x + bounds.width / 2, bounds.y + bounds.height / 2)] + gridPoints(bounds)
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
            switch try region(from: (px, py), bounds: bounds, maxX: maxX, maxY: maxY, windowSizes: windowSizes, own: own, edge: edge,
                              element: element) {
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
                               edge: (Double, Double, Double, Bool) throws -> Double,
                               element: ((Double, Double) throws -> AccessibilitySnapshot.Frame?)?) throws -> Region {
        let (px, py) = point
        let top = try edge(py, bounds.y, px, false)
        let narrowest = windowSizes.map(\.width).min() ?? 0
        var sides: (left: Double, right: Double, row: Double)?
        var first: (left: Double, right: Double?, row: Double)?
        var previous: (left: Double, right: Double?)?
        for depth in sideRowDepths {
            let row = top + depth
            guard row < maxY, try own(px, row) else { continue }
            // The previous row's edge, when two hits confirm it on this row,
            // or a halving search.
            func confirmed(_ edgeValue: Double?, inward: Double) throws -> Bool {
                guard let edgeValue, edgeValue > bounds.x + precision, edgeValue < maxX - precision else { return false }
                return try own(edgeValue + inward * precision, row) && !own(edgeValue - inward * precision, row)
            }
            let left = try confirmed(previous?.left ?? first?.left, inward: 1) ? (previous?.left ?? first!.left)
                : edge(px, bounds.x, row, true)
            // A row that cannot be a window's width is not searched to its
            // right edge: one hit says the application does not reach a
            // window's narrowest width from this left edge (a strip of a
            // covered window, or one past the screen's edge). It spares a
            // halving search, and a covered window's measurement took 95 s on
            // the iPad mini (2026-12-01), about 0.3 s a hit.
            let least = left + narrowest - sizeTolerance - 0.5
            let reaches = try least < maxX && own(least, row)
            var right: Double?
            if reaches {
                let known = previous?.right ?? first?.right
                let found = try confirmed(known, inward: -1) ? known! : edge(px, maxX, row, true)
                if windowSizes.contains(where: { abs($0.width - (found - left)) <= sizeTolerance }) {
                    sides = (left, found, row)
                    break
                }
                right = found
            }
            if first == nil || (first?.right == nil && right != nil) { first = (left, right, row) }
            // Two rows with the same sides read: the rows below read them
            // again. Rows cut short are not compared, since a window's
            // controls cut its first rows the same way and a lower row is whole.
            // Not for a region at the screen's top: the status bar can cut its
            // first rows alike, as its block over the top-right corner of a
            // split view pane on the iPhone Duo's inner display did for 105
            // points (rows 48 and 96 down read 392.8 of a 469-point pane,
            // 2026-12-03), and a lower row reads the pane whole.
            if top - bounds.y > hiddenTopBand, let previous, let previousRight = previous.right, let right,
               abs(previous.left - left) <= precision, abs(previousRight - right) <= precision { break }
            previous = (left, right)
        }
        guard let (left, right, row) = sides else {
            // The region read, for the refusal and so its points are not tried again.
            let (left, right): (Double, Double)
            if let first {
                (left, right) = (first.left, try first.right ?? edge(px, maxX, first.row, true))
            } else { (left, right) = try (edge(px, bounds.x, py, true), edge(px, maxX, py, true)) }
            let bottom = try edge(py, maxY, px, false)
            return .other(AccessibilitySnapshot.Frame(x: left, y: top, width: right - left, height: bottom - top))
        }
        let bottom = try edge(row, maxY, px, false)
        let width = right - left, height = bottom - top
        let sameWidth = windowSizes.filter { abs($0.width - width) <= sizeTolerance }
        guard let size = sameWidth.first(where: { abs($0.height - height) <= sizeTolerance })
                ?? sameWidth.filter({ height > $0.height + sizeTolerance }).max(by: { $0.height < $1.height }) else {
            // A window's width but short of its height: part of it is hidden
            // (under the status bar, or another window). Its top is read from
            // the application's own elements, or it is not placed.
            if let element, let size = sameWidth.filter({ $0.height > height }).min(by: { $0.height < $1.height }),
               let windowTop = try readTop(x: left + width / 2, width: width, top: top, sampleBottom: bottom,
                                           lowest: bottom - size.height - sizeTolerance, highest: top + sizeTolerance, element: element) {
                let x = min(max(((left - (size.width - width) / 2) * 4).rounded() / 4, bounds.x), maxX - size.width)
                return .window(AccessibilitySnapshot.Frame(x: x, y: windowTop, width: size.width, height: size.height))
            }
            return .other(AccessibilitySnapshot.Frame(x: left, y: top, width: width, height: height))
        }
        // The window's size is its own; it is centred on the region read,
        // so an even border another process answers on each side (a split
        // view pane's) cancels out; a region taller than the window keeps
        // its top. Kept on the screen, to a quarter of a point.
        func quarter(_ value: Double) -> Double { (value * 4).rounded() / 4 }
        var centredTop = abs(height - size.height) <= sizeTolerance ? top - (size.height - height) / 2 : top
        // A region taller than the window (the application's keyboard below
        // it) whose top is at the screen's top band may have the window's
        // top hidden under the status bar: on the iPad mini (2026-12-01) such
        // a window at y 0 was placed at y 32, and a slider's drags went 32
        // points below the slider. Its top is read from the application's
        // elements there, or the window is not placed.
        if height > size.height + sizeTolerance, top - bounds.y <= hiddenTopBand {
            guard let element,
                  let read = try readTop(x: left + width / 2, width: width, top: top, sampleBottom: min(bottom, top + size.height),
                                         lowest: bounds.y - sizeTolerance, highest: top + sizeTolerance, element: element) else {
                return .other(AccessibilitySnapshot.Frame(x: left, y: top, width: width, height: height))
            }
            centredTop = read
        }
        let x = min(max(quarter(left - (size.width - width) / 2), bounds.x), maxX - size.width)
        let y = min(max(quarter(centredTop), bounds.y), maxY - size.height)
        return .window(AccessibilitySnapshot.Frame(x: x, y: y, width: size.width, height: size.height))
    }

    /// The top of a window of `height` that holds the region read (from
    /// `top` to `bottom`) but is taller than it, from plain hit tests down
    /// the region's middle: the first element of the application that
    /// answers there and whose top edge is inside the region has that edge
    /// found on the screen by halving, and the window's top is that edge less
    /// the element's top in the window's coordinates. Nil when no element
    /// gives one, or the place found does not hold the region.
    /// `lowest` and `highest` bound where the window's top can be: for a
    /// region short of the window, no lower than the region's top and no
    /// higher than its bottom less the window's height; for one taller, at
    /// the screen's top or the region's.
    private static func readTop(x: Double, width: Double, top: Double, sampleBottom: Double, lowest: Double, highest: Double,
                                element: (Double, Double) throws -> AccessibilitySnapshot.Frame?) throws -> Double? {
        guard lowest <= highest else { return nil }
        // Down the middle, then down a column near the left, where a form's
        // labels are (the probe's on the iPad mini, 2026-12-01, did not reach
        // the middle above another window over the rest).
        let columns = [x, x - width * offsetLeftShare]
        for index in 0..<offsetSamples * columns.count {
            let x = columns[index / offsetSamples]
            let y = top + (sampleBottom - top) * (Double(index % offsetSamples) + 0.5) / Double(offsetSamples)
            guard let frame = try element(x, y), frame.height > 0, frame.height < sampleBottom - top else { continue }
            func same(_ value: Double) throws -> Bool { try element(x, value) == frame }
            // Above the element's top wherever the window is; an element cut
            // by the region's top (its edge hidden) is passed over.
            let above = y - frame.height - precision
            guard above > top + precision, !(try same(above)) else { continue }
            var inner = y, outer = above
            while abs(inner - outer) > precision {
                let middle = (inner + outer) / 2
                if try same(middle) { inner = middle } else { outer = middle }
            }
            let windowTop = (((inner + outer) / 2 - frame.y) * 4).rounded() / 4
            guard windowTop >= lowest, windowTop <= highest else { return nil }
            return windowTop
        }
        return nil
    }

    private static func round(_ value: Double) -> Double { (value * 10).rounded() / 10 }
}
