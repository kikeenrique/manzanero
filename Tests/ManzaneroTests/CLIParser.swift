import Foundation
import MCP
import Testing
@testable import Manzanero

struct CLIParserTests {
    static let device = "00008110-000A11112222801E"
    static let simulator = "11111111-2222-3333-4444-555555555555"
    /// The smallest valid sequence: the parser's request validates it.
    static let gesture = #"{"frames":[{"ms":0,"touches":[{"id":0,"x":0.5,"y":0.5}]},{"ms":60,"touches":[]}]}"#

    private func invocation(_ arguments: [String], environment: [String: String] = [:]) throws -> CLIInvocation {
        guard case .run(let invocation) = try CLI.parse(arguments, environment: environment) else {
            throw CommandFailure(.internal, "not an operation", inputSent: .none)
        }
        return invocation
    }

    private func usageFailure(_ arguments: [String], environment: [String: String] = [:]) throws -> CommandFailure {
        try #require(throws: CommandFailure.self) { try CLI.parse(arguments, environment: environment) }
    }

    /// Every command's documented forms, and the request the command service
    /// runs, as `summary` renders it.
    static let forms: [([String], [String])] = [
        (["tap", "0.5", "0.45", "--device", device], ["physical", device, "tap", "0.5", "0.45"]),
        (["tap", "--simulator", simulator, "0.5", "0.45"], ["simulator", simulator, "tap", "0.5", "0.45"]),
        (["long-press", "0.5", "0.5", "1.2", "--device", device], ["physical", device, "long-press", "0.5", "0.5", "1.2"]),
        (["swipe", "0.5", "0.8", "0.5", "0.2", "0.3", "--simulator", simulator], ["simulator", simulator, "swipe", "0.5", "0.8", "0.5", "0.2", "0.3"]),
        (["drag", "0.5", "0.8", "0.5", "0.2", "0.3", "--device", device], ["physical", device, "drag", "0.5", "0.8", "0.5", "0.2", "0.3"]),
        // The duration is optional: 0.5 s when it is left out.
        (["drag", "0.5", "0.8", "0.5", "0.2", "--device", device], ["physical", device, "drag", "0.5", "0.8", "0.5", "0.2", "0.5"]),
        (["swipe", "0.5", "0.8", "0.5", "0.2", "--simulator", simulator], ["simulator", simulator, "swipe", "0.5", "0.8", "0.5", "0.2", "0.5"]),
        (["pinch", "0.5", "0.5", "0.2", "0.6", "0.5", "--device", device], ["physical", device, "pinch", "0.5", "0.5", "0.2", "0.6", "0.5"]),
        (["multi-tap", "0.3", "0.4", "0.6", "0.4", "--simulator", simulator], ["simulator", simulator, "multi-tap", "0.3", "0.4", "0.6", "0.4"]),
        (["multi-drag", "0.5", "0.3", "0.6", "0.3", "0.4", "0.7", "0.6", "0.7", "0.4", "--device", device],
         ["physical", device, "multi-drag", "0.5", "0.3", "0.6", "0.3", "0.4", "0.7", "0.6", "0.7", "0.4"]),
        (["gesture", gesture, "--device", device], ["physical", device, "gesture", gesture]),
        (["button", "home", "--simulator", simulator], ["simulator", simulator, "button", "home"]),
        (["key", "return", "--device", device], ["physical", device, "key", "return"]),
        (["key", "A", "--modifier", "command", "--modifier", "shift", "--simulator", simulator], ["simulator", simulator, "key", "a", "shift", "command"]),
        (["key", "f5", "--modifier", "Control", "--device", device], ["physical", device, "key", "f5", "control"]),
        (["type", "Hello", "--device", device], ["physical", device, "type", "Hello", "us"]),
        (["type", "--layout", "Spanish - ISO", "año", "--simulator", simulator], ["simulator", simulator, "type", "año", "spanish-iso"]),
        (["detect-layout", "--id", "probe.text.field", "--device", device], ["physical", device, "detect-layout", "--id", "probe.text.field"]),
        (["paste", "mañana", "--device", device], ["physical", device, "paste", "mañana"]),
        (["wake", "--device", device], ["physical", device, "wake"]),
        (["wake", "--no-dismiss", "--device", device], ["physical", device, "wake", "--no-dismiss"]),
        (["tree", "--device", device], ["physical", device, "tree", "--max-nodes", "512"]),
        (["tree", "--pid", "42", "--simulator", simulator], ["simulator", simulator, "tree", "42", "--max-nodes", "512"]),
        (["tree", "--max-nodes", "2048", "--device", device], ["physical", device, "tree", "--max-nodes", "2048"]),
        (["press", "--id", "probe.button", "--device", device], ["physical", device, "press-id", "probe.button"]),
        (["press", "--label", "General", "--pid", "7", "--simulator", simulator], ["simulator", simulator, "press-label", "7", "General"]),
        (["press", "--label", "Username", "--index", "2", "--device", device], ["physical", device, "press-label", "Username", "--index", "2"]),
        (["scroll", "--label", "Row", "--pid", "7", "--index", "3", "--simulator", simulator], ["simulator", simulator, "scroll-label", "7", "Row", "--index", "3"]),
        (["set-value", "--label", "Username", "--index", "2", "tom", "--device", device], ["physical", device, "set-value-label", "Username", "tom", "--index", "2"]),
        (["wait", "--label", "Done", "--index", "2", "--until", "gone", "--device", device], ["physical", device, "wait-label", "Done", "--index", "2", "--until", "gone"]),
        (["scroll", "--label", "Row", "--device", device], ["physical", device, "scroll-label", "Row"]),
        (["scroll", "--id", "row", "--pid", "7", "--device", device], ["physical", device, "scroll-id", "7", "row"]),
        (["wait", "--id", "probe.summary", "--until", "gone", "--timeout", "5", "--simulator", simulator],
         ["simulator", simulator, "wait-id", "probe.summary", "--until", "gone", "--timeout", "5"]),
        (["wait", "--label", "Done", "--pid", "9", "--until", "value", "--value", "Ready", "--interval", "1", "--timeout", "2", "--device", device],
         ["physical", device, "wait-label", "9", "Done", "--until", "value", "--value", "Ready", "--timeout", "2", "--interval", "1"]),
        (["set-value", "--id", "field", "mañana 🚀", "--simulator", simulator], ["simulator", simulator, "set-value-id", "field", "mañana 🚀"]),
        (["set-value", "--label", "Field", "--pid", "7", "中", "--device", device], ["physical", device, "set-value-label", "7", "Field", "中"]),
        (["screenshot", "tmp/a.png", "--device", device], ["physical", device, "screenshot", "tmp/a.png"]),
        (["screen", "--simulator", simulator], ["simulator", simulator, "screen"]),
        (["screen", "ocr", "--device", device], ["physical", device, "screen", "ocr"]),
        (["record", "tmp/a.mp4", "5", "--device", device], ["physical", device, "record", "tmp/a.mp4", "5"]),
        (["record", "tmp/a.mp4", "5", "hevc", "--backend", "coredevice", "--device", device],
         ["physical", device, "record", "tmp/a.mp4", "5", "hevc", "--backend", "coredevice"]),
        (["frames", "tmp/f", "--device", device], ["physical", device, "frames", "tmp/f"]),
        (["frames", "tmp/f", "--count", "5", "--seconds", "2", "--interval", "250", "--overwrite", "--device", device],
         ["physical", device, "frames", "tmp/f", "--count", "5", "--seconds", "2", "--interval", "250", "--overwrite"]),
        (["apps", "--simulator", simulator], ["simulator", simulator, "apps"]),
        (["launch", "com.example.app", "--device", device], ["physical", device, "launch", "com.example.app"]),
        (["terminate", "123", "--device", device], ["physical", device, "terminate", "123"]),
        (["install", "tmp/App.app", "--simulator", simulator], ["simulator", simulator, "install", "tmp/App.app"]),
        (["uninstall", "com.example.app", "--simulator", simulator], ["simulator", simulator, "uninstall", "com.example.app"]),
        (["open-url", "https://example.com", "--device", device], ["physical", device, "open-url", "https://example.com"]),
        (["files", "list", "com.example.app", ".", "--device", device], ["physical", device, "files", "com.example.app", "."]),
        (["files", "pull", "com.example.app", "Documents/a", "tmp/a", "--device", device], ["physical", device, "pull", "com.example.app", "Documents/a", "tmp/a"]),
        (["files", "push", "com.example.app", "tmp/a", "Documents/a", "--device", device], ["physical", device, "push", "com.example.app", "tmp/a", "Documents/a"]),
        (["reports", "list", "--device", device], ["physical", device, "reports"]),
        (["reports", "list", "Retired", "--device", device], ["physical", device, "reports", "Retired"]),
        (["reports", "get", "a.ips", "tmp/a.ips", "--device", device], ["physical", device, "report", "a.ips", "tmp/a.ips"]),
        (["build-run", "App.xcodeproj", "App", "--simulator", simulator], ["simulator", simulator, "build-run", "App.xcodeproj", "App"]),
        (["build-run", "App.xcworkspace", "App", "--configuration", "Release", "--app-target", "App", "--allow-provisioning-updates",
          "--allow-device-registration", "--device", device],
         ["physical", device, "build-run", "App.xcworkspace", "App", "--configuration", "Release", "--app-target", "App",
          "--allow-provisioning-updates", "--allow-device-registration"]),
        (["logs", "--seconds", "10", "--bundle", "com.example.app", "--level", "debug", "--simulator", simulator],
         ["simulator", simulator, "logs", "--seconds", "10", "--bundle", "com.example.app", "--level", "debug"]),
        (["logs", "--start", "2026-01-01T00:00:00Z", "--end", "2026-01-01T00:01:00Z", "--process", "App", "--subsystem", "s", "--category", "c",
          "--max-entries", "5", "--max-bytes", "2048", "--output", "tmp/a.ndjson", "--simulator", simulator],
         ["simulator", simulator, "logs", "--start", "2026-01-01T00:00:00Z", "--end", "2026-01-01T00:01:00Z", "--process", "App", "--subsystem", "s",
          "--category", "c", "--max-entries", "5", "--max-bytes", "2048", "--output", "tmp/a.ndjson"]),
        (["logs", "--last", "60", "--pid", "42", "--simulator", simulator], ["simulator", simulator, "logs", "--last", "60", "--pid", "42"]),
        (["console", "com.example.app", "--seconds", "5", "--device", device], ["physical", device, "console", "com.example.app", "--seconds", "5"]),
        (["console", "com.example.app", "--seconds", "5", "--max-bytes", "2048", "--os-log", "--terminate", "--simulator", simulator, "--", "-flag", "--x"],
         ["simulator", simulator, "console", "com.example.app", "--seconds", "5", "--max-bytes", "2048", "--os-log", "--terminate", "--", "-flag", "--x"]),
        (["last-crash", "--bundle", "com.example.app", "--device", device], ["physical", device, "last-crash", "--bundle", "com.example.app"]),
        (["last-crash", "--process", "App", "--since", "2026-01-01T00:00:00Z", "--download", "tmp", "--simulator", simulator],
         ["simulator", simulator, "last-crash", "--process", "App", "--since", "2026-01-01T00:00:00Z", "--download", "tmp"]),
        (["devices"], ["devices", "physical"]),
        (["devices", "--simulators"], ["devices", "simulators"]),
        (["devices", "--simulators", "--booted", "--name", "phone"], ["devices", "simulators", "--booted", "--name", "phone"]),
        (["details", "--device", device], ["physical", device, "details"]),
        (["processes", "--device", device], ["physical", device, "processes"]),
        (["readiness", "--device", device], ["physical", device, "readiness"]),
        (["battery", "--device", device], ["physical", device, "battery"]),
        (["storage", "--device", device], ["physical", device, "storage"]),
        (["diagnostics", "battery", "--device", device], ["physical", device, "diagnostics-battery"]),
        (["media-status", "--device", device], ["physical", device, "media-status"]),
        (["web", "pages", "--simulator", simulator], ["simulator", simulator, "web-pages"]),
        (["web", "read", "com.apple.mobilesafari", "--simulator", simulator], ["simulator", simulator, "web-read", "com.apple.mobilesafari"]),
        (["web", "read", "4242", "3", "--simulator", simulator], ["simulator", simulator, "web-read", "4242", "3"]),
        (["boot", "--simulator", simulator], ["simulator", simulator, "boot"]),
        (["shutdown", "--simulator", simulator], ["simulator", simulator, "shutdown"]),
        (["handoff", "Approve the prompt", "--simulator", simulator], ["simulator", simulator, "handoff", "Approve the prompt"]),
        (["handoff", "Approve the prompt", "60", "--device", device], ["physical", device, "handoff", "Approve the prompt", "60"]),
        (["doctor"], ["doctor"]),
        (["keyboard-layouts"], ["keyboard-layouts"]),
        (["ocr", "tmp/a.png"], ["ocr", "tmp/a.png"]),
        (["decode-ax-archive", "tmp/a.plist"], ["decode-ax-archive", "tmp/a.plist"]),
    ]

    @Test(arguments: forms)
    func everyCommandParsesItsDocumentedForm(_ arguments: [String], _ expected: [String]) throws {
        let parsed = try invocation(arguments)
        if case .tool = parsed.request {
            #expect(parsed.request == (try toolRequest(expected)))
        } else {
            #expect(summary(parsed.request) == expected)
        }
        #expect(!parsed.dryRun && parsed.errorFormat == nil)
    }

    @Test func commandsCoverEveryOperationOnce() {
        let names = Self.forms.map { ["files", "reports", "web", "diagnostics"].contains($0.0[0]) ? "\($0.0[0]) \($0.0[1])" : $0.0[0] }
        #expect(Set(names).count == 55)
    }

    @Test func dryRunAndErrorFormatAreAcceptedInAnyPosition() throws {
        let expected = ["physical", Self.device, "tap", "0.5", "0.5"]
        for arguments in [["--dry-run", "tap", "0.5", "0.5", "--device", Self.device],
                          ["tap", "--dry-run", "0.5", "0.5", "--device", Self.device],
                          ["tap", "0.5", "0.5", "--device", Self.device, "--dry-run"],
                          ["--error-format", "json", "--dry-run", "tap", "0.5", "0.5", "--device", Self.device]] {
            let parsed = try invocation(arguments)
            #expect(summary(parsed.request) == expected && parsed.dryRun, "\(arguments)")
        }
        #expect(try invocation(["tap", "0.5", "0.5", "--device", Self.device, "--error-format", "json"]).errorFormat == .json)
        #expect(try invocation(["files", "--dry-run", "list", "a.b", ".", "--device", Self.device]).dryRun)
    }

    @Test func anExplicitTargetWinsOverTheEnvironment() throws {
        let both = [Target.deviceVariable: Self.device, Target.simulatorVariable: Self.simulator]
        #expect(summary(try invocation(["tap", "0.5", "0.5", "--simulator", Self.simulator], environment: both).request)[0...1] == ["simulator", Self.simulator])
        #expect(summary(try invocation(["tree", "--device", "other"], environment: [Target.deviceVariable: Self.device]).request)[1] == "other")
        #expect(summary(try invocation(["tree"], environment: [Target.deviceVariable: Self.device]).request)[0...1] == ["physical", Self.device])
        #expect(summary(try invocation(["tree"], environment: [Target.simulatorVariable: Self.simulator]).request)[0...1] == ["simulator", Self.simulator])
        // An empty variable counts as unset.
        #expect(summary(try invocation(["tree"], environment: [Target.deviceVariable: "", Target.simulatorVariable: Self.simulator]).request)[0] == "simulator")
        let ambiguous = try usageFailure(["tree"], environment: both)
        #expect(ambiguous.description == "Both MANZANERO_DEVICE and MANZANERO_SIMULATOR are set; pass --device or --simulator to choose one.")
        let missing = try usageFailure(["tree"])
        #expect(missing.description.hasPrefix("Name a target: --device <UDID> or --simulator <UUID|name>"))
        let twice = try usageFailure(["tree", "--device", Self.device, "--simulator", Self.simulator])
        #expect(twice.description == "Give exactly one of --device or --simulator.")
        // Commands without a target ignore the variables.
        #expect(try invocation(["doctor"], environment: both).request == .doctor)
        #expect(try invocation(["keyboard-layouts"], environment: both).request == .keyboardLayouts)
    }

    // MARK: A simulator by name

    static let other = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
    static let third = "99999999-8888-7777-6666-555555555555"
    static let listing = [
        SimulatorListing(name: "phone", udid: simulator, state: "Booted", runtime: "iOS 27.2"),
        SimulatorListing(name: "twin", udid: other, state: "Shutdown", runtime: "iOS 27.2"),
        SimulatorListing(name: "twin", udid: third, state: "Booted", runtime: "iOS 26.6"),
        // A simulator whose name looks like a UUID: a UUID is never a name.
        SimulatorListing(name: other, udid: third, state: "Shutdown", runtime: "iOS 27.2"),
    ]

    @Test func aSimulatorNameThatOneSimulatorHasResolvesToItsUUID() throws {
        try withSimulators(Self.listing) {
            let parsed = try invocation(["tap", "0.5", "0.5", "--simulator", "phone"])
            #expect(summary(parsed.request)[0...1] == ["simulator", Self.simulator] && parsed.simulatorName == "phone")
            // The environment variable takes a name too.
            let fromEnvironment = try invocation(["tree"], environment: [Target.simulatorVariable: "phone"])
            #expect(summary(fromEnvironment.request)[0...1] == ["simulator", Self.simulator] && fromEnvironment.simulatorName == "phone")
            // A launch goes to simctl with the UUID, not the name simctl would resolve itself.
            guard case .tool(let launch) = try invocation(["launch", "a.b", "--simulator", "phone"]).request else { Issue.record("not a tool"); return }
            #expect(launch.command.arguments == ["simctl", "launch", Self.simulator, "a.b"])
        }
    }

    @Test func theListingIsReadFromSimctlsJSON() throws {
        let json = #"{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-27-2":[{"name":"phone","udid":"\#(Self.simulator)","state":"Booted"}],"com.apple.CoreSimulator.SimRuntime.watchOS-26-0":[{"name":"watch","udid":"\#(Self.other)","state":"Shutdown"}],"other":[{"udid":"x"}]}}"#
        #expect(try SimulatorListing.parse(Data(json.utf8)) == [
            SimulatorListing(name: "phone", udid: Self.simulator, state: "Booted", runtime: "iOS 27.2"),
            SimulatorListing(name: "watch", udid: Self.other, state: "Shutdown", runtime: "watchOS 26.0"),
        ])
        #expect(throws: CommandFailure.self) { try SimulatorListing.parse(Data("[]".utf8)) }
        #expect(SimulatorListing.runtimeName("com.apple.CoreSimulator.SimRuntime.xrOS-27-0") == "xrOS 27.0")
    }

    @Test func theSimulatorListIsFilteredByStateAndExactName() throws {
        let json = #"{"devices":{"r1":[{"name":"phone","state":"Booted","udid":"A"},{"name":"pad","state":"Shutdown","udid":"B"}],"r2":[{"name":"phone","state":"Shutdown","udid":"C"}]}}"#
        let data = Data(json.utf8)
        func udids(_ filter: SimulatorFilter) throws -> [String] {
            let root = try #require(JSONSerialization.jsonObject(with: try filter.apply(data)) as? [String: Any])
            let devices = try #require(root["devices"] as? [String: [[String: Any]]])
            return devices.keys.sorted().flatMap { devices[$0]!.compactMap { $0["udid"] as? String } }
        }
        // Without a filter the output is simctl's, byte for byte.
        #expect(try SimulatorFilter().apply(data) == data)
        #expect(try udids(SimulatorFilter(booted: true)) == ["A"])
        #expect(try udids(SimulatorFilter(name: "phone")) == ["A", "C"])
        #expect(try udids(SimulatorFilter(booted: true, name: "pad")) == [])
        // Exact, not a search: no prefix, no case folding.
        #expect(try udids(SimulatorFilter(name: "Phone")) == [] && udids(SimulatorFilter(name: "ph")) == [])
        let empty = try #require(JSONSerialization.jsonObject(with: try SimulatorFilter(name: "none").apply(data)) as? [String: Any])
        #expect((empty["devices"] as? [String: Any])?.isEmpty == true)
    }

    @Test func aSimulatorNameIsComparedExactlyAndNeverGuessed() throws {
        try withSimulators(Self.listing) {
            let several = try #require(throws: CommandFailure.self) { try CLI.parse(["tree", "--simulator", "twin"], environment: [:]) }
            #expect(several.code == .targetUnresolved && several.inputSent == .none)
            #expect(several.description == "2 available simulators are named \"twin\": twin (iOS 27.2, Shutdown, \(Self.other)); twin (iOS 26.6, Booted, \(Self.third)). Give the UUID of the one meant; nothing was sent.")
            for name in ["nowhere", "Phone", "phone "] {
                let none = try #require(throws: CommandFailure.self) { try CLI.parse(["tree", "--simulator", name], environment: [:]) }
                #expect(none.code == .targetUnresolved && none.inputSent == .none)
                #expect(none.description == "No available simulator is named \"\(name)\" (names are compared exactly, case and spaces included). See devices --simulators, or give the simulator's UUID; nothing was sent.")
            }
        }
    }

    @Test func aUUIDShapedValueIsTakenAsAUUIDWithoutALookup() throws {
        try SimulatorTarget.$listing.withValue({ throw CommandFailure(.internal, "listed", inputSent: .none) }) {
            let parsed = try invocation(["tree", "--simulator", Self.other])
            #expect(summary(parsed.request)[0...1] == ["simulator", Self.other] && parsed.simulatorName == nil)
        }
    }

    @Test func aDryRunPlansWithTheNameAndLooksNothingUp() async throws {
        try await SimulatorTarget.$listing.withValue({ throw CommandFailure(.internal, "listed", inputSent: .none) }) {
            let parsed = try invocation(["tree", "--simulator", "phone", "--dry-run"])
            #expect(summary(parsed.request)[1] == SimulatorTarget.placeholder && parsed.simulatorName == "phone")
            for output in [try await CommandService().run(["tree", "--simulator", "phone"], dryRun: true),
                           parsed.annotate(try await CommandService().execute(parsed.request, dryRun: true))] {
                let plan = try #require(JSONSerialization.jsonObject(with: output.data) as? [String: Any])
                #expect(plan["device"] as? String == "phone" && plan["simulatorName"] as? String == "phone")
                #expect(plan["simulatorResolution"] as? String == SimulatorTarget.resolution)
                #expect(!String(decoding: output.data, as: UTF8.self).contains(SimulatorTarget.placeholder))
            }
            // A batch's steps carry the name in the plan too.
            let batch = try await CommandService().run(["batch", #"[["tap","0.5","0.5"]]"#, "--simulator", "phone"], dryRun: true)
            let text = String(decoding: batch.data, as: UTF8.self)
            #expect(!text.contains(SimulatorTarget.placeholder) && text.contains("\"device\" : \"phone\""))
        }
    }

    @Test func aNameAndItsUUIDAreOneDeviceToBatchesLeasesQuarantineAndOrdering() throws {
        try withSimulators(Self.listing) {
            let byName = try invocation(["tap", "0.5", "0.5", "--simulator", "phone"]).request
            let byUUID = try invocation(["tap", "0.5", "0.5", "--simulator", Self.simulator]).request
            // The lease and the quarantine mark key on the request's device.
            #expect(byName == byUUID && byName.addressed?.device == Self.simulator)
            guard case .simulatorInput(let input) = byName else { Issue.record("not simulator input"); return }
            #expect(input.device == Self.simulator)
            guard case .clearQuarantine(let target) = try invocation(["clear-quarantine", "--simulator", "phone"]).request else { Issue.record("not clear-quarantine"); return }
            #expect(target.identifier == Self.simulator)
            guard case .batch(let batch) = try invocation(["batch", #"[["tap","0.5","0.5"],["tree"]]"#, "--simulator", "phone"]).request else { Issue.record("not batch"); return }
            #expect(batch.target.identifier == Self.simulator && batch.requests.allSatisfy { $0.addressed?.device == Self.simulator })
            guard case .handoff(let handoff) = try invocation(["handoff", "Approve", "--simulator", "phone"]).request else { Issue.record("not handoff"); return }
            #expect(handoff.device == Self.simulator)
            // MCP orders a name's calls with its UUID's.
            let lane = { (device: String) in MCPCallLane.of(.init(name: "tap", arguments: ["platform": "simulator", "device": .string(device), "x": 0.5, "y": 0.5])) }
            #expect(lane("phone") == lane(Self.simulator) && lane("phone") != .free)
        }
    }

    @Test func typingLayoutComesFromTheOptionThenTheEnvironment() throws {
        let environment = [KeyboardLayout.environmentVariable: "german"]
        let fromEnvironment = try invocation(["type", "ß", "--device", Self.device], environment: environment).request
        #expect(summary(fromEnvironment) == ["physical", Self.device, "type", "ß", "german"])
        let explicit = try invocation(["type", "ñ", "--layout", "spanish-iso", "--device", Self.device], environment: environment).request
        #expect(summary(explicit) == ["physical", Self.device, "type", "ñ", "spanish-iso"])
        let empty = try invocation(["type", "a", "--device", Self.device], environment: [KeyboardLayout.environmentVariable: ""]).request
        #expect(summary(empty) == ["physical", Self.device, "type", "a", "us"])
        // A character of the environment's layout is refused in the explicit one.
        let russian = [KeyboardLayout.environmentVariable: "russian"]
        #expect(summary(try invocation(["type", "ж", "--device", Self.device], environment: russian).request).last == "russian")
        let refused = try usageFailure(["type", "ж", "--layout", "us", "--device", Self.device], environment: russian)
        #expect(refused.description.hasPrefix("The us keyboard layout cannot type 'ж' (U+0436), character 1"))
        let unknown = try usageFailure(["type", "a", "--device", Self.device], environment: [KeyboardLayout.environmentVariable: "klingon"])
        #expect(unknown.description.contains("Unknown keyboard layout 'klingon'"))
    }

    @Test(arguments: ["press", "scroll", "wait"])
    func selectorsNeedExactlyOneOfIdOrLabel(_ command: String) throws {
        for arguments in [[command, "--device", Self.device], [command, "--id", "a", "--label", "b", "--device", Self.device],
                          [command, "--label", "b", "--with-value", "c", "--device", Self.device]] {
            let failure = try usageFailure(arguments)
            #expect(failure.description == "Give exactly one of --id, --label, --with-value or --handle.")
            #expect(failure.code == .usage && failure.inputSent == .none && failure.retry == .no)
        }
    }

    /// `--with-value` selects by the element's current value, for one with
    /// neither identifier nor label.
    @Test func aSelectorMayNameAnElementByItsValue() throws {
        func operation(_ arguments: [String]) throws -> [String] {
            guard case .physicalInput(let input) = try invocation(arguments).request else { return [] }
            return [input.operation] + input.operands
        }
        #expect(try operation(["press", "--with-value", "Buscar", "--device", Self.device]) == ["press-value", "Buscar"])
        #expect(try operation(["scroll", "--with-value", "Buscar", "--index", "2", "--device", Self.device]) == ["scroll-value", "Buscar", "--index", "2"])
        #expect(try operation(["set-value", "--with-value", "Buscar", "wifi", "--device", Self.device]) == ["set-value-value", "Buscar", "wifi"])
        #expect(try operation(["wait", "--with-value", "Buscar", "--until", "gone", "--device", Self.device]) == ["wait-value", "Buscar", "--until", "gone"])
        // The value may begin with dashes, like the other selectors.
        #expect(try operation(["press", "--with-value", "--x", "--device", Self.device]) == ["press-value", "--x"])
        for (name, by) in [("press-id", "identifier"), ("wait-label", "label"), ("set-value-value", "value"), ("set-value-id", "identifier")] {
            #expect(AccessibilitySelector.by(operation: name) == by)
        }
        let layout = try usageFailure(["detect-layout", "--with-value", "x", "--device", Self.device])
        #expect(layout.description.hasPrefix("detect-layout does not take --with-value"))
        let matched = try usageFailure(["detect-layout", "--id", "field", "--match", "contains", "--device", Self.device])
        #expect(matched.description.hasPrefix("detect-layout does not take --match"))
    }

    @Test func selectorIndexIsValidatedBeforeAnyDeviceQuery() throws {
        for command in ["press", "scroll", "wait"] {
            for index in ["0", "513", "two", "-1"] {
                let failure = try usageFailure([command, "--label", "Row", "--index=\(index)", "--device", Self.device])
                #expect(failure.description.contains("--index must be a whole number in 1...512") && failure.inputSent == .none)
            }
        }
        #expect(try usageFailure(["set-value", "--label", "Row", "--index", "0", "x", "--device", Self.device]).description.contains("--index must be"))
        // detect-layout takes it too, with the same bounds.
        guard case .detectLayout(let layout) = try invocation(["detect-layout", "--id", "field", "--index", "2", "--device", Self.device]).request else {
            Issue.record("not detect-layout"); return
        }
        #expect(layout.index == 2 && layout.indexOperands == ["--index", "2"] && layout.selector.json["index"] as? Int == 2)
        #expect(try usageFailure(["detect-layout", "--id", "field", "--index", "0", "--device", Self.device]).description.contains("--index must be"))
    }

    @Test func selectorValuesMayBeginWithDashes() throws {
        #expect(summary(try invocation(["press", "--label", "-x", "--device", Self.device]).request) == ["physical", Self.device, "press-label", "-x"])
        // The root's own options are read before the command's, so a value
        // that spells one of them is attached with '=' (as MCP always does).
        let attached = try invocation(["press", "--label=--dry-run", "--device", Self.device])
        #expect(summary(attached.request) == ["physical", Self.device, "press-label", "--dry-run"] && !attached.dryRun)
        #expect(summary(try invocation(["wait", "--id", "-x", "--value", "-1", "--device", Self.device]).request)
            == ["physical", Self.device, "wait-id", "-x", "--value", "-1"])
    }

    /// Swift Argument Parser keeps the last value of a repeated single-value
    /// option, where the hand-written parsers refused a repeat.
    @Test func aRepeatedOptionKeepsItsLastValue() throws {
        let logs = try invocation(["logs", "--seconds", "5", "--seconds", "6", "--pid", "1", "--simulator", Self.simulator])
        #expect(summary(logs.request) == ["simulator", Self.simulator, "logs", "--seconds", "6", "--pid", "1"])
        let build = try invocation(["build-run", "A.xcodeproj", "A", "--configuration", "Debug", "--configuration", "Release",
                                    "--allow-provisioning-updates", "--allow-provisioning-updates", "--device", Self.device])
        #expect(summary(build.request) == ["physical", Self.device, "build-run", "A.xcodeproj", "A", "--configuration", "Release",
                                           "--allow-provisioning-updates"])
    }

    @Test func operandsAfterTheTerminatorPassThroughUnchanged() throws {
        // A coordinate outside 0...1 reaches the operation's own validation.
        let tap = try usageFailure(["tap", "--device", Self.device, "--", "-0.1", "0.5"])
        #expect(tap.text == nil && tap.description == "Physical input coordinates must be normalized numbers from 0 to 1.")
        #expect(summary(try invocation(["type", "--simulator", Self.simulator, "--", "--help"]).request) == ["simulator", Self.simulator, "type", "--help", "us"])
        let console = try invocation(["console", "a.b", "--seconds", "1", "--device", Self.device, "--", "--dry-run", "-x", "plain"])
        #expect(summary(console.request) == ["physical", Self.device, "console", "a.b", "--seconds", "1", "--", "--dry-run", "-x", "plain"])
        #expect(!console.dryRun)
    }

    @Test(arguments: [
        ["frobnicate"],
        ["tap", "0.5", "--device", device],
        ["tap", "0.5", "0.5", "0.5", "--device", device],
        ["tap", "0.5", "0.5", "--device", device, "--frob"],
        ["tap", "-0.5", "0.5", "--device", device],
        ["record", "a.mp4", "--device", device],
        ["console", "a.b", "--device", device],
        ["devices", "physical"],
        // The filters are for simulators: physical devices are not filtered.
        ["devices", "--booted"],
        ["devices", "--name", "phone"],
        ["--error-format", "xml", "doctor"],
        ["physical", device, "tap", "0.5", "0.5"],
    ])
    func malformedCallsAreUsageErrorsThatExit64(_ arguments: [String]) throws {
        let failure = try usageFailure(arguments)
        #expect(failure.code == .usage && failure.inputSent == .none && failure.retry == .no && failure.action == nil)
        #expect(CommandFailure.exitCode(for: failure) == 64)
        let object = try #require(try JSONSerialization.jsonObject(with: ErrorFormat.json.render(failure)) as? [String: [String: Any]])
        #expect(object["error"]?["code"] as? String == "usage" && object["error"]?["inputSent"] as? String == "none")
        #expect(object["error"]?["message"] as? String == failure.description)
        // The text format adds the command's usage to the library's message.
        let text = String(decoding: ErrorFormat.text.render(failure), as: UTF8.self)
        #expect(text.hasPrefix("Error: ") || failure.text == nil)
    }

    @Test func domainFailuresKeepTheirExitCodes() {
        #expect(CommandFailure.exitCode(for: CommandFailure.usage("Physical input coordinates must be normalized numbers from 0 to 1.")) == 64)
        #expect(CommandFailure.exitCode(for: CommandFailure.unsupported("Unsupported simulator operation: details.")) == 1)
        #expect(CommandFailure.exitCode(for: CommandFailure(.deviceBusy, "busy", inputSent: .none)) == 1)
        #expect(CommandFailure.exitCode(for: CancellationError()) == 1)
    }

    @Test func helpVersionAndCompletionScriptsAreOutputs() throws {
        for arguments in [[], ["--help"], ["-h"], ["help"], ["tap", "--help"], ["help", "wait"], ["files"], ["files", "pull", "--help"],
                          ["--version"], ["--generate-completion-script", "zsh"]] {
            guard case .output(let text) = try CLI.parse(arguments, environment: [:]) else { Issue.record("\(arguments) is not output"); continue }
            #expect(!text.isEmpty, "\(arguments)")
        }
        guard case .output(let version) = try CLI.parse(["--version"], environment: [:]) else { return }
        #expect(version == "manzanero \(manzaneroVersion)")
        guard case .output(let root) = try CLI.parse(["--help"], environment: [:]) else { return }
        #expect(root.contains("Apple device tools for terminals and agents"))
        guard case .output(let wait) = try CLI.parse(["wait", "--help"], environment: [:]) else { return }
        #expect(wait.contains("--id <identifier>") && wait.contains("124"))
    }

    @Test func mcpServesAndRefusesADryRun() throws {
        guard case .serve = try CLI.parse(["mcp"], environment: [:]) else { Issue.record("mcp is not served"); return }
        #expect(try usageFailure(["mcp", "--dry-run"]).description == "--dry-run requires a physical or simulator command.")
        #expect(throws: CommandFailure.self) { try CLI.invocation(["mcp"]) }
    }

    /// MCP's command lines never take the target from the environment.
    @Test func toolInvocationsIgnoreTheEnvironmentTarget() throws {
        #expect(throws: CommandFailure.self) { try CLI.invocation(["tree"]) }
        #expect(summary(try CLI.invocation(["tree", "--device=\(Self.device)"]).request) == ["physical", Self.device, "tree", "--max-nodes", "512"])
    }
}

/// Runs `body` with `simulators` as the listing a simulator's name is
/// resolved against, so a test never reads this Mac's simulators.
func withSimulators<T>(_ simulators: [SimulatorListing] = [], _ body: () throws -> T) rethrows -> T {
    try SimulatorTarget.$listing.withValue({ simulators }, operation: body)
}

func withSimulators<T>(_ simulators: [SimulatorListing] = [], _ body: () async throws -> T) async rethrows -> T {
    try await SimulatorTarget.$listing.withValue({ simulators }, operation: body)
}
