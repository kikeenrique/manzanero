import Foundation
import Testing
@testable import Manzanero

/// `WindowPlace.measure` against a scripted screen: the application (pid 42)
/// answers inside its window except a refused top bar, SpringBoard (pid 7)
/// answers elsewhere, and another window can cover part of the application's.
/// On an iPad simulator on 2026-12-01 the measure agreed with SpringBoard's
/// card to the point in portrait, after a move, and in landscape.
struct WindowPlaceTests {
    static let screen = AccessibilityDisplay.Bounds(x: 0, y: 0, width: 756, height: 1158)

    struct Screen {
        var window = AccessibilitySnapshot.Frame(x: 191, y: 279, width: 375, height: 486)
        var topBar = 32.0
        var cover: AccessibilitySnapshot.Frame?
        /// The application's own software keyboard, which answers with its
        /// process wherever it is.
        var keyboard: AccessibilitySnapshot.Frame?
        /// A border inside the window's edges that another process answers
        /// (a split view pane's on the iPhone Duo).
        var border = 0.0
        /// Strips a split view's divider answers, another process's.
        var dividers: [AccessibilitySnapshot.Frame] = []
        var hits = 0

        func contains(_ frame: AccessibilitySnapshot.Frame, _ x: Double, _ y: Double) -> Bool {
            x >= frame.x && x < frame.x + frame.width && y >= frame.y && y < frame.y + frame.height
        }

        mutating func answer(_ x: Double, _ y: Double) -> Int32? {
            hits += 1
            if let cover, contains(cover, x, y) { return 9 }
            if dividers.contains(where: { contains($0, x, y) }) { return 7 }
            if let keyboard, contains(keyboard, x, y) { return 42 }
            guard contains(window, x, y) else { return 7 }
            if x < window.x + border || x >= window.x + window.width - border
                || y < window.y + border || y >= window.y + window.height - border { return 7 }
            return y < window.y + topBar ? nil : 42
        }
    }

    static func measure(_ screen: inout Screen, sizes: [(width: Double, height: Double)] = [(375, 486)]) throws -> ApplicationWindow {
        try WindowPlace.measure(pid: 42, bounds: Self.screen, windowSizes: sizes) { x, y in screen.answer(x, y) }
    }

    @Test func aWindowIsPlacedWhereItIsWithItsOwnSize() throws {
        for place in [AccessibilitySnapshot.Frame(x: 191, y: 279, width: 375, height: 486),
                      AccessibilitySnapshot.Frame(x: 40, y: 124, width: 375, height: 486),
                      AccessibilitySnapshot.Frame(x: 0, y: 0, width: 375, height: 486),
                      AccessibilitySnapshot.Frame(x: 381, y: 672, width: 375, height: 486)] {
            var screen = Screen(window: place)
            #expect(try Self.measure(&screen) == .placed(place), "\(place)")
            // A handful of hits, not a scan of the screen.
            #expect(screen.hits < 120)
        }
    }

    /// The iPad mini on 2026-12-01: a 395 x 486 window at (369, 84) on a
    /// 1133 x 744 landscape screen, with the application's keyboard docked
    /// 1133 x 428 at y 316, measured 1133 x 660 before the sides were read
    /// high in the window.
    @Test func theApplicationsOwnKeyboardBelowTheWindowDoesNotWidenIt() throws {
        let landscape = AccessibilityDisplay.Bounds(x: 0, y: 0, width: 1133, height: 744)
        let window = AccessibilitySnapshot.Frame(x: 369, y: 84, width: 395, height: 486)
        var screen = Screen(window: window, keyboard: AccessibilitySnapshot.Frame(x: 0, y: 316, width: 1133, height: 428))
        let place = try WindowPlace.measure(pid: 42, bounds: landscape, windowSizes: [(395, 486)]) { x, y in screen.answer(x, y) }
        #expect(place == .placed(window))
        // Beside the centre, where the first point of the application is the
        // keyboard's (the iPad mini, 2026-12-01: a region of 1133 x 428),
        // that region is passed over and the window found by the next point.
        let besideWindow = AccessibilitySnapshot.Frame(x: 53, y: 84, width: 395, height: 486)
        var beside = Screen(window: besideWindow, keyboard: AccessibilitySnapshot.Frame(x: 0, y: 316, width: 1133, height: 428))
        #expect(try WindowPlace.measure(pid: 42, bounds: landscape, windowSizes: [(395, 486)]) { x, y in beside.answer(x, y) } == .placed(besideWindow))
    }

    /// The window's controls at its top-left answered by another process
    /// (the iPad mini, 2026-12-01: a row 48 points down read 323 of 395
    /// points): a lower row gives the window's width.
    @Test func theWindowsControlsDoNotNarrowIt() throws {
        var screen = Screen(cover: AccessibilitySnapshot.Frame(x: 191, y: 279, width: 72, height: 110))
        #expect(try Self.measure(&screen) == .placed(screen.window))
    }

    /// A split view pane on the iPhone Duo's inner display (2026-12-01): a
    /// 469 x 669 window at the screen's corner read 467.0 x 666.9 at
    /// (1.1, 1.0); centred on what was read, it is placed at its corner.
    @Test func aPanesBorderIsCentredOut() throws {
        let inner = AccessibilityDisplay.Bounds(x: 0, y: 0, width: 951, height: 669)
        let pane = AccessibilitySnapshot.Frame(x: 0, y: 0, width: 469, height: 669)
        var screen = Screen(window: pane, topBar: 0, border: 1)
        #expect(try WindowPlace.measure(pid: 42, bounds: inner, windowSizes: [(469, 669)]) { x, y in screen.answer(x, y) } == .placed(pane))
        let right = AccessibilitySnapshot.Frame(x: 482, y: 0, width: 469, height: 669)
        var other = Screen(window: right, topBar: 0, border: 1)
        #expect(try WindowPlace.measure(pid: 42, bounds: inner, windowSizes: [(469, 669)]) { x, y in other.answer(x, y) } == .placed(right))
    }

    /// The right pane of a split view on the iPhone Duo's inner display, with
    /// the status bar's block (time over Wi-Fi) inside its top-right corner,
    /// which another process answers, and the pane's own edge beside it: the device and the Duo simulator read
    /// 392.8 x 666.9 at (482.9, 1.0) and 467.0 x 563.1 at (482.9, 105.0) and
    /// placed nothing (2026-12-03).
    @Test func aPaneUnderTheStatusBarsCornerIsPlaced() throws {
        let inner = AccessibilityDisplay.Bounds(x: 0, y: 0, width: 951, height: 669)
        let right = AccessibilitySnapshot.Frame(x: 482, y: 0, width: 469, height: 669)
        var screen = Screen(window: right, topBar: 0, cover: AccessibilitySnapshot.Frame(x: 875.7, y: 0, width: 50, height: 105), border: 1)
        #expect(try WindowPlace.measure(pid: 42, bounds: inner, windowSizes: [(469, 669)]) { x, y in screen.answer(x, y) } == .placed(right))
    }

    @Test func aPartlyCoveredWindowIsNotPlaced() throws {
        // Another window over the window's right side, across every row its sides are read on.
        var screen = Screen(cover: AccessibilitySnapshot.Frame(x: 400, y: 279, width: 300, height: 250))
        guard case .unplaced(let reason) = try Self.measure(&screen) else { Issue.record("placed"); return }
        #expect(reason.contains("found no region of the application with the size of one of its windows"))
        // A window covered lower down is still where it is: its place is
        // read, and a press on a covered element is refused by its own hit.
        var lower = Screen(cover: AccessibilitySnapshot.Frame(x: 400, y: 400, width: 300, height: 500))
        #expect(try Self.measure(&lower) == .placed(lower.window))
    }

    /// The iPad mini (2026-12-01): another app's window over the middle of
    /// the probe's left two strips of it showing; refused, and each tree took
    /// about 95 s at 0.3 s a hit, 299 hits in this model before rows that
    /// cannot be a window's width were cut short.
    @Test func aCoveredWindowIsRefusedInFewerHits() throws {
        let landscape = AccessibilityDisplay.Bounds(x: 0, y: 0, width: 1133, height: 744)
        var screen = Screen(window: AccessibilitySnapshot.Frame(x: 344, y: 84, width: 446, height: 486),
                            cover: AccessibilitySnapshot.Frame(x: 357, y: 84, width: 397, height: 486))
        let place = try WindowPlace.measure(pid: 42, bounds: landscape, windowSizes: [(446, 486)]) { x, y in screen.answer(x, y) }
        guard case .unplaced(let reason) = place else { Issue.record("placed"); return }
        #expect(reason.contains("found no region of the application with the size of one of its windows"))
        #expect(screen.hits < 170, "\(screen.hits) hits")
    }

    /// The iPad mini (2026-12-01): a 420 x 486 window dragged to the
    /// top-left went under the status bar, which another process answers;
    /// the application answered from 32 to 486 points down, while its
    /// content began 22 points down (a screenshot and the field's hit). The
    /// region is a window's width and short of its height, so the window's
    /// top is read from the application's own elements.
    @Test func aWindowUnderTheStatusBarIsPlacedByItsElements() throws {
        let landscape = AccessibilityDisplay.Bounds(x: 0, y: 0, width: 1133, height: 744)
        let window = AccessibilitySnapshot.Frame(x: 0, y: 22, width: 420, height: 486)
        let statusBar = AccessibilitySnapshot.Frame(x: 0, y: 0, width: 1133, height: 32)
        let below = AccessibilitySnapshot.Frame(x: 0, y: 486, width: 1133, height: 258)
        var screen = Screen(window: window, topBar: 0)
        // Window coordinates: the field and the slider of the SwiftUI form,
        // inside a container as tall as the window.
        let elements = [AccessibilitySnapshot.Frame(x: 24, y: 70.5, width: 372, height: 34),
                        AccessibilitySnapshot.Frame(x: 24, y: 193.5, width: 372, height: 31),
                        AccessibilitySnapshot.Frame(x: 0, y: 0, width: 420, height: 486)]
        func covered(_ x: Double, _ y: Double) -> Bool { screen.contains(statusBar, x, y) || screen.contains(below, x, y) }
        var elementHits = 0
        let place = try WindowPlace.measure(pid: 42, bounds: landscape, windowSizes: [(420, 486)], answers: { x, y in
            covered(x, y) ? 7 : screen.answer(x, y)
        }, element: { x, y in
            elementHits += 1
            guard !covered(x, y), screen.contains(window, x, y) else { return nil }
            let (wx, wy) = (x - window.x, y - window.y)
            return elements.first { wx >= $0.x && wx < $0.x + $0.width && wy >= $0.y && wy < $0.y + $0.height }
        })
        #expect(place == .placed(window))
        #expect(elementHits > 0 && elementHits < 20)
        // The same window with the application's keyboard up (the iPad mini,
        // 2026-12-01): the region reads taller than the window from the
        // status bar's bottom, and was placed at y 32, a slider's drags then
        // going 32 points below it. Its top is read from the elements.
        let keyboard = AccessibilitySnapshot.Frame(x: 0, y: 316, width: 1133, height: 428)
        let top = AccessibilitySnapshot.Frame(x: 0, y: 0, width: 420, height: 486)
        var typing = Screen(window: top, topBar: 0, keyboard: keyboard)
        func hidden(_ x: Double, _ y: Double) -> Bool { typing.contains(statusBar, x, y) }
        let placedTyping = try WindowPlace.measure(pid: 42, bounds: landscape, windowSizes: [(420, 486)], answers: { x, y in
            hidden(x, y) ? 7 : typing.answer(x, y)
        }, element: { x, y in
            guard !hidden(x, y), typing.contains(top, x, y), !typing.contains(keyboard, x, y) else { return nil }
            let (wx, wy) = (x - top.x, y - top.y)
            return elements.first { wx >= $0.x && wx < $0.x + $0.width && wy >= $0.y && wy < $0.y + $0.height }
        })
        #expect(placedTyping == .placed(top))
        // Without elements it is refused, not placed at the status bar's bottom.
        var blind = Screen(window: top, topBar: 0, keyboard: keyboard)
        guard case .unplaced = try WindowPlace.measure(pid: 42, bounds: landscape, windowSizes: [(420, 486)], answers: { x, y in
            hidden(x, y) ? 7 : blind.answer(x, y)
        }) else { Issue.record("placed at the status bar's bottom"); return }
        // Without elements to read, it is refused as before.
        var plain = Screen(window: window, topBar: 0)
        guard case .unplaced = try WindowPlace.measure(pid: 42, bounds: landscape, windowSizes: [(420, 486)], answers: { x, y in
            covered(x, y) ? 7 : plain.answer(x, y)
        }) else { Issue.record("placed without elements"); return }
    }

    /// Two Files windows on an iPad simulator (2026-12-05), the front one 55
    /// points below the back one at the same sides: the application answers
    /// one region 541 points tall, which was placed at the back window's top
    /// while the elements in front were the lower window's. Their readings
    /// of the top differ from the region's, so nothing is placed; one window
    /// with the application's keyboard below it reads the same shape and is.
    @Test func twoWindowsOfOneApplicationOneOverTheOtherAreNotPlaced() throws {
        let back = AccessibilitySnapshot.Frame(x: 191, y: 281, width: 375, height: 486)
        let front = AccessibilitySnapshot.Frame(x: 191, y: 336, width: 375, height: 486)
        let frames = Self.rows((375, 486))
        func inside(_ frame: AccessibilitySnapshot.Frame, _ x: Double, _ y: Double) -> Bool {
            x >= frame.x && x < frame.x + frame.width && y >= frame.y && y < frame.y + frame.height
        }
        let stacked = try WindowPlace.measure(pid: 42, bounds: Self.screen, windowSizes: [(375, 486)], answers: { x, y in
            inside(back, x, y) || inside(front, x, y) ? 42 : 7
        }, element: { x, y in
            let window = inside(front, x, y) ? front : back
            guard inside(window, x, y) else { return nil }
            return frames.first { inside($0, x - window.x, y - window.y) }
        })
        guard case .unplaced(let reason) = stacked else { Issue.record("placed: \(stacked)"); return }
        #expect(reason.contains("found no region of the application with the size of one of its windows"))
        // One window, with the application's keyboard under it and across the screen.
        let keyboard = AccessibilitySnapshot.Frame(x: 0, y: 730, width: 756, height: 428)
        let typing = try WindowPlace.measure(pid: 42, bounds: Self.screen, windowSizes: [(375, 486)], answers: { x, y in
            inside(back, x, y) || inside(keyboard, x, y) ? 42 : 7
        }, element: { x, y in
            guard inside(back, x, y), !inside(keyboard, x, y) else { return nil }
            return frames.first { inside($0, x - back.x, y - back.y) }
        })
        #expect(typing == .placed(back))
        // The keyboard over the window's lower part, its keys answering as
        // the application's elements with frames in screen points (Files on
        // an iPad simulator, 2026-12-06: a window at y 375 read 375 x 783
        // with the keyboard from y 818, and was refused by a key at y 824).
        let low = AccessibilitySnapshot.Frame(x: 191, y: 375, width: 375, height: 486)
        let keys = AccessibilitySnapshot.Frame(x: 0, y: 818, width: 756, height: 340)
        let key = AccessibilitySnapshot.Frame(x: 302.5, y: 824, width: 150.5, height: 49)
        let overlapped = try WindowPlace.measure(pid: 42, bounds: Self.screen, windowSizes: [(375, 486)], answers: { x, y in
            inside(low, x, y) || inside(keys, x, y) ? 42 : 7
        }, element: { x, y in
            if inside(keys, x, y) { return inside(key, x, y) ? key : nil }
            guard inside(low, x, y) else { return nil }
            return frames.first { inside($0, x - low.x, y - low.y) }
        })
        #expect(overlapped == .placed(low))
        // The front window above the back one, whose last 53 points show
        // between it and the keyboard: the tab bar there is the back
        // window's, so nothing is placed.
        let upper = AccessibilitySnapshot.Frame(x: 191, y: 279, width: 375, height: 486)
        let tabBar = AccessibilitySnapshot.Frame(x: 30, y: 400, width: 315, height: 70)
        let peeking = try WindowPlace.measure(pid: 42, bounds: Self.screen, windowSizes: [(375, 486)], answers: { x, y in
            inside(upper, x, y) || inside(low, x, y) || inside(keys, x, y) ? 42 : 7
        }, element: { x, y in
            if inside(keys, x, y) { return inside(key, x, y) ? key : nil }
            if inside(upper, x, y) { return frames.first { inside($0, x - upper.x, y - upper.y) } }
            return inside(low, x, y) && inside(tabBar, x - low.x, y - low.y) ? tabBar : nil
        })
        guard case .unplaced = peeking else { Issue.record("placed: \(peeking)"); return }
    }

    /// A window's rows in its own coordinates: 343 points wide, as Settings'
    /// are in a 375-point window, over a container the window's size.
    static func rows(_ size: (width: Double, height: Double)) -> [AccessibilitySnapshot.Frame] {
        stride(from: 50.0, to: size.height - 80, by: 100).map { AccessibilitySnapshot.Frame(x: 16, y: $0, width: 343, height: 80) }
            + [AccessibilitySnapshot.Frame(x: 0, y: 0, width: size.width, height: size.height)]
    }

    /// The place of `screen`'s window with the application's own elements
    /// answering where the window shows.
    static func measureWithElements(_ screen: inout Screen, bounds: AccessibilityDisplay.Bounds, elements: Bool = true) throws -> ApplicationWindow {
        let window = screen.window, cover = screen.cover
        let frames = rows((window.width, window.height))
        func inside(_ frame: AccessibilitySnapshot.Frame, _ x: Double, _ y: Double) -> Bool {
            x >= frame.x && x < frame.x + frame.width && y >= frame.y && y < frame.y + frame.height
        }
        let element: ((Double, Double) throws -> AccessibilitySnapshot.Frame?)? = !elements ? nil : { x, y in
            guard x >= bounds.x, x < bounds.x + bounds.width, inside(window, x, y), cover.map({ !inside($0, x, y) }) ?? true else { return nil }
            return frames.first { inside($0, x - window.x, y - window.y) }
        }
        return try WindowPlace.measure(pid: 42, bounds: bounds, windowSizes: [(window.width, window.height)],
                                       answers: { x, y in screen.answer(x, y) }, element: element)
    }

    /// The iPad mini in portrait (744 x 1133, 2026-12-04): a left tile is a
    /// 375-point window where half the screen less the gap is about 367, so
    /// it runs past the left edge and the hits read 370.9 points at x 0; a
    /// right tile runs past the right edge. Refused until the window was
    /// placed from its visible side, confirmed by one of its own elements.
    @Test func aTilePastTheScreensSideEdgeIsPlacedByItsElements() throws {
        let portrait = AccessibilityDisplay.Bounds(x: 0, y: 0, width: 744, height: 1133)
        for x in [-4.0, 373] {
            let tile = AccessibilitySnapshot.Frame(x: x, y: 0, width: 375, height: 1064)
            var screen = Screen(window: tile)
            #expect(try Self.measureWithElements(&screen, bounds: portrait) == .placed(tile), "x \(x)")
            // Without elements to confirm it, it is refused as before.
            var blind = Screen(window: tile)
            guard case .unplaced = try Self.measureWithElements(&blind, bounds: portrait, elements: false) else { Issue.record("placed without elements at \(x)"); continue }
        }
    }

    /// A window dragged far past an edge (an iPad simulator, 2026-12-04:
    /// 375 x 488 at x -127 and at x 558 of 756 by SpringBoard's card): its
    /// rows are wider than what shows, so only one of their edges is on the
    /// screen, and that edge agrees with the window's visible side.
    @Test func aWindowFarPastAnEdgeIsPlacedByOneVisibleEdgeOfARow() throws {
        for x in [-127.0, 558] {
            let window = AccessibilitySnapshot.Frame(x: x, y: 278, width: 375, height: 488)
            var screen = Screen(window: window)
            #expect(try Self.measureWithElements(&screen, bounds: Self.screen) == .placed(window), "x \(x)")
        }
    }

    /// A window at the screen's left edge with another window over its right
    /// side reads the same region as a window past the left edge. Its own
    /// rows say it is at x 0, not 176 points off the screen, so it is not
    /// placed (Settings under Files on an iPad simulator, 2026-12-04).
    @Test func aWindowCoveredUpToTheScreensEdgeIsNotTakenForOnePastIt() throws {
        var screen = Screen(window: AccessibilitySnapshot.Frame(x: 0, y: 0, width: 375, height: 1035),
                            cover: AccessibilitySnapshot.Frame(x: 199, y: 0, width: 375, height: 1035))
        guard case .unplaced(let reason) = try Self.measureWithElements(&screen, bounds: Self.screen) else { Issue.record("placed"); return }
        #expect(reason.contains("found no region of the application with the size of one of its windows"))
    }

    /// Files after `window thirds` with three windows on an iPad mini
    /// simulator in portrait (2026-12-10): its window runs 67 points past
    /// the right edge and another covers its left part, so the hits read a
    /// strip at the right edge. Its elements agree on where it is, which is
    /// not where the strip could be. It is refused as before, and the
    /// elements that say so are measured once each: the same element
    /// answered eight of eleven samples, measured again each time, and the
    /// refusal took 292 requests on the simulator and 91.9 s on the iPad mini.
    @Test func aCutWindowItsElementsPutElsewhereIsRefusedWithoutMeasuringThemAgain() throws {
        let portrait = AccessibilityDisplay.Bounds(x: 0, y: 0, width: 744, height: 1133)
        var screen = Screen(window: AccessibilitySnapshot.Frame(x: 436, y: 0, width: 375, height: 1133),
                            cover: AccessibilitySnapshot.Frame(x: 300, y: 0, width: 259.25, height: 1133))
        var elementHits = 0
        let window = screen.window, cover = screen.cover!
        let frames = Self.rows((window.width, window.height))
        func inside(_ frame: AccessibilitySnapshot.Frame, _ x: Double, _ y: Double) -> Bool {
            x >= frame.x && x < frame.x + frame.width && y >= frame.y && y < frame.y + frame.height
        }
        let result = try WindowPlace.measure(pid: 42, bounds: portrait, windowSizes: [(window.width, window.height)],
                                             answers: { x, y in screen.answer(x, y) }, element: { x, y in
            elementHits += 1
            guard x < portrait.width, inside(window, x, y), !inside(cover, x, y) else { return nil }
            return frames.first { inside($0, x - window.x, y - window.y) }
        })
        guard case .unplaced(let reason) = result else { Issue.record("placed: \(result)"); return }
        #expect(reason.contains("found no region of the application with the size of one of its windows"))
        // 222 element hits before, 102 since.
        #expect(elementHits <= 120, "\(elementHits) element hits")
    }

    /// A left tile on an iPad mini simulator (756 points wide, 2026-12-04)
    /// is at x -1 by SpringBoard's card and reads 374 points at x 0, within
    /// the tolerance: its elements put it at -1, and without them it is
    /// centred and kept on the screen, at 0.
    @Test func aTileOnePointPastTheEdgeIsPlacedThereByItsElements() throws {
        let tile = AccessibilitySnapshot.Frame(x: -1, y: 0, width: 375, height: 1035)
        var screen = Screen(window: tile)
        #expect(try Self.measureWithElements(&screen, bounds: Self.screen) == .placed(tile))
        var blind = Screen(window: tile)
        #expect(try Self.measureWithElements(&blind, bounds: Self.screen, elements: false)
                == .placed(AccessibilitySnapshot.Frame(x: 0, y: 0, width: 375, height: 1035)))
    }

    /// A window with a short form at its top and nothing else, as the probe's
    /// SwiftUI form is: a field and a label in the window's own coordinates.
    /// The application's keyboard answers with keys whose frames are their
    /// places on the screen.
    static func measureForm(_ screen: inout Screen, bounds: AccessibilityDisplay.Bounds,
                            sizes: [(width: Double, height: Double)]) throws -> ApplicationWindow {
        try placeForm(&screen, bounds: bounds, sizes: sizes, remembered: nil, readsDividers: false).window
    }

    /// The same form, with a remembered reading and, when `readsDividers`,
    /// the question whether a divider answers at a point. Element and
    /// divider hits count in `screen.hits` too.
    static func placeForm(_ screen: inout Screen, bounds: AccessibilityDisplay.Bounds, sizes: [(width: Double, height: Double)],
                          remembered: WindowPlace.Reading?, readsDividers: Bool = true)
        throws -> (window: ApplicationWindow, reading: WindowPlace.Reading?, confirmed: Bool) {
        let window = screen.window, cover = screen.cover, keyboard = screen.keyboard, dividers = screen.dividers
        var extra = 0
        defer { screen.hits += extra }
        let form = [AccessibilitySnapshot.Frame(x: 24, y: 92.5, width: 327, height: 34),
                    AccessibilitySnapshot.Frame(x: 24, y: 262, width: 100, height: 20)]
        func inside(_ frame: AccessibilitySnapshot.Frame, _ x: Double, _ y: Double) -> Bool {
            x >= frame.x && x < frame.x + frame.width && y >= frame.y && y < frame.y + frame.height
        }
        let divider: ((Double, Double) throws -> Bool)? = readsDividers ? { x, y in
            extra += 1
            return dividers.contains { inside($0, x, y) }
        } : nil
        return try WindowPlace.place(pid: 42, bounds: bounds, windowSizes: sizes, remembered: remembered,
                                     answers: { x, y in screen.answer(x, y) }, element: { x, y in
            extra += 1
            guard x >= bounds.x, x < bounds.x + bounds.width, cover.map({ !inside($0, x, y) }) ?? true,
                  !dividers.contains(where: { inside($0, x, y) }) else { return nil }
            if let keyboard, inside(keyboard, x, y) {
                let column = ((x - keyboard.x) / 74).rounded(.down), row = ((y - keyboard.y - 31) / 56).rounded(.down)
                let key = AccessibilitySnapshot.Frame(x: keyboard.x + column * 74 + 4, y: keyboard.y + 31 + row * 56, width: 66, height: 49)
                return inside(key, x, y) ? key : nil
            }
            guard inside(window, x, y) else { return nil }
            return form.first { inside($0, x - window.x, y - window.y) }
        }, divider: divider)
    }

    /// A side tile was measured from nothing by every command, about 100
    /// hit tests and 28 s on the iPad mini (2026-12-09), because a region
    /// that is not the window's own height was not remembered. It is
    /// remembered with the elements that gave its side and top, and
    /// confirmed by the edges' hits and those elements' (the human owner's
    /// decision of 2026-12-10).
    @Test func aSideTileIsRememberedAndConfirmedByItsEdgesAndItsElements() throws {
        let portrait = AccessibilityDisplay.Bounds(x: 0, y: 0, width: 744, height: 1133)
        let sizes: [(width: Double, height: Double)] = [(375, 1010)]
        let cover = AccessibilitySnapshot.Frame(x: 0, y: 998, width: 744, height: 135)
        for x in [-4.0, 373] {
            let tile = AccessibilitySnapshot.Frame(x: x, y: 0, width: 375, height: 1010)
            var screen = Screen(window: tile, cover: cover)
            let first = try Self.placeForm(&screen, bounds: portrait, sizes: sizes, remembered: nil)
            let reading = try #require(first.reading, "x \(x)")
            #expect(first.window == .placed(tile) && (reading.anchors?.count ?? 0) == 2)
            let measuring = screen.hits
            screen.hits = 0
            let second = try Self.placeForm(&screen, bounds: portrait, sizes: sizes, remembered: reading)
            #expect(second.window == .placed(tile) && second.confirmed && screen.hits <= 16 && screen.hits < measuring / 4, "x \(x): \(screen.hits) of \(measuring)")
            // Two points further past the edge: measured again, at its place.
            let moved = AccessibilitySnapshot.Frame(x: x < 0 ? x - 2 : x + 2, y: 0, width: 375, height: 1010)
            var other = Screen(window: moved, cover: cover)
            let read = try Self.placeForm(&other, bounds: portrait, sizes: sizes, remembered: reading)
            #expect(read.window == .placed(moved) && !read.confirmed, "x \(x)")
        }
    }

    /// Where the region's edges do not move with the window (its top under
    /// the status bar, its keyboard below), only the element that gave the
    /// top says the window moved: the region is the same, and the remembered
    /// place must not be taken.
    @Test func aRememberedPlaceIsNotTakenWhenOnlyItsElementMoved() throws {
        let sizes: [(width: Double, height: Double)] = [(375, 1035), (756, 1158)]
        let cover = AccessibilitySnapshot.Frame(x: 0, y: 0, width: 756, height: 75)
        let keyboard = AccessibilitySnapshot.Frame(x: 0, y: 818, width: 756, height: 340)
        let tile = AccessibilitySnapshot.Frame(x: -1, y: 0, width: 375, height: 1035)
        var screen = Screen(window: tile, cover: cover, keyboard: keyboard)
        let first = try Self.placeForm(&screen, bounds: Self.screen, sizes: sizes, remembered: nil)
        let reading = try #require(first.reading)
        #expect(first.window == .placed(tile))
        #expect(try Self.placeForm(&screen, bounds: Self.screen, sizes: sizes, remembered: reading).confirmed)
        let lower = AccessibilitySnapshot.Frame(x: -1, y: 10, width: 375, height: 1035)
        var moved = Screen(window: lower, cover: cover, keyboard: keyboard)
        let read = try Self.placeForm(&moved, bounds: Self.screen, sizes: sizes, remembered: reading)
        #expect(!read.confirmed && read.window == .placed(lower))
        // A reading with anchors is not confirmed without element hits.
        var same = Screen(window: tile, cover: cover, keyboard: keyboard)
        #expect(try !WindowPlace.confirms(reading, pid: 42, bounds: Self.screen, windowSizes: sizes) { x, y in same.answer(x, y) })
    }

    /// A tile beside another application's has its side under the split
    /// view's divider, which answers a strip about 19 points into it (an
    /// iPad simulator in landscape, 2026-12-09: 544.5 of a 561.5-point
    /// half, 354.1 of a 375-point third). Told by the divider's identifier
    /// just outside the region, it is placed by an element with both side
    /// edges showing; the same region with anything else beside it is not.
    @Test func aTileUnderASplitViewsDividerIsPlacedAndACoveredOneIsNot() throws {
        let landscape = AccessibilityDisplay.Bounds(x: 0, y: 0, width: 1133, height: 744)
        func strip(_ x: Double) -> AccessibilitySnapshot.Frame { .init(x: x, y: 0, width: 44, height: 744) }
        let cases: [(AccessibilitySnapshot.Frame, [AccessibilitySnapshot.Frame])] = [
            (.init(x: 0, y: 0, width: 561.5, height: 744), [strip(544.5)]),
            (.init(x: 571.5, y: 0, width: 561.5, height: 744), [strip(544.5)]),
            (.init(x: -2, y: 0, width: 375, height: 744), [strip(354)]),
            (.init(x: 379, y: 0, width: 375, height: 744), [strip(354), strip(735)]),
        ]
        for (tile, dividers) in cases {
            let sizes: [(width: Double, height: Double)] = [(tile.width, 744)]
            var screen = Screen(window: tile, topBar: 0, dividers: dividers)
            let first = try Self.placeForm(&screen, bounds: landscape, sizes: sizes, remembered: nil)
            #expect(first.window == .placed(tile), "\(tile)")
            let reading = try #require(first.reading, "\(tile)")
            #expect(try Self.placeForm(&screen, bounds: landscape, sizes: sizes, remembered: reading).confirmed, "\(tile)")
            // A session that cannot ask about the divider does not place it.
            var blind = Screen(window: tile, topBar: 0, dividers: dividers)
            if case .placed = try Self.placeForm(&blind, bounds: landscape, sizes: sizes, remembered: nil, readsDividers: false).window,
               tile.x > 0, tile.x + tile.width < 1133 { Issue.record("placed without the divider: \(tile)") }
        }
        // Another window over the same strip, and a divider with more of
        // the window hidden than it reaches: not placed.
        let half = AccessibilitySnapshot.Frame(x: 571.5, y: 0, width: 561.5, height: 744)
        var covered = Screen(window: half, topBar: 0, cover: .init(x: 500, y: 0, width: 88.5, height: 744))
        if case .placed = try Self.placeForm(&covered, bounds: landscape, sizes: [(561.5, 744)], remembered: nil).window {
            Issue.record("a covered window was placed")
        }
        var deep = Screen(window: half, topBar: 0, dividers: [.init(x: 560, y: 0, width: 60, height: 744)])
        if case .placed = try Self.placeForm(&deep, bounds: landscape, sizes: [(561.5, 744)], remembered: nil).window {
            Issue.record("a window hidden further than a divider reaches was placed")
        }
    }

    /// Settings relaunched into the middle third in landscape (an iPad mini
    /// simulator, 2026-12-11): the window at (383, 0), the region read
    /// 357.9 x 744 at (400.1, 0) between the two dividers. No element has
    /// both side edges showing: its rows (343 points at x 16) have their left
    /// edge under the left divider, its background both, and its title
    /// answers hits well past its frame. Two rows that agree on the place
    /// place it; one row alone does not, and neither do rows that disagree.
    @Test func aMiddleThirdWithNoElementWhollyShowingIsPlacedByTwoRowsThatAgree() throws {
        let landscape = AccessibilityDisplay.Bounds(x: 0, y: 0, width: 1133, height: 744)
        let tile = AccessibilitySnapshot.Frame(x: 383, y: 0, width: 375, height: 744)
        let dividers = [AccessibilitySnapshot.Frame(x: 356.1, y: 0, width: 44, height: 744),
                        AccessibilitySnapshot.Frame(x: 758, y: 0, width: 44, height: 744)]
        let title = AccessibilitySnapshot.Frame(x: 154, y: 43.5, width: 66.5, height: 21)
        let background = AccessibilitySnapshot.Frame(x: 0, y: 0, width: 375, height: 744)
        func inside(_ frame: AccessibilitySnapshot.Frame, _ x: Double, _ y: Double) -> Bool {
            x >= frame.x && x < frame.x + frame.width && y >= frame.y && y < frame.y + frame.height
        }
        func place(rows: [AccessibilitySnapshot.Frame], offsets: [Double] = []) throws -> (ApplicationWindow, Int) {
            var screen = Screen(window: tile, topBar: 0, dividers: dividers)
            var requests = 0
            let window = try WindowPlace.place(pid: 42, bounds: landscape, windowSizes: [(375, 744)], remembered: nil,
                                               answers: { x, y in screen.answer(x, y) }, element: { x, y in
                requests += 1
                guard inside(tile, x, y), !dividers.contains(where: { inside($0, x, y) }) else { return nil }
                let (wx, wy) = (x - tile.x, y - tile.y)
                // The title answers 25 points past each side of its frame.
                if wx >= title.x - 25, wx < title.x + title.width + 25, wy >= title.y, wy < title.y + title.height { return title }
                for (index, row) in rows.enumerated() {
                    let shift = index < offsets.count ? offsets[index] : 0
                    if inside(row, wx - shift, wy) { return row }
                }
                return background
            }, divider: { x, y in
                requests += 1
                return dividers.contains { inside($0, x, y) }
            }).window
            return (window, requests + screen.hits)
        }
        let rows = [140.0, 283.5, 422.5, 526.5, 630.5].map { AccessibilitySnapshot.Frame(x: 16, y: $0, width: 343, height: 52) }
        let (placed, requests) = try place(rows: rows)
        #expect(placed == .placed(tile))
        #expect(requests <= 140, "\(requests) requests")
        // One row: its edge may be a neighbour's, so nothing is placed.
        if case .placed = try place(rows: [rows[0]]).0 { Issue.record("placed by one row") }
        // Rows that each put the window somewhere else, each with only its
        // right edge showing: not placed.
        if case .placed = try place(rows: rows, offsets: [0, -6, -12, -18, -24]).0 { Issue.record("placed by rows that disagree") }
    }

    /// A side tile on an iPad mini in portrait with the docked keyboard up
    /// under it (the device and a simulator of it, 2026-12-09): the region
    /// reads as tall as the screen and narrower than the tile, and the
    /// application lists a window of the screen's width beside the tile's.
    /// That window was taken for the tile, so the tile was not placed; and a
    /// key under the tile, whose frame is its place on the screen, must not
    /// say where the tile is.
    @Test func aSideTileWithTheKeyboardUnderItIsPlaced() throws {
        let portrait = AccessibilityDisplay.Bounds(x: 0, y: 0, width: 744, height: 1133)
        for x in [-4.0, 373] {
            let tile = AccessibilitySnapshot.Frame(x: x, y: 0, width: 375, height: 1010)
            var screen = Screen(window: tile, keyboard: AccessibilitySnapshot.Frame(x: 0, y: 793, width: 744, height: 340))
            #expect(try Self.measureForm(&screen, bounds: portrait, sizes: [(375, 1010), (744, 1133)]) == .placed(tile), "x \(x)")
        }
    }

    /// The same tile without the keyboard, its last 12 points answered by
    /// another process (an iPad mini simulator, 2026-12-09): the region is
    /// short of the tile, and the form's 230 points lie between six samples
    /// a column of a 998-point region, so a finer pass finds them.
    @Test func aTallTileWithAShortFormIsPlacedByAFinerPass() throws {
        let portrait = AccessibilityDisplay.Bounds(x: 0, y: 0, width: 744, height: 1133)
        let tile = AccessibilitySnapshot.Frame(x: -4, y: 0, width: 375, height: 1010)
        var screen = Screen(window: tile, cover: AccessibilitySnapshot.Frame(x: 0, y: 998, width: 744, height: 135))
        #expect(try Self.measureForm(&screen, bounds: portrait, sizes: [(375, 1010)]) == .placed(tile))
    }

    /// A left tile at y 0 whose top 75 points another process answers, with
    /// the keyboard under it (an iPad mini (A20 Pro) simulator, 2026-12-09):
    /// the region starts 75 points down and is taller than the tile, and it
    /// was placed at (0, 75) where SpringBoard's card said (-1, 0).
    @Test func aTileWithItsTopHiddenAndTheKeyboardUnderItIsPlacedAtItsOwnTop() throws {
        let tile = AccessibilitySnapshot.Frame(x: -1, y: 0, width: 375, height: 1035)
        var screen = Screen(window: tile, cover: AccessibilitySnapshot.Frame(x: 0, y: 0, width: 756, height: 75),
                            keyboard: AccessibilitySnapshot.Frame(x: 0, y: 818, width: 756, height: 340))
        #expect(try Self.measureForm(&screen, bounds: Self.screen, sizes: [(375, 1035), (756, 1158)]) == .placed(tile))
    }

    /// A window that cannot be placed (another window over its right side)
    /// with the application's keyboard on the screen: the keyboard's region
    /// is as wide as the screen, and its keys read the screen's top, so it
    /// was taken for the application's window of the display's size
    /// (2026-12-09). Nothing is placed.
    @Test func theKeyboardsRegionIsNotTakenForAWindowOfTheDisplaysSize() throws {
        var screen = Screen(window: AccessibilitySnapshot.Frame(x: 191, y: 279, width: 375, height: 486),
                            cover: AccessibilitySnapshot.Frame(x: 400, y: 200, width: 300, height: 600),
                            keyboard: AccessibilitySnapshot.Frame(x: 0, y: 818, width: 756, height: 340))
        guard case .unplaced = try Self.measureForm(&screen, bounds: Self.screen, sizes: [(375, 486), (756, 1158)]) else {
            Issue.record("placed"); return
        }
    }

    @Test func anApplicationThatNoPointAnswersIsNotPlaced() throws {
        var screen = Screen(window: AccessibilitySnapshot.Frame(x: 0, y: 0, width: 4, height: 4))
        guard case .unplaced(let reason) = try Self.measure(&screen, sizes: [(4, 4)]) else { Issue.record("placed"); return }
        #expect(reason.contains("no hit test across the screen answered the application"))
    }

    @Test func aRootWithoutWindowsIsNotMeasured() throws {
        var screen = Screen()
        #expect(try Self.measure(&screen, sizes: []) == .unplaced("the application's root lists no window at its origin"))
        #expect(screen.hits == 0)
    }

    static func place(_ screen: inout Screen, remembered: WindowPlace.Reading?, sizes: [(width: Double, height: Double)] = [(375, 486)])
        throws -> (window: ApplicationWindow, reading: WindowPlace.Reading?, confirmed: Bool) {
        try WindowPlace.place(pid: 42, bounds: Self.screen, windowSizes: sizes, remembered: remembered) { x, y in screen.answer(x, y) }
    }

    /// A split view pane on the iPhone Duo's simulator cost 79 measuring
    /// hits in every command (2026-12-08), and on the device one command in
    /// a pane took 86 s. A measured place is confirmed by the hits that
    /// decided its edges, and measured again when one answers otherwise.
    @Test func aRememberedPlaceIsConfirmedByAFewHitsAndMeasuredAgainWhenTheWindowMoved() throws {
        let window = AccessibilitySnapshot.Frame(x: 191, y: 279, width: 375, height: 486)
        var screen = Screen(window: window)
        let first = try Self.place(&screen, remembered: nil)
        #expect(first.window == .placed(window) && !first.confirmed)
        let reading = try #require(first.reading)
        let measuringHits = screen.hits
        screen.hits = 0
        let second = try Self.place(&screen, remembered: reading)
        #expect(second.window == .placed(window) && second.confirmed && second.reading == reading)
        #expect(screen.hits <= 9 && screen.hits < measuringHits / 4)
        // Moved by a point or by a pane, another size, covered, gone: measured again.
        for moved in [AccessibilitySnapshot.Frame(x: 192, y: 279, width: 375, height: 486),
                      AccessibilitySnapshot.Frame(x: 191, y: 281, width: 375, height: 486),
                      AccessibilitySnapshot.Frame(x: 381, y: 279, width: 375, height: 486)] {
            var other = Screen(window: moved)
            let read = try Self.place(&other, remembered: reading)
            #expect(read.window == .placed(moved) && !read.confirmed && read.reading != reading, "\(moved)")
        }
        var covered = Screen(window: window, cover: AccessibilitySnapshot.Frame(x: 400, y: 279, width: 300, height: 486))
        let read = try Self.place(&covered, remembered: reading)
        #expect(!read.confirmed && read.reading == nil)
        if case .placed = read.window { Issue.record("a covered window was placed") }
        // Another application's process identifier, another display and
        // other window sizes are not confirmed.
        var same = Screen(window: window)
        #expect(try !WindowPlace.confirms(reading, pid: 43, bounds: Self.screen, windowSizes: [(375, 486)]) { x, y in same.answer(x, y) })
        #expect(try !WindowPlace.confirms(reading, pid: 42, bounds: .init(x: 0, y: 0, width: 1158, height: 756), windowSizes: [(375, 486)]) { x, y in same.answer(x, y) })
        #expect(try !WindowPlace.confirms(reading, pid: 42, bounds: Self.screen, windowSizes: [(375, 486), (375, 486)]) { x, y in same.answer(x, y) })
        #expect(try WindowPlace.confirms(reading, pid: 42, bounds: Self.screen, windowSizes: [(375, 486)]) { x, y in same.answer(x, y) })
    }

    /// At the screen's corner each edge is the screen's, confirmed by one
    /// hit; and a window with the application's keyboard below it, whose
    /// region is taller than the window, is not remembered.
    @Test func aPlaceAtTheScreensEdgesIsConfirmedAndOneWithAKeyboardBelowIsNotRemembered() throws {
        let corner = AccessibilitySnapshot.Frame(x: 381, y: 672, width: 375, height: 486)
        var screen = Screen(window: corner)
        let reading = try #require(try Self.place(&screen, remembered: nil).reading)
        screen.hits = 0
        #expect(try Self.place(&screen, remembered: reading).confirmed)
        #expect(screen.hits <= 7)
        // The application's keyboard comes up under a remembered window:
        // its bottom edge no longer holds, and nothing is remembered.
        let window = AccessibilitySnapshot.Frame(x: 191, y: 279, width: 375, height: 486)
        var plain = Screen(window: window)
        let before = try #require(try Self.place(&plain, remembered: nil).reading)
        var typing = Screen(window: window, keyboard: AccessibilitySnapshot.Frame(x: 0, y: 700, width: 756, height: 458))
        let read = try Self.place(&typing, remembered: before)
        #expect(read.window == .placed(window) && !read.confirmed && read.reading == nil)
    }

    @Test func aRememberedPlaceIsReadByAnotherProcessUntilItIsOldOrDropped() throws {
        final class Clock: @unchecked Sendable { var date = Date(timeIntervalSince1970: 1_800_000_000) }
        let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("tmp/window-places-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("window-places.json")
        let clock = Clock()
        var screen = Screen()
        let reading = try #require(try Self.place(&screen, remembered: nil).reading)
        let device = "00008110-000A11112222801E"
        let first = WindowPlaceMemory(file: file, now: { clock.date })
        first.remember(reading, device: device, pid: 42)
        #expect(WindowPlaceMemory(file: file, now: { clock.date }).reading(device: device, pid: 42) == reading)
        #expect(WindowPlaceMemory(file: file, now: { clock.date }).reading(device: device, pid: 43) == nil)
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        // The file holds the edges and the place, and no name.
        let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        #expect(!text.contains("bundle") && !text.contains("label"))
        clock.date += WindowPlaceMemory.maximumAge + 1
        #expect(WindowPlaceMemory(file: file, now: { clock.date }).reading(device: device, pid: 42) == nil)
        clock.date -= WindowPlaceMemory.maximumAge + 1
        first.remember(nil, device: device, pid: 42)
        #expect(first.reading(device: device, pid: 42) == nil)
        #expect(WindowPlaceMemory(file: file, now: { clock.date }).reading(device: device, pid: 42) == nil)
        try Data("not json".utf8).write(to: file)
        #expect(WindowPlaceMemory(file: file, now: { clock.date }).reading(device: device, pid: 42) == nil)
    }
}
