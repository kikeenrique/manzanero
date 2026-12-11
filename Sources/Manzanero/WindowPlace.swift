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
    /// How far below the screen's top a region taller than its window may
    /// start with the window's top still hidden above it: on an iPad mini
    /// (A20 Pro) simulator the top 75 points of a left tile at y 0 answered
    /// another process, and with the keyboard under the tile it was placed
    /// at y 75 (2026-12-09). Within this reach the top is read from the
    /// application's elements or the window is not placed.
    static let hiddenTopReach = 80.0
    static let offsetSamples = 6
    /// How many times finer the second pass of `readTop` and `readSide` is,
    /// made only when no element answered the first.
    static let fineSampleFactor = 4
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

    /// A measurement that placed a window, kept so a later command can
    /// confirm the place with a few hit tests instead of measuring again: in
    /// a split view pane on the iPhone Duo one `back --pid` took 86 s
    /// (2026-12-08), and the same pane on its simulator cost 79 measuring
    /// hits in every command. It holds the region's edges as read, the
    /// column its top and bottom were read on and the row its sides were
    /// read on, with the display and the window sizes it was read for.
    /// Only a region of the window's own height gives one: a window whose
    /// top was read from an element (hidden under the status bar), or with
    /// the application's keyboard below it, is measured every time, because
    /// there the region's edges do not say where the window is.
    struct Reading: Codable, Equatable, Sendable {
        var left: Double, right: Double, top: Double, bottom: Double
        var column: Double, row: Double
        /// The window's place: x, y, width, height.
        var place: [Double]
        /// The display's bounds: x, y, width, height.
        var bounds: [Double]
        /// The application's window sizes, width then height, in order.
        var sizes: [[Double]]
        /// The elements whose edges gave the place where the region's
        /// edges did not (a top hidden under the status bar, a side past
        /// the screen's edge or under a split view's divider). Nil for a
        /// place the region's edges gave alone.
        var anchors: [Anchor]?

        var frame: AccessibilitySnapshot.Frame? {
            place.count == 4 ? AccessibilitySnapshot.Frame(x: place[0], y: place[1], width: place[2], height: place[3]) : nil
        }
    }

    /// One of the application's own elements whose edge on the screen gave
    /// a window's top or side: the point it answered at, its frame in the
    /// window's coordinates, the edge's screen coordinate and which edge it
    /// is. Numbers only. Asked again by `confirms`: the same frame at the
    /// point, and that frame half a point inside the edge and not half a
    /// point outside, so the window is where it was by that element too.
    struct Anchor: Codable, Equatable, Sendable {
        var x: Double, y: Double
        var frame: [Double]
        var edge: Double
        /// 0 the element's top, 1 its left, 2 its right.
        var side: Int
    }

    /// How far a split view's divider reaches into a window: SpringBoard's
    /// `splitview-handle` answered a strip from about 19 points inside a
    /// tile's edge to about 20 past it on an iPad simulator (2026-12-09).
    static let dividerReach = 24.0
    /// The one identifier read from what answers beside a region, compared
    /// and never printed (the human owner's decision of 2026-12-10).
    static let dividerIdentifier = "splitview-handle"

    /// How far inside and outside a remembered edge the confirming hits are.
    static let confirmReach = 0.5

    /// Whether the application's region still has the edges `reading`
    /// holds: the hits that decided each edge when it was measured, asked
    /// again. A point of the region must answer the application itself;
    /// each edge on the screen's edge must still reach it, and each other
    /// edge must have the application half a point inside it and not half a
    /// point outside (a refused point counts with the application, as in
    /// the measurement). A window of the same size cannot be elsewhere with
    /// all four edges where they were. Another display, or other window
    /// sizes, is not confirmed.
    static func confirms(_ reading: Reading, pid: Int32, bounds: AccessibilityDisplay.Bounds,
                         windowSizes: [(width: Double, height: Double)],
                         answers: (Double, Double) throws -> Int32?,
                         element: ((Double, Double) throws -> AccessibilitySnapshot.Frame?)? = nil) throws -> Bool {
        guard reading.bounds == [bounds.x, bounds.y, bounds.width, bounds.height],
              reading.sizes == windowSizes.map({ [$0.width, $0.height] }), reading.frame != nil,
              reading.left < reading.right, reading.top < reading.bottom,
              reading.column > reading.left, reading.column < reading.right, reading.row > reading.top, reading.row < reading.bottom,
              try answers(reading.column, reading.row) == pid else { return false }
        func own(_ x: Double, _ y: Double) throws -> Bool {
            let answer = try answers(x, y)
            return answer == nil || answer == pid
        }
        // `outward` is the direction away from the region along the axis.
        func holds(_ value: Double, limit: Double, outward: Double, probe: (Double) throws -> Bool) throws -> Bool {
            if abs(value - limit) <= precision { return try probe(limit - outward * confirmReach) }
            return try probe(value - outward * confirmReach) && !probe(value + outward * confirmReach)
        }
        guard try holds(reading.top, limit: bounds.y, outward: -1, probe: { try own(reading.column, $0) })
            && holds(reading.left, limit: bounds.x, outward: -1, probe: { try own($0, reading.row) })
            && holds(reading.right, limit: bounds.x + bounds.width, outward: 1, probe: { try own($0, reading.row) })
            && holds(reading.bottom, limit: bounds.y + bounds.height, outward: 1, probe: { try own(reading.column, $0) }) else { return false }
        for anchor in reading.anchors ?? [] {
            guard let element, anchor.frame.count == 4 else { return false }
            let frame = AccessibilitySnapshot.Frame(x: anchor.frame[0], y: anchor.frame[1], width: anchor.frame[2], height: anchor.frame[3])
            func same(_ x: Double, _ y: Double) throws -> Bool { try element(x, y) == frame }
            guard try same(anchor.x, anchor.y) else { return false }
            let inside: Bool, outside: Bool
            switch anchor.side {
            case 0: (inside, outside) = try (same(anchor.x, anchor.edge + confirmReach), same(anchor.x, anchor.edge - confirmReach))
            case 1: (inside, outside) = try (same(anchor.edge + confirmReach, anchor.y), same(anchor.edge - confirmReach, anchor.y))
            case 2: (inside, outside) = try (same(anchor.edge - confirmReach, anchor.y), same(anchor.edge + confirmReach, anchor.y))
            default: return false
            }
            guard inside, !outside else { return false }
        }
        return true
    }

    /// The application's window, by a remembered reading the hits confirm
    /// or by a measurement, and the reading to remember for the next
    /// command (nil when the place is not one to remember).
    static func place(pid: Int32, bounds: AccessibilityDisplay.Bounds, windowSizes: [(width: Double, height: Double)],
                      remembered: Reading?,
                      answers: (Double, Double) throws -> Int32?,
                      element: ((Double, Double) throws -> AccessibilitySnapshot.Frame?)? = nil,
                      divider: ((Double, Double) throws -> Bool)? = nil)
        throws -> (window: ApplicationWindow, reading: Reading?, confirmed: Bool) {
        if let remembered, let frame = remembered.frame,
           try confirms(remembered, pid: pid, bounds: bounds, windowSizes: windowSizes, answers: answers, element: element) {
            return (.placed(frame), remembered, true)
        }
        var reading: Reading?
        let window = try measure(pid: pid, bounds: bounds, windowSizes: windowSizes, answers: answers, element: element, divider: divider,
                                 reading: &reading)
        return (window, reading, false)
    }

    static func measure(pid: Int32, bounds: AccessibilityDisplay.Bounds, windowSizes: [(width: Double, height: Double)],
                        answers: (Double, Double) throws -> Int32?,
                        element: ((Double, Double) throws -> AccessibilitySnapshot.Frame?)? = nil,
                        divider: ((Double, Double) throws -> Bool)? = nil) throws -> ApplicationWindow {
        var reading: Reading?
        return try measure(pid: pid, bounds: bounds, windowSizes: windowSizes, answers: answers, element: element, divider: divider,
                           reading: &reading)
    }

    private static func measure(pid: Int32, bounds: AccessibilityDisplay.Bounds, windowSizes: [(width: Double, height: Double)],
                                answers: (Double, Double) throws -> Int32?,
                                element: ((Double, Double) throws -> AccessibilitySnapshot.Frame?)?,
                                divider: ((Double, Double) throws -> Bool)?,
                                reading: inout Reading?) throws -> ApplicationWindow {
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
                              element: element, divider: divider) {
            case .window(let frame, let edges):
                if let edges {
                    reading = Reading(left: edges.x, right: edges.x + edges.width, top: edges.y, bottom: edges.y + edges.height,
                                      column: px, row: edges.row, place: [frame.x, frame.y, frame.width, frame.height],
                                      bounds: [bounds.x, bounds.y, bounds.width, bounds.height],
                                      sizes: windowSizes.map { [$0.width, $0.height] },
                                      anchors: edges.anchors.isEmpty ? nil : edges.anchors)
                }
                return .placed(frame)
            case .other(let frame): regions.append(frame)
            }
        }
        guard found else { return .unplaced("no hit test across the screen answered the application, so its window was not found") }
        let read = regions.map { "\(round($0.width)) x \(round($0.height)) at (\(round($0.x)), \(round($0.y)))" }.joined(separator: "; ")
        return .unplaced("hit tests found no region of the application with the size of one of its windows (read: \(read)); another window may cover part of it")
    }

    private enum Region {
        /// The window, and for a place to remember the region read, the row
        /// its sides were read on and the elements that gave what the
        /// region's edges did not (`Reading`).
        case window(AccessibilitySnapshot.Frame, (x: Double, y: Double, width: Double, height: Double, row: Double, anchors: [Anchor])?)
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
                               element: ((Double, Double) throws -> AccessibilitySnapshot.Frame?)?,
                               divider: ((Double, Double) throws -> Bool)?) throws -> Region {
        let (px, py) = point
        let top = try edge(py, bounds.y, px, false)
        let narrowest = windowSizes.map(\.width).min() ?? 0
        var sides: (left: Double, right: Double, row: Double)?
        var first: (left: Double, right: Double?, row: Double)?
        var previous: (left: Double, right: Double?)?
        var lowest: (left: Double, right: Double?, row: Double)?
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
            lowest = (left, right, row)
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
        // A region no row of which has a window's width may be a window cut
        // by the screen's side edge: iPadOS keeps a window at least 375
        // points wide, so a left or right tile on an iPad mini in portrait
        // (half of 744 points less the gap) runs past the edge, and the hits
        // read 370.9 of its 375 points at x 0 (2026-12-04). It is taken for
        // that only when the lowest row read, clear of the window's controls,
        // touches exactly one side edge of the screen, a window of the
        // application is wider, and one of the application's own elements
        // says where the window is (`readSide`): a window covered by another
        // up to the screen's edge reads the same region and is not there.
        //
        // A side of a tile beside another application's is under the split
        // view's divider instead, SpringBoard's, which answers a strip up to
        // `dividerReach` into the window over its whole height (an iPad
        // simulator, 2026-12-09: a tile read about 18 points narrower than
        // any of its sizes and was not placed). Such a side is told by one
        // element hit just outside it that answers the divider's identifier
        // (`divider`), and the window is placed by an element's reading as a
        // cut one is, hidden no further than the divider reaches.
        var cut = false
        var dividers = (left: false, right: false)
        if sides == nil, element != nil, let lowest {
            let atLeft = lowest.left <= bounds.x + precision
            let right = try lowest.right
                ?? (atLeft || divider != nil ? edge(px, maxX, lowest.row, true) : (own(maxX - 0.5, lowest.row) ? maxX : nil))
            if let right, windowSizes.contains(where: { $0.width > right - lowest.left + sizeTolerance }) {
                let atRight = right >= maxX - precision
                if let divider {
                    dividers = try (!atLeft && divider(lowest.left - 2, lowest.row), !atRight && divider(right + 2, lowest.row))
                }
                if atLeft != atRight || dividers.left || dividers.right {
                    sides = (lowest.left, right, lowest.row)
                    cut = true
                }
            }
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
        let region = AccessibilitySnapshot.Frame(x: left, y: top, width: width, height: height)
        // Where the application's area widens to the far side of the screen
        // under the rows read: the top of its docked keyboard, whose keys
        // answer as the application's own elements with frames in screen
        // points. Elements are sampled only above it: under a left tile on an
        // iPad simulator a key read the window's left edge as the screen's
        // (2026-12-09). Nil when the region reaches both side edges or does
        // not widen.
        let farX: Double? = right < maxX - 1 ? maxX - 0.5 : left > bounds.x + 1 ? bounds.x + 0.5 : nil
        var widensAt: Double?
        if let farX, bottom - row > 1, try !own(farX, row), try own(farX, bottom - 0.5) {
            var inner = row, outer = bottom - 0.5
            while outer - inner > precision {
                let middle = (inner + outer) / 2
                if try own(farX, middle) { outer = middle } else { inner = middle }
            }
            widensAt = (inner + outer) / 2
        }
        let sampled = AccessibilitySnapshot.Frame(x: left, y: top, width: width, height: (widensAt ?? bottom) - top)
        func quarter(_ value: Double) -> Double { (value * 4).rounded() / 4 }
        // The window's left edge. Its size is its own; it is centred on the
        // region read, so an even border another process answers on each
        // side (a split view pane's) cancels out, and kept on the screen. A
        // region that touches one side edge of the screen and is narrower
        // than the window may be a window past that edge instead (a left tile
        // on an iPad mini simulator, 756 points wide, sat at x -1 by
        // SpringBoard's card, 2026-12-04): an element's reading within the
        // tolerance of the window's visible side is then taken as it is. A
        // cut window is placed only by such a reading.
        // Under a divider only an element with both side edges showing is
        // taken (or two elements, each with one edge showing, that agree on
        // the place: `readSide`), and the window it gives must hold the region with no more
        // hidden at a side than that side allows: anything past the screen's
        // edge, `dividerReach` under a divider, the tolerance elsewhere.
        var anchors: [Anchor] = []
        func placeX(_ size: (width: Double, height: Double)) throws -> Double? {
            let centred = min(max(quarter(left - (size.width - width) / 2), bounds.x), maxX - size.width)
            let atLeft = left <= bounds.x + precision, atRight = right >= maxX - precision
            guard cut || (atLeft != atRight && size.width - width > precision) else { return centred }
            if dividers.left || dividers.right {
                guard let element, let (read, anchor) = try readSide(region: sampled, expected: .nan, element: element) else { return nil }
                func allowed(_ hidden: Double, atEdge: Bool, divided: Bool) -> Bool {
                    hidden >= -sizeTolerance && (atEdge || hidden <= (divided ? dividerReach : sizeTolerance))
                }
                guard allowed(left - read, atEdge: atLeft, divided: dividers.left),
                      allowed(read + size.width - right, atEdge: atRight, divided: dividers.right) else { return nil }
                anchors.append(anchor)
                return read
            }
            let expected = atLeft ? right - size.width : left
            if let element, let (read, anchor) = try readSide(region: sampled, expected: expected, element: element),
               abs(read - expected) <= sizeTolerance {
                anchors.append(anchor)
                return read
            }
            return cut ? nil : centred
        }
        // A cut window is the narrowest of the application's windows wider
        // than the region: with the keyboard up the application also lists a
        // window of the screen's width, which a left tile on an iPad mini
        // with the keyboard under it was taken for (2026-12-09), so the
        // element's reading was compared with a place 373 points off the
        // screen and the tile was not placed.
        let wider = windowSizes.filter { $0.width > width + sizeTolerance }
        let narrowestWider = wider.map(\.width).min() ?? 0
        let sameWidth = cut ? wider.filter { $0.width - narrowestWider <= sizeTolerance }
            : windowSizes.filter { abs($0.width - width) <= sizeTolerance }
        guard let size = sameWidth.first(where: { abs($0.height - height) <= sizeTolerance })
                ?? sameWidth.filter({ height > $0.height + sizeTolerance }).max(by: { $0.height < $1.height }) else {
            // A window's width but short of its height: part of it is hidden
            // (under the status bar, or another window). Its top is read from
            // the application's own elements, or it is not placed.
            // Not a window of the display's size when the application has a
            // narrower one: that is its keyboard's, whose region, as wide as
            // the screen and short of it, reads the screen's top from a key
            // (an undocked keyboard over a window on an iPad simulator was
            // placed as a 744 x 1133 window, 2026-12-09).
            let narrower = windowSizes.contains { $0.width < bounds.width - sizeTolerance }
            func keyboards(_ size: (width: Double, height: Double)) -> Bool {
                narrower && abs(size.width - bounds.width) <= sizeTolerance && abs(size.height - bounds.height) <= sizeTolerance
            }
            if let element, let size = sameWidth.filter({ $0.height > height && !keyboards($0) }).min(by: { $0.height < $1.height }),
               let (windowTop, anchor) = try readTop(x: left + width / 2, width: width, top: top, sampleBottom: bottom,
                                                     lowest: bottom - size.height - sizeTolerance, highest: top + sizeTolerance, element: element),
               let x = try placeX(size) {
                // Remembered by the region's edges with the element that
                // gave the top (and the side's, for a cut window).
                return .window(AccessibilitySnapshot.Frame(x: x + 0, y: windowTop, width: size.width, height: size.height),
                               row > top && row < bottom ? (left, top, width, height, row, anchors + [anchor]) : nil)
            }
            return .other(region)
        }
        // A region of the window's height is centred on it too; a region
        // taller than the window keeps its top.
        var centredTop = abs(height - size.height) <= sizeTolerance ? top - (size.height - height) / 2 : top
        // A region taller than the window (the application's keyboard below
        // it) whose top is at the screen's top band may have the window's
        // top hidden under the status bar: on the iPad mini (2026-12-01) such
        // a window at y 0 was placed at y 32, and a slider's drags went 32
        // points below the slider. Its top is read from the application's
        // elements there, or the window is not placed.
        var topAnchor: Anchor?
        if height > size.height + sizeTolerance, top - bounds.y <= hiddenTopReach {
            guard let element,
                  let (read, anchor) = try readTop(x: left + width / 2, width: width, top: top,
                                                   sampleBottom: min(widensAt ?? bottom, top + size.height),
                                                   lowest: bounds.y - sizeTolerance, highest: top + sizeTolerance, element: element) else {
                return .other(region)
            }
            centredTop = read
            topAnchor = anchor
        } else if height > size.height + sizeTolerance, let element,
                  try anotherTop(x: left + width / 2, width: width, top: top, bottom: bottom, windowHeight: size.height, screenTop: bounds.y, element: element) {
            // Lower on the screen a region taller than the window may be two
            // windows of the application, one over the other: two Files
            // windows 55 points apart on an iPad simulator (2026-12-05) read
            // as one region 542 points tall and were placed at the back
            // window's top, while the tree's elements in front were the lower
            // window's. One place is not right for both, so none is taken.
            return .other(region)
        }
        guard let x = try placeX(size) else { return .other(region) }
        let y = min(max(quarter(centredTop), bounds.y), maxY - size.height)
        let sameHeight = abs(height - size.height) <= sizeTolerance && row > top && row < bottom
        // Plus zero: a top read a fraction above the screen rounds to -0.0,
        // which a receipt printed as "-0".
        // A place to remember: a region of the window's own height, or one
        // whose top an element gave (asked again with the edges).
        let kept = row > top && row < bottom && (sameHeight || topAnchor != nil)
        return .window(AccessibilitySnapshot.Frame(x: x + 0, y: y + 0, width: size.width, height: size.height),
                       kept ? (left, top, width, height, row, anchors + (topAnchor.map { [$0] } ?? [])) : nil)
    }

    /// The left edge of the window that holds `region`, from one of the
    /// application's own elements: plain hit tests down the region's middle
    /// and a column near its left find an element, and each of its side
    /// edges that is inside the region is found on the screen by halving.
    /// The window's left edge is that edge less its place in the window's
    /// coordinates. An element with both edges inside the region, its width
    /// apart, decides: its reading is the answer, whether or not it agrees
    /// with `expected` (the caller compares), since an edge that is a
    /// child's or a neighbour's would not be the element's width from the
    /// other. An element with one edge inside (a row wider than what shows
    /// of a window past the screen's edge: Settings' rows on an iPad
    /// simulator, 2026-12-04) counts only when its reading is within the
    /// tolerance of `expected`; with no `expected` (NaN, under a split
    /// view's divider), only when a second, different element with one edge
    /// showing gives the same place. Nil when no element gives one.
    private static func readSide(region: AccessibilitySnapshot.Frame, expected: Double,
                                 element: (Double, Double) throws -> AccessibilitySnapshot.Frame?) throws -> (Double, Anchor)? {
        let left = region.x, right = region.x + region.width
        // To half a point: an edge is found to within an eighth, and a right
        // tile at x 382 by SpringBoard's card read 382.25 to a quarter
        // (an iPad simulator, 2026-12-04).
        func half(_ value: Double) -> Double { (value * 2).rounded() / 2 }
        let columns = [left + region.width / 2, left + region.width * (0.5 - offsetLeftShare)]
        // A finer second pass only when no element answered the first, as in `readTop`.
        var answered = false
        var measured: [AccessibilitySnapshot.Frame] = [], elsewhere: [Double] = []
        var oneEdged: [(reading: Double, anchor: Anchor)] = []
        for (samples, index) in Self.samplePasses(columns: columns.count) {
            if samples != offsetSamples, answered { break }
            let x = columns[index / samples]
            let y = region.y + region.height * (Double(index % samples) + 0.5) / Double(samples)
            guard let frame = try element(x, y), frame.width > 0 else { continue }
            answered = true
            // An element already measured gives the same answer: the
            // application's background answered eight of eleven samples in
            // a strip of Files' window on an iPad simulator (2026-12-10),
            // each measured again with some eighteen hit tests.
            guard !measured.contains(where: { $0 == frame }) else { continue }
            measured.append(frame)
            func anchor(_ edge: Double, _ side: Int) -> Anchor {
                Anchor(x: x, y: y, frame: [frame.x, frame.y, frame.width, frame.height], edge: edge, side: side)
            }
            // The element's edge between the point and `limit`, a point
            // beyond it wherever the window is, or the region's edge.
            // An element that still answers just inside the region's edge
            // has no edge inside it, and one hit says so where a halving
            // search took nine or ten (the application's background, as wide
            // as its window, in a strip of Files' window on an iPad
            // simulator, 2026-12-11).
            func edge(toward limit: Double, regionEdge: Bool) throws -> Double {
                if regionEdge, try element(limit + (limit > x ? -2 : 2) * precision, y) == frame { return limit }
                var inner = x, outer = limit
                while abs(outer - inner) > precision {
                    let middle = (inner + outer) / 2
                    if try element(middle, y) == frame { inner = middle } else { outer = middle }
                }
                return (inner + outer) / 2
            }
            let rightLimit = min(x + frame.width + precision, right), leftLimit = max(x - frame.width - precision, left)
            let elementRight = try edge(toward: rightLimit, regionEdge: rightLimit == right)
            let rightInside = elementRight + 2 * precision < right
            // A right edge inside the region puts the left one a frame's
            // width away: at or past the region's left it cannot show, and
            // is not searched for (a Settings row's under the divider, 17
            // hits each, on the same simulator).
            let elementLeft = try rightInside && elementRight - frame.width <= left ? left
                : edge(toward: leftLimit, regionEdge: leftLimit == left)
            let leftInside = elementLeft - 2 * precision > left
            if rightInside, leftInside {
                guard abs(elementRight - elementLeft - frame.width) <= 2 * precision else { continue }
                return (half(elementLeft - frame.x), anchor(elementLeft, 1))
            }
            let reading = rightInside ? elementRight - frame.width - frame.x : leftInside ? elementLeft - frame.x : nil
            if let reading, abs(reading - expected) <= sizeTolerance {
                return (half(reading), rightInside ? anchor(elementRight, 2) : anchor(elementLeft, 1))
            }
            // Under a divider, where nothing is expected, two different
            // elements with one edge showing that give the same place to a
            // point stand for one element with both: a Settings relaunched
            // into the middle third in landscape showed only rows 343 points
            // wide, each with its left edge under the divider, and its title
            // answered hits well past its frame (an iPad simulator,
            // 2026-12-11), so the tile was not placed. One such element alone
            // still decides nothing, since its edge may be a neighbour's.
            if let reading, expected.isNaN {
                if let agreed = oneEdged.first(where: { abs($0.reading - reading) <= 2 * precision }) {
                    return (half(agreed.reading), agreed.anchor)
                }
                oneEdged.append((reading, rightInside ? anchor(elementRight, 2) : anchor(elementLeft, 1)))
            }
            // Two elements that agree on a place the region cannot be at:
            // the window is where they say, with part of it under another
            // window, and no further element will say otherwise. Not when
            // the caller takes only an element with both edges showing.
            if let reading, !expected.isNaN {
                if elsewhere.contains(where: { abs($0 - reading) <= sizeTolerance }) { return nil }
                elsewhere.append(reading)
            }
        }
        return nil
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
                                element: (Double, Double) throws -> AccessibilitySnapshot.Frame?) throws -> (Double, Anchor)? {
        guard lowest <= highest else { return nil }
        // Down the middle, then down a column near the left, where a form's
        // labels are (the probe's on the iPad mini, 2026-12-01, did not reach
        // the middle above another window over the rest).
        let columns = [x, x - width * offsetLeftShare]
        // A second, finer pass only when no element answered the first: a
        // short form at the top of a tall tile (the probe's, 230 points of a
        // 1010-point left tile on an iPad mini simulator, 2026-12-09) lies
        // between six samples a column, and the tile was not placed. Not
        // when elements answered and gave no reading: each sample is a
        // request, about 0.3 s on a device.
        var answered = false
        for (samples, index) in Self.samplePasses(columns: columns.count) {
            if samples != offsetSamples, answered { break }
            let x = columns[index / samples]
            let y = top + (sampleBottom - top) * (Double(index % samples) + 0.5) / Double(samples)
            guard let frame = try element(x, y), frame.height > 0, frame.height < sampleBottom - top else { continue }
            answered = true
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
            let edge = (inner + outer) / 2
            let windowTop = ((edge - frame.y) * 4).rounded() / 4
            guard windowTop >= lowest, windowTop <= highest else { return nil }
            // Plus zero: never -0.0, which a receipt printed as "-0".
            return (windowTop + 0, Anchor(x: x, y: y, frame: [frame.x, frame.y, frame.width, frame.height], edge: edge, side: 0))
        }
        return nil
    }

    /// Whether one of the application's own elements in a region taller
    /// than its window says the window's top is not the region's: plain hit
    /// tests down the region's middle and a column near its left, over its
    /// whole height. An element counts when its top edge, found by halving,
    /// has its bottom edge its own height below it (an edge that is a
    /// child's or a neighbour's does not), and its reading is that edge less
    /// its top in the window's coordinates. The application's keyboard below
    /// a window gives no reading, or the screen's top (its keys' frames are
    /// screen points), which is passed over; a second window of the
    /// application gives its own top.
    private static func anotherTop(x: Double, width: Double, top: Double, bottom: Double, windowHeight: Double, screenTop: Double,
                                   element: (Double, Double) throws -> AccessibilitySnapshot.Frame?) throws -> Bool {
        let columns = [x, x - width * offsetLeftShare]
        // Under a window at the region's top nothing of the window is left:
        // an element of the application there whose frame is not its place
        // on the screen (a key's is) belongs to another window, whatever of
        // it shows. The lower of two Files windows showed 53 points of its
        // tab bar between the upper one and the keyboard (an iPad
        // simulator, 2026-12-06), too little for an edge to be measured.
        let under = top + windowHeight + sizeTolerance
        for index in 0..<offsetSamples * columns.count where under < bottom {
            let x = columns[index / offsetSamples]
            let y = under + (bottom - under) * (Double(index % offsetSamples) + 0.5) / Double(offsetSamples)
            guard let frame = try element(x, y) else { continue }
            if !(x >= frame.x && x < frame.x + frame.width && y >= frame.y && y < frame.y + frame.height) { return true }
        }
        var read: [AccessibilitySnapshot.Frame] = []
        for index in 0..<offsetSamples * columns.count {
            let x = columns[index / offsetSamples]
            let y = top + (bottom - top) * (Double(index % offsetSamples) + 0.5) / Double(offsetSamples)
            guard let frame = try element(x, y), frame.height > 0, frame.height < bottom - top, !read.contains(frame) else { continue }
            read.append(frame)
            func same(_ value: Double) throws -> Bool { try element(x, value) == frame }
            let above = y - frame.height - precision
            guard above > top + precision, !(try same(above)) else { continue }
            var inner = y, outer = above
            while abs(inner - outer) > precision {
                let middle = (inner + outer) / 2
                if try same(middle) { inner = middle } else { outer = middle }
            }
            let edge = (inner + outer) / 2
            guard edge + frame.height + 1 < bottom, try same(edge + frame.height - 1), !(try same(edge + frame.height + 1)) else { continue }
            // An element whose frame is its place on the screen is not a
            // window's: the keys of the application's keyboard answer so on
            // an iPad simulator (2026-12-06), under a window they overlap.
            // A window with its top at the screen's would have put the
            // region's top there too.
            let reading = edge - frame.y
            if abs(reading - screenTop) <= sizeTolerance { continue }
            if abs(reading - top) > sizeTolerance { return true }
        }
        return false
    }

    /// The samples of `readTop` and `readSide`: `offsetSamples` a column,
    /// then the finer pass, each as the pass's count a column and an index
    /// across the columns.
    private static func samplePasses(columns: Int) -> [(samples: Int, index: Int)] {
        [offsetSamples, offsetSamples * fineSampleFactor].flatMap { samples in (0..<samples * columns).map { (samples, $0) } }
    }

    private static func round(_ value: Double) -> Double { (value * 10).rounded() / 10 }
}
