# Preparing a release

Distribution follows the prebuilt-archive model used by [cmagic](https://github.com/kikeenrique/cmagic/tree/d84805469c29a836f9328609a8cc6aef16c52cc2/mise/tasks) and its [Homebrew formula](https://github.com/kikeenrique/homebrew-tap/blob/main/Formula/cmagic.rb): GitHub release archives, SHA-256 checksums and a tap formula that installs without compiling on the tester's Mac.

The source repository is [kikeenrique/manzanero](https://github.com/kikeenrique/manzanero), configured locally as `origin`. The first beta, [v0.1.0-beta.1](https://github.com/kikeenrique/manzanero/releases/tag/v0.1.0-beta.1), was published on 2026-11-18 after a manual rehearsal of the workflow ([record](../verification/distribution.md#first-beta-published)); the second, [v0.1.0-beta.2](https://github.com/kikeenrique/manzanero/releases/tag/v0.1.0-beta.2), on 2026-11-21 by the steps below ([record](../verification/distribution.md#second-beta-published)). Manzanero uses the [MIT license](../../license); release archives include it alongside the separate third-party notices.

## Build and review locally

`Sources/Manzanero/Version.swift` is the single CLI/MCP version source; `mise run release` sets it. A published version's assets are never replaced.

```sh
mise run test
mise run package
mise run test:package
```

Output is under `tmp/dist/<version>/`:

- one Apple silicon archive, `manzanero-aarch64-apple-darwin.tar.gz` (v0.1.0-beta.1 shipped a universal binary under two names; an Intel slice cannot work, because Xcode 27 does not run on Intel);
- `SHA256SUMS`;
- a dynamic-linkage report.

The package task builds for arm64 with a C macro prefix map that keeps the checkout's absolute path out of the binary (lwIP's assertions embed `__FILE__`; Swift's own file prefix map is not used, because it broke the precompiled modules' paths), removes machine-specific runtime paths, writes every archive entry as owned by root (tar otherwise records the builder's login name), signs ad hoc and smoke-tests native version/help. The archive test checks extraction, the signature, that the executable is arm64 with a macOS 26.6 deployment target and carries no absolute path of the checkout, that every archive entry is owned by root, notices and CLI execution through a Homebrew-style symlink. Homebrew names macOS by major version only, so the 26.6 line is held by the executable's deployment target and by `manzanero doctor`.

Swift 6.4+ is needed by the resolved graph. Apple’s `swift-stdlib-tool` bundles compatibility libraries when needed; the verified optimized beta needed none. Homebrew preserves payload layout in libexec and symlinks the executable into bin.

Applicable package/transitive notices and Package.resolved are included, with the installation guide (`installing.md`) and the agents' skill (`skills/manzanero/SKILL.md`, which `test:package` compares with the repository's). No Apple device framework or non-Apple device helper is bundled. The package task signs ad hoc; the Developer ID signature and notarization are added on the human owner's Mac before a release is published ([notarization](#notarization)).

## GitHub workflow

The workflow uses its repository name at runtime rather than assuming a remote URL.

| Trigger | Result |
| --- | --- |
| Manual workflow dispatch | `mise run release:ci v<version> --no-release`: validate, test, package, upload `release-dist`; no release |
| Pushed matching `v<version>` tag | `mise run release:ci <tag>`: validate, test, package and create a draft release (a prerelease when the tag has a suffix, such as `-rc.1`) with the ad hoc archive and `SHA256SUMS`; the draft is published from the human owner's Mac once its binaries are signed and notarized |

The job is one mise task, so it runs on the human owner's Mac just as well; `mise run release` runs it there when no workflow run comes. Source version and tag must agree, and an existing release is left as it is. The job has `contents: write` to create the draft.

The workflow selects Xcode 27.3 (`/Applications/Xcode_27.3.app`) on the `xcode-27` image, the project's only Xcode ([decisions](../decisions.md#owner-decisions-2026-12-10)), following its [runner inventory](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md). The `macos-26` image tops out at Xcode 26.6 (Swift 6.3); `xcode-27` defaults to Xcode 27.1, so the path is selected explicitly, and `xcode-select` fails the job if the path disappears. Each run records the actual Xcode and Swift versions. A CI build is not live-device verification. See the [CI review](../archive/ci-review.md) for the original failure and subsequent validation.

## CI and caching

`.github/workflows/ci.yml` builds and tests pushes to `main` and pull requests, validates mise tasks, and runs the build under the hardened runtime ([the hardened runtime](#the-hardened-runtime)). A newer run for the same ref cancels an older CI run. Release runs for the same ref are serialized without cancellation to avoid interrupting publication.

Builds and caches use SwiftPM's standard places, locally and in CI, never `tmp/` ([decisions](../decisions.md#owner-decisions-2026-12-21)): products, the resolved checkouts and the compiler's module cache in the package's `.build` (debug and release products side by side there), and downloaded dependencies in the per-user cache, `~/Library/Caches/org.swift.swiftpm`. Both workflows use the same mise tasks and cache these paths:

| Cache | Path | Key part | Reuse |
| --- | --- | --- | --- |
| SwiftPM dependencies | `~/Library/Caches/org.swift.swiftpm` | `dependencies` | Shared between ordinary CI and packaging |
| Debug products, checkouts, modules | `.build` | `build-debug` | Saved by CI; restored by CI, and by the release workflow when it has no cache of its own |
| Debug and release products, checkouts, modules | `.build` | `build-release` | Saved and restored by the release workflow only |

Keys include the runner OS/architecture, a fingerprint of Xcode and Swift versions, and `Package.swift`/`Package.resolved`. Build-product keys also include the commit, with restore prefixes for incremental reuse. The release job's `.build` holds debug products (its tests) and release ones (the package), so it is saved under its own key: CI's restore prefixes never match it, and CI's cache stays debug-only.

Caches contain disposable generated state. Moving a checkout can invalidate absolute paths inside compiler modules; delete `.build` (`swift package clean` keeps the checkouts, `swift package reset` removes them too) and rebuild rather than changing source to work around stale output.

## Publish a release

Optionally, build the archive in CI without creating any release, to look at it first:

```sh
gh workflow run release.yml --ref main
```

The release is one command, from the human owner's own terminal, on `main` with a clean tree:

```sh
mise run release v0.2.0
```

It runs, in order, and stops at the first failure; running it again continues from where it stopped. Each step is a mise task, and nothing is edited by hand before, between or after them, documentation included: what a release carries is in its notes on GitHub.

Before any step, it prints what it is about to release and where (`Releasing v0.6.0 of <owner>/<repository>`, the repository as `gh repo view` names it), so a release started in the wrong folder shows at once. Then, unless the tag exists already (a rerun of the same release), it refuses a version that is not higher than the newest `v*` tag in the repository, naming both, and nothing is changed. The comparison follows semantic-version precedence: major, minor and patch as numbers; with equal numbers a version without a suffix is higher than one with a suffix (`v0.6.0` above `v0.6.0-beta.2`); two suffixes compare by `sort -V` (`beta.10` above `beta.2`).

1. `check:secrets` and `check:identifiers` on everything since the previous release tag; a finding stops the release, and nothing is written;
2. sets `Sources/Manzanero/Version.swift` to the version and commits it ("Set the version to <version>") unless it is set already, creates the tag (or reuses it at HEAD; a tag is never moved), and pushes `main` and the tag together in one atomic push;
3. waits for the release workflow the tag started (`release:ci` in CI) and its draft release; when no run comes within three minutes, runs `release:ci` here; a release that exists already is not waited for (`release:ci` leaves an existing draft as it is, and fails with that reason for a release that is published, so a tag pushed again shows a failed run that says why instead of a green one);
4. `release:notarize`: Developer ID signing, notarization, the hardened-runtime check of the signed binary, and publication ([notarization](#notarization), [the hardened runtime](#the-hardened-runtime)).

The Homebrew tap, [kikeenrique/homebrew-tap](https://github.com/kikeenrique/homebrew-tap), is another repository and follows a published release by its own means; no tap code lives here.

Run it from the human owner's own terminal. A shell inside an agent session has no access to the SSH key: on 2026-11-18 the task created the local tag there and then failed at the push; run again from a terminal, it reused the tag and published.

The task rejects a dirty worktree (leaving `tmp/` out of that check, since it is untracked on purpose) and a branch other than `main`. It never moves a tag or replaces a published release's assets; if a published release needs changes, choose a new version.

## Notarization

Signing with the Developer ID and notarization are the only release steps on the human owner's Mac; the signing identity and the notary credentials never go to CI. Since 2026-11-23; the trial passed that day ([record](../verification/distribution.md#signing-and-notarization-trial)), and no notarized release has been published yet.

One-time setup:

1. An Apple Developer Program membership and a Developer ID Application certificate with its private key in this Mac's keychain (`security find-identity -v -p codesigning` lists it).
2. Notary credentials stored in the keychain, from the human owner's own terminal, so that no secret passes through an agent session. Either an app-specific password (account.apple.com › Sign-In and Security › App-Specific Passwords; the team ID is in the developer account's membership details):

   ```sh
   xcrun notarytool store-credentials manzanero-notary --apple-id <apple-id> --team-id <TEAMID>
   ```

   or an App Store Connect API key (Users and Access › Integrations › Team Keys, Developer role; the `.p8` is downloadable once and stays out of every repository): `xcrun notarytool store-credentials manzanero-notary --key <path.p8> --key-id <KEYID> --issuer <ISSUER>`. `xcrun notarytool history --keychain-profile manzanero-notary` checks it.
3. The identity in the untracked `.env.local`, which `mise.toml` loads: `MANZANERO_SIGN_IDENTITY=<SHA-1 hash>`, the 40-digit hash `security find-identity -v -p codesigning` prints, or its full name `"Developer ID Application: <name> (<TEAMID>)"`. Use the hash when the keychain holds two certificates of one name (a new one beside the one it replaces): `codesign` refuses an ambiguous name, and the task lists the hashes to choose from. The certificate must belong to the notary profile's team. `MANZANERO_NOTARY_PROFILE` names another profile than `manzanero-notary`.

`mise run release:notarize <version>` then:

- downloads the draft release's archive and `SHA256SUMS` and checks them (it refuses a release that is not a draft, so a published asset is never replaced);
- signs the bundled Swift runtimes and the executable with the Developer ID and a secure timestamp, the executable with the hardened runtime, and checks all three. Just before the first signature it plays a sound and says the keychain may ask for the password: answered minutes late, `codesign` fails with "timestamps differ by N seconds" and is tried again;
- submits a zip of the same files to the notary service and waits, without a time limit, until it answers; it requires `Accepted` and keeps the service's log beside the archive. Apple says notarization ends for most software within 5 minutes, for 98 percent within 15, and typically within an hour;
- waits until Gatekeeper's own assessment (`spctl --assess --type install`) reports the executable "Notarized Developer ID", at most 60 minutes (five minutes after acceptance in the trial, at once in a later run);
- packs the archive again as the package task does, writes `SHA256SUMS`, runs `test:package`, replaces the draft's archive and checksum and publishes it: as a release, or as a prerelease when the tag has a suffix.

**A run that stops is continued by running it again.** Every call to Apple or GitHub is tried three times with a growing pause, and what each step achieved is kept in `tmp/dist/<version>/notarize/`: the signed files (reused while their signatures verify, never signed again), the submission's identifier (written before the wait, so a rerun asks the service about that submission and never uploads a second one; still in progress, it stops and says so), and markers for an accepted notarization and for Gatekeeper's assessment. Packing and checking the archive are repeated, and the upload replaces the draft's assets again; a release already published counts as done only if it carries the same archive. A notarization that ends `Invalid` or `Rejected` stops with its log, and `--restart` discards the kept state and starts again from signing. On 2026-11-23 a rerun after a finished run took 1 s and sent nothing, one with only the submission identifier kept asked the service about it and finished, and one after three failed uploads (a wrong profile name) reused the signed files and submitted once.

A bare executable cannot hold a stapled ticket (Apple: "it's not currently possible to staple tickets to them"), so `syspolicy_check distribution`, a local check of app bundles that demands one, always fails it; Gatekeeper fetches the ticket online the first time a downloaded copy runs. Through Homebrew the binary is not quarantined either way.

## The hardened runtime

A release is signed with the Developer ID and the hardened runtime and asks for no entitlements; development builds are signed ad hoc without it. The hardened runtime decides what a program may load at run time, and the tool loads Apple's private frameworks, so a refusal would show only in the signed binary. What it can refuse is the loading; a call that loaded behaves the same, and the device does not see how the Mac's binary is signed. Three checks cover it, with no device and no step by hand:

- **Every commit**, in CI: `mise run check:hardened` signs a copy of the build ad hoc with the hardened runtime (the same run-time restrictions, another signer), checks that it reports the source's version, and runs `doctor`, which opens every framework, class and method in its interface table (`AppleInterfaceAvailability.m`) with the flags the commands use. A capability with anything missing fails the run.
- **The table stays complete**: `InterfaceTableCoverageTests` fails when the bridge opens a framework (`dlopen`) that the table does not list with the same flags, so a new private path cannot skip the check.
- **Before publication**: `release:notarize` runs `check:hardened --signed` on the signed, notarized binary itself, the exact one the release ships. A failure stops the release with the draft unpublished. With `MANZANERO_RELEASE_SIMULATOR` naming a booted simulator in `.env.local`, it also opens Settings there and runs a `tree`, a `tap` and a two-second `record`.

`check:hardened --simulator <UUID>` runs that simulator smoke on any build. A simulator's Home Screen is not used for it: its tree is too large to read, with any build.

What none of these covers is a device-side service that judged the Mac binary's signer; none has been seen, and the binary's entitlements are the same, none, in development and in a release. Device behaviour is checked by the runs recorded in [verification](../verification/readme.md), not by the release. The hardened-runtime check replaced, on 2026-11-25, a manual trial before a release (package, sign and notarize locally, then run the signed binary on devices), which tested another build than the published one and needed the version set by hand.

The [public-readiness review](public-readiness.md) was completed before the first publication. See [installing](../guides/installing.md) for the installation experience.

## Rules for changing this

- `mise run release <tag>` (the tag form with its `v`, `v<major>.<minor>.<patch>`, or with a suffix for a prerelease; a bare number is refused before anything runs) is the whole release, each step a mise task: `check:secrets` and `check:identifiers`, the version commit, the tag and one atomic push of `main` and the tag, CI's draft prerelease from `release:ci` (run here when no workflow run comes), then `release:notarize`'s Developer ID signing, notarization and publication on the human owner's Mac; a rerun continues where it stopped.
- `mise run release` names the version and the repository first and refuses, before anything is scanned, committed, tagged or pushed, a new tag that is not higher than the newest `v*` tag by semantic-version precedence. The check stays, and no flag or variable bypasses it: a version that must go out below the newest tag is not released by this task (lesson: [lessons](lessons.md#commands)).
- Signing and notary credentials never go to CI, and no tap code lives in this repository: the Homebrew tap is another repository.
- Do not run `release` or `release:notarize` unless explicitly asked. They and every `git push` are run by the human owner from his own terminal: an agent session's shell has no access to the SSH key, so a push from it fails after the local tag has been created.
- A release changes no documentation and needs no step by hand: `mise run release <tag>` bumps the version, runs the identifier check and the secrets scan itself and stops at a finding, before a tag makes a later history change expensive. Do not write release results, version numbers of the "current" beta or check results into the docs.
- `mise run package` copies `skills/manzanero/SKILL.md` and `docs/guides/installing.md` into the release archive; `test:package` compares the skill with the repository's. Keep the installing guide current, and point it at `docs/status.md` rather than listing evidence.
- Packaging builds one arm64 archive: no Intel slice and no universal build.
