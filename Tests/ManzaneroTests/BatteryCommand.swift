import Foundation
import MCP
import Testing
@testable import Manzanero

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
        var answers: [String: Result<Any, CommandFailure>]
        var asked: [String] = []
        var detailsAsked: [String] = []
        init(battery: Result<Any, CommandFailure> = .success(BatteryCommandTests.battery),
             disk: Result<Any, CommandFailure> = .success(BatteryCommandTests.disk)) {
            answers = [LockdownValues.batteryDomain: battery, LockdownValues.diskUsageDomain: disk]
        }
        var environment: BatteryCommand.Environment {
            BatteryCommand.Environment(details: { device in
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

    @Test func everyKeyIsDecodedWithItsSource() throws {
        let battery = try BatteryReport.battery(Self.battery)
        #expect(battery["present"] as? Bool == true && battery["level"] as? Int64 == 100)
        #expect(battery["charging"] as? Bool == false && battery["fullyCharged"] as? Bool == true && battery["externalPower"] as? Bool == true)
        #expect(battery["notReturned"] as? [String] == [])
        #expect((battery["sourceKeys"] as? [String: String])?["level"] == "BatteryCurrentCapacity")
        let storage = try BatteryReport.storage(Self.disk)
        #expect(storage["totalBytes"] as? Int64 == 128000000000 && storage["availableBytes"] as? Int64 == 91537281024)
        #expect(storage["totalDataAvailableBytes"] as? Int64 == 102118559744 && storage["systemAvailableBytes"] as? Int64 == 0)
        #expect((storage["sourceKeys"] as? [String: String])?["availableBytes"] == "AmountDataAvailable")
        #expect(storage["notReturned"] as? [String] == [])
        // The opaque values are not passed on.
        #expect(!storage.keys.contains { $0.contains("NAND") || $0.contains("Calculate") })
    }

    @Test func missingKeysAreListedAndNotGuessed() throws {
        let battery = try BatteryReport.battery(["BatteryCurrentCapacity": 42])
        #expect(battery["level"] as? Int64 == 42 && battery["present"] == nil && battery["charging"] == nil)
        #expect(battery["notReturned"] as? [String] == ["present", "charging", "fullyCharged", "externalPower", "externalChargeCapable", "gasGauge"])
        let storage = try BatteryReport.storage([String: Any]())
        #expect(storage["notReturned"] as? [String] == BatteryReport.storageFields.map(\.field) && storage["totalBytes"] == nil)
    }

    @Test func aDeviceWithNoBatterySaysSo() throws {
        let battery = try BatteryReport.battery(["HasBattery": false])
        #expect(battery["present"] as? Bool == false && battery["level"] == nil)
        #expect((battery["notReturned"] as? [String])?.contains("level") == true)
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
        let failure = try #require(throws: CommandFailure.self) { try BatteryReport.battery(dictionary) }
        #expect(failure.description.contains(key) && failure.description.contains(words))
        #expect(failure.code == .transportFailed && failure.inputSent == .none)
    }

    @Test func aStorageValueOfTheWrongTypeRefusesTheAnswer() throws {
        for value in ["128 GB" as Any, false, -1, 1.5] {
            var dictionary = Self.disk
            dictionary["TotalDiskCapacity"] = value
            #expect(throws: CommandFailure.self) { try BatteryReport.storage(dictionary) }
        }
        #expect(throws: CommandFailure.self) { try BatteryReport.battery([1, 2]) }
    }

    @Test func theReceiptCarriesBothDomainsAndTheRoute() throws {
        let device = Device()
        let output = try BatteryCommand(Self.target).execute(device.environment)
        let receipt = try object(output.data)
        #expect(output.exitCode == 0 && receipt["status"] as? String == "read" && receipt["route"] as? String == "mobiledevice-lockdown")
        #expect(receipt["readOnly"] as? Bool == true && receipt["device"] as? String == Self.udid)
        #expect((receipt["battery"] as? [String: Any])?["level"] as? Int == 100)
        #expect((receipt["storage"] as? [String: Any])?["availableBytes"] as? Int64 == 91537281024)
        #expect(device.asked == [LockdownValues.batteryDomain, LockdownValues.diskUsageDomain])
        // A hardware UDID needs no details.
        #expect(device.detailsAsked.isEmpty)
    }

    @Test func aNameIsResolvedToTheHardwareUDIDFirst() throws {
        let device = Device()
        let receipt = try object(BatteryCommand(Target(platform: .physical, identifier: "phone")).execute(device.environment).data)
        #expect(device.detailsAsked == ["phone"] && receipt["device"] as? String == "phone")
    }

    @Test func aRefusedDomainIsMarkedAndBothRefusedFail() throws {
        let refusal = CommandFailure(.deviceNotReady, "The device returned no value for com.apple.mobile.battery (0xe8000007).", inputSent: .none)
        let partial = try object(BatteryCommand(Self.target).execute(Device(battery: .failure(refusal)).environment).data)
        #expect(partial["status"] as? String == "partial")
        let battery = try #require(partial["battery"] as? [String: Any])
        #expect(battery["unavailable"] as? String == refusal.description && battery["level"] == nil)
        #expect(battery["notReturned"] as? [String] == BatteryReport.batteryFields.map(\.field))
        #expect((partial["storage"] as? [String: Any])?["totalBytes"] as? Int64 == 128000000000)
        let both = try #require(throws: CommandFailure.self) {
            try BatteryCommand(Self.target).execute(Device(battery: .failure(refusal), disk: .failure(refusal)).environment)
        }
        #expect(both.description == refusal.description && both.inputSent == .none)
    }

    @Test func parserPlanAndMCPMapping() async throws {
        #expect(try request(["battery", "--device", Self.udid]) == .battery(try BatteryCommand(Self.target)))
        let service = CommandService()
        let plan = try object(await service.run(["battery", "--device", Self.udid], dryRun: true).data)
        #expect(plan["operation"] as? String == "battery" && plan["backend"] as? String == "mobiledevice-lockdown" && plan["readOnly"] as? Bool == true)
        #expect(plan["domains"] as? [String] == ["com.apple.mobile.battery", "com.apple.disk_usage"])
        let tool = try #require(MCPTools.definitions.first { $0.name == "read_battery" })
        #expect(tool.readOnly)
        let arguments = try tool.command(["device": .string(Self.udid)])
        #expect(arguments == ["battery", "--device=\(Self.udid)"])
        #expect(try request(arguments) == .battery(try BatteryCommand(Self.target)))
    }

    @Test func aSimulatorIsRefusedAsAUsageError() throws {
        let failure = try #require(throws: CommandFailure.self) { try request(["battery", "--simulator", Self.remote]) }
        #expect(failure.code == .usage && CommandFailure.exitCode(for: failure) == 64 && failure.inputSent == .none)
        #expect(failure.description.contains("Nothing was contacted"))
    }

    @Test func itIsAnObservationAndABatchStep() throws {
        let battery = try request(["battery", "--device", Self.udid])
        #expect(battery.isReadOnly && battery.signalContext == nil)
        #expect(battery.addressed?.operation == "battery" && battery.addressed?.platform == "physical")
        let batch = try BatchCommand(target: Self.target, steps: [["battery"], ["details"]])
        #expect(batch.requests.first == battery)
        #expect(CommandRequest.batch(batch).isReadOnly)
    }

    @Test func doctorListsTheInterfaceForTheCommand() throws {
        let capability = try #require(PrivateInterfaces.check().first { $0.identifier == "lockdown-values" })
        #expect(capability.usedByCommands && capability.summary.hasPrefix("battery"))
        #expect(capability.requirements.contains { $0.name == "AMDeviceCopyValueWithError" && $0.required })
        #expect(capability.requirements.contains { $0.name == "remote_device_copy_device_with_uuid" })
    }
}
