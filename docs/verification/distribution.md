# Verification: builds, releases and distribution

Local validation, the release rehearsals and the published betas. Part of the [verification record](readme.md).

## Current local validation

On 2026-11-18, after the deployment target moved to macOS 26.6, the suite passed 703 default Swift tests through xcsift with zero errors and warnings, and all 42 mise tasks validated; hosted CI last passed on the commit before that change, with 702 tests on macOS 27.0.1 and Xcode 27.2. The paragraphs below are earlier checkpoints.

The MCP startup and call-order checkpoint (2026-11-16) passed 663 default Swift tests through xcsift with zero errors/warnings, once normally and three times with `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`; the three MCP suites also passed 15 strict runs in a row; all 41 mise tasks validated. The implementation checkpoint before (typing in a named keyboard layout, 2026-11-16) passed 571 default Swift tests through xcsift with zero errors/warnings, normally and once with `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`, and all 41 mise tasks validated. The checkpoint before it (app logs, console and crashes, 2026-11-16) passed 516 default Swift tests through xcsift with zero errors/warnings, three times normally and three times with `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1` (one earlier strict run failed an existing streaming-runner wall-clock bound while new blocking tests shared the single pool thread; those suites now run on a dedicated thread); `mise run probe-app:test` passed 98; all 40 mise tasks validated; `mise run test:probe-touch <UDID> --dry-run` exited 0. Default tests are local regression checks, not hardware runs. Live checks are explicitly enabled and may have device effects.

Coverage includes argument validation, literal subprocess arguments, bounded output/deadlines/reaping, DTX/archive parsing, identity/geometry guards, report encoding, timing/cleanup attempts, MCP routing/lifetime and recording artifacts. It does not establish the Apple service's delivery, exact scheduling, device-side cleanup or broad device compatibility.

## The hardened-runtime check

**2026-11-25, night**, on the development Mac (macOS 27.2.1, Xcode 27.2), the new `check:hardened` task ([releasing](../contributing/releasing.md#the-hardened-runtime)).

| Step | Observed |
| --- | --- |
| `check:hardened` on the debug build (a copy signed ad hoc with `--options runtime`, `flags=0x10002(adhoc,runtime)`) | `--version` matched `Version.swift`; `doctor` loaded all 13 private-interface capabilities |
| The same with `--simulator` on `manzanero-research-phone`, three runs | Settings opened, then a `tree`, a `tap` and a two-second `record`, each time. On the Home Screen the `tree` had been refused (error 8, and error 18 with an unsigned build too), so the smoke test opens Settings first |
| `--signed` on a binary signed without the hardened runtime | Refused: "is not signed with the hardened runtime" |
| The table with AVConference's entry taken out, then restored | `InterfaceTableCoverageTests` failed on it; and `check:hardened` on the build made from it reported `native-recording` missing (1 of 13 capabilities) and failed |

A first version of the task failed now and then on a correct signature: `grep -q` in a pipe closed it early and, with `pipefail`, `codesign`'s broken pipe failed the check; the signature is now read whole before it is matched. The Developer ID path ran first the same night, in a release: `release:notarize` ran `check:hardened --signed` on the signed, notarized binary, and `doctor` loaded all 13 capabilities under the Developer ID signature before anything was published. GitHub's CI runner passed the commit check (`check:hardened` on its build) the same night.

## Distribution and privacy checkpoints

## Release rehearsal

**2026-11-18**, version 0.1.0-beta.1 as in `Version.swift`. Nothing was published and no tag exists.

| Step | Observed |
| --- | --- |
| On the Mac: `mise run package`, `mise run test:package`, `mise run release:formula kikeenrique/manzanero` | All passed: two byte-identical universal archives, ad hoc signed and not notarized; extraction, signatures, architectures, notices, symlink and CLI smoke; a formula with matching checksums, syntax OK; linkage to system libraries only |
| The owner pushed `main`; the ordinary CI run | Passed: build and 702 tests |
| The owner ran `gh workflow run release.yml --ref main` (run 44206257584) | `package` succeeded in 7 min 37 s (two release builds, 702 tests, packaging) and uploaded `beta-dist`; `publish` was skipped, as a manual run should. The workflow's first pass: its one earlier run had failed |
| The artifact, downloaded | `SHA256SUMS` and the formula agree, and the archive's own SHA-256 matches. Unpacked, the binary reports `manzanero 0.1.0-beta.1`, holds `x86_64` and `arm64`, is ad hoc signed, and has the commands of that commit |

The checksums of the CI archives differ from the Mac's local ones, as expected of separate builds; a published release takes CI's.

## First beta published

**2026-11-18, 00:49 UTC.** After the [audit and the small history rewrite](../contributing/public-readiness.md), the owner force-pushed `main`, CI passed on it (702 tests), and the owner ran `mise run release v0.1.0-beta.1` from his own terminal. A first attempt from inside an agent session created the local tag and failed at the push, because that shell has no access to the SSH key; the repeat reused the tag.

| Step | Observed |
| --- | --- |
| The tag's workflow run (44209986413) | `package` and `publish` both succeeded |
| The release | `v0.1.0-beta.1`, a prerelease, not a draft, with four assets: the two archives (6,901,207 bytes each), `SHA256SUMS` and `manzanero.rb` |
| The assets, downloaded | Both archives have the SHA-256 that `SHA256SUMS` and the formula give; unpacked, the binary reports `manzanero 0.1.0-beta.1` and holds `x86_64` and `arm64` |

The formula attached to this release fails `brew style` as shipped, with 5 `FormulaAudit/ComponentsOrder` offenses found when it was added to the tap: `url` and `sha256` inside a top-level `on_arm`/`on_intel`, and `depends_on` after them. The tap's copy wraps the two blocks in `on_macos` and puts `depends_on` first, with URLs and checksums unchanged. `release:formula` now generates that shape for later releases; `brew style` would not inspect the generated file outside a tap, so the new shape is checked only by `ruby -c` here and by the tap's own run on the same layout. Later: the generator's shape changed again to Apple silicon only, and that one passed `brew style` in the tap ([record](#the-taps-formula-apple-silicon-only)). The asset on the published release stays as it is, since releases are immutable.

## Second beta published

**2026-11-21, 00:22 UTC.** The human owner pushed `main`, CI passed on it, two manual runs of the release workflow built the archive without publishing (the first with 30 warnings from a Swift file prefix map, dropped before the second, which had none), and the human owner pushed the tag `v0.1.0-beta.2` from a terminal.

| Step | Observed |
| --- | --- |
| The tag's workflow run (44842753884) | Built, 805 tests passed, packaged and published |
| The release | `v0.1.0-beta.2`, a prerelease, not a draft, with three assets: one Apple silicon archive (3,675,533 bytes), `SHA256SUMS` and `manzanero.rb` |
| The assets, downloaded | The archive has the SHA-256 that `SHA256SUMS` and the formula give; unpacked, the binary reports `manzanero 0.1.0-beta.2`, holds `arm64` only with a deployment target of macOS 26.6, passes `codesign --verify --strict`, and carries no `/Users/` path |
| The formula | `url` for this tag's archive, `version "0.1.0-beta.2"`, `depends_on arch: :arm64`, `macos: :tahoe` and `xcode: ["27.0", :run]` |

The tap, the same night, done by the tap's own session and the human owner:

| Step | Observed |
| --- | --- |
| The formula in `kikeenrique/homebrew-tap` | Copied from the release unchanged: four lines differ from beta.1's (the URL's tag, `version`, `sha256`, the version in the test). `ruby -c` and `brew style` clean; committed as "Update manzanero to 0.1.0-beta.2" and pushed by the human owner |
| `brew update`, `brew upgrade kikeenrique/tap/manzanero` | Homebrew's clone of the tap at that commit; the Cellar holds only 0.1.0-beta.2, and the install receipt names that tap commit |
| `brew audit --strict --online kikeenrique/tap/manzanero` | No findings |
| `brew test`, and `manzanero --version` through the `bin` link | Both pass; `manzanero 0.1.0-beta.2` |
| The installed binary | Thin arm64, ad hoc signed, no team identifier; `com.apple.provenance` and no `com.apple.quarantine`. It ran at once, with no Gatekeeper block, as beta.1 did |

## Signing and notarization trial

2026-11-23, on the development Mac (macOS 27.2.1, Xcode 27.2), with `mise run package` and then `mise run release:notarize v0.1.0-beta.2 --local --no-publish` ([notarization](../contributing/releasing.md#notarization)); no release was changed.

- **Identity.** The keychain held two Developer ID Application certificates of one name and team (one from 2025, one issued that day); `codesign` refuses the name then, so the task takes the certificate's SHA-1 hash, set in `.env.local`. Signed with the newer one.
- **Signing.** The executable with the hardened runtime and a secure timestamp, the bundled Swift runtimes with a timestamp; `codesign --verify --strict` passed, and the executable's `Authority` is the Developer ID.
- **Notarization.** `notarytool submit --wait` through the keychain profile: `Accepted`, no issues in Apple's log, twice (the second run after the fix below).
- **Gatekeeper.** `syspolicy_check distribution` failed the first run with "Notary Ticket Missing": it demands a stapled ticket, which a bare executable cannot hold. `spctl --assess --type install` reported "Unnotarized Developer ID" for about five minutes after acceptance, then "Notarized Developer ID". The task now waits for that assessment, at most 15 minutes, instead of the staple check; on the second run it passed.
- **The archive.** Packed again, `test:package` passed on it (extraction, signatures, architecture, notices, the CLI through a Homebrew-style link).
- **The hardened runtime on devices**, with the signed binary from that archive: `doctor` listed every private interface available, as the unsigned debug build does; its one difference was the firewall entry, `no-rule` for the new executable's path. On `manzanero-research-phone` a `tap` reached the probe and `tree` read it. On the iPhone 13 mini, on its cable: `readiness`, `press --id probe.touch.reset` over the tool's own tunnel (`ownTunnelLink: cable`), a `tap` the probe counted, a `tree`, and a 5-second `record --backend coredevice` (94 H.264 frames) although the firewall had no rule for that path. No entitlement was needed.

## An install on a second Mac

2026-11-23, reported by the human owner: the tool was installed on a Mac other than the development one and works there. The beta's version, the install route and that Mac's macOS and Xcode versions were not recorded, nor which commands ran.

## Homebrew install from the tap

**2026-11-18, morning**, on the development Mac (Apple silicon, Homebrew 7.0.x), reported by the session working in the tap repository; the owner ran the install himself.

| Step | Observed |
| --- | --- |
| The formula in `kikeenrique/homebrew-tap`, in the adapted layout | `brew style`: no offenses. `brew audit --strict --online kikeenrique/tap/manzanero`: no findings |
| `brew install kikeenrique/tap/manzanero` | Succeeded: 27 files, 25.1 MB, the caveats shown |
| `brew test manzanero` | Passed |
| Through the installed `bin` symlink: `manzanero --version`, `manzanero --help` | `manzanero 0.1.0-beta.1`; the full command list. Exit 0 both |
| Gatekeeper | The binary ran at once, with no dialog. `com.apple.quarantine` is set nowhere in the installed files or on Homebrew's cached archive (only `com.apple.provenance`). `codesign -dv`: universal, `Signature=adhoc`, no team identifier. `spctl -a -t execute`: rejected, as expected of ad hoc, unnotarized code |

So a Homebrew install runs straight away, because Homebrew's download carries no quarantine and Gatekeeper then does not assess the binary at launch. An archive downloaded by hand in a browser would be quarantined, and `spctl` says it would be rejected; that path has not been tried. One Mac, the one that built nothing of this release but has Xcode and every development tool installed; a tester's clean Mac has not been tried.

## Apple silicon only, Xcode 27 and macOS 26.6

**2026-11-18.** The owner pointed out that the tool needs Xcode 27 or later, that Xcode 27 has no Intel build and that it needs macOS 26.6 or later, so v0.1.0-beta.1's x86_64 slice, its `on_intel` formula block and the "macOS 15+" in the manifest and guides described Macs the tool could never work on. On this Mac the selected Xcode 27.2's own executable holds `arm64` only. Changed for the next beta, and checked locally:

| Change | Observed |
| --- | --- |
| `Package.swift` deployment target 26.6, with the two `macOS 26` availability guards and the attributes removed | Build with no warnings; all tests pass; the debug executable's `LC_BUILD_VERSION` says `minos 26.6` |
| `doctor` gains a `Requirements` entry (Xcode 27, macOS 26.6, arm64) | `available` on this Mac; unit tests cover an older Xcode and macOS 26.5 (`unavailable`, exit 1) and an unreadable Xcode version (`unknown`) |
| `mise run package`, `test:package`, `release:formula` | One archive, `manzanero-aarch64-apple-darwin.tar.gz`; the executable is `arm64` only with `minos 26.6`; `SHA256SUMS` lists that one file; the formula has a single `url`, `depends_on arch: :arm64`, `macos: :tahoe` and `xcode: ["27.0", :run]`, `ruby -c` OK |

Not run: the hosted workflow with these changes (its runner is macOS 27.0.1 with Xcode 27.2, above the floor). `brew style` on the new formula shape ran later that day, below.

## The tap's formula, Apple silicon only

**2026-11-18**, on the development Mac (Apple silicon, macOS 27.2.1, Xcode 27.2), reported by the session working in the tap repository; the owner pushed the tap and ran the reinstall.

The tap's formula for v0.1.0-beta.1 was replaced with the shape the generator now emits, pointing at the archive already published: one `url` and `sha256`, `depends_on arch: :arm64`, `depends_on macos: :tahoe`, `depends_on xcode: ["27.0", :run]`, and the caveat naming Xcode 27 and macOS 26.6.

| Step | Observed |
| --- | --- |
| `brew style` | "1 file inspected, no offenses detected". The explicit `version` beside the `url` is not flagged |
| `brew audit --strict --online kikeenrique/tap/manzanero` | No findings |
| `brew reinstall kikeenrique/tap/manzanero` | Used the new formula (the install receipt names the new tap commit, and the installed copy of the formula has the new caveat). `brew upgrade` did nothing, the version being the same |
| `brew info` | "Required: arm64 architecture, macOS >= 26, Xcode >= 27.0", all three accepted on this Mac |
| `brew test`, `manzanero --version` | Passed; `manzanero 0.1.0-beta.1` |
| Quarantine | Still none on the binary |

So the generated formula can go into the tap unchanged. What the formula cannot say is 26.6: Homebrew compares macOS by major version, and the published beta.1 binary, built before the change, neither refuses to load on 26.0 to 26.5 nor has the `doctor` requirement. Not tried: Homebrew refusing the install on an Intel Mac, on macOS 15 or with an older Xcode.

## Earlier checkpoints

The four paragraphs below predate the sections above and are kept as written. Later: hosted CI and the release workflow have run, v0.1.0-beta.1 is published and installed through Homebrew, the archive is Apple silicon only from the next beta, the server lists 46 tools, and a second scan covered the history as it is now ([public readiness](../contributing/public-readiness.md)).

The Manzanero rename passed all 314 local Swift tests with no build errors or warnings. Native multitouch and timed-gesture sender tests also passed without a device. All 48 mise tasks validated, and 41 documented command forms passed dry-run checks. The renamed stdio MCP server identified itself as `manzanero`, listed 33 tools and exited successfully on EOF without running device operations.

Both architecture builds and the universal `manzanero` beta archives passed packaging checks. Extraction into a Homebrew-style layout verified signatures, architectures, notices, symlink execution, version/help and a dry-run command. The `manzanero.rb` formula generated with valid Ruby syntax using a placeholder `example/manzanero` repository; that is a local generation check, not a real release URL or public Homebrew installation. Test environment variables now use the `MANZANERO_` prefix. No live-device verification was repeated for this rename.

`8681d00` added local universal beta archives, checksum/formula generation and the tag/manual workflow. Both architectures built, native version/help ran, signatures/linkage and Homebrew-style extraction/symlink smoke passed. The optimized archive was about 4.1 MiB and needed no supplemental Swift compatibility library. The project now uses MIT, and its public source repository is [kikeenrique/manzanero](https://github.com/kikeenrique/manzanero). GitHub Actions, actual beta release and public Homebrew install have not run.

The earlier source/history privacy review used Gitleaks 8.30.1 against the pre-cleanup snapshot and its 88 reachable commits and found no detected leaks. Those scan results apply to the original history, not the rewritten trees. The later publication cleanup preserved author identities, removed personal paths and private investigation material, and verified those specific removals throughout reachable history. No additional secrets scan was requested. See [public readiness](../contributing/public-readiness.md).
