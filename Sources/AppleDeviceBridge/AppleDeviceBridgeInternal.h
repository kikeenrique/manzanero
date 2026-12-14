#ifndef APPLE_DEVICE_BRIDGE_INTERNAL_H
#define APPLE_DEVICE_BRIDGE_INTERNAL_H
#import <Foundation/Foundation.h>
#import <xpc/xpc.h>
#include "AppleDeviceBridge.h"

// Shared between the physical bridge (AppleDeviceBridge.m) and the simulator
// bridge (AppleSimulatorBridge.m). Both platforms speak the same Indigo HID
// dictionaries and validate the same schedules; only the connection differs.
// Not part of the public header: Swift never calls these.

xpc_object_t ADCButtonEvent(uint64_t usage, uint64_t state, BOOL barrier);
xpc_object_t ADCKeyboardEvent(uint64_t usage, uint64_t state, BOOL barrier);
xpc_object_t ADCTouchEvent(double x, double y, const ADCTouchPoint *second, uint64_t phase, BOOL barrier);
/// The same event with the payload's edge field set: CoreDevice's
/// DigitizerEdge raw value, none 0, top 1, left 2, bottom 3, right 4 (the
/// enum-case values in CoreDeviceUtilities), in the digitizer's native space.
xpc_object_t ADCTouchEventFromEdge(double x, double y, const ADCTouchPoint *second, uint64_t phase, uint64_t edge, BOOL barrier);
int ADCValidateTouchSchedule(const ADCTouchSample *samples, const ADCTouchPoint *secondPoints,
                             size_t count, char *error, size_t capacity);
int ADCValidateKeyboardSchedule(const ADCKeyboardSample *samples, size_t count, char *error, size_t capacity);
// Universal HID (three to five contacts and timed sequences): the request
// envelope, the report message and the 58-byte complete-state schedule check.
xpc_object_t ADCUniversalRequest(const char *operation, xpc_object_t arguments);
xpc_object_t ADCUniversalReport(const uint8_t *bytes, uint64_t surface);
/// The same `send` message for a report of another length (the consumer
/// button report's 17 bytes); ADCUniversalReport is this with 58.
xpc_object_t ADCUniversalReportOfLength(const uint8_t *bytes, size_t length, uint64_t surface);
/// The service ID asked for the remote's touch pad. The daemon's own are
/// 0x101 (touchscreen), 0x200 (keyboard), 0x300 (pointer), 0x402 (buttons)
/// and 0x500 (vendor-defined); a simulator's accepted this one and answered
/// it back.
static const uint64_t ADCRemoteTouchServiceID = 0x700;
/// The request that creates that touch-pad service for one call, and whether
/// a reply says it was created.
xpc_object_t ADCRemoteTouchCreateRequest(void);
BOOL ADCRemoteTouchCreated(xpc_object_t reply);
int ADCValidateDigitizerSchedule(const uint64_t *times, const uint8_t *reports,
                                 size_t count, char *error, size_t capacity);
/// One 58-byte report, as each report of a schedule is checked; previous is
/// the report sent before it, or NULL for the first.
int ADCValidateDigitizerReport(const uint8_t *bytes, const uint8_t *previous, char *error, size_t capacity);
BOOL ADCDigitizerReportActive(const uint8_t *bytes);
#endif
