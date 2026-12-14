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
| A standing instruction for working in the repository | [AGENTS.md](../../AGENTS.md), as the rule itself, in the present tense |
| The incident, measurement or history behind such an instruction | [Lessons](lessons.md), under the section of its rule, with its date |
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
