import Foundation
import Testing
@testable import Manzanero

/// An Apple TV that does not report its display (CoreDevice error 1001 for
/// the getdisplayinfo capability) is taken to have one external display of
/// 1920 x 1080 points; any other device, or any other failure, fails as before.
struct AssumedDisplayTests {
    private static let uuid = "6F1D2C3B-4A59-4E87-9C10-0A1B2C3D4E5F"

    /// The refusal as `ToolRunner` throws it: devicectl's stderr after its name.
    static let refusal = CommandFailure(.toolFailed, """
        xcrun failed (1): ERROR: This device does not support “Get Display Information” because it does not report display information. (com.apple.dt.CoreDeviceError error 1001 (0x3E9))
               CapabilityFeatureIdentifier = com.apple.coredevice.feature.getdisplayinfo
               CapabilityName = Get Display Information
        """, inputSent: .unknown)

    private static func details(_ type: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["info": ["outcome": "success"], "result": [
            "identifier": uuid, "properties": ["hardware": ["deviceType": type]]]])
    }

    private static let plan = AccessibilityDisplay.plan(device: uuid)

    private static func read(_ type: String, failure: any Error = refusal, use: AssumedDisplay.Use = .init(),
                             reads: BatchReads? = nil) throws -> Data {
        try AssumedDisplay.read(plan, details: details(type), reads: reads, use: use) { throw failure }
    }

    @Test func theRefusalIsToldByItsCapabilityNotItsSentence() {
        #expect(AssumedDisplay.isCapabilityRefusal(Self.refusal))
        #expect(AssumedDisplay.isCapabilityRefusal(CommandFailure(.toolFailed,
            "ERROR: Something else. (com.apple.dt.CoreDeviceError error 1001 (0x3E9)) CapabilityFeatureIdentifier = com.apple.coredevice.feature.getdisplayinfo",
            inputSent: .unknown)))
        // Another capability, or another error naming none, is not it.
        #expect(!AssumedDisplay.isCapabilityRefusal(CommandFailure(.toolFailed,
            "ERROR: This device does not support “Capture Screenshot”. (com.apple.dt.CoreDeviceError error 1001 (0x3E9))", inputSent: .unknown)))
        #expect(!AssumedDisplay.isCapabilityRefusal(CommandFailure(.toolFailed,
            "ERROR: A connection to this device could not be established. (com.apple.dt.CoreDeviceError error 4000 (0xFA0))", inputSent: .unknown)))
    }

    /// The tree's display: external, focus-driven, 1920 x 1080 points.
    @Test func anAppleTVThatRefusesTheReadGetsTheAssumedDisplay() throws {
        let use = AssumedDisplay.Use()
        let data = try Self.read("appleTV", use: use)
        #expect(AssumedDisplay.isAssumed(data) && use.assumed)
        let display = try AccessibilityDisplay(data)
        #expect(display.external && display.focusDriven)
        #expect(display.bounds == .init(x: 0, y: 0, width: 1920, height: 1080) && display.pointScale == 1 && display.orientation == "rot0")
        // Touch on it is refused as on any Apple TV's television.
        let touch = #expect(throws: CommandFailure.self) { try DirectTouchDisplay(data) }
        #expect(touch?.code == .unsupportedOperation && touch?.description == AppleTVRemote.touchRefusal)
    }

    @Test func aPIDTreeOnTheAssumedDisplayReportsItAndItsReceiptSaysSo() throws {
        let use = AssumedDisplay.Use()
        let data = try Self.read("appleTV", use: use)
        let bytes = try DirectPhysicalAccessibility.capture(device: "fixture", resolved: Self.uuid, pid: 42,
            session: AccessibilitySession(transport: DirectPhysicalAccessibilityTests().wire()),
            display: { try AccessibilityDisplay(data) })
        let output = use.annotate(CommandOutput(data: bytes))
        let tree = try #require(JSONSerialization.jsonObject(with: output.data) as? [String: Any])
        #expect((tree["display"] as? [String: Any]).flatMap { $0["bounds"] as? [String: Any] }?["width"] as? Int == 1920)
        #expect(tree["displayUnavailable"] == nil && tree["nodeCount"] as? Int == 1)
        #expect(tree[AssumedDisplay.field] as? String == "assumed")
        #expect(tree[AssumedDisplay.noteField] as? String == AssumedDisplay.note)
    }

    /// Selector actions see the display the Apple TV action tests drive
    /// (TapIfHidden, ElementGesture, HitTest): the same bounds, ID, scale and
    /// turn, focus-driven, and in addition external, as a reported
    /// television is, which has no backlight state to check.
    @Test func selectorActionsSeeTheAppleTVDisplayOfTheActionTests() throws {
        let assumed = try AccessibilityDisplay(Self.read("appleTV"))
        let tv = AccessibilityDisplay(bounds: .init(x: 0, y: 0, width: 1920, height: 1080), displayId: 1, pointScale: 1,
                                      orientation: "rot0", focusDriven: true)
        #expect(assumed.bounds == tv.bounds && assumed.displayId == tv.displayId && assumed.pointScale == tv.pointScale)
        #expect(assumed.orientation == tv.orientation && assumed.focusDriven && assumed.external && assumed.hitDisplayId == 0)
        // A reported 4K television has the same interface, at its own scale.
        #expect(try AccessibilityDisplay(DirectPhysicalAccessibilityTests.externalDisplay()).bounds == assumed.bounds)
    }

    @Test func anIPhoneWithTheSameRefusalStillFails() throws {
        for type in ["iPhone", "iPad", "appleWatch"] {
            let use = AssumedDisplay.Use()
            let failure = #expect(throws: CommandFailure.self) { try Self.read(type, use: use) }
            #expect(failure?.description == Self.refusal.description && !use.assumed)
        }
        // Without details nothing says it is an Apple TV.
        #expect(throws: CommandFailure.self) {
            try AssumedDisplay.read(Self.plan, details: nil, reads: nil, use: .init()) { throw Self.refusal }
        }
    }

    @Test func anAppleTVWithAnotherFailureStillFails() throws {
        let other = CommandFailure(.toolFailed,
            "xcrun failed (1): ERROR: The operation couldn’t be completed. (com.apple.dt.CoreDeviceError error 4 (0x04))", inputSent: .unknown)
        let use = AssumedDisplay.Use()
        let failure = #expect(throws: CommandFailure.self) { try Self.read("appleTV", failure: other, use: use) }
        #expect(failure?.description == other.description && !use.assumed)
    }

    /// The device's own reply is passed on unchanged and marks nothing.
    @Test func aReportedDisplayIsNotAssumed() throws {
        let own = try DirectPhysicalAccessibilityTests.externalDisplay()
        let use = AssumedDisplay.Use()
        let data = try AssumedDisplay.read(Self.plan, details: Self.details("appleTV"), reads: nil, use: use) { own }
        #expect(data == own && !use.assumed && !AssumedDisplay.isAssumed(data))
        let receipt = Data(#"{"status":"dispatched"}"#.utf8)
        #expect(use.annotate(CommandOutput(data: receipt)).data == receipt)
    }

    /// In a batch the assumed display is kept like a read one, a later step
    /// is told it was assumed, and the closing read, refused again, counts
    /// as unchanged.
    @Test func aBatchKeepsTheAssumedDisplay() throws {
        let reads = BatchReads()
        _ = try Self.read("appleTV", reads: reads)
        let later = AssumedDisplay.Use()
        let kept = try AssumedDisplay.read(Self.plan, details: Self.details("appleTV"), reads: reads, use: later) {
            Issue.record("A batch read the displays twice"); throw Self.refusal
        }
        #expect(AssumedDisplay.isAssumed(kept) && later.assumed)
        let closing = reads.closing { _ in throw Self.refusal }
        #expect(closing["displayChanged"] as? Bool == false)
    }

    @Test func theNoteIsOneSentenceAboutBehaviour() {
        #expect(AssumedDisplay.note == "The device does not report display information; an Apple TV's display is taken as 1920 x 1080 points.")
    }
}
