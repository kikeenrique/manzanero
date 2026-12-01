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
        var hits = 0

        func contains(_ frame: AccessibilitySnapshot.Frame, _ x: Double, _ y: Double) -> Bool {
            x >= frame.x && x < frame.x + frame.width && y >= frame.y && y < frame.y + frame.height
        }

        mutating func answer(_ x: Double, _ y: Double) -> Int32? {
            hits += 1
            if let cover, contains(cover, x, y) { return 9 }
            guard contains(window, x, y) else { return 7 }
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

    @Test func aPartlyCoveredWindowIsNotPlaced() throws {
        var screen = Screen(cover: AccessibilitySnapshot.Frame(x: 400, y: 400, width: 300, height: 500))
        guard case .unplaced(let reason) = try Self.measure(&screen) else { Issue.record("placed"); return }
        #expect(reason.contains("no window of the application has that size"))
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
}
