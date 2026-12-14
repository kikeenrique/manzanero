# Verification: recording, frames and sound

What was observed about the device's video and sound streams, `record` and `frames`. Part of the [verification record](readme.md).

## Sound across a pulled cable

2026-11-22, the iPhone 13 mini (iOS 27.2.1), the probe launched with `-ProbeTone YES` at the phone's volume as the human owner left it, `record <movie> 60 --backend coredevice --audio` on the tool's own tunnel over the cable, the human owner pulling the cable and putting it back. A first 60-second recording ran whole with no restart (6008 sound packets, none lost, 60.08 s of sound, 57 receiver reports): the cable had stayed in. In the second the cable was pulled about 8 s in: exit 0, `status: recorded`, a 60-second movie of 864 source pictures, `recovery: {restarts: 1, gaps: [{atSeconds: 7.79, seconds: 7.312, reason: stream-ended}]}`, and `audioTrack` with 5314 packets, `packetsLost: 0`, `packetsRefused: 0`, `secondsWritten: 53.14` (the movie less the gap), `restarts: 1` and 49 receiver reports summed over both sessions. The probe was closed afterwards. Not shown: whether the sound after the restart is in step with the picture (a measurement with the probe's flashes was started and stopped at the human owner's request before it was read), a lost link that needed the stop of both streams by identifier (unit-tested only), the Apple TV.

## An offer that asks for RTCP feedback

**2026-11-17, about 23:50**, the same phone, woken to its lock screen (`wake`: `awake-locked`), macOS 27.2.1, AVConference 2260.15.1. The one experiment the owner approved, to decide whether keyframe requests are worth building.

What was found first, on the Mac only: Apple's `AVCMediaStreamNegotiator` builds the whole offer and has no option for feedback. The request is a flag on its local configuration (`-[VCMediaNegotiatorLocalConfiguration setAllowRTCPFB:]`, reached as `mediaNegotiator.localSettings`), off by default for screen sharing, and it is field 5.2 of the offer's media blob. The blob is cached when the negotiator is created, so it has to be regenerated (`negotiationData`, `setMediaBlobCompressed:`) for the flag to reach the offer. In a loopback between two negotiators on the Mac the negotiated value was the AND of the two sides, and a stock answerer declined an asking offer. The offers that AXe and idevice reproduce from Apple's own client also leave the flag off.

A scratch build set the flag and regenerated the blob before `createOffer` when an environment variable was given. Two recordings, one after the other:

| Command | Observed |
| --- | --- |
| `record <new>.mp4 5 --backend coredevice`, stock offer | `recorded`, `frameDecoded: true`, 89 source frames, 5 receiver reports sent, 5 sender reports observed, `rtcp.negotiatedFeedback: disabled`. This is the second reading of the stock offer |
| The same with the asking offer | `recorded`, `frameDecoded: true`, 87 source frames, 5 and 5 reports, cleanup as before, `rtcp.negotiatedFeedback: disabled` |

So the phone was asked and did not agree, and asking did no harm to the stream. The offer's bytes were not dumped in that run; that it carried the flag rests on the loopback with the same calls and on every interface guard passing. One phone, one iOS version.

Decision that follows, as the owner set it beforehand: keyframe requests over negotiated feedback (PLI/FIR) are dropped, and recovery is to be a restart of the stream. The scratch change was not kept: it added four private interfaces for a result that is now known.

## The Apple TV's still screen, and a restart it did not need

2026-11-21, about 20:30, the Apple TV 4K (tvOS 27.2) at the human owner's word, the room kept quiet: video only, the tvOS probe in front (its still screen, Button A focused), nothing pressed. Its display reported `external`; the television was on.

- **Pictures on a still screen.** `frames … --count 1000 --seconds 60` (no `--interval`, so every picture that arrived) saved 69 pictures, all in the first 4.7 s, a median of 61 ms apart and at most 165 ms; then none for the rest of the minute. A second run of 30 s with `MANZANERO_KEEP_STREAM=1` did the same (68 pictures, the last at 4.84 s) and kept 1002 packets: the video's up to about 5 s, and then one 48-byte packet with sequence number 12 and an unchanged timestamp, 30 times, once a second, a series of its own beside the video's (sequence numbers near 53606). So unlike the phone, whose still screen delivered a picture at least every 119 ms, a still Apple TV screen stops sending video after about five seconds.
- **A restart it did not need.** `record … 15 --backend coredevice`, the first Apple TV recording since recovery was built, restarted its session once: `recovery.gaps` held one `no-pictures` gap at 4.9 s. Recovery counted every datagram as traffic, so the repeated packet made "packets and no picture for 3 s" a stall. Counting only new video packets (the negotiated payload type, a new sequence number and timestamp) still left one restart in a 30-second recording: the repeat's first arrival is new, and one packet within the 3 s was enough. With the stall also needing a new video packet within the last second (`RecordingRecovery.flowNanoseconds`; a stream that fails to decode sends tens a second), a 30-second recording of the same screen had `restarts: 0` and no gap, 73 source pictures, the last one held to the end, and a confirmed stop.

So silence cannot be a sign of a lost stream on an Apple TV: its still screen is silent, apart from that repeat, for as long as nothing moves.

## The Apple TV's video stream, read packet by packet

On 2026-11-20, the Apple TV 4K (tvOS 27.2) over the network, macOS 27.2.1, Xcode 27.2, on the human owner's word. The Apple TV had gone to its screen saver, a drawn scene that moves and zooms slowly; `frames` was let through its refusal by an experiment switch (`MANZANERO_TV_CAPTURE=1`), and each packet's header and first bytes were written out during the runs. This sends the device no input.

| Step | Result |
| --- | --- |
| `frames`, the video stream alone, seven runs of up to 8 seconds | The stream is not blank: 707 packets in the first second and a half of one run, 1462 packets and 251 pictures in 8 seconds of another, 0.4 to 0.9 MB for each saved image |
| The first saved frame of each run | A clean, whole picture of the screen, as a screenshot showed it, in the top-left 2400 × 1350 of the 3168 × 1792 frame, with a black line under it and grey to the right and below |
| A frame 0.27 s after the first | Clean too, and the scene had moved: the pictures that follow the key frame decode |
| Frames from about 0.4 s on, to 8 s | Damaged wherever the picture moves, and never repaired. Outlines of the scene appear in the grey area, at a larger scale than the first frame: the house and the pumpkins drawn about a third bigger, reaching the frame's edges |
| The packets | No gap in the sequence numbers in any run. One key frame (30 to 53 packets), then one slice for each picture, numbered 1, 2, 3 and so on without a jump. Pictures 1 to 7 are small (0.3 to 2.4 kB); from the eighth they are 7 to 29 kB, and their slice headers change from a reference set named in the stream's parameters to one written in the slice |
| The stream's parameters | 3168 × 1792 coded, 8 bits, no tiles, wavefront rows, one layer, no extension in the picture parameters or the slice headers. Nothing there announces a change |
| Each packet's RTP header extension | Four bytes: the number of packets of its picture, and a picture counter. Its profile word is `9011` on the key frame and again on one later picture, the first large one, and `9001` on the rest |
| The same with the device's system audio stream started first, in the same client session, as Apple's Device Hub does | The audio stream started, both stopped and were confirmed stopped, and the picture was damaged in the same way |

So the earlier reading was wrong: the picture does not leave the Apple TV blank. The "black rectangle on grey" of 2026-11-18 was a dark screen in the top-left of the frame, and its few packets were a picture that did not move. The device starts by sending the screen at 2400 × 1350 inside the larger frame and, some pictures later, sends it larger without a new key frame; this tool's decoder (VideoToolbox, fed the stream as it comes) predicts the larger pictures from the smaller ones and shows damage. Apple's Device Hub, which receives the same stream through AVConference, shows it right, so AVConference knows of the change. The picture marked `9011` in the header extension was taken for the signal; a longer capture showed that mark recurring on a period ([below](#the-same-stream-from-a-still-screen-kept-and-read-again)). The audio stream is not the cause, and its code was taken out again.

Not shown: what AVConference does at that picture (a new decoder, a rescaled reference, a request for a key frame); whether the device can be kept at the first scale; a still screen for more than the 2026-11-18 run; `record`; whether an iPhone's stream ever changes scale the same way.

### The same stream from a still screen, kept and read again

Later on 2026-11-20, once the human owner allowed the device again, with the room to stay quiet: no audio stream, no volume key. The Apple TV had been asleep for some hours. The first `remote home` was refused before any input ("Apple HID service did not become ready; no input sent."), a screenshot timed out after 60 seconds, and `launch` answered; the Mac's log showed the sleeping device answering `remotepairingd`'s heartbeats after 1.4 to 34 seconds. A second `remote home` four minutes later was dispatched and a screenshot showed the tvOS probe, now in the light appearance. So a sleeping Apple TV can be slow enough to fail the 3-second readiness wait, and the press is then not sent.

One `frames` capture of the probe's still screen with `MANZANERO_TV_CAPTURE=1`: 6 seconds, 1318 packets, 302 pictures, cleanup confirmed, and the stream kept as it arrived (1.4 MB).

| Read from the kept stream | Result |
| --- | --- |
| The NAL unit types | 20 once (the key frame), 1 for every other picture, and the three parameter sets once. No second key frame, no new parameter set, no SEI |
| Picture sizes | The key frame 41 kB; pictures 1 to 7 from 0.4 to 1.5 kB; **picture 8, 32.6 kB, and picture 10, 30.5 kB**; then 1 to 2 kB each, with one of 12 kB and one of 16 kB, on a screen where nothing moves |
| The mark in the RTP header extension (`9011`) | On the key frame and then on one picture in about 25 (pictures 23, 48, 74, 99, …), each about 4.2 kB. It recurs on a period, so it is not the signal of the change of scale, as was guessed in the first run |
| The last saved frame | The probe's screen three times over, at three sizes: sharp at the smallest, in the top-left 2400 × 1350, and as outlines at a middle size and at the full frame's size, where "Row 30" to "Row 40" and "Col 21" to "Col 30" stand at the places they have on a screenshot |

So the device steps the picture's size up twice, at pictures 8 and 10, about a third of a second in, each time as an ordinary predicted picture as large as a key frame. A decoder that predicts them from the smaller picture it holds adds the larger picture's edges on top of it, which is what this tool's frames show. The sender must be predicting from its own picture scaled up, and nothing in the stream says so: the receiver that shows it right, Apple's AVConference, has to know by another way.

Not shown: that way. The leads are AVConference's receiver on the Mac, and the session event channel Apple's Device Hub gives each stream and this tool does not ([record](apple-tv.md#device-hubs-screen-view-of-the-apple-tv)).

### A second decoder, and VideoToolbox's resolution adaptation

On 2026-11-20, on the Mac only, from the stream kept in the capture above; nothing was sent to the device. The human owner asked whether the stream has an identifiable format.

| Step | Result |
| --- | --- |
| The stream identified by `ffprobe` (ffmpeg 's own software decoder, used here to read a file and for nothing else) | HEVC, Main profile, level 5.1, 3168 × 1792, 4:2:0, 8 bits; 301 pictures |
| The same stream decoded by ffmpeg, pictures 5, 12 and 200 | No warning or error, and picture 200 is the picture this tool saved: the probe's screen at three sizes on top of each other |
| VideoToolbox's exported names, read from the SDK | A resolution adaptation of its own: `kVTCompressionPropertyKey_VideoResolutionAdaptation` on the encoder, and on the decoder `kVTDecompressionPropertyKey_VideoResolutionAdaptationType`, `kVTDecompressionPropertyKey_ActiveVideoResolution` and `kVTDecodeFrameOptionKey_ActiveVideoResolution`, with the keys `kVTDecompressionResolutionKey_Width` and `…_Height` |
| What a decoder session for this stream says it supports | `ActiveVideoResolution`, a width and a height, readable and writable and allowed among a frame's own options; `VideoResolutionAdaptationType`, with no description of its values |
| The stream decoded with `VideoResolutionAdaptationType` set to 1 or 2 and `ActiveVideoResolution` set on the session before pictures 0, 8 and 10 | Accepted each time, and the picture is unchanged |
| The same with the active resolution among each frame's options (`VTDecompressionSessionDecodeFrameWithOptionsAndOutputHandler`), as 2400 × 1350, 2880 × 1620 and 3168 × 1782 | Every picture refused, error -12911 |
| The same as 2400 × 1344, 2880 × 1632 and 3168 × 1792 | Every picture decoded, and the picture is unchanged |

So the format is identified and standard, and a standard decoder gives the damaged picture: this tool's decoding is not at fault, and the stream is not complete by itself. The missing part has a name: the sender uses VideoToolbox's resolution adaptation, in which the encoder changes the picture's size between key frames and the decoder is told the active size of each frame. The decoder on this Mac takes that option for each frame and checks its sizes, since some are refused, but the three sizes tried, which were measured from the saved frame, did not change what it decodes.

Not shown: the values Apple's receiver passes (the sizes, the adaptation type, and whether something else has to be set when the session is made), which are in AVConference's code; and how the receiver learns each frame's size, which is not in the packets' header extension and not in the stream.

### The Apple TV's video, fixed: an offer without resolution adaptation

On 2026-11-20, first on the Mac only, then on the Apple TV 4K (tvOS 27.2) with the tvOS probe in front, woken with one `remote home` and put back to sleep afterwards; no audio stream and no volume key.

On the Mac: the texts around VideoToolbox's resolution adaptation in the system libraries name it in the feature lists AVConference negotiates (`RVRA1`, `VRAE`, "Unknown vra reference scaling method", `vra_width`, `vra_height`). The screen-sharing settings this tool's offer is made from carry, for the HEVC payload, the feature list `FLS;VRAE:0;SW:1;`: the tool, through Apple's negotiator, was offering the adaptation to the device. With `VRAE` taken out of the negotiator's local video configuration (`mediaNegotiator.localSettings`, `mediaConfigurationForMediaType:` 2 and 3, `videoFeatureStrings`), the negotiator's blob shrank from 205 to 193 bytes, and the offer made again from it (`setMediaBlobCompressed:`, `createOffer`) from 495 to 483.

| On the Apple TV 4K | Result |
| --- | --- |
| `frames`, 6 seconds, with that offer | 1296 packets, 301 pictures, cleanup confirmed. The saved frames are the probe's screen as the screenshot before showed it, whole, across the frame |
| The kept stream | One key frame of 43 kB, then pictures that grow from 0.4 to 8 kB over the first second: no picture of key-frame size at the 8th or the 10th, so no step in size |
| `frames` with no switch set, after the change was made the behaviour for an external display | `captured`, 223 pictures in 5 seconds, frames saved at 3168 × 1782: the display's shape in the stream's width, without the ten black rows the frame ends with |
| `record tv.mp4 5 --backend coredevice` | `recorded`, 77 source frames, `frameDecoded: true`, `audio: false`; an H.264 movie of 3168 × 1792 and 78 frames whose picture at 3 seconds is the probe's screen. The movie keeps the ten black rows at the bottom |

So recording and `frames` work on the Apple TV: its pictures were damaged because this tool offered a feature its decoder cannot follow, and without the offer the device sends a stream any decoder shows right. The refusal is gone. The change applies to an external display only; a phone's offer is as it was.

Not shown: a screen that moves (the earlier, damaged runs were of the screen saver; these were of a still screen); a longer recording; the same offer to an iPhone, whose recordings have not shown this damage; whether the device now holds one picture size or changes it with key frames, over more than six seconds.

## Sound in a recording

On 2026-11-20, the iPhone 13 mini (iOS 27.2.1) on its cable and the Apple TV 4K (tvOS 27.2), macOS 27.2.1, Xcode 27.2, the human owner at the phone for part of it.

| Run | Result |
| --- | --- |
| The audio stream started beside the video on the phone, nothing playing | Both streams start, both stop and are confirmed gone. RTP payload type 101, 48 kHz; a packet every 10 ms, each with the same four-byte payload (`00 68 34 00`); a sender report about every second |
| The same with the iOS probe's first tone (a sine wave from `AVAudioEngine`) | The same silent packets. The human owner heard no tone: the player was broken |
| The human owner opened Device Hub's screen view of the phone and played a film in Apple's TV app | Sound came from the phone and from the Mac. The player had started muted. Device Hub's two start requests, read from the Mac's log: audio first, then video, one client session, no sender port named, an event channel with each |
| The tool's recording while the TV app played, twice | The first 8 packets carry sound (about 380 bytes each), every later one is the silent four bytes. The human owner saw the player mute itself when the recording started |
| The sender port left out of the tool's audio request, as Device Hub leaves it out | No difference |
| The probe's second tone (four beeps from `AVAudioPlayer`), which the human owner heard | 394 of 656 packets carry sound, from the first to the last; the others fall in the gaps between beeps |
| Those packets decoded on the Mac with AudioToolbox, as AAC-ELD at 48 kHz, stereo, 480 samples a packet, each payload taken whole | All 656 decoded, none refused; the peak is half of full scale, the level the probe plays at. The human owner was sent the sound |
| `record sound.mp4 8 --backend coredevice --audio` on the phone with the beeps | `recorded`, `audio: true`, 811 packets, none lost or refused; a movie with an H.264 picture of 8 seconds and an AAC track of 7.79 seconds at 48 kHz stereo, peak −4.5 dB |
| The same for 5 seconds on the Apple TV 4K, the silent tvOS probe in front | `recorded`, `audio: true`, 512 packets, none lost; an AAC track of 4.82 seconds beside the 3168 × 1782 picture. The device was woken for it and put back to sleep |
| A recording attempted while Device Hub's screen view of the phone was open | Refused: "Another media session is active"; the phone's status showed two sessions that were not the tool's |

So the stream works as Apple's own client uses it; the event channel is not needed for sound; and an app can mute its own player when the screen is captured, which no request of the tool's causes or can undo.

Not shown: sound on the Apple TV with something playing; picture and sound in step; a long recording and its drift; an iPad; whether the phone's volume at zero empties the capture (four volume steps up made no difference to a silent capture, which says little).

## Native media and recording

## Current owned path

**2026-11-14 — Apple negotiation, RTP/HEVC, VideoToolbox and AVFoundation.**

Read-only media-status passed through diagnostic, CLI and real MCP: support flags 972, AVC 2260.15.1, no running sessions in the checked state. This did not prove how earlier sessions ended or turn capability flags into capture proof.

Standard-RTP reception then delivered real packets under validated endpoint/cipher/profile bounds. HEVC reconstruction/VideoToolbox checks decoded 71 pictures with a Home input check and 65 without UI input. The tested coded image is 1136×2464 despite negotiated 1136×2448; only bounded padding is accepted.

Short CLI H.264 and MCP HEVC movies finalized and independently decoded with owned stop, fresh absence and tunnel release acknowledged. Later pixel-buffer work removed the movie JPEG roundtrip.

| Recording check | Observed result |
| --- | --- |
| 35-second CLI HEVC | 559 source frames, 35 local receiver-report sends; decoded artifact and required cleanup |
| 300-second CLI HEVC | Exactly 300 seconds, 5966 source frames, 295 report sends and 300 validated sender reports; stationary-screen scope |
| 20-second real MCP interaction | 360 frames and 20/20 report counters; 137-node AX read during capture, Home dispatch, then zero sessions |
| Temporal samples from interaction movie | Independently viewed Settings at time zero and Home near 18.983 seconds; numerical image difference alone was not the semantic assertion |

The interaction check establishes one AX-read/Home workflow during recording, not all gestures or every movie frame. The five-minute check does not prove motion quality or sustained frame rate.

Key checkpoints: `68beb1f`, `504ca28`, `d8aba6f`, `f88327f`, `d0c3e30`, `2ed88bc`, `3b5727b`.

## Frames on the phone

**2026-11-16**, iPhone 13 mini (iOS 27.2.1, wired), macOS 27.2.1, Xcode 27.2 (27B52), CoreDevice 651.32, AVConference 2260.15.1, debug build run from this checkout (the firewall rule covers it; `doctor` reported `allowed`). The probe app was in front unless noted.

| Check | Observed |
| --- | --- |
| `frames` against the bridge's decoded-JPEG mode (the first version) | Refused at once: `Installed AVCStreamOutput denies access to this process; no stream started`, tunnel release acknowledged. The installed `AVCStreamOutputAccess.plist` admits only named processes; `manzanero` is not one. `frames` was then built on the standard-RTP stream |
| `frames <dir> --count 10`, twice | 10 frames of 1125×2436, about 381 kB each (3.8 MB in all), stop reason `count`; setup 752–758 ms, first frame 506–526 ms after the stream request, 67 ms between frames on average; 2.4 s for the whole command. Owned stop, stream absence and tunnel release acknowledged |
| `frames <dir> --seconds 5 --interval 500` | 10 frames at 0, 567, 1037, 1560, 2029, 2562, 3028, 3527, 4037 and 4531 ms (mean 503.5 ms), stop reason `duration`, 7.3 s for the command. Before the interval grid, frames drifted to a 530–536 ms mean |
| `--seconds 30 --interval 200`, SIGINT after 4 s | Exit 130; 10 frames kept, `frames.json` `interrupted`, stderr summary with cleanup acknowledged; `media-status` afterwards: not running, 0 sessions |
| `--seconds 60 --interval 100`, SIGTERM after 4 s | Exit 143; 18 frames kept, `interrupted`, cleanup acknowledged, 0 sessions afterwards |
| Content | Frames opened as images: the probe app upright and readable (text-field caret visible in some, not others), then the Home screen after `button home`, then the probe app again after `launch`. The first Home frame showed a black 11-pixel strip on the right and 12 rows at the bottom: the stream is 1136×2448 for a 1125×2436 screen. After cropping to the display's bounds the frame matched a `screenshot` taken just after it in size and icon positions |
| Status bar | The first frame of a run showed the clock; later frames and a `screenshot` taken right after a run showed the screen-sharing indicator in its place. The home indicator and rounded corners are not in the stream |
| One image | `frames --count 1`: 1.78–1.86 s over three runs; `screenshot`: 0.69–0.72 s over three runs |
| MCP `capture_frames`, 5 frames at 200 ms, `image_max_edge: 400` | `isError: false`, 5 frames, inline 185×400 JPEG of 23 kB, scale 6.08. The same call sent right after `notifications/initialized` got no response (the known [open question](../roadmap.md#pending) of the time, since answered by [holding calls behind `initialize`](../guides/mcp.md#calls-sent-without-waiting)); sent a second later it answered. Later: fixed ([MCP calls sent without waiting](iphone.md#mcp-calls-sent-without-waiting)) |
| MCP cancellation (`notifications/cancelled`) 4 s into a 30-second capture | No response for the request, as MCP requires; 10 frames kept, `frames.json` `interrupted`, cleanup acknowledged, 0 sessions afterwards |

Not covered: landscape or upside-down displays, another device, runs longer than five seconds, the 1 GiB budget and the first-frame timeout on hardware, and two processes competing for the stream.

## Material media failures

- The installed `AVCStreamOutput` access validator denied this process. The probe now fails before starting media; no allowlist override, process spoof or framework hook was applied.
- Earlier frame probes started owned streams but captured zero frames. Session-specific stop/fresh absence/tunnel release were acknowledged in the scoped checks.
- Early standard-RTP attempts received no packets within their budget.
- An actual CLI movie attempt exceeded the twelve-second first-frame budget despite an active owned stream; cleanup was acknowledged and no successful movie was published.
- The default physical `devicectl` recording capability returned error 1001 on this prepared phone.
- Historical helper movies left a visible sharing indicator after local helper exit. That result is not current owned-stop evidence.

`rtcp.negotiatedFeedback` is implemented with guarded native getters. Installed signatures were checked (`@`, `@`, `B`); a live value was not obtained because the phone's display was off. No PLI/FIR request or recovery behavior has been verified.

Receiver-report counts are local sends/validated received reports, not remote acknowledgements or proof that reports caused liveness. Startup, keyframe/crash/disconnect recovery, rotation and other devices remain unfinished. See [recording](../guides/recording.md).

## Recording interruption and reuse

At `2bc1c3e`, real MCP cancelled a 30-second requested recording after its first frame and an active-status check. Owned cleanup was observed about 0.107 seconds after cancellation, fresh status found zero sessions, no cancelled destination was published and a new two-second HEVC recording succeeded.

At `ab422a6`, active EOF/SIGINT/SIGTERM checks each passed once:

| Event | Exit | Observed host shutdown interval |
| --- | --- | --- |
| EOF | 0 | About 0.090 s |
| SIGINT | 130 | About 0.148 s |
| SIGTERM | 143 | About 0.100 s |

Each acknowledged owned cleanup, emitted no pending success output/partial published movie, found zero sessions from a separate process and recorded again there. These are observations, not latency guarantees. Cancellation/reuse also passed after pixel-buffer integration.

Forced exits, startup/finalization interruption, blocked framework calls and independent controllers remain unverified. An acknowledged stop plus fresh absence does not prove destruction of every native resource.

## Upright pictures in landscape

**2026-11-25, evening**, the iPhone 13 mini (iOS 27.2.1) on its cable, the iOS probe in front, the phone turned with `rotate`.

| Step | Observed |
| --- | --- |
| Before the change, the probe launched with `-ProbeAllowRotation YES`, `rotate landscape-right` (`rot90`) | `screenshot` (Apple's `devicectl`): 2436 × 1125, upright. `frames --count 1`: 1125 × 2436, the interface on its side, its top-left corner at the picture's bottom left. The two commands disagreed |
| The same before that relaunch | The probe stayed portrait whatever the phone reported (`deviceOrientation: landscapeRight`, `currentOrientation: rot0`): it allowed landscape only with that option |
| After the change, the probe rebuilt (it now turns by default), in `landscape-right`, `landscape-left` and `portrait` | `frames`: 2436 × 1125, 2436 × 1125 and 1125 × 2436, `pictureTurn` 90, 270 and 0, each the size of the `screenshot` beside it; `record … 3`: 2464 × 1136, 2464 × 1136 and 1136 × 2464, 47 to 51 source pictures, `pictureTurn` in each result. The landscape-right picture and the landscape-left movie were looked at: upright, as the screenshot |

So `frames` and `record` now turn the panel's picture into the interface's orientation, as Apple's screenshot does, by the display's current orientation when the capture starts (`DirectTouchDisplay.pictureTurn`). A phone turned during a capture keeps the start's turn. The watch (a panel mounted sideways) and the Duo's inner display take the same rule.

**Later that evening, the Apple Watch Ultra** (watchOS 27.2.1, over the network), the watchOS probe installed for the run, launched and captured in one `batch` (a first try met the display going dark after the launch, a second a stale connection; the third, minutes later, ran whole): `frames` 422 × 514 and `record … 5` 448 × 528 (62 source pictures), both `pictureTurn: 270` and upright, the probe's rows reading normally; the `screenshot` beside them 422 × 514. Before the change the watch's pictures were 514 × 422 and sideways. The captures were deleted after reading and the probe uninstalled.

**Then the iPhone Duo**, unfolded by the human owner while the captures ran, its inner display (`LCD-1`, `currentOrientation: rot90`) the interface display, the iOS probe in front: `frames` 2016 × 1408 and `record … 3` 2016 × 1408, both `pictureTurn: 90` and upright, the probe reading normally in landscape; the `screenshot` beside them 2853 × 2007, landscape too. Before the change the inner display's pictures were 1408 × 2016 and sideways. The resolution stays what the device streams, about half the screenshot's. The captures were deleted after reading and the probe uninstalled.

## Sound across a pulled Ethernet cable on the Apple TV 4K

**2026-11-24, 17:08**, the Apple TV 4K (tvOS 27.2) on Ethernet, the tvOS probe's [tone](../internals/probe-app.md#a-tone) playing (`probe.tv.tone` read `playing`), with the human owner's word and at the television: `record tmp/tone-loss.mp4 60 --backend coredevice --audio`; the human owner pulled the Ethernet cable a few seconds in and plugged it back about ten seconds later.

| Observed | |
| --- | --- |
| Result | `status: recorded`, 60 s; `recovery.restarts: 2`, one gap `{atSeconds: 2.318, seconds: 17.778, reason: stream-ended}`; `audioTrack.restarts: 1`, 4262 sound packets, none lost or refused, 42.62 s of received sound |
| The track, its level every two seconds | The beeps from 0 to 2 s, digital silence from 4 to 16 s, the beeps again from 18 s to the end (RMS about 7400 to 8400); 59.92 s in all |

So a recording with sound recovers on the Apple TV as on the phone: the sound stream starts again with the session, and the gap is written as silence, so the sound after it keeps its place. The probe was closed twenty seconds after the recording ended and the device put to sleep.

Sound against picture, measured the same evening with AVFoundation from the movie itself: the times of the probe's white flashes (frames whose mean is near white) against the start of each round's first beep in the sound track (the first loud sample after the 0.4-second rest). The sound's rounds are exactly 1.600 s apart; the flashes, drawn by the probe at the display's pace, from 1.54 to 1.70 s.

| Movie | Picture after sound |
| --- | --- |
| A 20-second baseline with no loss, made for this (the probe closed in the same command) | −7 to +140 ms over twelve rounds, about +60 ms in the middle; one flash 487 ms late, a frame missed |
| The cable-pull movie, the one round before the gap | +38 ms |
| The same movie, the 25 rounds after the gap | +113 to +250 ms, about +150 ms in the middle, with no drift over 38 s |

So after a restart the Apple TV's picture runs about 0.1 s, some three frames, later against its sound than without one, and stays there; on the phone the sound after a restart was within a frame or two (2026-11-22). Part of the spread is the probe's own flash, which follows the player's position less the output latency the audio session reports.


## Music playing aloud, and a silent sound track, on the Apple TV 4K

**2026-11-24, about 16:30 to 16:50**, the Apple TV 4K (tvOS 27.2), Apple's Music app (`com.apple.TVMusic`) playing an Apple Music radio station, on the human owner's word, at the volume as it was; `record … --backend coredevice --audio`, the position read from the Now Playing progress bar's value (`TVMusic.nowPlaying.progressBar`, "1:45 elapsed, 6:05 remaining"), the human owner listening in the room.

| Run | Observed |
| --- | --- |
| 30 s, the station started by `press --id` on its tile | `status: recorded`, 3021 sound packets, none lost, 30.21 s written; every sample of the track zero. The human owner heard nothing in the room, so the run proved nothing |
| 20 s after blind `play-pause` presses | The presses were out of step with the player: the music was paused during the recording and started at the "pause" afterwards, as the human owner heard. Track all zeros, as it should be |
| 20 s with the playback checked first: two reads of the progress bar 3 s apart (1:48, then 1:55), then the recording, then a `play-pause` checked the same way (2:38 twice) | The human owner heard the music before, during and after the recording; the player advanced 51 s in 51 s, through the recording. 2008 sound packets, none lost; every sample of the track zero |

So a recording does not silence the Apple TV's own output (the human owner's question): the music went on aloud while the stream carried digital silence. Either Apple Music's protected audio is left out of the system audio the device streams, as FairPlay video is left out of its pictures, or the Apple TV's sound stream has never carried sound: every earlier Apple TV recording with `--audio` was made with nothing playing. The phone's stream carried the iOS probe's tone. Toggle a player only after reading its state: a blind `play-pause` started the music instead of pausing it.

The same afternoon the tvOS probe got the iOS probe's tone ([a tone](../internals/probe-app.md#a-tone)), a sound with no DRM. Built onto the device with `build-run`, relaunched with `-ProbeTone YES` (`probe.tv.tone` read `playing`), with the human owner listening in the room at the volume as it was: a 20-second `record … --backend coredevice --audio` took 2009 sound packets, none lost, and the track held the beeps from start to end, at an RMS level of about 7940 and peaks of 16644 in every four-second stretch (the probe plays at half of full scale). The probe was closed at once. So the Apple TV's sound stream carries what the device plays, and Apple Music's audio, which is protected, is left out of it, as FairPlay video is left out of the device's pictures.

## `frames --stdout` on the phone

**2026-11-26, about 19:36 local time, at `0649e08`**, the iPhone 13 mini (iOS 27.2.1, 24B156) on its cable, unlocked, the probe in front on its default screen (still); macOS 27.2.1, Xcode 27.2 (27B52), ffmpeg from Homebrew on the Mac. Standard output was the pictures and standard error the receipt, each sent to its own place.

| Command | Reader | Observed |
| --- | --- | --- |
| `frames --stdout --count 30 --device <UDID>` | `ffmpeg -f mjpeg -i - -f null -` | Both ended with exit 0. ffmpeg decoded 30 pictures of 1125 × 2436 from the pipe. Receipt: `output: stdout`, `format: concatenated-jpeg`, `frameCount: 30`, `stopReason: count`, `status: captured`, first frame after 1.06 s, 56.8 ms between frames on average, 4 956 000 bytes, no restart or gap; cleanup `ownedStopAcknowledged: true`, `ownedStreamAbsent: true` |
| `frames --stdout --count 10` | `wc -c` | 1 648 204 bytes read, the receipt's `totalBytes` to the byte |
| `frames --stdout --seconds 60` | `head -c 600000`, which closes the pipe after 600 000 bytes | The run ended about 2 s after it started instead of 60: `stopReason: output-closed`, `outputError` naming the broken pipe (POSIX 32), `status: captured`, exit 0. `frameCount: 4`, `totalBytes: 656018` (the four frames that went into the pipe before the reader closed it); cleanup `ownedStopAcknowledged: true`, `ownedStreamAbsent: true` |
| Next, `frames --stdout --count 3` and a `screenshot` | `wc -c` | The new stream started normally, first frame after 0.49 s, 492 088 bytes, `stopReason: count`; the screenshot was not blank. So the stream ended by the closed reader was stopped on the device |

With the phone's name instead of `<UDID>` the command was refused before any connection, as the native media route requires the hardware UDID ([recording](../guides/recording.md)).

Later: `record` and `frames` take a device's name since the same evening ([record](iphone.md#slider-after-the-lead-in-in-small-steps-and-frames-by-name)).

## Four minutes with sound on the phone, measured, 2026-11-27

**2026-11-27, about 08:57 local time**, the iPhone 13 mini (iOS 27.2.1, 24B156) on its cable, macOS 27.2.1 (26B131), Xcode 27.2 (27B52), on the human owner's word of that day, at the phone's volume as it was (no volume key was sent). The probe relaunched with `-ProbeTone YES`, then `record <movie> 240 --backend coredevice --audio` on the tool's own tunnel; the probe was relaunched without the tone as soon as the recording ended.

| Receipt | |
| --- | --- |
| Result | Exit 0 after 243 s, `status: recorded`, H.264 1136 x 2464, 240 s, 4149 source pictures |
| `audioTrack` | AAC-ELD received, AAC written, 48 kHz stereo; 24009 packets, none lost or refused, `secondsWritten` 240.09, `restarts: 0`, 231 receiver reports |
| `recovery` | `restarts: 0`, no gaps |
| Cleanup | device stop confirmed, owned stream absent, tunnel release acknowledged |

Measured from the movie with AVFoundation, as on [2026-11-24](#sound-across-a-pulled-ethernet-cable-on-the-apple-tv-4k): a flash is a picture whose sampled mean is near white, a round's first beep the first loud sample after at least 0.3 s of quiet.

| Measure | Value |
| --- | --- |
| Durations | Movie 240.0 s; video track 240.0 s (4150 pictures, the last at 239.998 s); sound track 0 to 240.0 s |
| Sound to the end | RMS of every ten seconds from 0.337 to 0.346, the last ten included; peak 0.78 of full scale |
| Beeps | 150 rounds, from 1.338 s to 239.738 s; every period 1.600 s |
| Flashes | 151 (the first picture of the movie was already white); periods 1.54 to 1.66 s, median 1.600 s, mean 1.600 s after the first |
| Picture against sound | The flash before the beep by 31 to 121 ms, median 60 ms: per minute medians 56, 61, 61 and 63 ms; the first ten rounds' median 51 ms, the last ten's 60 ms |

So a recording of four minutes with sound keeps both tracks to its end, loses nothing, and does not drift: the offset moved by less than a frame (16.7 ms) over the four minutes. The constant 60 ms includes the probe's own flash, which follows the player's position less the output latency the audio session reports, so it does not say by itself how far the stream's picture and sound are apart. The movie was deleted after measuring.

## `record` through devicectl on Xcode 27.3, the Apple TV 4K (2026-12-14)

After the change to `devicectl device capture screenrecording` (Xcode 27.3 has no `screen-record`), `record <file>.mp4 3` with the default backend on the Apple TV 4K (tvOS 27.2), the tvOS probe in front: exit 0, `status: recorded`, `backend: devicectl`, `durationSeconds: 3.028`; the movie read with AVFoundation had one video track, 3840 x 2160, 3.03 s. The movie was deleted after reading.

With the subcommand read from `devicectl device capture --help` (since the same day, so that Xcode 27.2's `screen-record` and 27.3's `screenrecording` both work), `record <file>.mp4 3` on the Apple TV 4K, the probe in front: exit 0, `status: recorded`, `backend: devicectl`, `durationSeconds: 3.007`, 12 MB; Xcode 27.3's help listed `screenrecording`. The 27.2 path ran only against a fixture of the help text, since only Xcode 27.3 is used on this Mac. The movie was deleted.
