import Foundation
import MCP
import Testing
@testable import Manzanero

/// `battery` and `storage`: one lockdown domain each, over the same route.
struct BatteryCommandTests {
    static let udid = "00008110-000A11112222801E"
    static let remote = "11111111-2222-3333-4444-555555555555"
    static let target = Target(platform: .physical, identifier: udid)

    /// The two domains as the iPhone 13 mini returned them on 2026-11-28.
    static var battery: [String: Any] { [
        "BatteryCurrentCapacity": 100, "BatteryIsCharging": false, "ExternalChargeCapable": true,
        "ExternalConnected": true, "FullyCharged": true, "GasGaugeCapability": true, "HasBattery": true] }
    static var disk: [String: Any] { [
        "AmountDataAvailable": 91537281024 as Int64, "AmountDataReserved": 209715200, "AmountRestoreAvailable": 100136108032 as Int64,
        "CalculateDiskUsage": "OkilyDokily", "NANDInfo": Data([1, 0, 0, 0]), "TotalDataAvailable": 102118559744 as Int64,
        "TotalDataCapacity": 111398379520 as Int64, "TotalDiskCapacity": 128000000000 as Int64, "TotalSystemAvailable": 0,
        "TotalSystemCapacity": 8389111808 as Int64] }

    private func object(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// An environment that answers from dictionaries and records what it was asked.
    final class Device: @unchecked Sendable {
        var answers: [String: Result<Any, any Error>]
        var asked: [String] = []
        var detailsAsked: [String] = []
        init(battery: Result<Any, any Error> = .success(BatteryCommandTests.battery),
             disk: Result<Any, any Error> = .success(BatteryCommandTests.disk)) {
            answers = [LockdownValues.batteryDomain: battery, LockdownValues.diskUsageDomain: disk]
        }
        var environment: LockdownValues.Environment {
            LockdownValues.Environment(details: { device in
                self.detailsAsked.append(device)
                return try JSONSerialization.data(withJSONObject: ["result": ["properties": ["hardware": ["udid": BatteryCommandTests.udid]]]])
            }, remoteIdentifier: { udid in
                #expect(udid == BatteryCommandTests.udid)
                return BatteryCommandTests.remote
            }, read: { identifier, domain in
                #expect(identifier == BatteryCommandTests.remote)
                self.asked.append(domain)
                return try self.answers[domain]!.get()
            })
        }
    }

    static let refused = LockdownValues.DomainRefused(domain: LockdownValues.batteryDomain,
        message: "The device returned no value for com.apple.mobile.battery (0xe8000007).")

    // MARK: The battery decoder

    @Test func aBatteryIsDecodedWithItsSources() throws {
        guard case .read(let battery) = try BatteryReport.outcome(Self.battery) else { Issue.record("not read"); return }
        #expect(battery["present"] as? Bool == true && battery["level"] as? Int64 == 100)
        #expect(battery["charging"] as? Bool == false && battery["fullyCharged"] as? Bool == true && battery["externalPower"] as? Bool == true)
        #expect(battery["notReturned"] as? [String] == [])
        #expect((battery["sourceKeys"] as? [String: String])?["level"] == "BatteryCurrentCapacity")
    }

    @Test func missingKeysAreListedAndNotGuessed() throws {
        guard case .read(let battery) = try BatteryReport.outcome(["BatteryCurrentCapacity": 42]) else { Issue.record("not read"); return }
        #expect(battery["level"] as? Int64 == 42 && battery["present"] == nil && battery["charging"] == nil)
        #expect(battery["notReturned"] as? [String] == ["present", "charging", "fullyCharged", "externalPower", "externalChargeCapable", "gasGauge"])
    }

    @Test func aDeviceThatSaysItHasNoBatteryIsNoBattery() throws {
        guard case .noBattery = try BatteryReport.outcome(["HasBattery": false]) else { Issue.record("not no-battery"); return }
        // The device's own word wins over any other key it returns.
        guard case .noBattery = try BatteryReport.outcome(["HasBattery": false, "BatteryCurrentCapacity": 0]) else { Issue.record("not no-battery"); return }
    }

    @Test func anAnswerThatCannotTellIsNotAvailable() throws {
        for answer in [[String: Any](), ["ExternalConnected": true]] {
            guard case .notAvailable(let reason) = try BatteryReport.outcome(answer) else { Issue.record("read as \(answer)"); return }
            #expect(reason.contains("neither HasBattery nor BatteryCurrentCapacity"))
        }
    }

    /// The wrong values, by name: a parameter of type Any cannot cross
    /// Swift Testing's argument boundary.
    static func wrongValue(_ name: String) -> Any {
        switch name {
        case "one": 1
        case "text": "yes"
        case "true": true
        case "real": 55.5
        default: 140
        }
    }

    @Test(arguments: [
        ("BatteryIsCharging", "one", "is not a boolean"),
        ("HasBattery", "text", "is not a boolean"),
        ("BatteryCurrentCapacity", "true", "is not an integer"),
        ("BatteryCurrentCapacity", "real", "is not an integer"),
        ("BatteryCurrentCapacity", "too-large", "not a percentage"),
    ])
    func aBatteryKeyOfTheWrongTypeRefusesTheAnswer(_ key: String, _ value: String, _ words: String) throws {
        var dictionary = Self.battery
        dictionary[key] = Self.wrongValue(value)
        let failure = try #require(throws: CommandFailure.self) { try BatteryReport.outcome(dictionary) }
        #expect(failure.description.contains(key) && failure.description.contains(words))
        #expect(failure.code == .transportFailed && failure.inputSent == .none)
    }

    // MARK: The storage decoder

    @Test func storageIsDecodedWithItsSources() throws {
        let storage = try StorageReport.storage(Self.disk)
        // availableBytes is the larger TotalDataAvailable, the figure Settings shows.
        #expect(storage["totalBytes"] as? Int64 == 128000000000 && storage["availableBytes"] as? Int64 == 102118559744)
        #expect(storage["amountDataAvailableBytes"] as? Int64 == 91537281024 && storage["systemAvailableBytes"] as? Int64 == 0)
        #expect(storage["totalDataAvailableBytes"] == nil)
        let sources = try #require(storage["sourceKeys"] as? [String: String])
        #expect(sources["availableBytes"] == "TotalDataAvailable" && sources["amountDataAvailableBytes"] == "AmountDataAvailable")
        #expect(storage["notReturned"] as? [String] == [])
        // The opaque values are not passed on.
        #expect(!storage.keys.contains { $0.contains("NAND") || $0.contains("Calculate") })
        let empty = try StorageReport.storage([String: Any]())
        #expect(empty["notReturned"] as? [String] == StorageReport.fields.map(\.field) && empty["totalBytes"] == nil)
    }

    @Test func aStorageValueOfTheWrongTypeRefusesTheAnswer() throws {
        for value in ["128 GB" as Any, false, -1, 1.5] {
            var dictionary = Self.disk
            dictionary["TotalDiskCapacity"] = value
            #expect(throws: CommandFailure.self) { try StorageReport.storage(dictionary) }
        }
        #expect(throws: CommandFailure.self) { try StorageReport.storage([1, 2]) }
        #expect(throws: CommandFailure.self) { try BatteryReport.outcome([1, 2]) }
    }

    @Test func batteryHelpPointsAtDiagnosticsBattery() {
        let help = ManzaneroCLI.Battery.helpMessage(columns: 400)
        #expect(help.contains("diagnostics battery"))
    }

    // MARK: The receipts

    @Test func batteryAsksForTheBatteryDomainOnly() throws {
        let device = Device()
        let output = try BatteryCommand(Self.target).execute(device.environment)
        let receipt = try object(output.data)
        #expect(output.exitCode == 0 && receipt["status"] as? String == "read" && receipt["route"] as? String == "mobiledevice-lockdown")
        #expect(receipt["readOnly"] as? Bool == true && receipt["device"] as? String == Self.udid)
        #expect((receipt["battery"] as? [String: Any])?["level"] as? Int == 100)
        #expect(receipt["storage"] == nil && receipt["note"] == nil)
        // The pointer to diagnostics battery, present whenever a battery was read.
        #expect(receipt["more"] as? String == "The battery's cycle count, capacities, voltage and current are read with diagnostics battery.")
        #expect(device.asked == [LockdownValues.batteryDomain])
        // A hardware UDID needs no details.
        #expect(device.detailsAsked.isEmpty)
    }

    @Test func storageAsksForTheDiskUsageDomainOnly() throws {
        let device = Device()
        let output = try StorageCommand(Self.target).execute(device.environment)
        let receipt = try object(output.data)
        #expect(output.exitCode == 0 && receipt["status"] as? String == "read" && receipt["route"] as? String == "mobiledevice-lockdown")
        #expect(receipt["operation"] as? String == "storage" && receipt["readOnly"] as? Bool == true)
        #expect((receipt["storage"] as? [String: Any])?["availableBytes"] as? Int64 == 102118559744)
        #expect(receipt["battery"] == nil)
        #expect(device.asked == [LockdownValues.diskUsageDomain])
    }

    @Test func aDeviceWithNoBatterySaysSoPlainly() throws {
        let output = try BatteryCommand(Self.target).execute(Device(battery: .success(["HasBattery": false])).environment)
        let receipt = try object(output.data)
        #expect(output.exitCode == 0 && receipt["status"] as? String == "no-battery")
        #expect(receipt["note"] as? String == "This device has no battery.")
        #expect(receipt["battery"] == nil && receipt["level"] == nil && receipt["charging"] == nil && receipt["present"] == nil)
        #expect((receipt["sourceKeys"] as? [String: String])?["status"] == "HasBattery")
        #expect(receipt["more"] == nil)
    }

    @Test func aRefusedOrSilentBatteryDomainIsNotAvailableNotNoBattery() throws {
        let refusedOutput = try BatteryCommand(Self.target).execute(Device(battery: .failure(Self.refused)).environment)
        let refused = try object(refusedOutput.data)
        #expect(refusedOutput.exitCode == 0 && refused["status"] as? String == "not-available")
        #expect(refused["note"] as? String == "The battery state is not available from this device.")
        #expect(refused["reason"] as? String == Self.refused.message && refused["battery"] == nil)
        let silent = try object(BatteryCommand(Self.target).execute(Device(battery: .success([String: Any]())).environment).data)
        #expect(silent["status"] as? String == "not-available" && silent["battery"] == nil)
    }

    @Test func aFailedConnectionIsAFailureForBoth() throws {
        let lost = CommandFailure(.deviceNotReady, "The device refused the connection (0xe800002d); nothing was read.", inputSent: .none)
        let battery = try #require(throws: CommandFailure.self) {
            try BatteryCommand(Self.target).execute(Device(battery: .failure(lost)).environment)
        }
        #expect(battery.code == .deviceNotReady && battery.inputSent == .none)
        let storage = try #require(throws: CommandFailure.self) {
            try StorageCommand(Self.target).execute(Device(disk: .failure(lost)).environment)
        }
        #expect(storage.code == .deviceNotReady && storage.inputSent == .none)
    }

    @Test func aRefusedDiskUsageDomainFailsStorage() throws {
        let refused = LockdownValues.DomainRefused(domain: LockdownValues.diskUsageDomain, message: "The device returned no value for com.apple.disk_usage (0xe8000007).")
        let failure = try #require(throws: CommandFailure.self) {
            try StorageCommand(Self.target).execute(Device(disk: .failure(refused)).environment)
        }
        #expect(failure.code == .unsupportedOperation && failure.inputSent == .none)
        #expect(failure.description.contains(refused.message))
    }

    @Test func aNameIsResolvedToTheHardwareUDIDFirst() throws {
        let device = Device()
        let receipt = try object(BatteryCommand(Target(platform: .physical, identifier: "phone")).execute(device.environment).data)
        #expect(device.detailsAsked == ["phone"] && receipt["device"] as? String == "phone")
        let storage = Device()
        _ = try StorageCommand(Target(platform: .physical, identifier: "phone")).execute(storage.environment)
        #expect(storage.detailsAsked == ["phone"])
    }

    // MARK: Front ends

    @Test(arguments: [("battery", "read_battery", "com.apple.mobile.battery"), ("storage", "read_storage", "com.apple.disk_usage")])
    func parserPlanAndMCPMapping(_ operation: String, _ toolName: String, _ domain: String) async throws {
        let expected: CommandRequest = operation == "battery" ? .battery(try BatteryCommand(Self.target)) : .storage(try StorageCommand(Self.target))
        #expect(try request([operation, "--device", Self.udid]) == expected)
        let service = CommandService()
        let plan = try object(await service.run([operation, "--device", Self.udid], dryRun: true).data)
        #expect(plan["operation"] as? String == operation && plan["backend"] as? String == "mobiledevice-lockdown" && plan["readOnly"] as? Bool == true)
        #expect(plan["domain"] as? String == domain && plan["domains"] == nil)
        let tool = try #require(MCPTools.definitions.first { $0.name == toolName })
        #expect(tool.readOnly)
        let arguments = try tool.command(["device": .string(Self.udid)])
        #expect(arguments == [operation, "--device=\(Self.udid)"])
        #expect(try request(arguments) == expected)
    }

    @Test(arguments: ["battery", "storage"])
    func aSimulatorIsRefusedAsAUsageError(_ operation: String) throws {
        let failure = try #require(throws: CommandFailure.self) { try request([operation, "--simulator", Self.remote]) }
        #expect(failure.code == .usage && CommandFailure.exitCode(for: failure) == 64 && failure.inputSent == .none)
        #expect(failure.description.contains("Nothing was contacted") && failure.description.hasPrefix(operation))
    }

    /// A device `remoted` holds no connection to is refused with nothing
    /// read, and the refusal says what brings the connection up.
    @Test func aDeviceWithoutAConnectionIsRefusedWithTheWayToBringItUp() {
        let failure = #expect(throws: CommandFailure.self) {
            try LockdownValues.remoteIdentifier(device: Self.udid, dump: { Data("Found localdevice (bridge)\n".utf8) })
        }
        #expect(failure?.code == .deviceNotReady && failure?.inputSent == CommandFailure.InputSent.none)
        #expect(failure?.description.contains("nothing was read") == true && failure?.description.contains("such as readiness") == true)
    }

    @Test func bothAreObservationsAndBatchSteps() throws {
        let battery = try request(["battery", "--device", Self.udid])
        let storage = try request(["storage", "--device", Self.udid])
        for (request, operation) in [(battery, "battery"), (storage, "storage")] {
            #expect(request.isReadOnly && request.signalContext == nil)
            #expect(request.addressed?.operation == operation && request.addressed?.platform == "physical")
        }
        let batch = try BatchCommand(target: Self.target, steps: [["battery"], ["storage"], ["details"]])
        #expect(Array(batch.requests.prefix(2)) == [battery, storage])
        #expect(CommandRequest.batch(batch).isReadOnly)
    }

    @Test func doctorListsTheInterfaceForBothCommands() throws {
        let capability = try #require(PrivateInterfaces.check().first { $0.identifier == "lockdown-values" })
        #expect(capability.usedByCommands && capability.summary.hasPrefix("battery and storage"))
        #expect(capability.requirements.contains { $0.name == "AMDeviceCopyValueWithError" && $0.required })
        #expect(capability.requirements.contains { $0.name == "remote_device_copy_device_with_uuid" })
    }
}
