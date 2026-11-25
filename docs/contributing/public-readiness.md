# Public repository readiness

The project uses the [MIT license](../../license), and its public source repository is [kikeenrique/manzanero](https://github.com/kikeenrique/manzanero). The first beta's release assets were published on 2026-11-18 and its formula is in the [tap](https://github.com/kikeenrique/homebrew-tap).

## Publication checklist

| Item | Status |
| --- | --- |
| Root license | MIT, selected by the owner. The license is included in beta archives and declared in the Homebrew formula. Separate notices in `ThirdParty/` retain their own terms. |
| Repository instructions | Portable instructions replace the personal home-directory import. Local execution permissions remain in ignored `.codex/config.toml`. |
| Git identity | Keep existing author and committer names and email addresses, as requested by the owner. |
| History privacy | Complete: all 95 existing commits were rewritten to remove personal home paths, local execution configuration and the private investigation document. Targeted checks passed across reachable history; author/committer identities and timestamps were preserved. On 2026-11-18 a second, small rewrite removed the test phone's UDID from 11 commits. |
| Documentation | Describe supported operations and distinguish implementation from observed device behavior. See [verification](../verification/readme.md). |
| Project description | Independent Apple-device wording is used in current files and historical revisions, including source and test identifiers. Targeted checks across reachable history passed. The server identifier rename passed all 314 tests with no build errors or warnings. |
| Hosting and releases | Public source repository created; v0.1.0-beta.1 published as a prerelease on 2026-11-18, v0.1.0-beta.2 on 2026-11-21 ([record](../verification/distribution.md#second-beta-published)). Each formula is in the tap, and Homebrew installs passed on one Mac. The first beta shipped a universal binary, an Intel block in its formula and a macOS 15 claim, none of which the tool can honour; the second ships one Apple silicon archive with the real requirements. See [releasing](releasing.md). |

History cleanup changes commit IDs. `tmp/` is untracked working space: never publish that directory or include it in a source archive. Required attribution remains in [dependencies](../internals/dependencies.md) and `ThirdParty/`.

## How the scan is run

`mise run release` runs both checks below on everything since the previous release tag and stops at a finding; nothing is recorded for a clean run. `mise run check:identifiers` searches the added lines and commit messages for this Mac's device identifiers, the names given to its devices, the signing certificates' hashes and team IDs, the account name, home path and git identity, read from the Mac each time and never written. `mise run check:secrets` runs Gitleaks 8.30.1 (pinned by the task) with default rules and full redaction over the commits after `origin/main`, or every reachable commit with `--all`, and over an export of the tracked files. One reviewed false positive is allowed and nothing else: `Sources/Manzanero/RemotePairing.swift`, which builds a CryptoKit key from a variable named `privateKey` (`.gitleaks.toml` for the files, `.gitleaksignore` for its commit in history). On 2026-11-23 both scans found nothing else, over 422 commits.

## Public description

> Manzanero is an independent Swift command-line tool for inspecting and automating Apple devices, with an optional MCP server for agents.

Lead with actual capabilities and limitations. Retain attribution for implementation references and avoid implying affiliation with Apple.

[GitHub's licensing guidance](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/licensing-a-repository) explains why a root license matters for open-source reuse.
