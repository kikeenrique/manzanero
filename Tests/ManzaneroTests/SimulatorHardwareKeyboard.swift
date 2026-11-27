import Foundation
import MCP
import Testing
@testable import Manzanero

/// `settings --hardware-keyboard on|off` against an injected CoreSimulator call.
@Suite(.cleansLeaseDirectories)
struct SimulatorHardwareKeyboardTests {
    static let uuid = SimulatorDeviceTests.uuid
    static let device = "00008110-000A11112222801E"

    final class Calls: @unchecked Sendable {
        var states: [(device: String, on: Bool)] = []
        var failure: CommandFailure?
    }

    static func service(_ calls: Calls, state: String = "Booted",
                        leases: DeviceLeaseRegistry = SimulatorAccessibilityTests.usableLeases()) -> CommandService {
        var environment = SimulatorInputTests.environment(SimulatorInputTests.Sent(), state: state)
        environment.hardwareKeyboard = { device, on in
            if let failure = calls.failure { throw failure }
            calls.states.append((device, on))
        }
        return CommandService(leases: leases, simulator: environment,
                              readinessQuery: { _ in Issue.record("The hardware keyboard queried CoreDevice"); return Data() })
    }

    @Test func parsesToASimulatorStateThatIsNotReadOnly() throws {
        for state in ["on", "off"] {
            let cli = ["settings", "--hardware-keyboard", state, "--simulator", Self.uuid]
            let input = try #require(try simulatorInput(cli))
            #expect(input.operation == SimulatorHardwareKeyboard.operation && input.operands == [state])
            let parsed = try request(cli)
            #expect(!parsed.isReadOnly)
            #expect(parsed.signalContext == "simulator input")
            #expect(parsed.addressed?.platform == "simulator" && parsed.addressed?.operation == SimulatorHardwareKeyboard.operation)
        }
        // A failure after the call holds nothing down, so it never quarantines.
        #expect(!DeviceQuarantine.canLeaveInputHeld(SimulatorHardwareKeyboard.operation))
    }

    /// A device's bare on and off parse (they are batch steps) and are its
    /// own command, not the simulator's call.
    @Test func aPhysicalDeviceParsesToItsOwnCommand() throws {
        for state in ["on", "off"] {
            let parsed = try request(["settings", "--hardware-keyboard", state, "--device", Self.device])
            guard case .hardwareKeyboard(let keyboard) = parsed else { Issue.record("Parsed as \(parsed)"); continue }
            #expect(keyboard.on == (state == "on") && keyboard.seconds == nil && keyboard.target.platform == .physical)
        }
    }

    @Test(arguments: [["--hardware-keyboard", "yes"], ["--hardware-keyboard", "state"], ["--hardware-keyboard", "on", "--appearance", "dark"],
                      ["--hardware-keyboard", "off", "--voiceover", "off"], ["--hardware-keyboard", "on", "--biometrics", "state"]])
    func misuseIsAUsageError(_ options: [String]) {
        let failure = #expect(throws: CommandFailure.self) { try request(["settings"] + options + ["--simulator", Self.uuid]) }
        #expect(failure?.code == .usage && failure?.inputSent == CommandFailure.InputSent.none)
    }

    @Test func dryRunPlansTheCallWithoutLookingTheSimulatorUp() async throws {
        let calls = Calls()
        let plan = try SimulatorInputTests.json(await Self.service(calls, state: "Shutdown")
            .run(["settings", "--hardware-keyboard", "on", "--simulator", Self.uuid], dryRun: true))
        #expect(calls.states.isEmpty)
        #expect(plan["operation"] as? String == "settings" && plan["hardwareKeyboard"] as? String == "on")
        #expect(plan["call"] as? String == "-[SimDevice setHardwareKeyboardEnabled:keyboardType:error:]")
        #expect(plan["keyboardType"] as? String == "ANSI (0)" && plan["stateReadable"] as? Bool == false)
        #expect(plan["deviceLease"] as? String == "simulator UUID" && plan["liveVerified"] as? Bool == false)
    }

    @Test func onAndOffEachMakeOneCall() async throws {
        let calls = Calls()
        let service = Self.service(calls)
        let on = try SimulatorInputTests.json(await service.run(["settings", "--hardware-keyboard", "on", "--simulator", Self.uuid]))
        let off = try SimulatorInputTests.json(await service.run(["settings", "--hardware-keyboard", "off", "--simulator", Self.uuid]))
        #expect(calls.states.map(\.on) == [true, false] && calls.states.allSatisfy { $0.device == Self.uuid })
        #expect(on["status"] as? String == "set" && on["hardwareKeyboard"] as? String == "on" && off["hardwareKeyboard"] as? String == "off")
        #expect(on["stateReadable"] as? Bool == false && (on["effect"] as? String)?.contains("no software keyboard") == true)
    }

    @Test func anUnbootedSimulatorIsRefusedBeforeTheCall() async throws {
        let calls = Calls()
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(calls, state: "Shutdown").run(["settings", "--hardware-keyboard", "on", "--simulator", Self.uuid])
        })
        #expect(failure.code == .deviceNotReady && failure.inputSent == .none && calls.states.isEmpty)
    }

    @Test func aFailedCallIsReportedAndLeavesNoQuarantine() async throws {
        let calls = Calls()
        calls.failure = CommandFailure.inputDispatch(status: 2, message: "CoreSimulator could not change the hardware keyboard: no detail")
        let leases = SimulatorAccessibilityTests.usableLeases()
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(calls, leases: leases).run(["settings", "--hardware-keyboard", "on", "--simulator", Self.uuid])
        })
        #expect(failure.code == .inputOutcomeUnknown)
        calls.failure = nil
        _ = try await Self.service(calls, leases: leases).run(["settings", "--hardware-keyboard", "off", "--simulator", Self.uuid])
        #expect(calls.states.map(\.on) == [false])
    }

    @Test func mcpDeviceSettingsPassesTheState() throws {
        let tool = try #require(MCPTools.definitions.first { $0.name == "device_settings" })
        let command = try tool.command(["device": .string(Self.uuid), "platform": "simulator", "operation": "settings", "hardware_keyboard": "on"])
        #expect(command.contains { $0.hasPrefix("--hardware-keyboard") })
        let input = try #require(try simulatorInput(command))
        #expect(input.operation == SimulatorHardwareKeyboard.operation && input.operands == ["on"])
    }
}
