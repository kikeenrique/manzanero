import Foundation
import MCP
import Testing
@testable import Manzanero

/// `diagnostics battery`: the decoder of the relay's power-source entry, the
/// receipt, and the front ends. The relay's own request and framing are
/// `DiagnosticsRelayTests`'.
struct BatteryDiagnosticsCommandTests {
    static let udid = "00008110-000A11112222801E"
    static let remote = "11111111-2222-3333-4444-555555555555"
    static let target = Target(platform: .physical, identifier: udid)

    /// The facts the iPhone 13 mini returned on 2026-11-28, with placeholder
    /// identifying keys that must never reach a receipt.
    static var entry: [String: Any] { [
        "BatteryInstalled": true, "CycleCount": 724, "CurrentCapacity": 100, "MaxCapacity": 100,
        "Voltage": 4379, "InstantAmperage": 4, "IsCharging": false, "FullyCharged": true, "ExternalConnected": true,
        "Serial": "FIXTURE-SERIAL", "ManufacturerData": Data([1, 2, 3]),
        "BatteryData": ["DesignCapacity": 2392, "FullChargeCapacity": 2112, "AppleRawCurrentCapacity": 2088,
                        "SerialString": "FIXTURE-SERIAL"] as [String: Any]] }
    static func reply(_ entry: [String: Any]?) -> [String: Any] {
        guard let entry else { return ["Status": "Success"] }
        return ["Status": "Success", "Diagnostics": ["IORegistry": entry]]
    }

    private func object(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    final class Device: @unchecked Sendable {
        let answer: Result<[String: Any], any Error>
        var asked: [String] = []
        var detailsAsked: [String] = []
        init(_ answer: Result<[String: Any], any Error> = .success(BatteryDiagnosticsCommandTests.reply(BatteryDiagnosticsCommandTests.entry))) {
            self.answer = answer
        }
        var environment: BatteryDiagnosticsCommand.Environment {
            BatteryDiagnosticsCommand.Environment(details: { device in
                self.detailsAsked.append(device)
                return try JSONSerialization.data(withJSONObject: ["result": ["properties": ["hardware": ["udid": BatteryDiagnosticsCommandTests.udid]]]])
            }, remoteIdentifier: { udid in
                #expect(udid == BatteryDiagnosticsCommandTests.udid)
                return BatteryDiagnosticsCommandTests.remote
            }, readPowerSource: { identifier in
                self.asked.append(identifier)
                return try self.answer.get()
            })
        }
    }

    // MARK: The decoder

    @Test func everyHealthFactIsDecodedWithItsKey() throws {
        guard case .read(let battery) = try BatteryDiagnosticsReport.outcome(Self.reply(Self.entry)) else { Issue.record("not read"); return }
        #expect(battery["cycleCount"] as? Int64 == 724)
        #expect(battery["designCapacityMAh"] as? Int64 == 2392 && battery["fullChargeCapacityMAh"] as? Int64 == 2112)
        #expect(battery["currentCapacityMAh"] as? Int64 == 2088)
        #expect(battery["fullChargeOfDesignPercent"] as? NSDecimalNumber == NSDecimalNumber(string: "88.3"))
        #expect((battery["fullChargeOfDesignBasis"] as? String)?.contains("FullChargeCapacity / DesignCapacity") == true)
        // No field is named for health: Settings' figure is not in the reply.
        #expect(!battery.keys.contains { $0.lowercased().contains("health") })
        #expect(battery["voltageMV"] as? Int64 == 4379 && battery["currentMA"] as? Int64 == 4)
        #expect(battery["charging"] as? Bool == false && battery["fullyCharged"] as? Bool == true)
        #expect(battery["externalPower"] as? Bool == true && battery["present"] as? Bool == true)
        let keys = try #require(battery["sourceKeys"] as? [String: String])
        #expect(keys["cycleCount"] == "CycleCount" && keys["designCapacityMAh"] == "BatteryData.DesignCapacity")
        #expect(keys["currentMA"] == "InstantAmperage" && keys["charging"] == "IsCharging")
        // The phone's entry had no temperature: listed, not guessed.
        #expect(battery["notReturned"] as? [String] == ["temperatureRaw", "temperatureCelsius"])
        #expect(battery["temperatureCelsius"] == nil && battery["temperatureConversion"] == nil)
    }

    @Test func aTemperatureIsConvertedFromHundredthsOfADegree() throws {
        var entry = Self.entry
        entry["Temperature"] = 2950
        guard case .read(let battery) = try BatteryDiagnosticsReport.outcome(Self.reply(entry)) else { Issue.record("not read"); return }
        #expect(battery["temperatureRaw"] as? Int64 == 2950 && battery["temperatureCelsius"] as? NSDecimalNumber == NSDecimalNumber(string: "29.5"))
        #expect((battery["temperatureConversion"] as? String)?.contains("/ 100") == true)
        #expect(battery["notReturned"] as? [String] == [])
        // A key on the entry wins over the same key in BatteryData.
        entry["DesignCapacity"] = 2400
        guard case .read(let top) = try BatteryDiagnosticsReport.outcome(Self.reply(entry)) else { Issue.record("not read"); return }
        #expect(top["designCapacityMAh"] as? Int64 == 2400 && (top["sourceKeys"] as? [String: String])?["designCapacityMAh"] == "DesignCapacity")
    }

    @Test func missingFactsAreListedAndNoHealthIsMadeUp() throws {
        guard case .read(let battery) = try BatteryDiagnosticsReport.outcome(Self.reply(["CycleCount": 10])) else { Issue.record("not read"); return }
        #expect(battery["cycleCount"] as? Int64 == 10 && battery["fullChargeOfDesignPercent"] == nil && battery["present"] == nil)
        #expect(battery["notReturned"] as? [String] == BatteryDiagnosticsReport.fields.map(\.field).filter { $0 != "cycleCount" }
                + ["temperatureCelsius", "fullChargeOfDesignPercent"])
        // Only the maximum: no ratio.
        guard case .read(let half) = try BatteryDiagnosticsReport.outcome(Self.reply(["FullChargeCapacity": 2000])) else { Issue.record("not read"); return }
        #expect(half["fullChargeOfDesignPercent"] == nil)
    }

    @Test func identifyingKeysNeverReachTheReceipt() throws {
        let text = String(decoding: try BatteryDiagnosticsCommand(Self.target).execute(Device().environment).data, as: UTF8.self)
        #expect(!text.contains("FIXTURE-SERIAL") && !text.contains("Serial") && !text.contains("ManufacturerData"))
        // Decimal values print as decimals.
        #expect(text.contains("\"fullChargeOfDesignPercent\" : 88.3,"))
        // A read receipt says that Settings' figure is not this ratio.
        let receipt = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        #expect(receipt["note"] as? String == BatteryDiagnosticsReport.settingsNote)
        #expect(BatteryDiagnosticsReport.settingsNote.contains("Apple's own figure") && BatteryDiagnosticsReport.settingsNote.contains("can differ"))
        var entry = Self.entry
        entry["Temperature"] = -150
        let cold = String(decoding: try BatteryDiagnosticsCommand(Self.target).execute(Device(.success(Self.reply(entry))).environment).data, as: UTF8.self)
        #expect(cold.contains("\"temperatureCelsius\" : -1.5,"))
    }

    @Test func noPowerSourceEntryOrAnotherStatusIsNotAvailable() throws {
        for (reply, words) in [(Self.reply(nil), "no IOPMPowerSource entry"), (Self.reply([:]), "no IOPMPowerSource entry"),
                               (["Status": "UnknownRequest"], "Status UnknownRequest"), ([:], "no Status")] as [([String: Any], String)] {
            guard case .notAvailable(let reason) = try BatteryDiagnosticsReport.outcome(reply) else { Issue.record("read \(reply)"); return }
            #expect(reason.contains(words))
        }
        let output = try BatteryDiagnosticsCommand(Self.target).execute(Device(.success(Self.reply(nil))).environment)
        let receipt = try object(output.data)
        #expect(output.exitCode == 0 && receipt["status"] as? String == "not-available" && receipt["battery"] == nil)
        #expect(receipt["note"] as? String == "The battery's diagnostics are not available from this device.")
    }

    @Test func onlyTheEntrysOwnWordIsNoBattery() throws {
        let output = try BatteryDiagnosticsCommand(Self.target).execute(Device(.success(Self.reply(["BatteryInstalled": false, "CycleCount": 3]))).environment)
        let receipt = try object(output.data)
        #expect(output.exitCode == 0 && receipt["status"] as? String == "no-battery")
        #expect(receipt["note"] as? String == "This device has no battery." && receipt["battery"] == nil)
        #expect((receipt["sourceKeys"] as? [String: String])?["status"] == "BatteryInstalled")
    }

    static func wrongValue(_ name: String) -> Any {
        switch name {
        case "one": 1
        case "text": "724"
        case "true": true
        case "real": 29.5
        default: -5
        }
    }

    @Test(arguments: [
        ("IsCharging", "one", "is not a boolean"),
        ("CycleCount", "text", "is not an integer"),
        ("CycleCount", "true", "is not an integer"),
        ("Temperature", "real", "is not an integer"),
        ("Voltage", "negative", "is negative"),
    ])
    func aFactOfTheWrongTypeRefusesTheAnswer(_ key: String, _ value: String, _ words: String) throws {
        var entry = Self.entry
        entry[key] = Self.wrongValue(value)
        let failure = try #require(throws: CommandFailure.self) { try BatteryDiagnosticsReport.outcome(Self.reply(entry)) }
        #expect(failure.description.contains(key) && failure.description.contains(words))
        #expect(failure.code == .transportFailed && failure.inputSent == .none)
    }

    @Test func aReplyOfTheWrongShapeIsRefused() throws {
        for reply in [["Status": 1], ["Status": "Success", "Diagnostics": [1]], ["Status": "Success", "Diagnostics": ["IORegistry": "x"]],
                      Self.reply(["BatteryData": [1]])] as [[String: Any]] {
            #expect(throws: CommandFailure.self) { try BatteryDiagnosticsReport.outcome(reply) }
        }
        // A negative current is a current, not a wrong type.
        var entry = Self.entry
        entry["InstantAmperage"] = -310
        guard case .read(let battery) = try BatteryDiagnosticsReport.outcome(Self.reply(entry)) else { Issue.record("not read"); return }
        #expect(battery["currentMA"] as? Int64 == -310)
    }

    // MARK: The receipt

    @Test func theReceiptNamesTheRouteAndTheOneRequest() throws {
        let device = Device()
        let output = try BatteryDiagnosticsCommand(Self.target).execute(device.environment)
        let receipt = try object(output.data)
        #expect(output.exitCode == 0 && receipt["status"] as? String == "read" && receipt["operation"] as? String == "diagnostics-battery")
        #expect(receipt["route"] as? String == "mobiledevice-diagnostics-relay" && receipt["readOnly"] as? Bool == true)
        #expect(receipt["request"] as? [String: String] == ["Request": "IORegistry", "EntryClass": "IOPMPowerSource"])
        #expect((receipt["battery"] as? [String: Any])?["cycleCount"] as? Int == 724)
        #expect(device.asked == [Self.remote] && device.detailsAsked.isEmpty)
        let named = Device()
        _ = try BatteryDiagnosticsCommand(Target(platform: .physical, identifier: "phone")).execute(named.environment)
        #expect(named.detailsAsked == ["phone"])
    }

    @Test func aFailedConnectionIsAFailureThatSentNoInput() throws {
        let lost = CommandFailure(.deviceNotReady, "The device did not start the diagnostics relay service (0xe8000022); no connection was opened.", inputSent: .none)
        let failure = try #require(throws: CommandFailure.self) {
            try BatteryDiagnosticsCommand(Self.target).execute(Device(.failure(lost)).environment)
        }
        #expect(failure.code == .deviceNotReady && failure.inputSent == .none)
    }

    // MARK: Front ends

    @Test func parserPlanAndMCPMapping() async throws {
        let expected = CommandRequest.batteryDiagnostics(try BatteryDiagnosticsCommand(Self.target))
        #expect(try request(["diagnostics", "battery", "--device", Self.udid]) == expected)
        let plan = try object(await CommandService().run(["diagnostics", "battery", "--device", Self.udid], dryRun: true).data)
        #expect(plan["operation"] as? String == "diagnostics-battery" && plan["backend"] as? String == "mobiledevice-diagnostics-relay")
        #expect(plan["readOnly"] as? Bool == true && plan["service"] as? String == "com.apple.mobile.diagnostics_relay")
        #expect(plan["request"] as? [String: String] == ["Request": "IORegistry", "EntryClass": "IOPMPowerSource"])
        let tool = try #require(MCPTools.definitions.first { $0.name == "read_battery_diagnostics" })
        #expect(tool.readOnly)
        let schema = try #require(tool.tool.inputSchema.objectValue)
        #expect(schema["properties"]?.objectValue?.keys.sorted() == ["device"])
        let arguments = try tool.command(["device": .string(Self.udid)])
        #expect(arguments == ["diagnostics", "battery", "--device=\(Self.udid)"])
        #expect(try request(arguments) == expected)
    }

    @Test func aSimulatorIsRefusedBeforeAnythingIsContacted() throws {
        let failure = try #require(throws: CommandFailure.self) { try request(["diagnostics", "battery", "--simulator", Self.remote]) }
        #expect(failure.code == .usage && CommandFailure.exitCode(for: failure) == 64 && failure.inputSent == .none)
        #expect(failure.description.contains("Nothing was contacted"))
    }

    @Test func itIsAnObservationAndABatchStep() throws {
        let diagnostics = try request(["diagnostics", "battery", "--device", Self.udid])
        #expect(diagnostics.isReadOnly && diagnostics.signalContext == nil)
        #expect(diagnostics.addressed?.operation == "diagnostics-battery" && diagnostics.addressed?.platform == "physical")
        let batch = try BatchCommand(target: Self.target, steps: [["battery"], ["diagnostics", "battery"]])
        #expect(batch.requests.last == diagnostics)
        #expect(CommandRequest.batch(batch).isReadOnly)
    }

    @Test func doctorListsTheInterfaceForTheCommand() throws {
        let capability = try #require(PrivateInterfaces.check().first { $0.identifier == "diagnostics-relay" })
        #expect(capability.usedByCommands && capability.summary.hasPrefix("diagnostics battery"))
        #expect(capability.requirements.contains { $0.name == "AMDeviceSecureStartService" && $0.required })
        #expect(capability.requirements.contains { $0.name == "remote_device_copy_device_with_uuid" })
    }
}
