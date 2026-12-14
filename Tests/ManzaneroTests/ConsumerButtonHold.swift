import AppleDeviceBridge
import Foundation
import Testing
import XPC
@testable import Manzanero

/// `remote home --hold` on a physical Apple TV: a consumer button service of
/// the tool's own on the device's Universal HID service, UniversalHID's
/// consumer report, and the bridge's local-sink scheduler. Nothing here
/// contacts a device.
struct ConsumerButtonHoldTests {
    private static let uuid = "6F1D2C3B-4A59-4E87-9C10-0A1B2C3D4E5F"

    private static func query(_ plan: DeviceCommand) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["info": ["outcome": "success", "version": "651.32"], "result": [
            "identifier": uuid, "properties": ["state": ["developerModeStatus": "enabled"], "hardware": ["deviceType": "appleTV"]]]])
    }

    /// Report ID 2, the usage little-endian in the first of four slots, the
    /// other slots and the eight timestamp bytes zero; the up report is
    /// report ID 2 and sixteen zeros.
    @Test func theReportsAreUniversalHIDsConsumerReport() throws {
        #expect(ADCConsumerReportLength == 17 && ADCConsumerReportID == 2)
        let menu = try #require(ConsumerButtonHold.reports(0x40))
        #expect(menu.down == [0x02, 0x40, 0x00] + [UInt8](repeating: 0, count: 14))
        #expect(menu.up == [0x02] + [UInt8](repeating: 0, count: 16))
        let home = try #require(ConsumerButtonHold.reports(0x223))
        #expect(home.down == [0x02, 0x23, 0x02] + [UInt8](repeating: 0, count: 14))
        #expect(home.up == menu.up)
        // Any other usage fills nothing.
        #expect(ConsumerButtonHold.reports(0x46) == nil && ConsumerButtonHold.reports(0xCD) == nil)
    }

    @Test func theServiceIsCreatedInTheTouchPadRequestsShape() throws {
        let pointer = try #require(ADCCopyConsumerButtonServiceCreateRequest())
        let message = Unmanaged<AnyObject>.fromOpaque(pointer).takeRetainedValue() as! xpc_object_t
        #expect(String(cString: try #require(xpc_dictionary_get_string(message, "messageType"))) == "Request")
        #expect(String(cString: try #require(xpc_dictionary_get_string(message, "featureIdentifier")))
                == "com.apple.coredevice.feature.remote.universalhidservice")
        let payload = try #require(xpc_dictionary_get_dictionary(message, "payload"))
        let arguments = try #require(xpc_dictionary_get_dictionary(payload, "createService"))
        let description = try #require(xpc_dictionary_get_dictionary(arguments, "_0"))
        #expect(xpc_dictionary_get_uint64(description, "_ServiceID") == 0x702)
        #expect(xpc_dictionary_get_uint64(description, "PrimaryUsagePage") == 12 && xpc_dictionary_get_uint64(description, "PrimaryUsage") == 1)
        #expect(String(cString: try #require(xpc_dictionary_get_string(description, "Product"))) == "Manzanero remote buttons")
        let pairs = try #require(xpc_dictionary_get_array(description, "DeviceUsagePairs"))
        #expect(xpc_array_get_count(pairs) == 1)
        let pair = try #require(xpc_array_get_dictionary(pairs, 0))
        #expect(xpc_dictionary_get_int64(pair, "DeviceUsagePage") == 12 && xpc_dictionary_get_int64(pair, "DeviceUsage") == 1)
        // The reply must name the service asked for.
        let created = xpc_dictionary_create_empty()
        xpc_dictionary_set_uint64(created, "serviceID", ADCConsumerButtonServiceID)
        #expect(ADCConsumerButtonServiceCreated(Unmanaged.passUnretained(created).toOpaque()) == 1)
        let other = xpc_dictionary_create_empty()
        xpc_dictionary_set_uint64(other, "serviceID", 0x700)
        #expect(ADCConsumerButtonServiceCreated(Unmanaged.passUnretained(other).toOpaque()) == 0)
        let refused = xpc_dictionary_create_empty()
        xpc_dictionary_set_uint64(refused, "serviceID", ADCConsumerButtonServiceID)
        xpc_dictionary_set_string(refused, "error", "no")
        #expect(ADCConsumerButtonServiceCreated(Unmanaged.passUnretained(refused).toOpaque()) == 0)
    }

    @Test func theSchedulerSendsDownThenUp() throws {
        var sent: [[UInt8]] = []
        let result = ADCRunConsumerHold(0x223, 80_000, { 0 }) { sent.append(Array(UnsafeBufferPointer(start: $0, count: 17))) }
        let expected = try #require(ConsumerButtonHold.reports(0x223))
        #expect(result == 0 && sent == [expected.down, expected.up])
    }

    /// A cancellation during the hold still sends the empty report, once.
    @Test func aCancelledHoldStillSendsTheEmptyReport() throws {
        var sent: [[UInt8]] = []
        let result = ADCRunConsumerHold(0x40, 3_000_000, { sent.isEmpty ? 0 : 1 }) {
            sent.append(Array(UnsafeBufferPointer(start: $0, count: 17)))
        }
        let expected = try #require(ConsumerButtonHold.reports(0x40))
        #expect(result == 1 && sent == [expected.down, expected.up])
        // Cancelled before the down: nothing at all.
        let unexpected: ADCConsumerReportSink = { _ in Issue.record("a report was sent") }
        #expect(ADCRunConsumerHold(0x40, 80_000, { 1 }, unexpected) == 1)
    }

    @Test func theBridgeBoundsTheUsageAndTheHold() {
        let unexpected: ADCConsumerReportSink = { _ in Issue.record("a report was sent") }
        let checked: ADCInputShouldStop = { Issue.record("an invalid hold checked cancellation"); return 0 }
        for (usage, hold) in [(UInt64(0x46), UInt32(80_000)), (0xCD, 80_000), (0, 80_000), (0x40, 3_000_001), (0x40, 79_999)] {
            #expect(ADCRunConsumerHold(usage, hold, checked, unexpected) == 2)
        }
        // The device function refuses the same before opening anything.
        var error = [CChar](repeating: 0, count: 256)
        #expect(ADCPerformConsumerButtonHold(Self.uuid, "651.32", 0x46, 1_000_000, nil, &error, error.count) == 1)
        #expect(ADCPerformConsumerButtonHold(Self.uuid, "651.32", 0x40, 3_500_000, nil, &error, error.count) == 1)
        #expect(String(cString: error).contains("no input sent"))
    }

    @Test func theSwitchChoosesMenuOrACHomeOnly() throws {
        #expect(try ConsumerButtonHold.usage([:]) == 0x40)
        #expect(try ConsumerButtonHold.usage(["MANZANERO_REMOTE_HOME_USAGE": "0x40"]) == 0x40)
        #expect(try ConsumerButtonHold.usage(["MANZANERO_REMOTE_HOME_USAGE": "0x223"]) == 0x223)
        for value in ["0x46", "547", "home", "", "0x2230"] {
            let failure = #expect(throws: CommandFailure.self) { try ConsumerButtonHold.usage(["MANZANERO_REMOTE_HOME_USAGE": value]) }
            #expect(failure?.code == .usage && failure?.description == ConsumerButtonHold.usageRefusal)
        }
        // A refused value refuses only a held home: other buttons ignore it.
        let refused = ["MANZANERO_REMOTE_HOME_USAGE": "0x46"]
        #expect(throws: CommandFailure.self) { try AppleTVRemote.validatePhysical(["home", "--hold", "1"], environment: refused) }
        #expect(throws: Never.self) { try AppleTVRemote.validatePhysical(["home"], environment: refused) }
        #expect(throws: Never.self) { try AppleTVRemote.validatePhysical(["select", "--hold", "1"], environment: refused) }
    }

    @Test func aHeldHomeGoesToTheConsumerServiceAndAPlainHomeDoesNot() throws {
        var holds: [ConsumerButtonHold] = [], buttons: [DirectPhysicalInput.Button] = []
        func run(_ operands: [String], _ environment: [String: String] = [:]) throws -> [String: Any] {
            let input = CoreDeviceInput(device: Self.uuid, operation: "remote", operands: operands)
            let data = try AppleTVRemote.execute(input, query: Self.query, key: { _ in Issue.record("a key was pressed") },
                                                 button: { buttons.append($0) }, swipe: { _ in Issue.record("a swipe was sent") },
                                                 consumerHold: { holds.append($0) }, environment: environment)
            return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let held = try run(["home", "--hold", "1.5"])
        #expect(holds.count == 1 && holds[0].usage == 0x40 && holds[0].holdMicroseconds == 1_500_000 && buttons.isEmpty)
        #expect(held["service"] as? String == "com.apple.coredevice.feature.remote.universalhidservice")
        #expect(held["consumerUsage"] as? String == "0x40" && held["consumerUsageName"] as? String == "Menu")
        #expect(held["serviceID"] as? String == "0x702" && held["usagePage"] as? Int == 12)
        #expect(held["holdMilliseconds"] as? Int == 1500 && held["status"] as? String == "dispatched")
        let acHome = try run(["home", "--hold", "2"], ["MANZANERO_REMOTE_HOME_USAGE": "0x223"])
        #expect(holds.count == 2 && holds[1].usage == 0x223 && acHome["consumerUsage"] as? String == "0x223")
        // A plain home stays on the button service, as before.
        let plain = try run(["home"], ["MANZANERO_REMOTE_HOME_USAGE": "0x223"])
        #expect(holds.count == 2 && buttons.count == 1 && buttons[0].usage == 0x40 && buttons[0].holdMicroseconds == 80_000)
        #expect(plain["service"] as? String == "com.apple.coredevice.feature.remote.hid.button")
    }

    @Test func theDryRunPlanNamesTheRoute() throws {
        let input = CoreDeviceInput(device: Self.uuid, operation: "remote", operands: ["home", "--hold", "1.5"])
        let plan = try AppleTVRemote.plan(input, environment: ["MANZANERO_REMOTE_HOME_USAGE": "0x223"])
        #expect(plan["service"] as? String == "com.apple.coredevice.feature.remote.universalhidservice")
        #expect(plan["consumerUsage"] as? String == "0x223" && plan["holdMilliseconds"] as? UInt32 == 1500)
        #expect((plan["execution"] as? String)?.contains("consumer button service") == true)
        let plain = try AppleTVRemote.plan(CoreDeviceInput(device: Self.uuid, operation: "remote", operands: ["home"]))
        #expect(plain["service"] as? String == "com.apple.coredevice.feature.remote.hid.button" && plain["holdMilliseconds"] as? UInt32 == 80)
    }

    /// The command is physical input: under the signal scope, as every remote press.
    @Test func aHeldHomeIsPhysicalInputUnderTheSignalScope() throws {
        let request = try CLI.invocation(["remote", "home", "--hold", "1.5", "--device", Self.uuid]).request
        #expect(request.signalContext == "physical input" && !request.isReadOnly)
    }
}
