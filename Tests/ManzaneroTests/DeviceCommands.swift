import Foundation
import MCP
import Testing
@testable import Manzanero

struct DeviceCommandsTests {
    let simulator = "1DCC0F91-CF8C-4774-BD9C-BC94AF982632"

    @Test func physicalLaunchKeepsAllDevicectlOptionsBeforeAppArgument() throws {
        let plan = try DeviceCommand.plan(physical: true, device: "fixture-phone", operation: "launch", operands: ["com.apple.Preferences"])
        #expect(plan.arguments == ["devicectl", "device", "process", "launch", "--device", "fixture-phone",
            "--timeout", "60", "--json-output", "-", "com.apple.Preferences"])
        #expect(plan.jsonOutput)
    }

    @Test func rebootPlansDevicectlForADeviceAndSimctlForASimulator() async throws {
        let device = "00008110-000A11112222801E"
        let physical = try DeviceCommand.plan(physical: true, device: device, operation: "reboot")
        #expect(physical.arguments == ["devicectl", "device", "reboot", "--device", device, "--timeout", "180", "--json-output", "-"])
        #expect(physical.jsonOutput)
        let simulated = try DeviceCommand.plan(physical: false, device: simulator, operation: "reboot")
        #expect(simulated.arguments == ["simctl", "reboot", simulator] && !simulated.jsonOutput)
        #expect(throws: CommandFailure.self) { try DeviceCommand.plan(physical: true, device: device, operation: "reboot", operands: ["now"]) }

        #expect(summary(try request(["reboot", "--device", device])) == ["physical", device, "reboot"])
        #expect(summary(try request(["reboot", "--simulator", simulator])) == ["simulator", simulator, "reboot"])
        let rebooting = try request(["reboot", "--simulator", simulator])
        #expect(!rebooting.isReadOnly && rebooting.addressed?.operation == "reboot")

        let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried device"); return Data() })
        let plan = try #require(try JSONSerialization.jsonObject(with: await service.run(["reboot", "--device", device], dryRun: true).data) as? [String: Any])
        #expect(plan["arguments"] as? [String] == physical.arguments)

        let tool = try #require(MCPTools.definitions.first { $0.name == "reboot_device" })
        #expect(try tool.command(["platform": .string("physical"), "device": .string(device)]) == ["reboot", "--device=\(device)"])
        #expect(try tool.command(["platform": .string("simulator"), "device": .string(simulator)]) == ["reboot", "--simulator=\(simulator)"])
        #expect(!tool.readOnly)
    }

    @Test func profilesAreListedAndRemovedThroughDevicectlOnDevicesOnly() async throws {
        let device = "00008110-000A11112222801E"
        let tail = ["--device", device, "--timeout", "60", "--json-output", "-"]
        #expect(try DeviceCommand.plan(physical: true, device: device, operation: "profiles").arguments == ["devicectl", "device", "profile", "list"] + tail)
        #expect(try DeviceCommand.plan(physical: true, device: device, operation: "profile-remove", operands: ["LoggingProfile", "configuration"]).arguments
            == ["devicectl", "device", "profile", "remove", "LoggingProfile", "--type", "configuration"] + tail)
        #expect(try DeviceCommand.plan(physical: true, device: device, operation: "profile-remove", operands: ["LoggingProfile"]).arguments
            == ["devicectl", "device", "profile", "remove", "LoggingProfile"] + tail)
        for bad in [["-x"], ["two words"], ["LoggingProfile", "managed"], [], ["a", "configuration", "extra"]] {
            #expect(throws: CommandFailure.self) { try DeviceCommand.plan(physical: true, device: device, operation: "profile-remove", operands: bad) }
        }
        #expect(throws: CommandFailure.self) { try DeviceCommand.plan(physical: false, device: simulator, operation: "profiles") }

        #expect(summary(try request(["profile", "list", "--device", device])) == ["physical", device, "profiles"])
        func planned(_ words: [String]) throws -> [String] {
            guard case .tool(let tool) = try request(words) else { return [] }
            return tool.command.arguments
        }
        let removal = ["devicectl", "device", "profile", "remove", "LoggingProfile", "--type", "configuration"] + tail
        #expect(try planned(["profile", "remove", "LoggingProfile", "--type", "configuration", "--device", device]) == removal)
        #expect(try request(["profile", "list", "--device", device]).isReadOnly)
        #expect(!(try request(["profile", "remove", "LoggingProfile", "--device", device]).isReadOnly))

        let list = try #require(MCPTools.definitions.first { $0.name == "list_profiles" })
        #expect(try list.command(["device": .string(device)]) == ["profile", "list", "--device=\(device)"] && list.readOnly)
        let remove = try #require(MCPTools.definitions.first { $0.name == "remove_profile" })
        let words = try remove.command(["device": .string(device), "identifier": .string("LoggingProfile"), "type": .string("configuration")])
        #expect(words == ["profile", "remove", "--device=\(device)", "--type=configuration", "--", "LoggingProfile"] && !remove.readOnly)
        #expect(try planned(words) == removal)
    }

    @Test func launchOptionsReachDevicectlAndSimctl() throws {
        let options = try LaunchOptions(arguments: ["-ProbeList", "YES"], environment: ["A=1", "B=x=y"], language: "pt-BR", locale: "es_ES", relaunch: true)
        let physical = try DeviceCommand.launch(physical: true, device: "fixture-phone", bundle: "com.example.app", options: options)
        #expect(physical.arguments == ["devicectl", "device", "process", "launch", "--device", "fixture-phone", "--terminate-existing",
            "--environment-variables", #"{"A":"1","B":"x=y"}"#, "--timeout", "60", "--json-output", "-", "--", "com.example.app",
            "-AppleLanguages", "(pt-BR)", "-AppleLocale", "es_ES", "-ProbeList", "YES"])
        #expect(physical.environment.isEmpty)
        let simulated = try DeviceCommand.launch(physical: false, device: simulator, bundle: "com.example.app", options: options)
        #expect(simulated.arguments == ["simctl", "launch", "--terminate-running-process", simulator, "com.example.app",
            "-AppleLanguages", "(pt-BR)", "-AppleLocale", "es_ES", "-ProbeList", "YES"])
        #expect(simulated.environment == ["SIMCTL_CHILD_A": "1", "SIMCTL_CHILD_B": "x=y"])
        // Without options, launch plans exactly as before.
        #expect(try DeviceCommand.launch(physical: true, device: "fixture-phone", bundle: "com.apple.Preferences", options: LaunchOptions())
            == DeviceCommand.plan(physical: true, device: "fixture-phone", operation: "launch", operands: ["com.apple.Preferences"]))
    }

    @Test(arguments: [(["=1"], nil, nil), (["1A=2"], nil, nil), (["A"], nil, nil), (["A=1", "A=2"], nil, nil),
                      ([], "e", nil), ([], "es_ES", nil), ([], nil, "es-ES"), ([], nil, "es_")] as [([String], String?, String?)])
    func invalidLaunchOptionsAreUsageErrors(_ environment: [String], _ language: String?, _ locale: String?) {
        #expect(throws: CommandFailure.self) { try LaunchOptions(environment: environment, language: language, locale: locale) }
    }

    @Test func launchCommandParsesItsOptions() throws {
        let parsed = try request(["launch", "com.example.app", "--device", "fixture-phone", "--env", "A=1", "--language", "es", "--relaunch", "--", "-x", "--y"])
        guard case .tool(let tool) = parsed else { Issue.record("launch is not a tool request"); return }
        #expect(tool.command == (try DeviceCommand.launch(physical: true, device: "fixture-phone", bundle: "com.example.app",
            options: LaunchOptions(arguments: ["-x", "--y"], environment: ["A=1"], language: "es", relaunch: true))))
    }

    @Test func launchWaitsForTheFrontOnlyWhenAsked() throws {
        let simulator = "11111111-2222-3333-4444-555555555555"
        guard case .tool(let plain) = try request(["launch", "a.b", "--simulator", simulator]) else { Issue.record("not a tool"); return }
        #expect(plain.waitFront == nil && plain.launchBundle == "a.b")
        guard case .tool(let waiting) = try request(["launch", "a.b", "--wait-front", "--simulator", simulator]) else { Issue.record("not a tool"); return }
        #expect(waiting.waitFront == (try LaunchFront(seconds: nil)) && waiting.waitFront?.seconds == 10)
        // The launch itself plans as without the option.
        #expect(waiting.command == plain.command)
        guard case .tool(let longer) = try request(["launch", "a.b", "--wait-front", "--wait-front-seconds", "60", "--simulator", simulator]) else { Issue.record("not a tool"); return }
        #expect(longer.waitFront?.seconds == 60)
        for bad in [["launch", "a.b", "--wait-front", "--wait-front-seconds", "0.5", "--simulator", simulator],
                    ["launch", "a.b", "--wait-front", "--wait-front-seconds", "61", "--simulator", simulator],
                    ["launch", "a.b", "--wait-front-seconds", "5", "--simulator", simulator]] {
            let failure = try #require(throws: CommandFailure.self) { try request(bad) }
            #expect(failure.code == .usage && failure.inputSent == .none, "\(bad)")
        }
        // MCP app_action takes the same, and a batch step parses it.
        let tool = try #require(MCPTools.definitions.first { $0.name == "app_action" })
        let arguments = try tool.command(["platform": "simulator", "device": .string(simulator), "operation": "launch", "value": "a.b",
                                          "wait_front": true, "wait_front_seconds": 5])
        #expect(arguments == ["launch", "--simulator=\(simulator)", "--wait-front", "--wait-front-seconds=5", "a.b"])
        #expect(tool.answerExitCodes == [0, 124])
        let batch = try BatchCommand(target: Target(platform: .simulator, identifier: simulator), steps: [["launch", "a.b", "--wait-front"], ["tree"]])
        guard case .tool(let step) = batch.requests[0] else { Issue.record("not a tool"); return }
        #expect(step.waitFront?.seconds == 10)
    }

    @Test func aLaunchWithoutTheWaitSaysTheAppMayNotBeInFrontYet() throws {
        let text = String(decoding: LaunchFront.noted(Data("a.b: 4242\n".utf8)), as: UTF8.self)
        #expect(text == "a.b: 4242\nnote: \(LaunchFront.note)\n")
        let json = try #require(JSONSerialization.jsonObject(with: LaunchFront.noted(Data(#"{"info":{"outcome":"success"},"result":{"process":{"processIdentifier":7}}}"#.utf8))) as? [String: Any])
        #expect(json["note"] as? String == LaunchFront.note && (json["result"] as? [String: Any]) != nil)
        // The note states the limit and the option, and names no device.
        #expect(LaunchFront.note.contains("--wait-front") && !LaunchFront.note.contains("iPhone") && !LaunchFront.note.contains("simulator"))
        #expect(LaunchFront.launchedPID(Data("a.b: 4242\n".utf8), bundle: "a.b") == 4242)
        #expect(LaunchFront.launchedPID(Data(#"{"result":{"process":{"processIdentifier":7}}}"#.utf8), bundle: "a.b") == 7)
        #expect(LaunchFront.launchedPID(Data("other: 1\n".utf8), bundle: "a.b") == nil)
    }

    /// A clock whose sleeps end at once at their deadline: the wait's bound
    /// is reached by its own polls, with no wall-clock time.
    final class SteppingClock: Clock, @unchecked Sendable {
        private let lock = NSLock()
        private var offset: Duration = .zero
        var now: ManualTestClock.Instant { lock.withLock { ManualTestClock.Instant(offset: offset) } }
        var minimumResolution: Duration { .zero }
        func sleep(until deadline: ManualTestClock.Instant, tolerance: Duration?) async throws {
            lock.withLock { offset = max(offset, deadline.offset) }
        }
    }

    private func frontWait(_ looks: [Result<LaunchFront.Look, CommandFailure>], seconds: String? = "2",
                           launch: String = "a.b: 4242\n") async throws -> (output: CommandOutput, receipt: [String: Any], calls: Int) {
        var remaining = looks, calls = 0
        let output = try await LaunchFront(seconds: seconds).run(launch: Data(launch.utf8), platform: .simulator, device: "D", bundle: "a.b", look: { pid in
            #expect(pid == 4242)
            calls += 1
            let next = remaining.count > 1 ? remaining.removeFirst() : remaining[0]
            return try next.get()
        }, clock: SteppingClock())
        return (output, try #require(JSONSerialization.jsonObject(with: output.data) as? [String: Any]), calls)
    }

    @Test func theFrontWaitReportsWhetherAndWhenTheAppCameToTheFront() async throws {
        let springBoard = LaunchFront.Look(pid: 100, selection: "frontmost-or-centre-hit", inFront: false)
        let probe = LaunchFront.Look(pid: 4242, selection: "frontmost-or-centre-hit", inFront: true)
        // In front at the first look.
        let atOnce = try await frontWait([.success(probe)])
        #expect(atOnce.output.exitCode == 0 && atOnce.receipt["status"] as? String == "in-front" && atOnce.calls == 1)
        let front = try #require(atOnce.receipt["front"] as? [String: Any])
        #expect(front["inFront"] as? Bool == true && front["polls"] as? Int == 1 && front["elapsedSeconds"] as? Double == 0)
        #expect(atOnce.receipt["pid"] as? Int == 4242 && atOnce.receipt["launch"] as? String == "a.b: 4242\n")
        // After two looks at another process, half a second apart.
        let later = try await frontWait([.success(springBoard), .success(springBoard), .success(probe)])
        let laterFront = try #require(later.receipt["front"] as? [String: Any])
        #expect(later.output.exitCode == 0 && laterFront["polls"] as? Int == 3 && laterFront["elapsedSeconds"] as? Double == 1)
        #expect(laterFront["processesObserved"] as? [Int] == [100, 4242])
        // Never: the bound ends it as wait's timeout does, the app launched.
        let never = try await frontWait([.success(springBoard)])
        let neverFront = try #require(never.receipt["front"] as? [String: Any])
        #expect(never.output.exitCode == 124 && never.receipt["status"] as? String == "timed-out")
        #expect(neverFront["inFront"] as? Bool == false && neverFront["elapsedSeconds"] as? Double == 2 && neverFront["polls"] as? Int == 5)
        #expect((neverFront["reason"] as? String)?.contains("The app was launched.") == true)
    }

    @Test func aFrontWaitThatCannotLookSaysSoWithoutFailingTheLaunch() async throws {
        let refused = CommandFailure(.deviceNotReady, "The tool's own tunnel is unavailable.", inputSent: .none)
        let unknown = try await frontWait([.failure(refused)])
        #expect(unknown.output.exitCode == 1 && unknown.receipt["status"] as? String == "front-unknown" && unknown.calls == 1)
        let front = try #require(unknown.receipt["front"] as? [String: Any])
        #expect((front["reason"] as? String)?.hasSuffix(refused.description) == true && front["inFront"] as? Bool == false)
        // No process ID in the launch's output: nothing to look for.
        let noPID = try await frontWait([.failure(refused)], launch: "")
        #expect(noPID.output.exitCode == 1 && noPID.calls == 0 && noPID.receipt["pid"] is NSNull)
    }

    @Test func physicalTerminateByBundleResolvesItsOneProcess() throws {
        let tool = try DeviceOperation(Target(platform: .physical, identifier: "fixture-phone"), "terminate", ["com.example.app"])
        #expect(tool.bundleToResolve == "com.example.app")
        #expect(tool.command.arguments.contains(DeviceCommand.resolvedPIDPlaceholder))
        let byPID = try DeviceOperation(Target(platform: .physical, identifier: "fixture-phone"), "terminate", ["42"])
        #expect(byPID.bundleToResolve == nil)
        let onSimulator = try DeviceOperation(Target(platform: .simulator, identifier: simulator), "terminate", ["com.example.app"])
        #expect(onSimulator.bundleToResolve == nil && onSimulator.command.arguments == ["simctl", "terminate", simulator, "com.example.app"])
        #expect(throws: CommandFailure.self) { try DeviceOperation(Target(platform: .physical, identifier: "fixture-phone"), "terminate", ["0"]) }

        let apps = Data(#"{"result":{"apps":[{"bundleIdentifier":"com.example.app","url":"file:///private/var/containers/Bundle/Application/X/App.app/"}]}}"#.utf8)
        func processes(_ paths: [(Int, String)]) -> Data {
            let list = paths.map { #"{"processIdentifier":\#($0.0),"executable":"file://\#($0.1)"}"# }.joined(separator: ",")
            return Data(#"{"result":{"runningProcesses":[\#(list)]}}"#.utf8)
        }
        let main = "/var/containers/Bundle/Application/X/App.app/App"
        let widget = "/var/containers/Bundle/Application/X/App.app/PlugIns/W.appex/W"
        #expect(try RunningApp.pid(of: "com.example.app", apps: apps, processes: processes([(7, "/usr/libexec/x"), (42, main), (43, widget)])) == 42)
        let none = try #require(throws: CommandFailure.self) { try RunningApp.pid(of: "com.example.app", apps: apps, processes: processes([(43, widget)])) }
        #expect(none.description.contains("is not running") && none.inputSent == .none)
        let two = try #require(throws: CommandFailure.self) { try RunningApp.pid(of: "com.example.app", apps: apps, processes: processes([(42, main), (44, main)])) }
        #expect(two.description.contains("PIDs 42, 44"))
        #expect(throws: CommandFailure.self) { try RunningApp.pid(of: "com.other.app", apps: apps, processes: processes([(42, main)])) }
    }

    func failure(_ args: [String], dryRun: Bool) async -> String? {
        await commandFailure(args, dryRun: dryRun).map { String(describing: $0) }
    }

    func commandFailure(_ args: [String], dryRun: Bool) async -> (any Error)? {
        let service = CommandService(readinessQuery: { _ in Issue.record("Removed route queried a device"); return Data() })
        do {
            _ = try await service.run(args, dryRun: dryRun)
            return nil
        } catch {
            return error
        }
    }

    /// Each command with the target inserted after the operation name.
    @Test(arguments: [["tap", "10", "10"], ["tap", "--", "--help", "0.5"], ["swipe", "0", "0", "10", "10", "1"],
                      ["drag", "0", "0", "10", "10", "1"], ["tree", "--pid", "0"], ["press", "--id", ""],
                      ["type", "a→b"], ["button", "power"], ["key", "f13"]])
    func invalidSimulatorInputFailsAsUsageWithoutAPlan(_ command: [String]) async throws {
        func targeted(_ simulator: String) -> [String] { [command[0], "--simulator", simulator] + command.dropFirst() }
        for dryRun in [false, true] {
            let message = try #require(await failure(targeted(simulator), dryRun: dryRun))
            #expect(!message.lowercased().contains("axe") && !message.contains("not available"))
            // 'booted' is a name: refused when it runs, as no simulator has it,
            // and planned as a name, so the dry run fails as the UUID's does.
            let alias = try #require(await withSimulators { await failure(targeted("booted"), dryRun: dryRun) })
            #expect(dryRun ? alias == message : alias.hasPrefix("No available simulator is named \"booted\""))
        }
    }

    /// Removed operations are not commands: the parser refuses them as usage errors.
    @Test(arguments: [["hid-info"], ["ax-snapshot"], ["ax-snapshot", "tmp/fixture.plist"]])
    func removedPhysicalObservationsAreUnknownCommands(_ operands: [String]) async throws {
        for dryRun in [false, true] {
            let error = try #require(await commandFailure(operands + ["--device", "fixture"], dryRun: dryRun) as? CommandFailure)
            #expect(error.code == .usage && error.inputSent == .none)
        }
    }

    // The retired helper's `physical <UDID> logs <seconds> [pid]` form is not
    // in the grammar (logs takes options only).
    @Test(arguments: [["logs", "30"], ["logs", "1", "123"]])
    func physicalLogsOperandsAreUsageErrors(_ command: [String]) async throws {
        for dryRun in [false, true] {
            let error = try #require(await commandFailure(command + ["--device", "fixture"], dryRun: dryRun) as? CommandFailure)
            #expect(error.code == .usage && error.inputSent == .none)
        }
    }

    @Test func physicalLogsPlanTheRelayAndStreamOnly() async throws {
        let output = try await CommandService(readinessQuery: { _ in Issue.record("Dry run queried a device"); return Data() })
            .run(["logs", "--seconds", "5", "--bundle", "com.example.probe", "--level", "debug", "--device", "fixture"], dryRun: true)
        let plan = try #require(JSONSerialization.jsonObject(with: output.data) as? [String: Any])
        #expect(plan["backend"] as? String == "os-trace-relay" && plan["platform"] as? String == "physical")
        #expect(plan["service"] as? String == OSTraceRelay.service && plan["readOnly"] as? Bool == true)
        #expect((plan["targetResolution"] as? [String: Any])?["bundles"] as? [String] == ["com.example.probe"])
        for stored in [["--last", "30"], ["--start", "2026-11-20T10:00:00Z"]] {
            await #expect { _ = try await CommandService().run(["logs"] + stored + ["--pid", "1", "--device", "fixture"], dryRun: true) } throws: {
                ($0 as? CommandFailure)?.code == .usage && ($0 as? CommandFailure)?.description.contains("--seconds") == true
            }
        }
    }

    @Test func pairingCommandsAreNoLongerRecognised() async throws {
        for args in [["pair", "wifi", "phone.local", "1234", "tmp/phone.pairing.plist"],
                     ["--pairing-file", "tmp/phone.pairing.plist", "tap", "0", "1", "--device", "fixture"]] {
            for dryRun in [false, true] {
                let error = try #require(await commandFailure(args, dryRun: dryRun) as? CommandFailure)
                #expect(error.code == .usage && error.inputSent == .none, "\(args)")
            }
        }
    }

    @Test func thereIsNoPhysicalBackendOption() async throws {
        for args in [["button", "home", "--physical-backend", "idevice", "--device", "fixture"],
                     ["button", "home", "--physical-backend", "coredevice", "--device", "fixture"]] {
            for dryRun in [false, true] {
                let error = try #require(await commandFailure(args, dryRun: dryRun) as? CommandFailure)
                #expect(error.code == .usage && error.inputSent == .none)
            }
        }
        let input = try #require(try physicalInput(["button", "home", "--device", "fixture"]))
        #expect(input.operation == "button" && input.operands == ["home"])
    }

    @Test func remainingDeviceCommandDryRunsPlanOnlyAppleTools() async throws {
        let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried device"); return Data() })
        for args in [["apps", "--device", "fixture"], ["screenshot", "tmp/x.png", "--device", "fixture"],
                     ["reports", "list", "--device", "fixture"], ["boot", "--simulator", simulator], ["screenshot", "tmp/x.png", "--simulator", simulator]] {
            let output = try await service.run(args, dryRun: true)
            let plan = try #require(try JSONSerialization.jsonObject(with: output.data) as? [String: Any])
            #expect(plan["executable"] as? String == "/usr/bin/xcrun")
            // A simulator screenshot also says how its display is chosen at run time.
            let simulatorCapture = args.first == "screenshot" && args.contains("--simulator")
            #expect(Set(plan.keys) == (simulatorCapture ? ["executable", "arguments", "display"] : ["executable", "arguments"]))
        }
    }

    @Test func emptySimctlOutputBecomesAReceiptOfWhatWasSent() throws {
        for (operation, operands) in [("boot", []), ("shutdown", []), ("reboot", []), ("terminate", ["com.example.app"]),
                                      ("install", ["tmp/App.app"]), ("uninstall", ["com.example.app"]),
                                      ("open-url", ["https://example.com"])] as [(String, [String])] {
            let plan = try DeviceCommand.plan(physical: false, device: simulator, operation: operation, operands: operands)
            for output in [Data(), Data("\n".utf8)] {
                let data = try #require(try SimctlReceipt.receipt(for: output, operation: operation, device: simulator,
                                                                  executable: plan.executable, arguments: plan.arguments))
                let receipt = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
                #expect(Set(receipt.keys) == ["operation", "platform", "device", "executable", "arguments", "exitCode", "stdout", "verified", "note"])
                #expect(receipt["operation"] as? String == operation)
                #expect(receipt["platform"] as? String == "simulator")
                #expect(receipt["device"] as? String == simulator)
                #expect(receipt["executable"] as? String == "/usr/bin/xcrun")
                #expect(receipt["arguments"] as? [String] == plan.arguments)
                #expect(receipt["exitCode"] as? Int == 0)
                #expect(receipt["stdout"] as? String == "")
                #expect(receipt["verified"] as? Bool == false)
                // It claims no effect it did not read.
                let note = try #require(receipt["note"] as? String)
                for claim in ["booted", "shut down", "rebooted", "terminated", "installed", "uninstalled", "opened"] {
                    #expect(!note.contains(claim))
                }
            }
        }
    }

    @Test func printedSimctlOutputAndDevicectlOutputAreLeftAsTheyAre() throws {
        // simctl's launch prints `bundle: pid`; LaunchFront annotates it.
        let launch = try DeviceCommand.plan(physical: false, device: simulator, operation: "launch", operands: ["com.example.app"])
        #expect(try SimctlReceipt.receipt(for: Data("com.example.app: 4242\n".utf8), operation: "launch", device: simulator,
                                          executable: launch.executable, arguments: launch.arguments) == nil)
        let physical = try DeviceCommand.plan(physical: true, device: "fixture-phone", operation: "reboot")
        #expect(try SimctlReceipt.receipt(for: Data(), operation: "reboot", device: "fixture-phone",
                                          executable: physical.executable, arguments: physical.arguments) == nil)
    }
}
