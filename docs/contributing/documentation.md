# Documentation maintenance

## Where a fact belongs

| Kind of fact | Where it goes |
| --- | --- |
| What a command does, its operands, results and limits | Its guide. Generated help (`manzanero <command> --help`) is the command reference |
| How the tool works inside: protocols, transports, private interfaces, the probe apps | The internals pages |
| What was observed on a device or a simulator, with date, OS and tool versions | [Verification](../verification/readme.md), in the file of its area, as a new dated section. Entries are not rewritten |
| What works where, and the limits that matter | [Status](../status.md): bring it up to date whenever a status in it changes |
| What has been achieved, summarised by area; work still open, hardware runs owed | The [roadmap](../roadmap.md): Achieved and Pending. When a pending item is finished and its result is in verification, it moves to Achieved as one line under its area |
| A decision of the human owner | [Decisions](../decisions.md), under its date |
| Tasks, CI, releasing, publication checks | The contributing pages |
| A general instruction for working in the repository | [AGENTS.md](../../AGENTS.md): short, in the present tense, with no dates, incidents or device quirks, linking to the pages below for detail |
| A specific rule for changing one area of the tool (a guard to keep, a request not to send, a check that must stay) | The area's own page (guide or internals), under its heading `## Rules for changing this`, a bullet list, whole and unweakened |
| How each of the human owner's devices and the project's simulators may be used in a run | [Test devices](test-devices.md) |
| The incident, measurement or history behind an instruction or rule | [Lessons](lessons.md), under the section of its rule, with its date. A rule never lives only there: lessons are stories, rules live on the area page |
| Finished research, proposals and reviews | The archive, frozen: its pages describe the day they were written and are not kept current |

The roadmap's Achieved section is the one place that lists what was done, summarised by area, one line per capability, never as a dated log: verification still holds the records and git the history, and no other page keeps such a list. Dated facts stay in verification; a guide says what is true now.

## Reviewing a change

Check these before describing a capability as available:

- Does the shared service reach an executable route permitted by runtime policy?
- Do argument names, defaults, ranges and output fields match source/task help?
- Does the evidence exercise the current backend, rather than a retired helper?
- Are native acceptance, visible effect and cleanup separate?
- Are failures, limitations and device/OS/tool versions retained?
- Are examples actionable from a source checkout, with existing parent paths where required?
- Do local links and anchors resolve (`DocumentationLinksTests` fails when one does not), and does the readme lead to the right page?
- Are private identifiers, screenshots, credentials and local paths excluded?

Only run meaningful validation for the change. A docs-only edit needs source, command and link review, not a new physical-device action. Never turn a passing build or fixture into a broad hardware claim.

The [publication checklist](public-readiness.md) is a separate privacy, licensing and publication checkpoint. Documentation cleanup does not select a license, rewrite Git identity or history, or provide legal clearance.

## Rules for changing this

- `docs/` has a place for each kind of fact (`docs/readme.md` is its index, the table above the rule): `guides/` for what a command does and its limits, `internals/` for how the tool works, `contributing/` for tasks, releasing, test devices and the lessons behind the rules, `verification/` for what was observed (one file per area, a new dated section per run, entries not rewritten), `archive/` for finished research, proposals and reviews, frozen as written. At the top only `status.md`, `roadmap.md` and `decisions.md`.
- The roadmap's Achieved section is the one summary of what was done, by area and never as a dated log; do not add another page that lists what was done, and do not add a second page that restates a status (the human owner's requests of 2026-11-26 and 2026-11-27; lesson: `docs/contributing/lessons.md#workflow`).
- `docs/verification/` records what has actually been observed on a device, one file per area (`docs/verification/readme.md` is its index). `docs/status.md` is the one summary of it for the human owner (commands by platform, the routes, the limits that matter): keep it short and plain, and bring it up to date whenever a status in it changes.
- `docs/roadmap.md` has two parts (the human owner, 2026-11-27): Achieved, one line per capability that exists and has been checked, under its area (finding a device, touch and keys, text, accessibility, pictures and sound, apps and logs, other families, transport, agents, delivery), saying in a few words on what it was checked and linking its guide; and Pending (next work, hardware runs owed, open questions, not built, not to be built, to be looked at again later). When a pending item is finished and its result is recorded in verification, move it to Achieved as one line under its area; do not add dates as headings, do not restate verification there, and keep its lines from copying `docs/status.md`'s cells (status says what works where, the roadmap what was achieved as tasks).
- `docs/decisions.md` records the human owner's decisions by date. `docs/internals/device-services.md` lists the services a device offers and which ones the tool uses. Update them rather than implying coverage from a passing build.
- Do not record cleanups (of `tmp/`, build output or caches) in the roadmap, the status pages or any other task list: they are housekeeping, not tasks (the human owner, 2026-11-21).
- **Built-in text describes behaviour, never evidence.** What the binary says about itself (help, MCP tool descriptions, result fields and notes) describes what a command does and its limits, never on which devices it was seen working, because such claims go stale inside a published binary. `NoEvidenceInBuiltInTextTests` fails on them. `docs/guides/installing.md` is copied into every release archive: keep it current, and point it at `docs/status.md` rather than listing evidence.
- Never name a third-party app the human owner had a run made in: not its name, bundle identifier or version, nor an account, profile, title or on-screen text from it, in docs, tests, code comments or commit messages. Write "a third-party streaming app" (or what kind of app it is) and placeholders such as `press --label <profile>`; the observations themselves are what the record needs. Apple's own apps (Settings, Safari, the TV app) and this project's probes may be named.
- A device identifier is local device data: in tests and docs use the fixture UDID `00008110-000A11112222801E` or `<UDID>`, never the one a command was just run against (lesson: `docs/contributing/lessons.md#workflow`).
- Record OS and tool versions and limitations for device integration checks. A successful build or dry run does not prove live-device functionality.
- `DocumentationLinksTests` fails on a link or anchor that does not resolve; when a heading is renamed or a page moves, fix what points at it. Keep the root readme (`readme.md`) as the entry point and maintain its links.
