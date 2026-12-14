# Physical text entry

Use `type` for clipboard-free keyboard events at the current focus, in the keyboard layout the device uses. For text no layout types, use `set-value`, which replaces a named field's whole value through accessibility, or [paste](native-input.md#direct-unicode-paste) when the text must go to the current focus and replacing the device clipboard is acceptable.

## Current direct implementation

```sh
manzanero type 'Ab9!z' --device <UDID>
manzanero type --layout spanish-iso 'Año ¿qué?' --device <UDID>
MANZANERO_KEYBOARD_LAYOUT=german manzanero type 'Grüße' --device <UDID>
manzanero keyboard-layouts
manzanero key backspace --device <UDID>
manzanero set-value --id <identifier> 'mañana 🚀 中' --device <UDID>
manzanero paste 'mañana 🚀 中' --device <UDID>
```

`set-value` is the same operation as on a simulator, with the same guards, receipt and limits; see [set-value](simulator-input.md#unicode-text-set-value). On a physical device it selects the app at the display centre, as `press` does, and takes the device lease.

`type` and MCP `type_text` with `platform: physical` use the in-process CoreDevice/Indigo keyboard route. No virtual keyboard registration, helper executable or clipboard write is used.

## Layouts

The device turns key codes into characters with its own hardware-keyboard layout (Settings › General › Keyboard › Hardware Keyboard), so the caller names that layout: `--layout <name>`, else `MANZANERO_KEYBOARD_LAYOUT`, else `us`. MCP `type_text` takes a `layout` field (default `us`) and does not read the server's environment. Names are those `manzanero keyboard-layouts` (MCP `list_keyboard_layouts`) prints, such as `us`, `spanish-iso`, `german`, `french`, `british`, `us-international-pc`; case, spaces and punctuation are ignored, so the iOS name `Spanish - ISO` works too. Note that Apple's `spanish` is the legacy Spanish layout; modern Spanish keyboards are `spanish-iso`.

The character table comes from the macOS layout of that name ([research](../archive/keyboard-layouts.md)): every character the layout produces plainly, with Shift, with Option, with Shift+Option, or with one dead key followed by one key, plus tab and LF newline. Text is `1...512` characters; the first character the layout cannot produce refuses the whole text before any device access, with a message naming it and its position and pointing to `set-value`. Each character's strokes are translated again before sending, so the schedule produces exactly the text on a device that uses that layout. For `us`, ASCII text gives exactly the schedule of the former fixed US table.

**The device's own layout is not read on a physical device.** No Apple tool exposes it; the receipt's `deviceLayout` says `not-read`, and the text is right only if the phone uses the named layout. A wrong name types wrong characters without any error. (On a simulator the setting is read and a different explicit layout is refused; see [simulator input](simulator-input.md#keyboard-layouts).)

### The keyboard type

```sh
manzanero type --layout latin-american --keyboard-type ansi '|° ¿qué?' --device <UDID>
```

The device applies its own keyboard type (on iOS, Settings › General › Keyboard › Hardware Keyboard › Keyboard Type: ANSI, ISO or JIS) to the keys this tool sends, and in some layouts it changes what a key types. `--keyboard-type ansi|iso|jis` (MCP `keyboard_type`) builds the table for that type; without it the table is ISO's, exactly as before the option, so every invocation without it sends the schedule it always sent. The receipt and the `--dry-run` plan name the type in `keyboardType`. `fill --keys` takes the option too, and so does a `type` step of a `batch`. `key` names keys by their place, not characters, and takes no layout or type.

Which layouts it matters for, on the Mac's own tables (`manzanero keyboard-layouts` lists each layout's `keyboardTypes`, the types grouped by the table they give):

- **ANSI against ISO: 13 layouts**, and only on the key left of 1 and the key beside the left Shift (HID 53 and 100): `latin-american`, `turkish-standard`, `canadian-french-pc`, `russian-win`, `arabic-pc`, `arabic-azerty`, `lithuanian-lst1582`, `uzbek-cyrillic`, `persian-isiri2901`, `guarani`, `kaingang`, `nheengatu` and `wixarika`. In Latin American, under ISO HID 53 types `<` (Shift `>`) and HID 100 `|` (Shift `°`); under ANSI both keys type `|` and `°` and no key types `<` or `>`, so `--keyboard-type ansi` refuses `<` before anything is sent.
- **JIS against ISO: 114 layouts**, on more keys: US, ABC and other US-like layouts type Shift+2 as `"` and the bracket keys shifted along under JIS, as a Japanese keyboard does. Latin American is the same under JIS as under ISO.
- **The rest, 137 of the 262 on the test Mac, are the same under every type**: Spanish – ISO, German, French and British among them. The type does not matter for them.

The simulator applies the ISO table whatever keyboard type its simulated hardware keyboard is attached with ([simulator input](simulator-input.md#keyboard-layouts)), so there `--keyboard-type ansi` types the ANSI table's keys into an ISO device: the option is for a device whose setting is ANSI or JIS.

A device's type cannot be read. `detect-layout` works it out where the layout's tables differ ([below](#finding-the-layout-detect-layout)). On a phone set to ANSI, Latin American typed with the default table gave `|°|°` for `<>|°`, and `detect-layout` without the types answered `no-match`; under ISO or JIS the default table typed exactly ([verification](../verification/iphone.md#the-hardware-keyboards-type-row-and-a-layout-after-the-service-is-gone-2026-11-27)). On the same phone set to JIS, Spanish on ABC, `detect-layout` named the US-like layouts with `keyboardType: jis`, and `type --layout us --keyboard-type jis '@"[]^:'` typed exactly while the default ISO table gave `"*@[&+`; Latin American, Turkish F and Canadian – PC were named with ANSI or ISO as set ([verification](../verification/iphone.md#the-keyboard-type-under-iso-and-jis-a-us-like-layout-under-jis-and-the-layouts-spanish-offers-2026-11-27)).

**Do not assume `us`.** A phone picks a layout without anyone choosing one, probably from its language: the test iPhone 13 mini, set to Spanish, applied Spanish – ISO, so the default `us` typed wrong punctuation there while `--layout spanish-iso` typed every character exactly, including Shift, Option and dead keys ([verification](../verification/iphone.md#keyboard-layouts-on-the-phone)). Find it with `detect-layout` first.

## Finding the layout: `detect-layout`

```sh
manzanero launch com.lemambo.manzanero.probeapp --device <UDID>
manzanero detect-layout --id probe.text.field --device <UDID>
manzanero type --layout spanish-iso '¿Qué? <º> @€' --device <UDID>
```

`detect-layout` (MCP `detect_keyboard_layout`) types a short probe into one named text field, reads what arrived and compares it with what every keyboard layout on this Mac would have typed. It works on physical devices and simulators. The field is named with `--id` or `--label`, and `--index` (MCP `index`) chooses among several that match, by position; `--with-value` and `--handle` are refused, because the probe changes the field's value, and so is `--match`: the field is named exactly. The command's help lists those options with the shared selector group all the same.

- **The probe** is computed from the Mac's layouts when the command runs, under each keyboard type: a layout whose types give different tables is one candidate per table (262 layouts give 387 tables on the test Mac). It is a greedy choice of letter, digit and punctuation keys, with and without Shift: each key is the one that best tells the layouts apart, and only when no key tells them apart any better, the one that best tells a layout's keyboard types apart. Never Option, Return, Tab, Escape, space or arrows; a key that types a control character in any table is not used; ties prefer keys that are not letters; and no table may be left with a dead key pending at the end. On the test Mac it is the same 12 keys as before the types were compared: they tell the 262 layouts apart in 215 groups and the 387 tables in 288, and its second key is HID 53, which splits every ANSI table from its ISO one. 21 layouts (Indic and other scripts such as `telugu` and `urdu`) differ between JIS and the other types only on keys the probe does not press, mostly under Option. `--dry-run` prints the keys and the counts without contacting the device.
- **Steps.** Read the field's value from the tree; `set-value` it to `x`, with the guards of `press` and the settable check (this focuses it with the caret at the end, and keeps the probe from starting a sentence); type the probe as HID keyboard events; read the field again and take what follows the `x`; compare.
- **Result.** `status` is `detected` (one layout; `layoutOption` is the `--layout` value to use), `ambiguous` (several layouts that type the same probe; all are listed, and they can still differ on keys the probe does not press, such as Option ones) or `no-match` (with the text that `arrived` and hints, under no keyboard type). It never picks one of several. The ten US-like layouts (`us`, `abc`, `us-extended`, `australian`, `canadian`, `dutch`, `brazilian`, `polish-pro`, `turkish-qwerty`, `unicode-hex-input`) differ only under Option, so a US device comes back `ambiguous` among them; any of them types the same non-Option characters.
- **The keyboard type**, beside the layout. Each listed layout has `keyboardTypes` (the types under which it types what arrived), `keyboardTypeStatus`, `keyboardType` and `typeOptions`:
  - `determined`: the types listed give the layout one table and the others another, so `keyboardType` is the one to pass. Under ISO or JIS, Latin American gives `keyboardTypes: [iso, jis]` and `keyboardType: iso`, since those two type it alike; under ANSI, `[ansi]` and `ansi`.
  - `not-needed`: the layout types the same under every type (Spanish – ISO, German), so the type is not determined and does not matter; `keyboardType` is null.
  - `undetermined`: the types that match give the layout different tables that differ only on keys the probe does not press; check the device's setting and pass it.

  With one layout the same fields stand at the top, with `keyboardTypeNote` in words, `typeOptions` (`--layout latin-american --keyboard-type ansi`, or `--layout spanish-iso` alone) and `typeTextFields` (MCP `type_text`'s `layout` and `keyboard_type`). With several, the top `keyboardTypeStatus` is theirs when they agree and `per-layout` when they do not; the US-like group comes back `per-layout`, as `us` and `abc` are the same under ANSI and ISO and differ under JIS, while `australian` and `dutch` are the same under all three.
- **What a caller does next**: pass `typeOptions` (or `typeTextFields`) to `type`. A layout that came back `not-needed` needs no `--keyboard-type`.
- **Restore.** It deletes what the field holds with that many backspaces and reads it again. An empty field reads as its placeholder, so getting the first value back means the field was empty and is restored (`cleared-to-original`); otherwise the first value is set back with `set-value` (`set-value`). `restore.confirmed` says whether the read-back matched. If the backspaces did not all arrive, it stops with `not-cleared` rather than write the placeholder as text. Cancellation (SIGINT, SIGTERM, MCP) still restores, and says so on stderr. No setting is read or changed on a physical device.
- **Simulator.** The simulator's own `hw=` setting is reported in `deviceSetting`, with `agrees` when it names a layout; `hw=Automatic` names none.
- **Which field.** Autocorrection, auto-capitalisation, smart quotes and dashes, input methods (Japanese, Chinese, Korean) and fields that filter or reformat input all change what arrives. Use a plain text field with those off; the probe app's `probe.text.field` is the reference. A field that does not keep `x` as set is refused before typing. When nothing matches but a layout would after undoing a case change or smart punctuation, the result lists it under `matchesAfterUndoing`, as a hint only.

It sends input (about 30 key events and up to two set-values) and takes the device lease. The steps are existing operations run one after another, so it takes 7–9 seconds.

What is verified: US, Spanish – ISO, German, French and Latin American on a simulator ([verification](../verification/simulators.md#keyboard-layouts-on-the-simulator)). On one phone: Spanish – ISO, and ABC, Austrian and Latin American after they were chosen in Settings while a keyboard service was held ([verification](../verification/iphone.md#hardware-keyboard-layouts-on-the-phone-with-a-keyboard-service-held)). Latin American was detected under the ISO and JIS keyboard types and not under ANSI before the types were compared (above). `detect-layout` found Spanish – ISO on that phone and the explicit setting on a simulator in four settings ([verification](../verification/simulators.md#layout-detection)). Since the types are compared it reports Spanish – ISO on that phone with the type `not-needed`, and on a simulator Latin American with `keyboardTypes: [iso, jis]` ([phone](../verification/iphone.md#the-keyboard-type-in-detect-layout-and-type-on-the-phone-2026-11-27), [simulator](../verification/simulators.md#the-keyboard-type-in-detect-layout-and-type-on-a-simulator-2026-11-27)). On that phone, set to ANSI, Latin American is reported as `ansi`, and the ANSI table typed what the phone types and refused `<`, which that phone has no key for ([verification](../verification/iphone.md#the-keyboard-type-worked-out-on-the-phone-with-spanish-on-latin-american)); set to ISO and to JIS it was reported with those types, and Turkish F and Canadian – PC with the type in force ([verification](../verification/iphone.md#the-keyboard-type-under-iso-and-jis-a-us-like-layout-under-jis-and-the-layouts-spanish-offers-2026-11-27)).

## Focus and other state

Typing acts at the current focus. It does not focus a field, select all, inspect the value, change the hardware-keyboard layout or manage Caps Lock. Caps Lock, input methods (Japanese, Chinese, Korean), autocorrection and the application can change the resulting text.

Tab may move focus; LF generates Return and can submit a form. Choose a non-sensitive field and inspect the result before issuing follow-up actions.

The software keyboard does not need to be on screen for typing to arrive, and it can be kept away while text is entered: `settings --hardware-keyboard on` makes iOS count a hardware keyboard as attached, on a device only while a command or a `batch` holds it ([device settings](device-settings.md#a-hardware-keyboard-on-a-device)). An app then lays itself out as if no keyboard were on screen.

## Passwords and other secret text

`type`, `set-value` and `fill` take their text as an argument or from a file: `--text-file <path>`, or `--text-file -` for standard input (MCP: `text_file` on `type_text`, `set_element_value` and `fill_element`, a path on the server's Mac, relative to its working directory). The text is then not on the command line, where the process list, shell history and an agent's transcript show it:

```sh
security find-generic-password -w -s <service> | manzanero type --text-file - --device <UDID>
manzanero fill --id password.field --text-file secret.txt --device <UDID>
```

- One trailing line ending (LF or CRLF) is dropped, since `echo` and `security … -w` add one and it would otherwise be typed as Return; a second one stays. The file must be UTF-8 and hold at most 1 MiB; each command's own limit still applies.
- Standard input is read only by a command run on its own: a `batch` step and an MCP call (whose standard input is the protocol) are refused and must name a file.
- Text from a file is concealed: a refusal names the character it cannot type by position only ("cannot type a character, character 3"), and `fill` does not echo what a mismatching field reads (`readBackValue`). A secure field reads back as one bullet per character and is compared by length, whatever the source. Plans and receipts give counts, never the text, for either source.
- This keeps the text off the command line, not off the device: `tree` shows a field's value as the app reports it, which for a secure field is bullets.
- A secure field, UIKit's and SwiftUI's alike, replaces its whole text with the first key typed after it takes the focus again, as with a person's typing; a plain field appends. So `type` into a secure field that already holds text leaves only what was typed; `fill` and `set-value` replace the value either way. Seen on an iPhone simulator, where `fill` and `set-value` from a file, and `type --text-file -`, put the text into both kinds of secure field with no trace of it in a receipt or on stderr ([record](../verification/simulators.md#switches-and-secret-fields-on-the-controls-probe-2026-11-30)), and the same on the iPhone 13 mini ([record](../verification/iphone.md#the-days-new-commands-on-the-iphone-13-mini-2026-11-30)).

## Scheduling and cleanup

The complete string is validated before device access. Each character maps to one or two Keyboard/Keypad HID usages; Left Shift and Left Option bracket a key that needs them, and every key is released before the next. A dead-key character is two such strokes.

Events use absolute monotonic offsets spaced by 10 ms. A schedule holds at most 2048 events (20.47 seconds), the former worst case of 512 shifted characters; Option and dead-key characters need four to twelve events each, so a long text of them is refused with the count and should be split. Those are requested host times, not guaranteed device delivery times. The C boundary independently checks usages (main block, F1–F12, the navigation block, arrows, Non-US backslash 100, and the left Control, Shift, Option and Command keys, the last two sets also for [`key`](native-input.md#direct-named-keyboard-keys)), counts, balanced transitions and complete release.

Cancellation or transport failure stops future typing and attempts release of the outstanding key set. The operation never replays a partial string. Forced exit, crashes or transport loss can prevent cleanup, and already-entered text is not rolled back; after a typing failure with an unknown outcome, or a typing process that died, input to the device is refused until [`clear-quarantine`](native-input.md#quarantine-after-an-uncertain-release). A cancellation between the two strokes of a dead-key character can leave the dead key pending on the device. See [input cancellation](native-input.md#task-cancellation-and-release-attempts).

## Result and evidence

The receipt contains counts, `layout` (the name), `layoutIdentifier` (the macOS identifier), `keyboardType` (the type the table was built for) and `deviceLayout`, not the supplied text. `verified`, `insertionVerified` and `releaseVerified` remain false. The dry-run plan has the same layout fields and `deviceLayoutCheck`.

CLI and real MCP mixed-case/digit/punctuation strings were visually checked in Settings search on iPhone 13 mini with the former US table, then cleared. Letters, digits and `!` are the same in US and in Spanish – ISO, which that phone uses, which is the likely reason those checks looked right. With `--layout spanish-iso`, a 76-character punctuation string and texts with Shift, Option and dead keys read back exactly from the probe's field ([verification](../verification/iphone.md#keyboard-layouts-on-the-phone)). This is scoped evidence, not complete layout/field coverage or maximum-length delivery; MCP `type_text` with a layout has not been run against a phone.

```sh
mise run test:mcp-type <UDID> 'mCp2!x'
mise run test:mcp-type <UDID> 'Año ¿qué? <º>' spanish-iso
```

The live task types into the current field and writes its screenshots and receipt as working files under `tmp/`. It does not choose or clear a field or change the phone's layout. Do not use secrets as test text.

## Historical implementation

The retired Rust bridge registered an owned virtual mainKeyboard and attempted reset/removal. That path has been removed. Its cleanup and layout assumptions are not the current Indigo implementation's guarantees.

## Rules for changing this

- **Typing in a named layout** builds its tables from the Mac's own keyboard layouts (`KeyboardLayout.swift`; every Text Input Sources and `UCKeyTranslate` call runs under one lock, because concurrent calls crashed); `detect-layout` is `LayoutDetection.swift`. A phone's layout cannot be read.
- Tables are built per keyboard type (`KeyboardLayout.KeyboardType`: ANSI, ISO, JIS; `UCKeyTranslate` types 40, 41, 42): `type --keyboard-type` names it, ISO by default, and without it the operands and the schedule are as they always were (a test holds that).
- A phone's type cannot be read either, except by `detect-layout`, which compares each layout's distinct tables (types that type a layout alike are one table) and reports the type with the layout, or `not-needed` for the layouts every type types alike; its probe keys are chosen for the layouts first and for the types only after. A simulator applies ISO whatever its simulated keyboard's type, so a type other than ISO can only be shown on a device.
- Unicode entry is `set-value` on both platforms (`DirectAccessibilitySetValue` over `AccessibilityValueSetting`).
- `detect-layout` refuses `--with-value`, `--handle` and `--match` ([direct accessibility](direct-accessibility.md#rules-for-changing-this)).
