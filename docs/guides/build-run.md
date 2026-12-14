# Build, install and launch an iOS app

`build-run` uses the selected Xcode to build an explicit project/workspace, choose one application product, install it and launch it on an iPhone or iPad, an Apple TV or an Apple Watch, or a simulator of one (the destination platform is the device's, step 3 below).

```sh
manzanero build-run 'My App.xcodeproj' 'My App' --simulator <UUID>
manzanero build-run 'My App.xcworkspace' 'My Scheme' --configuration Release --device <UDID>
manzanero build-run 'My App.xcworkspace' 'My Scheme' --app-target 'Main App' --simulator <UUID>
manzanero build-run 'My App.xcodeproj' 'My App' --allow-provisioning-updates --device <UDID>
manzanero build-run 'My App.xcodeproj' 'My App' --simulator <UUID> --dry-run
```

## Required inputs

The project/workspace must already exist, and a scheme is required. Configuration defaults to `Debug`; custom names are passed literally. If the scheme builds multiple apps, select one with `--app-target`.

Use an explicit physical hardware UDID or CoreDevice UUID, or a simulator UUID. Names and `booted` are rejected so Xcode's build destination and deployment target agree. Simulators must already be booted. Project generation, automatic scheme selection and folders are unsupported.

xcodebuild's `-destination id=` takes the identifier "as shown in the Devices window" (`man xcodebuild`), which for a physical device is the hardware UDID. When given a CoreDevice UUID, Build & Run first reads `devicectl device info details` for that device, checks that it reports the same UUID, and passes its hardware UDID to both xcodebuild invocations. If the UDID cannot be resolved it stops before building and asks for the hardware UDID. devicectl, which accepts either form, keeps the identifier you passed. Passing the hardware UDID avoids the extra query.

xcsift must be on PATH.

## Signing and provisioning (physical only)

By default, physical builds use the project's signing settings and only the certificates and provisioning profiles already on the Mac. Apple's developer services are not contacted. A new app, a new bundle identifier or a new device therefore fails to sign unless a matching development profile already exists.

One opt-in option changes that. **It lets Xcode act on your Apple developer account.**

| Option | Passes to `xcodebuild build` | Effect |
| --- | --- | --- |
| `--allow-provisioning-updates` | `-allowProvisioningUpdates` | xcodebuild talks to Apple's developer services with the account signed in under Xcode > Settings > Accounts. For automatically signed targets it may create and update certificates, app IDs and provisioning profiles; for manually signed targets it downloads missing or updated profiles. |
**The tool never registers a device with a team** (xcodebuild's `-allowProvisioningDeviceRegistration` is not passed, by the human owner's decision of 2026-12-02): registering adds the device to the team's device list, which counts against the team's yearly device limit, and that is the developer's own step. A device the team lacks is added from Xcode first (build and run there once, or Certificates, Identifiers & Profiles on the developer site); the signing failure's hint says so. `--allow-device-registration` existed until that date and is now refused as an unknown option.

The option applies only to the build, not to the build-settings query, and changes nothing else in the pipeline. It cannot choose a team: the project must set `DEVELOPMENT_TEAM`, and Xcode must have an account for that team. App Store Connect API keys (`-authenticationKey*`) are not exposed. It is rejected for simulator targets, which build without provisioning profiles. In MCP it is the optional boolean `allow_provisioning_updates` of `build_run`; an agent should ask before setting it.

## Execution

1. For a physical CoreDevice UUID, resolve the hardware UDID for xcodebuild's destination.
2. Query JSON build settings for the requested project, scheme, configuration and destination.
3. Resolve exactly one application target, its product path (`TARGET_BUILD_DIR`, which is `…/Build/Products/<configuration>-iphoneos` for an iPhone or `-appletvos` for an Apple TV) and bundle identifier. The destination is given to xcodebuild by its identifier alone, so the platform is the device's: an iPhone, an Apple TV, a watch, or a simulator of one. A device build is still refused for a simulator and a simulator build for a device.
4. Build into a new `tmp/build-run-<UUID>/` directory, adding the provisioning flags when requested.
5. Validate the app's Info.plist against its expected bundle ID, application package type and destination platform (`iPhoneOS` or `AppleTVOS` for a device, and so on for the other families).
6. Install it (`devicectl device install app` or `simctl install`), then launch with `--terminate-existing` (`--terminate-running-process` on a simulator), so a copy that is already running is stopped and the new build runs.

Build directories retain derived data, source-package state and raw `build.log`. Project scripts may write elsewhere according to their own configuration.

Every invocation uses an argument array. The merged Xcode log is passed to xcsift after build completion; diagnostics go to stderr. Xcode's exit status remains authoritative.

While xcodebuild runs, a progress line goes to stderr every 10 seconds, read from the log so far: the time, how many steps the log names (`SwiftCompile`, `CompileC`, `Ld`, `CodeSign`, `PhaseScriptExecution` and the others xcodebuild writes at the start of a line), and the latest with its file, such as `build-run: 40 s, 12 steps, now SwiftCompile ProbeTVVideo.swift`. A build shorter than 10 seconds prints none. `--build-timeout <seconds>` (30…7200; MCP `build_timeout_seconds`) stops xcodebuild at that deadline, before anything reaches the device, and fails as `timeout` naming the raw log so far; without it there is no deadline. Both since 2026-11-23; the deadline and the progress are unit-tested against a real process, and a `build-run` of the iOS probe on a simulator with `--build-timeout 900` built, installed and launched it in about 10 seconds, too quickly for a progress line. Devicectl options precede the app operand so they are not forwarded as app arguments.

## Results and failures

Success returns JSON with `status: launched`, bundle identifier, app path, build directory and backend launch result. `verified: false` means app UI/continued health has not been checked. Follow with a screenshot, tree or app-specific assertion.

A failed build or product validation stops before install. Failed install stops before launch. Failed launch can leave an already-installed app. No rollback is promised. A locked iPhone or iPad installs the app and refuses the launch (`FBSOpenApplicationErrorDomain` 7, "the device was not, or could not be, unlocked"), and a sleeping Apple TV refuses a launch too (CoreDevice error 10002): unlock or wake the device and `launch` the app, with no second build. `build-run` always launches, by the human owner's decision; `install` alone installs without launching.

When a physical build fails, Build & Run scans the raw log for known signing messages and appends the likely cause to the error, after the original message and raw log path: no development team, no Xcode account for the team, no development certificate, the device not registered or not in the profile, no matching profile, or a bundle identifier owned by another team. Where an option would help it names it, for example `rerun with --allow-provisioning-updates`. A log that matches none of these is reported unchanged. The hints are pattern matches on Xcode's wording and may miss reworded messages.

Dry-run returns the planned argument arrays without resolving an app, creating the build directory or querying a device: `buildSettingsArguments`, `buildArguments` (including any provisioning flags), and `installArguments`/`launchArguments` with placeholders for the app path and bundle identifier. Physical plans add a `provisioning` object stating which options are set and what they allow, and `destinationResolution` when a CoreDevice UUID will be resolved before the build.

## Verification and limits

Simulator project/Debug and workspace/Release flows were checked. On the iPhone 13 mini (Xcode 27.2, 27B52), with the [probe app](../internals/probe-app.md):

- The first `--allow-provisioning-updates` build failed at signing (no Xcode account, and the existing wildcard profile did not include the phone), and the appended hint named both causes.
- After the owner registered the phone with the team, the same command built, signed, installed and launched the app in about 12 seconds.
- Later, after an `uninstall`, a build without the option reinstalled and launched it with the existing profile.

CoreDevice UUID resolution has not been run on hardware; it was checked against `xcodebuild -help`, `man xcodebuild` and `devicectl help`, dry runs and unit tests. See [verification](../verification/iphone.md#touch-delivery-measured-with-the-probe-app).

SIGINT or SIGTERM (Ctrl-C) stops the command, as it does the others that own something: during the build `xcodebuild` is stopped with it, nothing is installed or launched, and the exit code is 130 or 143 with no receipt; the build directory and the log so far stay. Between the device steps the command ends at the next one: an install already under way finishes, and the launch after it is not sent ([record](../verification/iphone.md#build-run-interrupted-during-its-build-with-the-signal-scope-2026-11-29)). The stderr line says that: "Interrupted by SIGTERM; stopping build and run. A build under way is stopped; a device step under way (install or launch) finishes, and nothing after it is sent." Until 2026-11-30 it printed the input commands' line, about a release that `build-run` does not have.

Progress beyond the stderr line (MCP has no progress notifications for it), reuse of earlier build directories, automatic symbolication and crash monitoring are unfinished. MCP `build_run` shares these limits. See [verification](../verification/readme.md) and the [roadmap](../roadmap.md).

## Rules for changing this

- **`build-run` always launches** (the human owner's decision of 2026-12-10): do not add an option that stops after the install; `install` is the command that installs without launching. A sleeping Apple TV or a locked phone or iPad refuses the launch, not the install.
- **`build-run` is under the signal scope** (`CommandRequest.signalContext`, "build and run"): an interrupt stops `xcodebuild` through `ToolRunner`'s cancellation check and ends the command between its device steps (`Task.checkCancellation` before each), so an install under way finishes and the launch after it is not sent.
- When testing an interrupt of a command outside the scope from an agent's shell, send SIGTERM or start the command in the foreground: a background job of a non-interactive shell starts with SIGINT ignored, and a command without a handler of its own never sees it (lesson: `docs/contributing/lessons.md#build-and-run`).
- Build the probe, and run every device or simulator command, with Xcode 27.3 only ([development tasks](../contributing/development-tasks.md#rules-for-changing-this)).
