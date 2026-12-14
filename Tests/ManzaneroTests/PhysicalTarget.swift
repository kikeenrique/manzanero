import Foundation
import Testing
@testable import Manzanero

/// A device named by its name is resolved to the CoreDevice identifier of
/// the one paired device with that exact name, in the parser, and never
/// guessed: CoreDevice can list a second, unpaired entry with the same name.
struct PhysicalTargetTests {
    private static let paired = "6F1D2C3B-4A59-4E87-9C10-0A1B2C3D4E5F"
    private static let unpaired = "0A1B2C3D-4E5F-4A59-9C10-6F1D2C3B4E87"

    private static func listing(_ entries: [(id: String, name: String, pairing: String)]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["info": ["outcome": "success"], "result": ["devices": entries.map {
            ["identifier": $0.id, "deviceProperties": ["name": $0.name], "connectionProperties": ["pairingState": $0.pairing]]
        }]])
    }

    /// Parses `arguments` with `listing` as the device list; counts the lookups.
    private final class Lookups: @unchecked Sendable { var count = 0 }
    private static func parse(_ arguments: [String], listing: Data, lookups: Lookups = .init(), dryRun: Bool = false) throws -> CLIInvocation {
        try PhysicalTarget.$listing.withValue({ lookups.count += 1; return listing }) {
            try CLI.invocation(arguments, dryRun: dryRun)
        }
    }

    @Test func aNameListedTwiceResolvesToThePairedEntry() throws {
        let listing = try Self.listing([(Self.unpaired, "Living Room", "unpaired"), (Self.paired, "Living Room", "paired")])
        #expect(try PhysicalTarget.resolve("Living Room", in: listing) == Self.paired)
        let lookups = Lookups()
        let invocation = try Self.parse(["tree", "--device", "Living Room"], listing: listing, lookups: lookups)
        #expect(invocation.request.addressed?.device == Self.paired && lookups.count == 1)
    }

    @Test func twoPairedOrNoneAreRefused() throws {
        let two = try Self.listing([(Self.unpaired, "Living Room", "paired"), (Self.paired, "Living Room", "paired")])
        let both = #expect(throws: CommandFailure.self) { try PhysicalTarget.resolve("Living Room", in: two) }
        #expect(both?.code == .targetUnresolved && both?.inputSent == CommandFailure.InputSent.none)
        #expect(both?.description.contains("2 devices are named \"Living Room\" and 2 of them paired") == true)
        let none = try Self.listing([(Self.unpaired, "Living Room", "unpaired")])
        let unpaired = #expect(throws: CommandFailure.self) { try PhysicalTarget.resolve("Living Room", in: none) }
        #expect(unpaired?.description.contains("1 device is named \"Living Room\" and 0 of them paired") == true)
        // Exact names only: no case-insensitive or partial match.
        let missing = #expect(throws: CommandFailure.self) { try PhysicalTarget.resolve("living room", in: two) }
        #expect(missing?.description.contains("No device is named") == true)
        #expect(throws: CommandFailure.self) { try Self.parse(["tree", "--device", "Living Room"], listing: two) }
    }

    @Test func identifiersAreNotLookedUp() throws {
        let lookups = Lookups()
        for value in [Self.paired, "00008110-000A11112222801E", String(repeating: "a1", count: 20)] {
            let invocation = try Self.parse(["tree", "--device", value], listing: Data(), lookups: lookups)
            #expect(invocation.request.addressed?.device == value)
        }
        #expect(lookups.count == 0)
    }

    /// Without the production entry points' listing a name is passed on.
    @Test func withoutAListingANameIsPassedOn() throws {
        #expect(try CLI.invocation(["tree", "--device", "Living Room"]).request.addressed?.device == "Living Room")
    }

    @Test func aDryRunListsNothing() throws {
        let lookups = Lookups()
        _ = try Self.parse(["tree", "--device", "Living Room"], listing: Data(), lookups: lookups, dryRun: true)
        #expect(lookups.count == 0)
    }

    /// A batch resolves its target once and gives its steps the identifier.
    @Test func aBatchResolvesOnce() throws {
        let listing = try Self.listing([(Self.paired, "Living Room", "paired")])
        let lookups = Lookups()
        let invocation = try Self.parse(["batch", "--device", "Living Room", #"[["tree"],["tree"],["tree"]]"#], listing: listing, lookups: lookups)
        #expect(invocation.request.addressed?.device == Self.paired && lookups.count == 1)
    }
}
