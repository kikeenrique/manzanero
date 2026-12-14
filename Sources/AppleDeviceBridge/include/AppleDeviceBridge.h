#ifndef APPLE_DEVICE_BRIDGE_H
#define APPLE_DEVICE_BRIDGE_H
#include <stddef.h>
#include <stdint.h>

/// Reads Foundation's property-list UID scalar without unarchiving a class.
/// Returns 1 for a UID, 0 for another plist value, -1 if Apple symbols are absent.
int ADCReadArchiveUID(const void *object, uint64_t *value);

/// Checks a live socket-inventory PID against Apple's exact remoted path.
int ADCIsRemotedProcess(int pid);

/// Bounded domain/code and whitelisted standard explanations from a borrowed
/// XPC error dictionary. Does not dump arbitrary userInfo or instantiate errors.
void ADCDescribeCoreDeviceError(const void *errorDictionary, char *output, size_t capacity);

/// Closes the AX service socket opened to the RSD-advertised port.
void ADCCloseAccessibilitySocket(int descriptor);

/// Validates a borrowed RemoteXPC RSD Handshake and returns only the exact AX
/// service port. No class decoding or service connection. Returns zero on success.
int ADCValidateRSDHandshake(const void *message, const char *expectedUDID, uint16_t *axPort,
                           char *error, size_t errorCapacity);
/// Network-based control bootstrap. Copies a sockaddr_in6; no FD is
/// transferred. Owns/cancels the Network and RemoteXPC connections. Uses
/// Apple's failsafe version flags for the bootstrap; advertisedVersionFlags is
/// the host capability advertisement in the RSD message, not an override.
int ADCOpenRSDDirectoryNetwork(const void *address, size_t addressLength, const char *expectedUDID,
                               const char *localUUID, uint64_t advertisedVersionFlags,
                               int (^shouldCancel)(void), uint16_t *axPort, void **owner,
                               char *error, size_t errorCapacity);
void ADCCloseRSDDirectory(void *owner);
int ADCIsRSDDirectoryActive(void *owner);
/// The port an open directory's handshake advertises for one lockdown shim
/// service (a name ending in ".shim.remote"), accepted only when it is
/// advertised as not RemoteXPC and not encrypted. Reads the retained
/// handshake; opens nothing. Returns zero on success.
int ADCCopyRSDShimServicePort(void *owner, const char *serviceName, uint16_t *port,
                              char *error, size_t errorCapacity);

/// Exact-UDID pairing-daemon assertion, without initiating pairing. Open owns
/// browse/device connections and an opaque assertion UUID; close consumes owner
/// and separately reports whether release was acknowledged. No device input.
int ADCValidateTunnelAssertionReply(const void *reply, char *address, size_t addressCapacity,
                                    char *error, size_t errorCapacity);
/// Status of ADCOpenNativeTunnelAssertion when the pairing daemon's browse
/// connection reported an error before any endpoint was selected. No assertion
/// was requested and nothing was sent to the device, so opening again is safe.
#define ADCTunnelBrowseInterrupted 3
int ADCOpenNativeTunnelAssertion(const char *expectedUDID, int (^shouldCancel)(void),
                                 char *address, size_t addressCapacity, void **owner,
                                 char *error, size_t errorCapacity);
int ADCCloseNativeTunnelAssertion(void *owner, char *error, size_t errorCapacity);

typedef struct {
    uint64_t supportedFeatures;
    uint64_t sessionCount;
    double runDurationSeconds;
    int running;
    char avcVersion[128];
} ADCMediaInspection;
/// Read-only media control inspection. No offer, stream start, stop or UDP media
/// socket. Exposes counts/capabilities only, never session identities or keys.
int ADCValidateMediaInspection(const void *supportReply, const void *statusReply,
                               ADCMediaInspection *result, char *error, size_t errorCapacity);
int ADCInspectMedia(const char *uuid, const char *version, int (^shouldCancel)(void),
                    ADCMediaInspection *result, char *error, size_t errorCapacity);

typedef struct {
    int startAttempted;
    int stopAcknowledged;
    int ownedStreamAbsent;
} ADCVideoCleanup;
/// Validates negotiated IPv6 endpoints against the selected tunnel and bound
/// receiver. Returns only the sender port; never exports stream keys or IDs.
int ADCValidateVideoEndpoints(const void *reply, const char *hostAddress, const char *deviceAddress,
                              uint16_t receiverPort, uint16_t *senderPort, char *error, size_t errorCapacity);
/// Main-thread, single-owner capture as a standard-RTP receiver, through
/// Apple's negotiator. Create prepares only local resources and a control
/// channel. Start requests one media stream and rejects encrypted or non-RTP
/// replies. No global hooks/state.
int ADCCreateVideoPacketSession(const char *uuid, const char *version, const char *interface,
                                const char *hostAddress, const char *deviceAddress, int (^cancelled)(void),
                                void **owner, char *error, size_t errorCapacity);
/// Synchronously borrows one datagram (max 65535 bytes); 1 delivered, 0 pending,
/// -1 failure. This is transport data, not a decoded video frame.
int ADCCopyNextVideoPacket(void *owner, int (^cancelled)(void),
                           void (^sink)(const uint8_t *, size_t), char *error, size_t errorCapacity);
typedef struct {
    uint64_t negotiatorMode;
    uint64_t width;
    uint64_t height;
    uint64_t frameRate;
    uint64_t payloadType;
} ADCVideoPacketProfile;
int ADCValidateVideoPacketProfile(const void *reply, ADCVideoPacketProfile *profile, char *error, size_t errorCapacity);
/// Whitelisted negotiated video metadata only; no identities/keys or packets.
int ADCReadVideoPacketProfile(void *owner, ADCVideoPacketProfile *profile);
typedef struct {
    uint32_t senderSSRC;
    uint32_t receiverSSRC;
    double reportIntervalSeconds;
    uint8_t feedbackKnown;
    uint8_t feedbackEnabled;
} ADCVideoRTCPProfile;
/// In-memory transport identity only. Never serialize this profile in receipts.
int ADCValidateVideoRTCPProfile(const void *reply, uint32_t offeredReceiver, uint16_t receiverPort,
                                ADCVideoRTCPProfile *profile, char *error, size_t errorCapacity);
int ADCReadVideoRTCPProfile(void *owner, ADCVideoRTCPProfile *profile);
int ADCValidateVideoReceiverReport(const uint8_t *packet, size_t length, uint32_t sender, uint32_t receiver,
                                   char *error, size_t errorCapacity);
/// Sends one bounded compound receiver report to the owned connected peer.
/// Returns 1 sent, 0 transient drop, -1 failure; does not retry or change peers.
int ADCSendVideoReceiverReport(void *owner, const uint8_t *packet, size_t length,
                               int (^cancelled)(void), char *error, size_t errorCapacity);
/// Read-only owned-session status: 1 present, 0 absent, -1 unknown/error.
int ADCVideoSessionActive(void *owner, int (^cancelled)(void), char *error, size_t errorCapacity);
int ADCValidateOwnedVideoStatus(const void *reply, uint32_t identifier, char *error, size_t errorCapacity);
int ADCStartVideoSession(void *owner, int64_t displayID, int (^cancelled)(void), char *error, size_t errorCapacity);
/// Takes VideoToolbox's resolution adaptation (`VRAE`) out of the offer, so
/// that the device sends a stream a standard decoder shows right. Call
/// before the start.
int ADCOfferVideoWithoutResolutionAdaptation(void *owner, char *error, size_t errorCapacity);
/// What was agreed for the device's system audio stream. A zero is a value
/// the installed negotiator did not give.
typedef struct {
    uint64_t payloadType;         // RTP payload type of the stream
    uint64_t streamIdentifier;    // the stream's SSRC, as the start reply names it
    uint64_t codecType;           // AVConference's own number for the codec
    uint64_t sampleRate;
    uint64_t channels;
    uint64_t packetMilliseconds;
} ADCAudioPacketProfile;
/// Starts the device's system audio output as a second stream of the same
/// client session, on a socket of its own. Call it before
/// ADCStartVideoSession, or alone. ADCCloseVideoSession stops it with the
/// video and confirms both.
int ADCStartAudioSession(void *owner, int (^cancelled)(void), char *error, size_t errorCapacity);
/// One datagram of the audio stream: 1 delivered, 0 pending, -1 failure.
int ADCCopyNextAudioPacket(void *owner, void (^sink)(const uint8_t *, size_t), char *error, size_t errorCapacity);
int ADCReadAudioPacketProfile(void *owner, ADCAudioPacketProfile *profile);
/// The audio stream's RTCP sender and receiver, as its start reply named them
/// (the same check as the video's). Returns 1 when the reply named none: the
/// audio stream then gets no receiver reports, as before 2026-11-21, when it
/// ended about 30 s after it started (the start asks for a 30 s timeout).
int ADCReadAudioRTCPProfile(void *owner, ADCVideoRTCPProfile *profile);
/// Sends one bounded compound receiver report for the audio stream on the
/// audio socket. Returns 1 sent, 0 transient drop, -1 failure.
int ADCSendAudioReceiverReport(void *owner, const uint8_t *packet, size_t length,
                               int (^cancelled)(void), char *error, size_t errorCapacity);
/// Consumes owner, closes its socket and requests a stop of only its
/// reply-derived RemoteSSRC with stopAll=false. No stop-all fallback.
int ADCCloseVideoSession(void *owner, ADCVideoCleanup *result, char *error, size_t errorCapacity);
/// The device's identifier of an open session's owned video stream; 0 when known.
int ADCReadVideoOwnedIdentifier(void *owner, uint32_t *identifier);
/// The device's identifier of an open session's owned sound stream, once
/// it was started; non-zero status when there is none.
int ADCReadAudioOwnedIdentifier(void *owner, uint32_t *identifier);
/// Stops one or two owned streams (a session's video, and its sound if it
/// was started) by their identifiers over a fresh control connection (never
/// stop-all), acknowledged only when every one is reported stopped, and
/// reads whether any session remains: for a session whose stop could not be
/// sent because the device was unreachable.
int ADCStopMediaStreamsByIdentifier(const char *uuid, const char *version, const uint32_t *identifiers, size_t count,
                                    int (^cancelled)(void), ADCVideoCleanup *result, char *error, size_t errorCapacity);

typedef int (^ADCInputShouldStop)(void);
/// Non-zero status of the input functions below (digitizer reports, button,
/// key, keyboard and touch) once input was attempted: its effect and release
/// are unknown. Any other non-zero status means no input was sent.
#define ADCInputOutcomeUnknown 2
typedef void (^ADCDigitizerSink)(const uint8_t *report);
/// Shared scheduler, also exercised with a local sink. Returns 0 completed,
/// 1 stopped (with release attempted), or 2 invalid (no callbacks invoked).
/// Callbacks run synchronously on the calling thread and are never retained.
int ADCRunDigitizerSchedule(const uint64_t *nanoseconds, const uint8_t *reports, size_t count,
                            ADCInputShouldStop shouldStop, ADCDigitizerSink sendReport);
/// The hardware keyboard on a physical device (`settings --hardware-keyboard`):
/// a keyboard service of the tool's own (Generic Desktop, Keyboard) that the
/// device's Universal HID service creates on request, in the touch-pad
/// request's shape. While the connection that created it is open, iOS counts
/// a hardware keyboard as attached; when it closes, for whatever reason (a
/// close, the process's exit), the device takes the service away. No key is
/// ever sent through it: the tool's keys go through Apple's own keyboard
/// service as before.
#define ADCKeyboardServiceID 0x701ULL
/// The product name asked for; the device lists it as "CD-Manzanero keyboard".
#define ADCKeyboardServiceProduct "Manzanero keyboard"
/// Opens a Universal HID connection, creates the service, waits for a
/// barrier and requires the device's own list to show it. Zero with an
/// owner that holds the connection; any other status: nothing is held and
/// the connection, if one was made, is closed.
int ADCOpenKeyboardService(const char *uuid, const char *version, uint64_t *serviceID, void **owner,
                           char *error, size_t errorCapacity);
/// 1 while the owner's connection is open and has reported no error.
int ADCKeyboardServiceIsOpen(void *owner);
/// Closes the connection, which takes the service away, and consumes owner.
void ADCCloseKeyboardService(void *owner);
/// Read-only: the Universal HID services a physical device lists, read on a
/// connection of its own that creates nothing; `sink` (may be NULL) gets one
/// call per service, and `keyboardListed` says whether the tool's keyboard
/// service is among them. Returns zero. A service created on another
/// connection is not in this list, even while it is held: the device lists
/// its own services and those created on the asking connection only. So
/// this cannot tell whether a keyboard service is held elsewhere; the opt-in
/// check uses it.
int ADCListUniversalHIDServices(const char *uuid, const char *version, void (^sink)(uint64_t serviceID, const char *product),
                                int *keyboardListed, char *error, size_t errorCapacity);
/// The checks those calls make on a reply, for tests: whether a
/// createService reply created the keyboard service (1 or 0), and, for a
/// connectedServices reply, -1 when it is not a valid list, else whether the
/// keyboard service is listed (1 or 0), calling `sink` (may be NULL) per service.
int ADCKeyboardServiceCreated(const void *reply);
int ADCForEachUniversalHIDService(const void *reply, void (^sink)(uint64_t serviceID, const char *product));
/// The same schedule sent to a touch-pad service created for the call on a
/// physical device's Universal HID service: the Apple TV remote's surface.
int ADCPerformCancellableRemoteTouch(const char *uuid, const char *version,
                              const uint64_t *nanoseconds, const uint8_t *reports, size_t count,
                              ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
/// Finite complete-state digitizer schedule; reports are count * 58 bytes.
/// `touchscreen`, or NULL: the unique ID of the display whose touchscreen
/// takes the reports (`CoreDevice touchscreen(<unique ID>)`), for a device
/// with more than one display, such as an iPhone Duo. NULL takes the one
/// touchscreen a device lists.
int ADCPerformCancellableDigitizerReports(const char *uuid, const char *version, const char *touchscreen,
                              const uint64_t *nanoseconds, const uint8_t *reports, size_t count,
                              ADCInputShouldStop shouldCancel, uint64_t *surface,
                              char *error, size_t errorCapacity);

/// What a live digitizer provider returns: a report to send, nothing yet
/// (ask again after the delay), or the end of the stream.
#define ADCLiveDigitizerSend 1
#define ADCLiveDigitizerIdle 0
#define ADCLiveDigitizerEnd (-1)
/// The longest delay a provider may ask for at once, and the longest a live
/// stream may last; past it the stream stops and releases, as if cancelled.
#define ADCLiveDigitizerMaximumDelayNanoseconds 1000000000ULL
#define ADCLiveDigitizerMaximumNanoseconds 600000000000ULL
/// Asked for the next report of a live stream on the calling thread. For
/// ADCLiveDigitizerSend it fills the 58 bytes of report and the time to wait
/// from now before sending it; for ADCLiveDigitizerIdle only the wait.
typedef int (^ADCDigitizerProvider)(uint8_t *report, uint64_t *delayNanoseconds);
/// The live scheduler, also exercised with a local sink. Each report is
/// checked as a schedule's are (the contact count stays that of the first
/// report, which must have an active contact; an inactive contact may not
/// move). Whenever the stream ends (the provider ends it, shouldStop, an
/// invalid report or the time limit) every active contact of the last report
/// sent is released, once. Returns 0 ended by the provider, 1 stopped,
/// 2 invalid before anything was sent (nothing sent), 3 invalid after.
int ADCRunLiveDigitizer(ADCDigitizerProvider next, ADCInputShouldStop shouldStop, ADCDigitizerSink sendReport);
/// The live scheduler on the same connection, touchscreen discovery, barriers
/// and drain as ADCPerformCancellableDigitizerReports, for one connection that
/// lasts as long as the provider keeps the stream going (a `hold` batch step).
/// Same status contract: zero, ADCInputOutcomeUnknown once input was
/// attempted and the end is not confirmed, any other value when nothing was sent.
int ADCPerformLiveDigitizerReports(const char *uuid, const char *version, const char *touchscreen, ADCDigitizerProvider next,
                                   ADCInputShouldStop shouldCancel, uint64_t *surface,
                                   char *error, size_t errorCapacity);

/// A held consumer button on a physical device (`remote home --hold` on an
/// Apple TV): a consumer button service of the tool's own (Consumer page 12,
/// Consumer Control 1) that the device's Universal HID service creates on
/// request, in the touch-pad request's shape, for the one call. The report is
/// UniversalHID.framework's consumer report: report ID 2, four little-endian
/// 16-bit consumer usages (0 empty), eight timestamp bytes (sent as zeros).
#define ADCConsumerButtonServiceID 0x702ULL
#define ADCConsumerButtonServiceProduct "Manzanero remote buttons"
#define ADCConsumerReportID 2
#define ADCConsumerReportLength 17
/// The only usages taken: consumer Menu and AC Home.
#define ADCConsumerUsageMenu 0x40ULL
#define ADCConsumerUsageACHome 0x223ULL
#define ADCConsumerHoldMinimumMicroseconds 80000U
#define ADCConsumerHoldMaximumMicroseconds 3000000U
/// Fills `report` (ADCConsumerReportLength bytes) with `usage` in the first
/// slot, or the empty report for usage 0. Returns 0, or 2 for another usage.
int ADCConsumerButtonReport(uint64_t usage, uint8_t *report);
typedef void (^ADCConsumerReportSink)(const uint8_t *report);
/// The hold's scheduler, also exercised with a local sink: the down report,
/// the hold in slices of at most 10 ms checking shouldStop, then the empty
/// report, which is sent whatever ended the hold. Returns 0 completed,
/// 1 stopped (before anything was sent when shouldStop is set at the start,
/// otherwise after the empty report), 2 invalid (no callbacks invoked).
int ADCRunConsumerHold(uint64_t usage, unsigned holdMicroseconds, ADCInputShouldStop shouldStop, ADCConsumerReportSink sendReport);
/// For tests: the createService request (a retained xpc dictionary the caller
/// releases), and whether a reply created the service (1 or 0).
const void *ADCCopyConsumerButtonServiceCreateRequest(void);
int ADCConsumerButtonServiceCreated(const void *reply);
/// Opens a Universal HID connection, creates the service and checks its
/// serviceID, waits for a barrier, runs ADCRunConsumerHold on the connection,
/// asks for a closing barrier, drains as every input does and closes the
/// connection, which takes the service away. Usage ADCConsumerUsageMenu or
/// ADCConsumerUsageACHome; the hold within the bounds above. Same status
/// contract as ADCPressButton: zero; ADCInputOutcomeUnknown once the down
/// report was sent and the end is not confirmed (cancellation, transport
/// failure, no barrier); any other value when nothing was sent.
int ADCPerformConsumerButtonHold(const char *uuid, const char *version, uint64_t usage, unsigned holdMicroseconds,
                                 ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);

/// Returns zero only after sending one down/up pair and a service barrier.
/// This is transport dispatch, never verification of device UI or key release.
int ADCPressButton(const char *uuid, const char *version, uint64_t usage,
                   unsigned holdMicroseconds, ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
/// An Apple Watch's own buttons on a physical watch's button service, with
/// the usage pages a watch simulator takes: the side button (consumer page
/// 12, usage 0x95) and the Ultra's Action button (page 0xFF01, usage 0x200).
/// An 80 ms press. Same status contract as ADCPressButton.
int ADCPressWatchButton(const char *uuid, const char *version, uint64_t usagePage, uint64_t usage,
                        ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
/// Digital Crown rotation on a physical Apple Watch: the simulator's
/// IndigoScrollEvent steps on the device's hid.scroll service, between the
/// shared barriers and followed by the shared drain. 1...1000 steps, each a
/// non-zero integer of at most 1000 units, `intervalNanoseconds` apart
/// (1...1000 ms). Same status contract as ADCPressButton.
int ADCRotateCrown(const char *uuid, const char *version, const double *deltas, size_t count, uint64_t intervalNanoseconds,
                   ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
int ADCPressKeyboardKey(const char *uuid, const char *version, uint64_t usage,
                       ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
typedef struct {
    uint64_t nanoseconds;
    uint64_t usage;
    uint64_t state; // 1 down, 2 up
} ADCKeyboardSample;
int ADCPerformKeyboard(const char *uuid, const char *version,
                       const ADCKeyboardSample *samples, size_t count,
                       ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);

typedef struct {
    uint64_t nanoseconds;
    double x;
    double y;
    uint64_t phase; // 0 down, 1 move, 2 up
} ADCTouchSample;
typedef struct { double x; double y; } ADCTouchPoint;
int ADCPerformTouch(const char *uuid, const char *version,
                    const ADCTouchSample *samples, size_t count,
                    ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
/// ADCPerformTouch with every event marked as starting at a digitizer edge
/// (CoreDevice's DigitizerEdge: top 1, left 2, bottom 3, right 4), the Indigo
/// digitizer event's `edge` field, as ADCSimulatorPerformEdgeTouch sends a
/// simulator. Another edge value fails before anything is sent.
int ADCPerformEdgeTouch(const char *uuid, const char *version,
                    const ADCTouchSample *samples, size_t count, uint64_t edge,
                    ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
int ADCPerformTwoContactTouch(const char *uuid, const char *version,
                    const ADCTouchSample *samples, const ADCTouchPoint *secondPoints,
                    size_t count, ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);

/// Production Indigo schedulers with synchronous local-sink test boundaries.
/// Return 0 completed, 1 interrupted with release attempted if needed,
/// 2 invalid before callbacks. Sinks run synchronously; sample pointers are
/// borrowed only for the duration of the sink call and must not be retained.
typedef void (^ADCTouchSink)(const ADCTouchSample *, const ADCTouchPoint *);
typedef void (^ADCKeySink)(uint64_t usage, uint64_t state);
int ADCRunTouchSchedule(const ADCTouchSample *samples, const ADCTouchPoint *secondPoints, size_t count,
                        ADCInputShouldStop shouldStop, ADCTouchSink sendSample);
int ADCRunKeyboardSchedule(const ADCKeyboardSample *samples, size_t count,
                           ADCInputShouldStop shouldStop, ADCKeySink sendKey);
int ADCRunPress(uint64_t usage, unsigned holdMicroseconds, ADCInputShouldStop shouldStop, ADCKeySink sendKey);

/// Simulator bridge (AppleSimulatorBridge.m). CoreSimulator addresses one
/// SimDevice of the default device set by UUID. Nothing here starts, boots or
/// shuts down a simulator.
typedef struct {
    double widthPoints;   // portrait main-screen size in points
    double heightPoints;
    double scale;         // pixels per point
    int booted;           // stateString is exactly "Booted"
    char state[32];       // CoreSimulator's stateString, truncated
    char name[128];       // device name, truncated
    char family[32];      // the device type's productFamily ("iPhone", "Apple TV", "Apple Watch"), or empty
} ADCSimulatorInfo;
/// Status of ADCOpenSimulatorDevice when no simulator has the UUID.
#define ADCSimulatorNotFound 3
/// Loads CoreSimulator (RTLD_NOW | RTLD_GLOBAL) and, when accessibility is
/// non-zero, AccessibilityPlatformTranslation (RTLD_NOW | RTLD_LOCAL), then
/// checks the classes and selectors the simulator paths call. Returns zero.
int ADCPrepareCoreSimulator(int accessibility, char *error, size_t errorCapacity);
/// Looks up the UUID in the default device set of developerDir. Returns 0 with
/// an owner (whatever the state; check info->booted), ADCSimulatorNotFound, or
/// 1. Reads properties only; sends nothing to the simulator.
int ADCOpenSimulatorDevice(const char *developerDir, const char *uuid, ADCSimulatorInfo *info,
                           void **owner, char *error, size_t errorCapacity);
/// Re-reads state and geometry of an open device. Returns zero.
int ADCReadSimulatorDevice(void *owner, ADCSimulatorInfo *info, char *error, size_t errorCapacity);
void ADCCloseSimulatorDevice(void *owner);
/// Status of ADCSimulatorAXExchange once the request was handed to
/// CoreSimulator but no usable reply arrived (timeout, cancellation, nil or an
/// unarchivable response). Any other non-zero status means nothing was sent.
#define ADCSimulatorAXSent 2
/// One AX request: unarchives the project's AXPTranslatorRequest archive into
/// the framework's own class (secure coding, allow-listed classes; the
/// archived client type is kept), sends it with
/// -[SimDevice sendAccessibilityRequestAsync:...] and archives the
/// AXPTranslatorResponse for the data-only Swift decoder. The response bytes
/// are borrowed only during sink. Waits at most timeoutSeconds, polling
/// shouldCancel every 10 ms.
int ADCSimulatorAXExchange(void *owner, const uint8_t *request, size_t length, double timeoutSeconds,
                           ADCInputShouldStop shouldCancel, void (^sink)(const uint8_t *, size_t),
                           char *error, size_t errorCapacity);
/// Simulator Indigo HID over host XPC to the simulator's dtuhidd daemon. The
/// messages, schedules, validation, release-on-stop and the status contract
/// (zero; ADCInputOutcomeUnknown once input was attempted; another non-zero
/// value when nothing was sent) are those of ADCPerformTouch,
/// ADCPerformKeyboard and ADCPressButton. The device must still be Booted.
int ADCSimulatorPerformTouch(void *owner, const ADCTouchSample *samples, size_t count,
                             ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
/// One contact whose every event carries the payload's edge field (top 1,
/// left 2, bottom 3, right 4, in the digitizer's native space), as Device
/// Hub marks a touch that starts at the screen's edge; the system's edge
/// gestures (Home, the app switcher) follow it. 0 or above 4 is refused.
int ADCSimulatorPerformEdgeTouch(void *owner, const ADCTouchSample *samples, size_t count, uint64_t edge,
                                 ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
/// Two contacts in one Indigo digitizer schedule (pointOne and pointTwo), as
/// ADCPerformTwoContactTouch sends them to a physical device.
int ADCSimulatorPerformTwoContactTouch(void *owner, const ADCTouchSample *samples, const ADCTouchPoint *secondPoints,
                                       size_t count, ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
int ADCSimulatorPerformKeyboard(void *owner, const ADCKeyboardSample *samples, size_t count,
                                ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
int ADCSimulatorPressKeyboardKey(void *owner, uint64_t usage, ADCInputShouldStop shouldCancel,
                                 char *error, size_t errorCapacity);
/// The display operand of an iOS 26 simulator's touchscreen: its display
/// information gives no uniqueId, and its universalhidservice lists the one
/// touchscreen as `CoreDevice touchscreen(nil)` (iOS 26.5, Xcode 27.3).
#define ADCUnnamedTouchscreen "nil"
/// The touchscreen a simulator touch goes to, from a `connectedServices`
/// listing given as parallel arrays (Product, or NULL; _ServiceID, or 0):
/// the one service whose Product is exactly `CoreDevice touchscreen(<display>)`,
/// where display is a UUID or ADCUnnamedTouchscreen. Zero with *selected set
/// when exactly one service with a service ID matches; non-zero otherwise
/// (none, several, an invalid display, more than 128 services). Pure.
int ADCSelectTouchscreen(const char *const *products, const uint64_t *serviceIDs, size_t count, const char *display,
                         uint64_t *selected);
/// Complete-state Universal HID reports (58 bytes each), validated and
/// scheduled as by ADCPerformCancellableDigitizerReports, sent to the touchscreen
/// that the simulator's universalhidservice lists for displayUUID (the
/// interface display's uniqueId from ADCSimulatorDisplayInfo, or
/// ADCUnnamedTouchscreen on an iOS 26 simulator), chosen by ADCSelectTouchscreen.
int ADCSimulatorPerformDigitizerReports(void *owner, const char *displayUUID, const uint64_t *nanoseconds,
                                        const uint8_t *reports, size_t count, ADCInputShouldStop shouldCancel,
                                        uint64_t *surface, char *error, size_t errorCapacity);
/// The Siri Remote's touch surface on an Apple TV simulator. Asks the
/// simulator's universalhidservice to create one touch-pad service (usage
/// page 13, usage 5) for this connection, sends it the same complete-state
/// reports as ADCSimulatorPerformDigitizerReports, and lets the daemon cancel
/// the service when the connection closes. Same status contract.
/// The live scheduler (ADCRunLiveDigitizer) on the touchscreen of one simulator
/// display, as ADCSimulatorPerformDigitizerReports chooses it, for one
/// connection that lasts as long as the provider keeps the stream going (a
/// `hold` batch step on a simulator). Same status contract as
/// ADCPerformLiveDigitizerReports.
int ADCSimulatorPerformLiveDigitizerReports(void *owner, const char *displayUUID, ADCDigitizerProvider next,
                                            ADCInputShouldStop shouldCancel, uint64_t *surface,
                                            char *error, size_t errorCapacity);
int ADCSimulatorPerformRemoteTouch(void *owner, const uint64_t *nanoseconds, const uint8_t *reports, size_t count,
                                   ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
/// One read-only CoreDevice display-information request to the simulator's
/// dtdeviceinfod. The sink receives JSON in devicectl's shape,
/// {"info":{"outcome":"success"},"result":{displays, orientation, …}}, borrowed
/// for the call. Returns zero. Sends no input.
int ADCSimulatorDisplayInfo(void *owner, void (^sink)(const uint8_t *, size_t), char *error, size_t errorCapacity);
/// The simulator's Universal HID services as its universalhidservice lists
/// them: the readiness barrier and one `connectedServices` request, the
/// listing the touch path reads before it picks a touchscreen. The sink
/// receives a JSON array of the descriptors (every key), borrowed for the
/// call. Returns zero. Sends no input.
int ADCSimulatorHIDServices(void *owner, void (^sink)(const uint8_t *, size_t), char *error, size_t errorCapacity);
/// Home (64), lock/side (48), volume up (233) and volume down (234).
int ADCSimulatorPressButton(void *owner, uint64_t usage, unsigned holdMicroseconds,
                            ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
/// One Apple TV remote or Apple Watch button on the simulator's button
/// service, consumer page: 0x40 (TV/Home), 0x46 (Menu/Back), 0xCD
/// (Play/Pause) or 0x95 (the watch's side button); or page 0xFF01, usage
/// 0x200, the Apple Watch Ultra's Action button. Hold
/// 1...400000 microseconds. Down, hold, up (sent even when stopped). Same
/// status contract as ADCSimulatorPressButton.
int ADCSimulatorPressRemoteButton(void *owner, uint64_t usagePage, uint64_t usage, unsigned holdMicroseconds,
                                  ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
/// Digital Crown rotation on a watchOS simulator: one IndigoScrollEvent on
/// hid.scroll per step ({point: {x: 0, y: delta, z: 0}, phase 0, momentum 0,
/// target 0}), steps `intervalNanoseconds` apart (1...1000 ms). 1...1000 steps,
/// each a non-zero integer of at most 1000 units (the daemon drops fractions).
/// Same status contract as ADCSimulatorPressButton.
int ADCSimulatorRotateCrown(void *owner, const double *deltas, size_t count, uint64_t intervalNanoseconds,
                            ADCInputShouldStop shouldCancel, char *error, size_t errorCapacity);
/// iPhone Duo hinge: one IndigoVendorDefinedEvent on the simulator's
/// hid.vendordefined service (usage page 0xFF61, usage 0x5B, version 0, data
/// a binary IOCFSerialize of {source: "hinge-slider-control", type: "range",
/// value: degrees}), between the shared barriers and followed by the shared
/// drain. 0 is closed, 180 fully open; the guest animates to the value.
/// Same status contract as ADCSimulatorPressButton.
int ADCSimulatorSetHingeAngle(void *owner, double degrees, ADCInputShouldStop shouldCancel,
                              char *error, size_t errorCapacity);
/// One sample of the CoreDevice streamhingeangle action on the simulator's
/// monitormotion service: {angle, mechanicalAngle, minAngle, maxAngle,
/// velocity (each {value, unit}), isAngleValid, isVelocityValid, timestamp}
/// as JSON to `sink`. Waits at most `timeoutSeconds` (0...30) for the first
/// sample, then cancels the connection, which ends the stream. Read-only.
int ADCSimulatorReadHingeAngle(void *owner, double timeoutSeconds, ADCInputShouldStop shouldCancel,
                               void (^sink)(const uint8_t *, size_t), char *error, size_t errorCapacity);
/// Whether the simulator counts a hardware keyboard as attached:
/// -[SimDevice setHardwareKeyboardEnabled:keyboardType:error:], which the
/// simulator's CoreSimulatorBridge turns into GraphicsServices'
/// GSEventSetHardwareKeyboardAttachedWithCountryCodeAndType(enabled, 0, type).
/// `keyboardType` is the HID standard keyboard type: 0 ANSI, 1 ISO, 2 JIS.
/// While attached, iOS shows no software keyboard. The state lasts until it
/// is switched off or the simulator shuts down. Booted simulators only.
/// Zero; ADCInputOutcomeUnknown when the call was made and failed; another
/// non-zero status when nothing was sent.
int ADCSimulatorSetHardwareKeyboard(void *owner, int enabled, uint8_t keyboardType, char *error, size_t errorCapacity);
/// Host-only availability of the dynamically resolved Apple interfaces, grouped
/// by capability. Loads the listed frameworks with the operations' own flags and
/// looks up symbols, classes and selectors; never calls a resolved function,
/// messages a checked class, opens a connection or contacts a device.
enum {
    ADCInterfaceFramework = 0,      // name is the framework binary path
    ADCInterfaceSymbol = 1,         // C symbol resolved with RTLD_DEFAULT
    ADCInterfaceClass = 2,          // Objective-C class name
    ADCInterfaceInstanceMethod = 3, // owner is the class, name the selector
    ADCInterfaceClassMethod = 4,
    ADCInterfaceFile = 5            // name is a path; existence only, never opened
};
typedef struct {
    int kind;
    const char *name;
    const char *owner;  // NULL unless kind is a method
    int required;       // 0: missing degrades the capability without disabling it
    int available;
} ADCInterfaceRequirement;
typedef struct {
    const char *identifier;
    const char *summary;
    int minimumMacOSMajor;  // 0 when the executable's floor suffices
    int usedByCommands;     // 0 for bridge paths no CLI/MCP command reaches
    const ADCInterfaceRequirement *requirements;
    size_t requirementCount;
} ADCCapabilityCheck;
/// Calls sink synchronously once per capability. Every pointer, including the
/// static strings, is borrowed only for the duration of the call.
void ADCCheckCapabilities(__attribute__((noescape)) void (^sink)(const ADCCapabilityCheck *capability));

/// A tunnel of the tool's own to a device on its cable or on the network
/// (AppleDeviceTunnel.m). Apple's private MobileDevice framework finds the
/// device, uses the trust the Mac already has, and starts the device's
/// tunnel service (com.apple.internal.devicecompute.CoreDeviceProxy); after
/// its greeting the service exchanges raw IPv6 packets, which the caller
/// carries. Both links go through Apple's usbmuxd, so the process makes no
/// connection to the local network itself. No pairing is started, and a
/// locked device refuses the service.
typedef struct {
    uint8_t clientAddress[16];  // the Mac's end of the tunnel
    uint8_t serverAddress[16];  // the device's end
    uint16_t mtu;
    uint16_t serviceDirectoryPort;  // the device's RSD port on the tunnel
    uint8_t overNetwork;  // 1 when the device was reached over the network, 0 on its cable
} ADCDeviceTunnelInfo;
/// Returns zero with an owner to close. Nothing but the service's greeting
/// is exchanged. On failure the error says what refused it.
int ADCOpenDeviceTunnel(const char *udid, ADCDeviceTunnelInfo *info, void **owner, char *error, size_t errorCapacity);
/// The same tunnel for a device paired with the tool's own identity: a TLS
/// connection with a pre-shared key to the listener the device's pairing
/// service gave (`RemotePairingClient.createListener`), then the same
/// greeting. `key` is the pairing session's key. Uses public Network and
/// Security interfaces only. `info->overNetwork` is 2. The owner is used and
/// released like `ADCOpenDeviceTunnel`'s.
int ADCOpenPairedDeviceTunnel(const char *host, uint16_t port, const uint8_t *key, size_t keyLength,
                              ADCDeviceTunnelInfo *info, void **owner, char *error, size_t errorCapacity);
/// Sends one IPv6 packet. Returns zero. May be called while another thread
/// is blocked in ADCDeviceTunnelReceive, and from one thread at a time.
int ADCDeviceTunnelSend(void *owner, const uint8_t *packet, size_t length);
/// Blocks for one IPv6 packet and returns its length, zero when the tunnel
/// was closed, or -1 on an error or a packet larger than the buffer. Call
/// from one thread only.
long ADCDeviceTunnelReceive(void *owner, uint8_t *buffer, size_t capacity);
/// Ends the service connection, which unblocks a waiting receive. The owner
/// stays valid until ADCReleaseDeviceTunnel.
void ADCCloseDeviceTunnel(void *owner);
void ADCReleaseDeviceTunnel(void *owner);
/// The device's accessibility daemon through the Mac's own remoted, by the
/// shim Apple's MobileDevice framework is served (AppleAccessibilityShim.m).
/// `remoteUUID` is the device's identifier in remoted, as `remotectl
/// dumpstate` prints it. On success the caller owns `descriptor`, a stream
/// on which the daemon speaks DTX, and releases `owner` after closing it.
/// Experimental: no command uses it yet.
int ADCOpenAccessibilityShim(const char *remoteUUID, int *descriptor, void **owner, char *error, size_t errorCapacity);
void ADCReleaseAccessibilityShim(void *owner);
/// One lockdown domain of the device (`AMDeviceCopyValue(device, domain,
/// NULL)`), through the same open sequence as ADCOpenAccessibilityShim: the
/// MobileDevice framework asks the Mac's remoted, and no service directory
/// connection of this process is opened. Read-only. On success returns zero
/// and `*bytes` holds the value as a binary property list of `*length` bytes,
/// freed with ADCFreeLockdownValue. On failure returns one with the message
/// in `error` and, when the device or framework gave one, its code in
/// `*status`; it returns two instead when the device connected and started a
/// session but returned no value for the domain (the domain refused, not the
/// connection). The session is stopped and the device disconnected on every path.
int ADCCopyLockdownValue(const char *remoteUUID, const char *domain, uint8_t **bytes, size_t *length,
                         int32_t *status, char *error, size_t errorCapacity);
void ADCFreeLockdownValue(uint8_t *bytes);
/// The device's diagnostics relay (com.apple.mobile.diagnostics_relay, served
/// to Apple's MobileDevice framework as its .shim.remote service) through the
/// same open sequence as ADCOpenAccessibilityShim; no service directory
/// connection of this process is opened. It only opens: the caller owns
/// `descriptor`, a plain stream of length-prefixed property lists, and
/// releases `owner` after closing it. That service also restarts, shuts down
/// and sleeps a device, so the only request ever written on the stream is
/// DiagnosticsRelay's one constant (DiagnosticsRelay.swift).
int ADCOpenDiagnosticsRelay(const char *remoteUUID, int *descriptor, void **owner, char *error, size_t errorCapacity);
void ADCReleaseDiagnosticsRelay(void *owner);
/// The devices a tunnel of the tool's own could be opened to: one call per
/// entry Apple's usbmuxd lists, with its UDID and 1 for the cable or 2 for
/// the network. Asks the Mac's daemon only; no device is contacted. Returns
/// zero, or one when the MobileDevice framework is unavailable.
int ADCListDeviceTunnelLinks(__attribute__((noescape)) void (^sink)(const char *udid, int link));
#endif
