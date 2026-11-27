import AppleDeviceBridge
import Foundation
import MCP
import Synchronization
import Testing
import XPC
@testable import Manzanero

/// `settings --hardware-keyboard` on a physical device, and the held forms on
/// a simulator: parsing, plans, refusals, the batch's pairing rules, and the
/// keyboard service's lifetime through a fake transport in place of the
/// device (`KeyboardServiceTransport`).
@Suite(.cleansLeaseDirectories, .dedicatedThread)
struct DeviceHardwareKeyboardTests {
    static let udid = "00008110-000A11112222801E"
    static let uuid = "6F1D2C3B-4A59-4E87-9C10-0A1B2C3D4E5F"
    static let simulator = SimulatorDeviceTests.uuid

    /// The device in place of the phone: what was opened and closed, and
    /// what the list says.
    final class Device: Sendable {
        struct State {
            var opened = 0
            var closed = 0
            var open = false
            var lost = false
        }
        let state = Mutex(State())
        let failOpen: Bool
        let family: String
        init(failOpen: Bool = false, family: String = "iPhone") { self.failOpen = failOpen; self.family = family }

        var transport: KeyboardServiceTransport {
            KeyboardServiceTransport(open: { [self] uuid, version in
                #expect(uuid == DeviceHardwareKeyboardTests.uuid && version == "651.32")
                if failOpen { throw CommandFailure(.transportFailed, "Apple Universal HID did not create a keyboard service.", inputSent: .none) }
                state.withLock { $0.opened += 1; $0.open = true }
                return KeyboardServiceOwner(serviceID: ADCKeyboardServiceID, isOpen: { [self] in state.withLock { $0.open && !$0.lost } },
                                            close: { [self] in state.withLock { $0.closed += 1; $0.open = false } })
            })
        }

        var details: Data {
            (try? JSONSerialization.data(withJSONObject: ["info": ["outcome": "success", "version": "651.32"], "result": [
                "identifier": DeviceHardwareKeyboardTests.uuid, "properties": ["state": ["developerModeStatus": "enabled"],
                "hardware": ["udid": DeviceHardwareKeyboardTests.udid, "deviceType": family]]]])) ?? Data()
        }

        func service(leases: DeviceLeaseRegistry = SimulatorAccessibilityTests.usableLeases(), holdTransport: HoldTransport? = nil,
                     wait: @escaping @Sendable (Duration) async throws -> Void = { _ in }) -> CommandService {
            let details = details
            let display = (try? DirectPhysicalTouchTests().display()) ?? Data()
            return CommandService(leases: leases, readinessQuery: { _ in details },
                                  uiReadinessQuery: { plan in
                                      guard plan.arguments.contains("displays") else { throw CommandFailure(.toolFailed, "No lock state here.", inputSent: .none) }
                                      return display
                                  },
                                  holdTransport: holdTransport ?? HoldTransport { _, _, _, _ in HoldStream.Outcome(status: 1, surface: 0, message: "No stream here; no input sent.") },
                                  keyboardService: transport, keyboardWait: wait)
        }
    }

    private static func json(_ output: CommandOutput) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: output.data) as? [String: Any])
    }

    // MARK: Parsing

    @Test func aDeviceParsesItsOwnFormsAndASimulatorKeepsItsSetting() throws {
        #expect(summary(try request(["settings", "--hardware-keyboard", "on", "--device", Self.udid])) == ["physical", Self.udid, "hardware-keyboard", "on"])
        #expect(summary(try request(["settings", "--hardware-keyboard", "off", "--device", Self.udid])) == ["physical", Self.udid, "hardware-keyboard", "off"])
        #expect(summary(try request(["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "30", "--device", Self.udid]))
                == ["physical", Self.udid, "hardware-keyboard", "on", "--hardware-keyboard-seconds", "30"])
        #expect(summary(try request(["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "600", "--simulator", Self.simulator]))
                == ["simulator", Self.simulator, "hardware-keyboard", "on", "--hardware-keyboard-seconds", "600"])
        // A simulator's bare on and off stay its own setting, unchanged.
        #expect(try simulatorInput(["settings", "--hardware-keyboard", "on", "--simulator", Self.simulator])?.operation == SimulatorHardwareKeyboard.operation)
        for words in [["on"], ["off"], ["on", "--hardware-keyboard-seconds", "5"]] {
            let parsed = try request(["settings", "--hardware-keyboard"] + words + ["--device", Self.udid])
            #expect(!parsed.isReadOnly && parsed.signalContext == "hardware keyboard")
            #expect(parsed.addressed?.platform == "physical" && parsed.addressed?.operation == "hardware-keyboard")
        }
        #expect(try request(["settings", "--hardware-keyboard", "on", "--device", Self.udid]).hardwareKeyboardSwitch == true)
        #expect(try request(["settings", "--hardware-keyboard", "off", "--simulator", Self.simulator]).hardwareKeyboardSwitch == false)
        #expect(try request(["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "5", "--device", Self.udid]).hardwareKeyboardSwitch == nil)
    }

    @Test(arguments: [["--hardware-keyboard", "off", "--hardware-keyboard-seconds", "5"], ["--hardware-keyboard", "on", "--hardware-keyboard-seconds", "0"],
                      ["--hardware-keyboard", "on", "--hardware-keyboard-seconds", "601"], ["--hardware-keyboard", "on", "--hardware-keyboard-seconds", "x"],
                      ["--hardware-keyboard-seconds", "5"], ["--hardware-keyboard-seconds", "5", "--appearance", "dark"]])
    func misuseIsAUsageError(_ options: [String]) {
        for target in [["--device", Self.udid], ["--simulator", Self.simulator]] {
            let failure = #expect(throws: CommandFailure.self) { try request(["settings"] + options + target) }
            #expect(failure?.code == .usage && failure?.inputSent == CommandFailure.InputSent.none)
        }
    }

    // MARK: Standalone forms

    @Test func aBareOnOrOffOnADeviceIsRefusedWithoutContact() async throws {
        let device = Device()
        let service = CommandService(readinessQuery: { _ in Issue.record("A refused form queried the device"); return Data() },
                                     keyboardService: device.transport)
        for (state, message) in [("on", "--hardware-keyboard-seconds"), ("off", "no other process can switch it off")] {
            for dryRun in [false, true] {
                let failure = try #require(await #expect(throws: CommandFailure.self) {
                    _ = try await service.run(["settings", "--hardware-keyboard", state, "--device", Self.udid], dryRun: dryRun)
                })
                #expect(failure.code == .usage && failure.inputSent == .none && failure.description.contains(message))
            }
        }
        #expect(device.state.withLock { $0.opened } == 0)
    }

    @Test func theTimedFormPlansWithoutContact() async throws {
        let device = Device()
        let service = CommandService(readinessQuery: { _ in Issue.record("A dry run queried the device"); return Data() },
                                     keyboardService: device.transport)
        let plan = try Self.json(await service.run(["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "45", "--device", Self.udid], dryRun: true))
        #expect(plan["seconds"] as? Int == 45 && plan["backend"] as? String == "coredevice-direct" && plan["identityArguments"] != nil)
        let serviceFields = try #require(plan["service"] as? [String: Any])
        #expect(serviceFields["usagePage"] as? Int == 1 && serviceFields["usage"] as? Int == 6 && serviceFields["serviceID"] as? Int == 0x701)
        #expect((plan["lifetime"] as? String)?.contains("only while") == true && (plan["execution"] as? String)?.contains("not the input lease") == true)
        let simulatorPlan = try Self.json(await service.run(["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "45", "--simulator", Self.simulator], dryRun: true))
        #expect(simulatorPlan["backend"] as? String == "coresimulator" && (simulatorPlan["execution"] as? String)?.contains("a wait of 45 s") == true)
        #expect(device.state.withLock { $0.opened } == 0)
    }

    @Test(.timeLimit(.minutes(1))) func theTimedFormHoldsForItsTimeAndLetsGo() async throws {
        let device = Device()
        let slices = Mutex<[Duration]>([])
        let output = try await device.service(wait: { slice in
            // The service is held during every slice of the wait.
            #expect(device.state.withLock { $0.open })
            slices.withLock { $0.append(slice) }
        }).run(["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "2", "--device", Self.udid])
        let receipt = try Self.json(output)
        #expect(output.exitCode == 0 && receipt["status"] as? String == "released" && receipt["releasedBy"] as? String == "deadline")
        #expect(receipt["release"] as? String == "connection-closed" && receipt["releaseVerified"] as? Bool == false && receipt["releaseNote"] != nil)
        #expect(receipt["seconds"] as? Int == 2 && receipt["serviceID"] as? Int == 0x701 && receipt["resolvedCoreDeviceUUID"] as? String == Self.uuid)
        #expect(slices.withLock { $0 }.reduce(Duration.zero, +) == .seconds(2))
        #expect(device.state.withLock { ($0.opened, $0.closed, $0.open) } == (1, 1, false))
    }

    @Test(.timeLimit(.minutes(1))) func aLostConnectionEndsTheTimedFormEarly() async throws {
        let device = Device()
        let output = try await device.service(wait: { _ in device.state.withLock { $0.lost = true } })
            .run(["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "60", "--device", Self.udid])
        let receipt = try Self.json(output)
        #expect(output.exitCode == 1 && receipt["releasedBy"] as? String == "connection-lost" && receipt["connection"] as? String == "lost-before-release")
        #expect(device.state.withLock { $0.closed } == 1)
    }

    /// SIGINT and SIGTERM reach the command as a cancellation; the service
    /// is let go before the cancellation goes on.
    @Test(.timeLimit(.minutes(1))) func cancellationLetsTheTimedFormGo() async throws {
        let device = Device(), waiting = TestSignal()
        let service = device.service(wait: { _ in
            waiting.signal()
            try await Task.sleep(for: .seconds(60))
        })
        let task = Task { try await service.run(["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "600", "--device", Self.udid]) }
        await waiting.wait()
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(device.state.withLock { ($0.opened, $0.closed, $0.open) } == (1, 1, false))
    }

    @Test func anAppleTVAndAnAppleWatchAreRefusedBeforeTheService() async throws {
        for family in ["appleTV", "appleWatch"] {
            let device = Device(family: family)
            let failure = try #require(await #expect(throws: CommandFailure.self) {
                _ = try await device.service().run(["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "5", "--device", Self.udid])
            })
            #expect(failure.code == .unsupportedOperation && failure.inputSent == .none)
            #expect(device.state.withLock { $0.opened } == 0)
        }
    }

    /// The service takes no input lease: a holder in another process does
    /// not refuse it, and while it is held, input takes the lease as usual.
    /// A second holder of the keyboard is refused.
    @Test(.timeLimit(.minutes(1))) func itTakesItsOwnLockAndNotTheInputLease() async throws {
        let directory = LeaseDirectories.register("tmp/keyboard-leases-\(UUID().uuidString)")
        let leases = DeviceLeaseRegistry(directory: directory)
        let device = Device(), waiting = TestSignal(), proceed = TestSignal()
        let service = device.service(leases: leases, wait: { _ in
            waiting.signal()
            _ = await proceed.wait()
        })
        let task = Task { try await service.run(["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "1", "--device", Self.udid]) }
        await waiting.wait()
        // Input's lease is free meanwhile, here as in another process.
        let input = try leases.acquire(device: Self.uuid, operation: "type")
        input.release()
        // A second hardware keyboard is refused, whoever asks.
        let second = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await device.service(leases: DeviceLeaseRegistry(directory: directory))
                .run(["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "5", "--device", Self.udid])
        })
        #expect(second.code == .deviceBusy && second.inputSent == .none && second.description.contains("already held"))
        proceed.signal()
        let receipt = try Self.json(try await task.value)
        #expect(receipt["status"] as? String == "released")
        #expect(device.state.withLock { $0.opened } == 1)
        // A quarantined device still lets it run: it presses nothing.
        leases.markUncertain(device: Self.uuid, reason: "a test")
        let again = try await device.service(leases: leases).run(["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "1", "--device", Self.udid])
        #expect(again.exitCode == 0)
    }

    @Test func aRefusedOpenReleasesItsLock() async throws {
        let leases = SimulatorAccessibilityTests.usableLeases()
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Device(failOpen: true).service(leases: leases)
                .run(["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "5", "--device", Self.udid])
        })
        #expect(failure.code == .transportFailed && failure.inputSent == .none)
        let lock = try leases.exclusive(device: Self.uuid, purpose: HardwareKeyboardCommand.lockPurpose)
        lock.release()
    }

    // MARK: Batch

    @Test(arguments: [
        ([["settings", "--hardware-keyboard", "on"], ["settings", "--hardware-keyboard", "on"]], "still on"),
        ([["settings", "--hardware-keyboard", "off"]], "without an on before it"),
        ([["settings", "--hardware-keyboard", "on"], ["settings", "--hardware-keyboard", "off"], ["settings", "--hardware-keyboard", "off"]], "without an on before it"),
        ([["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "5"]], "cannot be a batch step"),
    ])
    func batchesAreRefusedBeforeAnythingRuns(steps: [[String]], message: String) {
        for target in [Target(platform: .physical, identifier: Self.udid), Target(platform: .simulator, identifier: Self.simulator)] {
            let failure = #expect(throws: CommandFailure.self) { try BatchCommand(target: target, steps: steps) }
            #expect(failure?.code == .usage && failure?.description.contains(message) == true && failure?.description.contains("Nothing was run") == true)
        }
    }

    @Test func spansNameTheStepsBetween() throws {
        let batch = try BatchCommand(target: Target(platform: .physical, identifier: Self.udid), steps: [
            ["settings", "--hardware-keyboard", "on"], ["type", "abc"], ["tree"], ["settings", "--hardware-keyboard", "off"], ["tree"],
            ["settings", "--hardware-keyboard", "on"], ["tree"]])
        #expect(batch.keyboards == [HardwareKeyboardSpan(step: 1, offStep: 4, stepsWhileOn: [2, 3]), HardwareKeyboardSpan(step: 6, offStep: nil, stepsWhileOn: [7])])
        #expect(batch.keyboard(containing: 3)?.step == 1 && batch.keyboard(containing: 5) == nil)
        #expect(BatchCommand.receipt(batch, results: [], failedStep: nil, dryRun: true)["hardwareKeyboardNote"] != nil)
        #expect(MCPTools.definitions.first { $0.name == "run_batch" }?.description.contains("--hardware-keyboard") == true)
    }

    @Test func aBatchPlansItsHardwareKeyboardWithoutContact() async throws {
        let device = Device()
        let service = CommandService(readinessQuery: { _ in Issue.record("A dry run queried the device"); return Data() },
                                     keyboardService: device.transport)
        let receipt = try Self.json(await service.run(["batch", "--device", Self.udid, "--dry-run",
            #"[["settings","--hardware-keyboard","on"],["type","abc"],["settings","--hardware-keyboard","off"]]"#]))
        #expect(receipt["status"] as? String == "planned")
        let plan = try #require((receipt["hardwareKeyboard"] as? [[String: Any]])?.first)
        #expect(plan["onStep"] as? Int == 1 && plan["offStep"] as? Int == 3 && plan["stepsWhileOn"] as? [Int] == [2])
        let steps = try #require(receipt["steps"] as? [[String: Any]]).compactMap { $0["output"] as? [String: Any] }
        #expect(steps[0]["hardwareKeyboard"] as? String == "on" && steps[2]["hardwareKeyboard"] as? String == "off")
        #expect(device.state.withLock { $0.opened } == 0)
    }

    @Test(.timeLimit(.minutes(1))) func anOffStepLetsItGoAndTheStepsBetweenRunWithIt() async throws {
        let device = Device()
        let output = try await device.service().run(["batch", "--device", Self.udid,
            #"[["settings","--hardware-keyboard","on"],["clear-quarantine"],["settings","--hardware-keyboard","off"],["clear-quarantine"]]"#])
        let receipt = try Self.json(output)
        #expect(output.exitCode == 0 && receipt["status"] as? String == "completed")
        let steps = try #require(receipt["steps"] as? [[String: Any]])
        let on = try #require(steps[0]["output"] as? [String: Any]), off = try #require(steps[2]["output"] as? [String: Any])
        #expect(on["status"] as? String == "on" && on["offBy"] as? String == "step 3" && on["listedOnItsConnection"] as? Bool == true)
        #expect(off["status"] as? String == "released" && off["release"] as? String == "connection-closed" && off["releasedBy"] as? String == "off-step")
        let summary = try #require((receipt["hardwareKeyboard"] as? [[String: Any]])?.first)
        #expect(summary["onStep"] as? Int == 1 && summary["offStep"] as? Int == 3 && summary["stepsWhileOn"] as? [Int] == [2])
        #expect(device.state.withLock { ($0.opened, $0.closed) } == (1, 1))
    }

    @Test(.timeLimit(.minutes(1))) func theEndOfTheBatchLetsItGo() async throws {
        let device = Device()
        let output = try await device.service().run(["batch", "--device", Self.udid, #"[["settings","--hardware-keyboard","on"],["clear-quarantine"]]"#])
        let receipt = try Self.json(output)
        #expect(output.exitCode == 0 && (receipt["hardwareKeyboardNote"] as? String)?.contains("switched off when the batch ends") == true)
        let summary = try #require((receipt["hardwareKeyboard"] as? [[String: Any]])?.first)
        #expect(summary["releasedBy"] as? String == "end-of-batch" && summary["status"] as? String == "released")
        #expect(device.state.withLock { ($0.opened, $0.closed) } == (1, 1))
    }

    @Test(.timeLimit(.minutes(1))) func aFailedStepLetsItGo() async throws {
        let device = Device()
        // The hold's stream ends before its first report: the step fails.
        let output = try await device.service().run(["batch", "--device", Self.udid,
            #"[["settings","--hardware-keyboard","on"],["hold","0.5","0.5"],["release"],["settings","--hardware-keyboard","off"]]"#])
        let receipt = try Self.json(output)
        #expect(output.exitCode == 1 && receipt["failedStep"] as? Int == 2)
        let summary = try #require((receipt["hardwareKeyboard"] as? [[String: Any]])?.first)
        #expect(summary["releasedBy"] as? String == "failed-step 2" && summary["status"] as? String == "released")
        #expect(device.state.withLock { ($0.opened, $0.closed) } == (1, 1))
    }

    @Test(.timeLimit(.minutes(1))) func cancellationLetsTheBatchsKeyboardGo() async throws {
        let device = Device(), pressed = TestSignal()
        let transport = HoldTransport.local { report in
            if report[1] == 2, report[3 + 5] & 0xc0 != 0 { pressed.signal() }
        }
        let service = device.service(holdTransport: transport)
        let task = Task {
            try await service.run(["batch", "--device", Self.udid,
                #"[["settings","--hardware-keyboard","on"],["hold","0.5","0.5"],["long-press","0.3","0.3","10"],["release"],["settings","--hardware-keyboard","off"]]"#])
        }
        await pressed.wait()
        #expect(device.state.withLock { $0.open })
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(device.state.withLock { ($0.opened, $0.closed, $0.open) } == (1, 1, false))
    }

    @Test(.timeLimit(.minutes(1))) func aSimulatorsBatchPairSwitchesItsSettingOnAndOffAgain() async throws {
        let calls = SimulatorHardwareKeyboardTests.Calls()
        let service = SimulatorHardwareKeyboardTests.service(calls)
        let output = try await service.run(["batch", "--simulator", Self.simulator,
            #"[["settings","--hardware-keyboard","on"],["clear-quarantine"],["settings","--hardware-keyboard","off"],["settings","--hardware-keyboard","on"]]"#])
        let receipt = try Self.json(output)
        #expect(output.exitCode == 0)
        // On, off at its step, on again, and off at the end of the batch.
        #expect(calls.states.map(\.on) == [true, false, true, false])
        let summaries = try #require(receipt["hardwareKeyboard"] as? [[String: Any]])
        #expect(summaries.map { $0["releasedBy"] as? String } == ["off-step", "end-of-batch"] && summaries.allSatisfy { $0["release"] as? String == "switched-off" })
    }

    @Test(.timeLimit(.minutes(1))) func aSimulatorThatCannotBeSwitchedOffFailsTheBatch() async throws {
        var environment = SimulatorInputTests.environment(SimulatorInputTests.Sent())
        environment.hardwareKeyboard = { _, on in
            if !on { throw CommandFailure(.transportFailed, "CoreSimulator did not answer.", inputSent: .none) }
        }
        let service = CommandService(leases: SimulatorAccessibilityTests.usableLeases(), simulator: environment,
                                     readinessQuery: { _ in Issue.record("A simulator queried CoreDevice"); return Data() })
        let output = try await service.run(["batch", "--simulator", Self.simulator, #"[["settings","--hardware-keyboard","on"],["clear-quarantine"]]"#])
        let receipt = try Self.json(output)
        #expect(output.exitCode == 1 && receipt["status"] as? String == "failed" && receipt["failedStep"] is NSNull)
        #expect((receipt["note"] as? String)?.contains("may still be on") == true)
        #expect((receipt["hardwareKeyboard"] as? [[String: Any]])?.first?["release"] as? String == "not-switched-off")
    }

    @Test(.timeLimit(.minutes(1))) func aSimulatorsTimedFormSwitchesItOffAtTheEnd() async throws {
        let calls = SimulatorHardwareKeyboardTests.Calls()
        var environment = SimulatorInputTests.environment(SimulatorInputTests.Sent())
        environment.hardwareKeyboard = { device, on in calls.states.append((device, on)) }
        let service = CommandService(leases: SimulatorAccessibilityTests.usableLeases(), simulator: environment,
                                     readinessQuery: { _ in Issue.record("A simulator queried CoreDevice"); return Data() }, keyboardWait: { _ in })
        let receipt = try Self.json(await service.run(["settings", "--hardware-keyboard", "on", "--hardware-keyboard-seconds", "3", "--simulator", Self.simulator]))
        #expect(calls.states.map(\.on) == [true, false] && receipt["status"] as? String == "released" && receipt["release"] as? String == "switched-off" && receipt["backend"] as? String == "coresimulator")
    }

    @Test func mcpRefusesTheBareFormOnADeviceAndCarriesTheBatchSteps() async throws {
        let tool = try #require(MCPTools.definitions.first { $0.name == "device_settings" })
        let command = try tool.command(["device": .string(Self.udid), "platform": "physical", "operation": "settings", "hardware_keyboard": "on"])
        guard case .hardwareKeyboard(let keyboard) = try request(command) else { Issue.record("Not the device's command"); return }
        #expect(keyboard.seconds == nil && tool.description.contains("run_batch"))
    }

    // MARK: The bridge's checks of a reply

    @Test func theBridgeReadsACreationReplyAndAListing() {
        let created = xpc_dictionary_create_empty()
        xpc_dictionary_set_uint64(created, "serviceID", ADCKeyboardServiceID)
        #expect(ADCKeyboardServiceCreated(Unmanaged.passUnretained(created).toOpaque()) == 1)
        let other = xpc_dictionary_create_empty()
        xpc_dictionary_set_uint64(other, "serviceID", 0x700)
        #expect(ADCKeyboardServiceCreated(Unmanaged.passUnretained(other).toOpaque()) == 0)

        func listing(_ products: [(UInt64, String)]) -> xpc_object_t {
            let services = xpc_array_create_empty()
            for (id, product) in products {
                let entry = xpc_dictionary_create_empty()
                xpc_dictionary_set_uint64(entry, "_ServiceID", id)
                xpc_dictionary_set_string(entry, "Product", product)
                xpc_array_append_value(services, entry)
            }
            let reply = xpc_dictionary_create_empty()
            xpc_dictionary_set_value(reply, "connectedServices", services)
            return reply
        }
        let names = Mutex<[String]>([])
        let held = listing([(257, "CoreDevice touchscreen(nil)"), (512, "CoreDevice keyboard"), (1793, "CD-Manzanero keyboard")])
        #expect(ADCForEachUniversalHIDService(Unmanaged.passUnretained(held).toOpaque()) { _, product in
            names.withLock { $0.append(product.map { String(cString: $0) } ?? "") }
        } == 1)
        #expect(names.withLock { $0 } == ["CoreDevice touchscreen(nil)", "CoreDevice keyboard", "CD-Manzanero keyboard"])
        // Apple's own keyboard service is not the tool's.
        let gone = listing([(257, "CoreDevice touchscreen(nil)"), (512, "CoreDevice keyboard")])
        #expect(ADCForEachUniversalHIDService(Unmanaged.passUnretained(gone).toOpaque(), nil) == 0)
        let failed = xpc_dictionary_create_empty()
        xpc_dictionary_set_string(failed, "error", "no")
        #expect(ADCForEachUniversalHIDService(Unmanaged.passUnretained(failed).toOpaque(), nil) == -1)
    }
}
