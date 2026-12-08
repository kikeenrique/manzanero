import Foundation
import Testing
@testable import Manzanero

/// What a physical batch reads once (`BatchReads`): the device's details,
/// its displays, and its lock state after the last step.
struct BatchReadsTests {
    static let uuid = "11111111-2222-3333-4444-555555555555"
    static let displaysPlan = DeviceCommand(arguments: ["devicectl", "device", "info", "displays", "--device", uuid,
                                                         "--timeout", "10", "--quiet", "--json-output", "-"], jsonOutput: true)

    static func displays(orientation: String) -> Data {
        Data(#"{"info":{"outcome":"success"},"result":{"displays":[{"id":1,"currentOrientation":"\#(orientation)"}]}}"#.utf8)
    }

    static func lockState(_ required: Bool) -> Data {
        Data(#"{"info":{"outcome":"success"},"result":{"deviceIdentifier":"\#(uuid)","passcodeRequired":\#(required)}}"#.utf8)
    }

    @Test func detailsAndDisplaysAreKeptForTheBatchAndOnlyDisplaysPlansAreKept() {
        let reads = BatchReads()
        #expect(reads.details(for: "phone") == nil)
        reads.keep(details: Data("details".utf8), for: "phone")
        #expect(reads.details(for: "phone") == Data("details".utf8) && reads.details(for: "other") == nil)
        #expect(BatchReads.isDisplays(Self.displaysPlan))
        #expect(!BatchReads.isDisplays(DeviceCommand(arguments: ["devicectl", "device", "info", "lockState"], jsonOutput: true)))
        #expect(reads.displays(Self.displaysPlan) == nil)
        reads.keep(displays: Self.displays(orientation: "rot0"), for: Self.displaysPlan)
        #expect(reads.displays(Self.displaysPlan) == Self.displays(orientation: "rot0"))
    }

    /// The tunnel's address is in the details: a step served kept details
    /// that the assertion refuses is run once more with fresh ones, and a
    /// step that read its own is not.
    @Test func keptDetailsAreDroppedOnlyForAStepThatWasServedThem() {
        let reads = BatchReads()
        reads.beginStep()
        reads.keep(details: Data("details".utf8), for: "phone")
        #expect(!reads.dropDetailsIfServed())
        reads.beginStep()
        #expect(reads.details(for: "phone") != nil)
        #expect(reads.dropDetailsIfServed())
        #expect(reads.details(for: "phone") == nil)
        #expect(!reads.dropDetailsIfServed())
    }

    @Test func aFrontmostApplicationOffTheDisplayIsForgottenByAStepOfAnotherKind() {
        let reads = BatchReads()
        #expect(!reads.frontmostOffDisplay(37))
        reads.noteFrontmostOffDisplay(37)
        #expect(reads.frontmostOffDisplay(37) && !reads.frontmostOffDisplay(38))
        reads.forgetFrontmost()
        #expect(!reads.frontmostOffDisplay(37))
    }

    @Test func theBatchEndsWithOneDisplaysReadComparedAndOneLockRead() throws {
        // Nothing read, no input: nothing added, nothing asked.
        #expect(BatchReads().closing(query: { _ in Issue.record("asked"); return Data() }).isEmpty)
        for (after, changed) in [("rot0", false), ("rot90", true)] {
            let reads = BatchReads()
            reads.keep(displays: Self.displays(orientation: "rot0"), for: Self.displaysPlan)
            reads.noteInput(uuid: Self.uuid)
            var asked: [String] = []
            let fields = reads.closing { plan in
                asked.append(plan.arguments[3])
                return plan.arguments[3] == "displays" ? Self.displays(orientation: after) : Self.lockState(true)
            }
            #expect(asked == ["displays", "lockState"])
            #expect(fields["displayChanged"] as? Bool == changed)
            #expect(fields["passcodeRequired"] as? Bool == true && fields["lockNote"] as? String == DeviceUIReadiness.lockNote)
            #expect((fields["displayNote"] as? String)?.contains("read once") == true)
        }
        // A second read that fails says so, and fails nothing.
        let reads = BatchReads()
        reads.keep(displays: Self.displays(orientation: "rot0"), for: Self.displaysPlan)
        struct Refused: Error {}
        let fields = reads.closing { _ in throw Refused() }
        #expect(fields["displayChanged"] is NSNull && fields["passcodeRequired"] == nil)
    }
}
