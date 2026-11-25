# Verification: human handoff

What was observed in `handoff` runs with the human owner at the device. Part of the [verification record](readme.md).

## Handoff with a physical step

**2026-11-17**, same phone and host; the owner at an interactive terminal. The phone has no passcode and no Face ID, so the step was a physical one: rotating it.

| Step | Observed |
| --- | --- |
| Before: Safari in front, `tree` | `display.orientation: rot0`; screenshot 1125×2436 |
| `handoff '<message>' 5` from a non-interactive shell | Exit 1, `host-requirement`, "Handoff needs an interactive terminal, or an MCP host with form elicitation support", `inputSent: none` |
| `handoff 'Rotate the phone to landscape and leave it there' 300`, run by the owner in a terminal | The request on stderr with the three answers offered; the owner rotated the phone and typed `done`. Receipt: `status: acknowledged`, `mechanism: terminal`, `humanAcknowledged: true`, `verified: false`. The exit status was not noted |
| After: `screenshot` | 2436×1125, Safari laid out in landscape: the step had been done |
| After: `tree` | Exit 1, `transport-failed`: "native AX centre selection requires portrait geometry". The tree does not read a phone in landscape |

Not shown: a system prompt (permission, Face ID, passcode, purchase), which this phone cannot raise for a passcode and which was not set up for a permission; `decline`, `cancel` and a timeout on a device; the MCP form flow with a real host; the pause on mutations while a handoff is pending, which is per process and so not visible between a terminal handoff and commands from another process. Later: all of these ran the same day and the next, in the sections that follow.

## A passcode on the phone: pairing, handoff and the lock screen

**2026-11-17, evening**, same phone and host, after the owner set a passcode on the phone, which had had none.

**Pairing.** The first `readiness` after the passcode was set exited 1 with `connection: disconnected`, `pairing: unpaired`, Developer Mode unknown and the display and lock queries failing; Xcode's device window offered "Pair" for the phone. No prompt appeared on the phone by itself. Setting a passcode on a phone that was paired without one appears to have dropped the pairing; this is one observation.

| Step | Observed |
| --- | --- |
| `handoff 'Click Pair in Device Hub, then tap Trust on the phone and enter the passcode' 300`, run by the owner | The owner paired and typed `done`: `status: acknowledged`, `mechanism: terminal`, `humanAcknowledged: true`, `verified: false`, exit 0 |
| `readiness` afterwards | Exit 0: `connected`, `paired`, Developer Mode `enabled`, developer image services `available`, `passcodeRequired: false` while unlocked. `screenshot` and `tree` worked again |

This is the handoff's first run around a real system step (pairing, with the passcode entered on the phone). What the phone showed was not observed from the Mac.

**The lock screen with a passcode.**

| Command | Observed |
| --- | --- |
| `button lock`, then `readiness` | `displayPower: off`, `passcodeRequired: true`, `ui.status: needsUserAction`, with the action "Unlock the selected device directly; do not send its passcode to the tool"; prerequisites still present, exit 0 |
| `wake` | Exit 1, `status: awake-locked`: `sideButtonPressed: true`, `homePressed: false`, `displayPower: on`, and the action "The device requires a passcode. Unlock it directly; the tool does not enter passcodes" |
| `wake` again while awake | Exit 0, `already-awake`, no button pressed |
| `tree` and `tap` once the display had gone off again (within about 10 s) | Both exit 1, `display-off`, `inputSent: none`, `action: wake` |
| `screenshot` with the display off | Exit 0 and a black image |
| `tree` right after a `wake` | Exit 0: the lock screen's own tree, 176 nodes, with "Bloqueado", the date and time, "Linterna" and "Cámara" |
| `tap 0.5 0.5` right after a `wake` | Exit 0, `dispatched`: input is gated on the display being on, not on the lock. The receipt says nothing about the lock |
| `screenshot` right after | The lock screen |

So `wake` keeps its promise with a passcode (it wakes, does not press Home and enters nothing), and the failures on a sleeping phone are classified. Two things to know: a screenshot of a sleeping phone succeeds with a black image, and touch is sent to a lock screen without any note that the phone is locked.

Later the same evening input receipts gained `passcodeRequired` and a `lockNote` ([guide](../guides/native-input.md#receipts-and-partial-effects)). On the locked phone, right after a `wake`: `tap 0.5 0.5` and `key escape` both returned `dispatched` with `passcodeRequired: true` and the note. After the unlock below, `button home` returned `passcodeRequired: false` and no note.

**The other handoff answers, and an unlock**, run by the owner in a terminal with the phone locked:

| Command and answer | Observed |
| --- | --- |
| `handoff '<message>' 60`, answered `decline` | `status: declined`, `humanAcknowledged: false`, exit 1 |
| `handoff '<message>' 10`, left unanswered | `status: timedOut`, `humanAcknowledged: false`, exit 1 |
| `handoff 'Unlock the phone with the passcode' 300`; the owner unlocked it and answered `done` | `status: acknowledged`, exit 0. Afterwards `readiness` read `passcodeRequired: false` with the display on, and `tree` and the screenshot showed Settings, not the lock screen |
| `handoff '<message>' 60`, answered `cancel` | `status: cancelled`, `humanAcknowledged: false`, exit 1 |

End of input was not run on a device. Not shown: the passcode keypad, a phone restarted and not yet unlocked, Face ID, and a notification or call on the lock screen.

## Handoff with an app permission prompt

**2026-11-17, evening**, same phone and host, with the probe app rebuilt to include its [permission probe](../internals/probe-app.md#permission-probe) and installed by `build-run` (no provisioning options; the existing profile was reused).

| Step | Observed |
| --- | --- |
| `tree` after launch | `probe.permission.request` at 204,400 155×52 with value `{"requests":0,"status":"notDetermined","v":1}` |
| `press --id probe.permission.request` | `accepted`. The screenshot showed the system alert "Probe quiere enviarte notificaciones" over the probe; `tree` selected the alert's process (pid 39, 139 nodes) and read its title, its text and the buttons "No permitir" and "Permitir" |
| `handoff 'Answer the notification prompt on the phone: Permitir or No permitir, your choice' 300`, run by the owner | The owner decided the prompt and answered `done`: `status: acknowledged`, `humanAcknowledged: true`, `verified: false`, exit 0 |
| `tree` afterwards | The probe app again (16 nodes), no alert, and the element's value `{"requests":1,"status":"denied","v":1}` |

The decision was the person's; the tool pressed neither button. The receipt does not say which was chosen, and the probe's status shows it was "No permitir". Not shown: a biometric or purchase prompt, and a prompt raised by an app other than the probe.

## Handoff through an MCP host: the pause and the form

**2026-11-17, evening**, same phone and host. `manzanero mcp` ran as a stdio server of an interactive Claude Code session; the probe app had been uninstalled and installed again, so its notification status read `notDetermined`, and `press_element probe.permission.request` raised the prompt.

| Step | Observed |
| --- | --- |
| `request_handoff` and a `tap`, issued together by the host's model | The host ran them one after the other. `request_handoff` returned `status: notCompleted`, `mechanism: mcp-form`, `humanAcknowledged: false`, as an error result. The `tap` then ran, `dispatched`, and the probe recorded it, so no handoff was pending by then |
| `request_handoff` again, with a second agent of the same host sending one `tap` about 25 s later | The tap was refused: "Automation is paused for this device while human handoff is pending. Wait for the person's response." The probe's gesture count did not change. The handoff later returned `notCompleted` again |
| `tap` after that handoff had returned | `dispatched`, and recorded by the probe as its next gesture: the pause ended with the request |

The pause on a device's mutations while a handoff is pending is therefore shown on a phone, from a real host. An acknowledged form is not. `request_handoff` ran four times that evening and returned `notCompleted` each time. The host's own log shows it received each form request (`mode=form fields=["completed"]`) and answered `action=accept` with the `completed` field after 11, 48, 89 and 6 seconds. The owner at first reported seeing no form, then that they had typed their answer ("the action was done") at the host's prompt: the form is drawn inline where messages are normally typed, and submitting it with Enter leaves its checkbox at the default, unticked. The server did what it should with that, reporting `notCompleted` and no acknowledgement. The host has no hook that answers forms, and was Claude Code 2.1.326.

On the phone the step itself was done both times it was asked for: the owner chose "Permitir", and the probe read `authorized` afterwards. A check without any handoff, by screenshot at 2 and 22 seconds after `press --id probe.permission.request` on a fresh install, showed that the prompt appears and stays until someone answers it.

After these runs the tool result gained a line describing the form answer (its action, and each field's name and type, with the value only for Booleans and numbers), and the checkbox was replaced by one required choice, `done` or `not done`, with no default.

| Step, with that form and the server reconnected | Observed |
| --- | --- |
| Fresh install, `press --id probe.permission.request`, `tree` | The prompt on the phone, confirmed from the tree before asking |
| `request_handoff`; the owner chose "Permitir" on the phone and `done` in the form | `status: acknowledged`, `humanAcknowledged: true`, `mechanism: mcp-form`, after 62 s. The host log read `action=accept … fields=["outcome"]` |
| Screenshot and `tree` afterwards | The probe app, no prompt, `{"requests":1,"status":"authorized","v":1}` |

That is one MCP handoff acknowledged by a person and confirmed on the device. The describing line did not reach the model in this host, which showed only the structured result; it is now in the structured result as `formAnswer` as well.

The owner then showed how Claude Code had drawn that form: a paragraph of text, the field as "not set" with "This field is required" in red, and the host's own Accept and Decline underneath. They judged it unacceptable and very confusing, since it asks the same thing twice. The form now has no fields and three short lines, and the host's buttons are the answer ([handoff](../guides/handoff.md#mcp-flow)). With the server reconnected on that form:

| Step | Observed |
| --- | --- |
| Fresh install, `press --id probe.permission.request`, screenshot and `tree` | The prompt on the phone, confirmed by both before asking |
| `request_handoff 'Answer the notification prompt on the phone: Permitir or No permitir.'`; the owner chose "Permitir" on the phone and pressed Accept in the host | `status: acknowledged`, `humanAcknowledged: true`, after 86 s, with `formAnswer` "action accept; empty content". The host log read `mode=form fields=[]` for the request and the answer |
| Screenshot and `tree` afterwards | The probe app, no prompt, `{"requests":1,"status":"authorized","v":1}` |
| `request_handoff` with nothing to do on the phone; the owner pressed Decline | `status: declined`, `humanAcknowledged: false`, an error result, with "action decline; no content" |

So the form with no fields was answered by a person both ways, and the acknowledged one was confirmed on the device. Cancel (Esc) was not run from a host. Later: it was, on 2026-11-18 ([the last handoff runs](#the-last-handoff-runs-on-the-phone)).

The owner still found that form's wording wrong: what it says does not agree with the action. The phone asks one question, "Probe quiere enviarte notificaciones", answered "No permitir" or "Permitir"; the form asked another, whether the step was done, with the host's fixed buttons Accept and Decline, under a step that named both phone answers. Accept reads as "Permitir" and Decline as "No permitir", so someone who refused the permission would press Decline and report a finished step as not done. The text was rewritten to put the form's own question first and to say what each button means for it ([handoff](../guides/handoff.md#mcp-flow)). With that wording and the server reconnected, a fresh prompt (confirmed by screenshot and `tree`) and `request_handoff 'Answer the notification prompt on the phone.'`: the owner chose "Permitir" and pressed Accept; `status: acknowledged`, `formAnswer` "action accept; empty content"; afterwards the screenshot and `tree` showed the probe with no prompt and `status: authorized`. The owner's screenshot of that form showed what the host does with it: the title "MCP server "manzanero" requests your input", then only the first three lines of the message (the question, a blank line and the step) followed by "… (+4 more lines)", then Accept and Decline with "Esc to cancel · ↑/↓ to navigate". The lines saying what the buttons mean were folded away. The message was cut to three lines with no blank ones, button meanings first ([handoff](../guides/handoff.md#mcp-flow)). 

With the three-line message and the server reconnected, the case the wording is for was run: a fresh prompt (confirmed by screenshot and `tree`), `request_handoff 'Answer the notification prompt on the phone.'`, and the owner chose "No permitir" on the phone and Accept in the host. `status: acknowledged`, `formAnswer` "action accept; empty content"; afterwards the screenshot and `tree` showed the probe with no prompt and `{"requests":1,"status":"denied","v":1}`. A refusal on the device was reported as a finished step, as it should be. How the host drew the three-line message was not captured.

## Handoff that watches the device

**2026-11-17, night**, same phone and host, after the owner asked whether there was no other way than a form. `handoff --until` ([guide](../guides/handoff.md#watching-the-device---until)) was run from a non-interactive shell, which the form-based handoff refuses.

| Command | Observed |
| --- | --- |
| `handoff 'Unlock the phone' 20 --until unlocked`, phone already unlocked | Exit 0 at once: `status: observed`, `alreadyMet: true`, `polls: 1`, `verified: true`, observation `displayPower: on`, `passcodeRequired: false` |
| `handoff 'Answer the prompt' 20 --until gone --label Permitir`, no prompt on screen | Exit 0 at once: `observed`, `alreadyMet: true`, observation reason `absent` |
| Fresh install, `press --id probe.permission.request`, `tree` (prompt present), then `handoff 'Answer the notification prompt on the phone' 180 --until gone --label Permitir`; the owner answered on the phone and touched nothing on the Mac | The request was printed on stderr with "Watching the device for: the element with label 'Permitir' gone". Exit 0 after 21 s and 4 looks: `status: observed`, `mechanism: device-observation`, `alreadyMet: false`, `verified: true` |
| Screenshot and `tree` afterwards | The probe app, no prompt, `{"requests":1,"status":"denied","v":1}` |

Not run on the phone: a timeout, `unlocked` and `paired` from the locked or unpaired state, the typed answers while watching, a watch longer than 21 s, the MCP `until` field from a host, and a simulator. Unit tests cover the loop with injected device readings: a condition met on the third look, an already-met one, a timeout, a failed look, the pause refusing a tap, and cancellation. Later: every item of that list ran, in the two sections that follow.

## Handoff watch: a timeout on the phone and runs on a simulator

**2026-11-17, 23:08**, the same phone, asleep and locked (`displayPower: off`, `passcodeRequired: true`), and one iPhone 17e simulator (iOS 27.2) with the probe app, all from a non-interactive shell.

| Command | Observed |
| --- | --- |
| Phone: `handoff 'Unlock the phone' 180 --until unlocked`; nobody touched the phone | Exit 1 after 182 s and 63 looks: `status: timedOut`, `alreadyMet: false`, `verified: false`, last observation `displayPower: off`, `passcodeRequired: true`. This is the timeout and a three-minute watch; the unlock itself did not happen |
| Simulator, a notification prompt on screen (screenshot): `handoff 'Answer the notification prompt' 60 --until gone --label Allow`, and 9 s later a second process ran `press --label Allow` | The press was accepted (the pause is per process). Exit 0 after 11 s and 3 looks: `status: observed`, `verified: true`, observation reason `absent` |
| Simulator: `handoff … --until value --id probe.text.field --value hola`, the field already holding `hola` | Exit 0 at once: `alreadyMet: true`, `polls: 1` |
| Simulator: the same for `adios`, and 7 s later a second process ran `set-value --id probe.text.field adios` | Exit 0 after 8 s and 2 looks: `observed`, `verified: true` |
| Simulator: `handoff … 60 --until value --id probe.text.value --value hola` while the prompt covered the app | `timedOut` after 65 s and 13 looks, observation `no-match` in the prompt's process (SpringBoard): the watch reads the frontmost application, so an element of the app under a prompt is not seen. Also, `probe.text.value` holds JSON, not the text; the field itself is `probe.text.field` |

The request line printed for a `value` condition ended in a bare "value"; it now names the awaited value ("the element with identifier 'probe.text.field' value 'nunca'"), and the plan's `until` carries it.

The runs that needed the owner at the phone followed within the hour, below.

## The last handoff runs on the phone

**2026-11-17, 23:54 to 2026-11-18, 00:02**, the same phone with the owner at it, and Claude Code as the MCP host with the server reconnected after the rebuild. Each row was followed by a look at the phone (`readiness`, a screenshot or a tree).

| Step | Observed |
| --- | --- |
| Phone asleep and locked. `handoff 'Unlock the phone' 180 --until unlocked` from a non-interactive shell; the owner unlocked it | Exit 0 after 73 s and 26 looks: `status: observed`, `alreadyMet: false`, `verified: true`, observation `displayPower: on`, `passcodeRequired: false` |
| `press_button lock` (receipt `passcodeRequired: false`; `readiness` a moment later: display off, passcode required), then MCP `request_handoff` with `until: unlocked`, `timeout_seconds: 180`; the owner unlocked it | No form. `observed` after 24 s and 9 looks, `mechanism: device-observation` |
| MCP `request_handoff` without `until`, asking for Esc on the form | First try: the host returned `action accept; empty content` and the result was `acknowledged`, so Enter or Accept was pressed. Second try: `action cancel; no content`, `status: cancelled`, `humanAcknowledged: false`, returned as an error result |
| Settings › Face ID y código (`press --id com.apple.settings.passcodeAndBiometrics`): the passcode gate. `tree` | The gate is in the tree: `Passcode field` ("Campo del código"), the keypad's ten digits by identifier and label, `Delete`, `Cancel`. Nothing was pressed on it |
| MCP `request_handoff 'Enter your passcode on the phone'` with `until: gone`, `by: identifier`, `text: Passcode field`; the owner entered the passcode | `observed` after 14 s and 3 looks, observation reason `absent`; the tree then showed the page behind the gate ("Configurar Face ID", "Desbloquear el iPhone") |
| In the owner's own terminal: `handoff 'Type decline here' 120 --until visible --id no.such.element`, and `decline` typed | `status: declined` after 17 s and 3 looks, `mechanism: terminal`, `verified: false`, last observation `no-match` |
| With the owner's permission, `devicectl manage unpair`; `readiness`: `disconnected`, `unpaired`. Then `handoff 'Pair the phone: tap Trust and enter the passcode' 300 --until paired`; the owner paired it again | Exit 0 after 50 s and 23 looks: `observed`, observation `connected`, `paired`. A `tree` right after read Settings |

So every way a handoff ends has now run on the phone with a person: the device observed (`unlocked`, `paired`, an element gone), a timeout, a typed decline while watching, and from the host Accept, Decline and Cancel. The passcode gate stands in for a biometric prompt, which this phone cannot raise without Face ID set up.

Not run, and not planned on this setup: a second MCP host (only Claude Code is configured here) and a real Face ID or purchase prompt. Still untested: whether a host removes a form the server withdraws, which is why a watching handoff shows none.
