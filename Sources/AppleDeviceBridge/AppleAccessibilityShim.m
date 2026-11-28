// The device's accessibility daemon reached through the Mac's own remoted,
// as Apple's Accessibility Inspector reaches it: Apple's MobileDevice
// framework asks remoted for the daemon's shim service
// (com.apple.accessibility.axAuditDaemon.remoteserver.shim.remote), which
// remoted serves to the framework's helper. No service directory connection
// of this process is opened, so the device does not reset remoted's
// (docs/internals/transport.md#the-cost-of-this-route). Experimental.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <string.h>
#include <unistd.h>
#include <uuid/uuid.h>
#include "AppleDeviceBridge.h"

static int ADCShimFail(char *error, size_t capacity, NSString *message) {
    if (error && capacity) strlcpy(error, message.UTF8String ?: "Accessibility shim failure.", capacity);
    return 1;
}

typedef struct {
    void *(*copyRemoteDevice)(const unsigned char *);
    CFTypeRef (*createDevice)(void *, CFErrorRef *);
    int (*connect)(void *);
    int (*startSession)(void *);
    int (*stopSession)(void *);
    int (*disconnect)(void *);
    int (*startService)(void *, CFStringRef, CFDictionaryRef, void **);
    int (*serviceSocket)(void *);
    void *(*secureContext)(void *);
    void (*invalidate)(void *);
    // AMDeviceCopyValueWithError(device, domain, key, &status): read from
    // the framework's code on 2026-11-28 (AMDeviceCopyValue is the same
    // call with a NULL status). The domain and key are CFStrings, a NULL key
    // asks for the whole domain, the status is a 32-bit code and the value
    // is returned retained. Optional: the accessibility shim does not need it.
    CFTypeRef (*copyValue)(void *, CFStringRef, CFStringRef, int32_t *);
} ADCShimFunctions;

static const ADCShimFunctions *ADCLoadShimFunctions(void) {
    static ADCShimFunctions functions;
    static BOOL available;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // The flags and names here are mirrored in doctor's table
        // (AppleInterfaceAvailability.m, "accessibility-shim").
        void *discovery = dlopen("/System/Library/PrivateFrameworks/RemoteServiceDiscovery.framework/RemoteServiceDiscovery", RTLD_NOW);
        void *mobile = dlopen("/System/Library/PrivateFrameworks/MobileDevice.framework/MobileDevice", RTLD_NOW | RTLD_GLOBAL);
        if (!discovery || !mobile) return;
        functions.copyRemoteDevice = dlsym(discovery, "remote_device_copy_device_with_uuid");
        functions.createDevice = dlsym(mobile, "AMDeviceCreateWithRemoteDeviceWithError");
        functions.connect = dlsym(mobile, "AMDeviceConnect");
        functions.startSession = dlsym(mobile, "AMDeviceStartSession");
        functions.stopSession = dlsym(mobile, "AMDeviceStopSession");
        functions.disconnect = dlsym(mobile, "AMDeviceDisconnect");
        functions.startService = dlsym(mobile, "AMDeviceSecureStartService");
        functions.serviceSocket = dlsym(mobile, "AMDServiceConnectionGetSocket");
        functions.secureContext = dlsym(mobile, "AMDServiceConnectionGetSecureIOContext");
        functions.invalidate = dlsym(mobile, "AMDServiceConnectionInvalidate");
        // Mirrored in doctor's table under "lockdown-values".
        functions.copyValue = dlsym(mobile, "AMDeviceCopyValueWithError");
        available = functions.copyRemoteDevice && functions.createDevice && functions.connect && functions.startSession &&
            functions.stopSession && functions.disconnect && functions.startService && functions.serviceSocket &&
            functions.secureContext && functions.invalidate;
    });
    return available ? &functions : NULL;
}

@interface ADCAccessibilityShimOwner : NSObject
@property(nonatomic, strong) id remoteDevice;
@property(nonatomic, strong) id device;
@property(nonatomic) void *service;
@end
@implementation ADCAccessibilityShimOwner
@end

// The open sequence of a service served through remoted to the framework's
// helper. Static: each exported function below passes its own constant
// service name, so no caller of the bridge chooses the service.
static int ADCOpenRemotedService(const char *remoteUUID, CFStringRef serviceName, NSString *what,
                                 int *descriptor, void **owner, char *error, size_t capacity) {
    @autoreleasepool {
        if (owner) *owner = NULL;
        if (descriptor) *descriptor = -1;
        uuid_t uuid;
        if (!remoteUUID || !descriptor || !owner || uuid_parse(remoteUUID, uuid) != 0)
            return ADCShimFail(error, capacity, [NSString stringWithFormat:@"The %@ requires the device's identifier in remoted; nothing was contacted.", what]);
        const ADCShimFunctions *f = ADCLoadShimFunctions();
        if (!f) return ADCShimFail(error, capacity, [NSString stringWithFormat:@"Apple's RemoteServiceDiscovery or MobileDevice interfaces for the %@ are unavailable; nothing was contacted.", what]);
        id remote = (__bridge_transfer id)f->copyRemoteDevice(uuid);
        if (!remote) return ADCShimFail(error, capacity, @"remoted does not know the device under that identifier; nothing was contacted.");
        CFErrorRef created = NULL;
        id device = CFBridgingRelease(f->createDevice((__bridge void *)remote, &created));
        if (!device) {
            NSString *reason = created ? CFBridgingRelease(CFErrorCopyDescription(created)) : @"no reason given";
            if (created) CFRelease(created);
            return ADCShimFail(error, capacity, [NSString stringWithFormat:@"Apple's MobileDevice framework did not accept the device (%@); nothing was contacted.", reason]);
        }
        void *handle = (__bridge void *)device;
        int status = f->connect(handle);
        if (status) return ADCShimFail(error, capacity, [NSString stringWithFormat:@"The device refused the connection (0x%x); no %@ connection was opened.", status, what]);
        status = f->startSession(handle);
        if (status) {
            f->disconnect(handle);
            return ADCShimFail(error, capacity, [NSString stringWithFormat:@"The device did not start a session (0x%x); no %@ connection was opened.", status, what]);
        }
        void *service = NULL;
        status = f->startService(handle, serviceName, NULL, &service);
        // The service connection lives on by itself, as the tunnel's does.
        f->stopSession(handle);
        f->disconnect(handle);
        if (status || !service)
            return ADCShimFail(error, capacity, [NSString stringWithFormat:@"The device did not start the %@ service (0x%x); no connection was opened.", what, status]);
        // The Swift side reads and writes a stream descriptor. An encrypted
        // service connection could not be handed over that way.
        int socket = f->serviceSocket(service);
        if (f->secureContext(service) || socket < 0) {
            f->invalidate(service);
            return ADCShimFail(error, capacity, [NSString stringWithFormat:@"The %@ service connection is encrypted or has no socket; it was closed.", what]);
        }
        int copy = dup(socket);
        if (copy < 0) {
            f->invalidate(service);
            return ADCShimFail(error, capacity, [NSString stringWithFormat:@"The %@ service's socket could not be duplicated; it was closed.", what]);
        }
        ADCAccessibilityShimOwner *lifetime = [ADCAccessibilityShimOwner new];
        lifetime.remoteDevice = remote;
        lifetime.device = device;
        lifetime.service = service;
        *descriptor = copy;
        *owner = (void *)CFBridgingRetain(lifetime);
        return 0;
    }
}

int ADCOpenAccessibilityShim(const char *remoteUUID, int *descriptor, void **owner, char *error, size_t capacity) {
    return ADCOpenRemotedService(remoteUUID, CFSTR("com.apple.accessibility.axAuditDaemon.remoteserver"),
                                 @"accessibility", descriptor, owner, error, capacity);
}

// The device's diagnostics relay, served to the framework's helper as
// com.apple.mobile.diagnostics_relay.shim.remote. The same service restarts,
// shuts down and sleeps a device: this function only opens the connection,
// and the one request ever sent on it is a constant of DiagnosticsRelay.swift
// (the IORegistry read of IOPMPowerSource). Nothing here takes a request.
int ADCOpenDiagnosticsRelay(const char *remoteUUID, int *descriptor, void **owner, char *error, size_t capacity) {
    return ADCOpenRemotedService(remoteUUID, CFSTR("com.apple.mobile.diagnostics_relay"),
                                 @"diagnostics relay", descriptor, owner, error, capacity);
}

// One lockdown domain of the device, through the same open sequence: the
// framework asks remoted, and no service directory connection of this
// process is opened. Read-only.
int ADCCopyLockdownValue(const char *remoteUUID, const char *domain, uint8_t **bytes, size_t *length,
                         int32_t *status, char *error, size_t capacity) {
    @autoreleasepool {
        if (bytes) *bytes = NULL;
        if (length) *length = 0;
        if (status) *status = 0;
        uuid_t uuid;
        if (!remoteUUID || !domain || !*domain || !bytes || !length || uuid_parse(remoteUUID, uuid) != 0)
            return ADCShimFail(error, capacity, @"A lockdown read requires the device's identifier in remoted and a domain; nothing was contacted.");
        const ADCShimFunctions *f = ADCLoadShimFunctions();
        if (!f || !f->copyValue)
            return ADCShimFail(error, capacity, @"Apple's RemoteServiceDiscovery or MobileDevice interfaces for lockdown values are unavailable; nothing was contacted.");
        NSString *domainName = [NSString stringWithUTF8String:domain];
        if (!domainName) return ADCShimFail(error, capacity, @"The lockdown domain is not UTF-8; nothing was contacted.");
        id remote = (__bridge_transfer id)f->copyRemoteDevice(uuid);
        if (!remote) return ADCShimFail(error, capacity, @"remoted does not know the device under that identifier; nothing was contacted.");
        CFErrorRef created = NULL;
        id device = CFBridgingRelease(f->createDevice((__bridge void *)remote, &created));
        if (!device) {
            NSString *reason = created ? CFBridgingRelease(CFErrorCopyDescription(created)) : @"no reason given";
            if (created) CFRelease(created);
            return ADCShimFail(error, capacity, [NSString stringWithFormat:@"Apple's MobileDevice framework did not accept the device (%@); nothing was contacted.", reason]);
        }
        void *handle = (__bridge void *)device;
        int code = f->connect(handle);
        if (code) {
            if (status) *status = code;
            return ADCShimFail(error, capacity, [NSString stringWithFormat:@"The device refused the connection (0x%x); nothing was read.", code]);
        }
        code = f->startSession(handle);
        if (code) {
            f->disconnect(handle);
            if (status) *status = code;
            return ADCShimFail(error, capacity, [NSString stringWithFormat:@"The device did not start a session (0x%x); nothing was read.", code]);
        }
        int32_t readStatus = 0;
        CFTypeRef value = f->copyValue(handle, (__bridge CFStringRef)domainName, NULL, &readStatus);
        f->stopSession(handle);
        f->disconnect(handle);
        if (!value) {
            if (status) *status = readStatus;
            ADCShimFail(error, capacity, [NSString stringWithFormat:@"The device returned no value for %@ (0x%x).", domainName, readStatus]);
            return 2;
        }
        CFErrorRef serialized = NULL;
        CFDataRef data = CFPropertyListCreateData(kCFAllocatorDefault, value, kCFPropertyListBinaryFormat_v1_0, 0, &serialized);
        CFRelease(value);
        if (!data) {
            if (serialized) CFRelease(serialized);
            return ADCShimFail(error, capacity, [NSString stringWithFormat:@"The value the device returned for %@ is not a property list.", domainName]);
        }
        size_t count = (size_t)CFDataGetLength(data);
        uint8_t *copy = malloc(count ? count : 1);
        if (!copy) {
            CFRelease(data);
            return ADCShimFail(error, capacity, @"Out of memory for the lockdown value.");
        }
        memcpy(copy, CFDataGetBytePtr(data), count);
        CFRelease(data);
        *bytes = copy;
        *length = count;
        return 0;
    }
}

void ADCFreeLockdownValue(uint8_t *bytes) {
    free(bytes);
}

void ADCReleaseAccessibilityShim(void *owner) {
    if (!owner) return;
    ADCAccessibilityShimOwner *lifetime = CFBridgingRelease(owner);
    const ADCShimFunctions *f = ADCLoadShimFunctions();
    if (f && lifetime.service) f->invalidate(lifetime.service);
    lifetime.service = NULL;
}

void ADCReleaseDiagnosticsRelay(void *owner) {
    ADCReleaseAccessibilityShim(owner);
}
