// KeymoteMicDriver.c
// Clean-room MIT CoreAudio AudioServerPlugIn virtual loopback microphone for Keymote.
// Copyright (c) 2026 Keymote contributors. Licensed under the MIT License.
//
// Exposes a single duplex loopback device ("Keymote Remote Mic", UID "com.xhugoliu.keymote.mic")
// reporting kAudioDeviceTransportTypeUSB so macOS dictation and third-party voice input tools
// accept it without virtual-device filtering.

#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CoreFoundation.h>
#include <mach/mach_time.h>
#include <os/lock.h>
#include <stdatomic.h>
#include <stdint.h>
#include <string.h>

// MARK: - Constants & Object IDs

enum {
    kObjectID_PlugIn        = kAudioObjectPlugInObject,
    kObjectID_Device        = 2,
    kObjectID_Stream_Input  = 3,
    kObjectID_Stream_Output = 4,
};

#define kKeymoteMic_ChannelCount         2U
#define kKeymoteMic_RingBufferFrames     16384U
#define kKeymoteMic_RingBufferMask       (kKeymoteMic_RingBufferFrames - 1U)
#define kKeymoteMic_ZeroTimeStampPeriod  kKeymoteMic_RingBufferFrames

#define kKeymoteMic_DeviceName           CFSTR("Keymote Remote Mic")
#define kKeymoteMic_Manufacturer         CFSTR("Keymote")
#define kKeymoteMic_DeviceUID            CFSTR("com.xhugoliu.keymote.mic")
#define kKeymoteMic_ModelUID             CFSTR("com.xhugoliu.keymote.mic.model")
#define kKeymoteMic_InputStreamName      CFSTR("Keymote Remote Mic Input")
#define kKeymoteMic_OutputStreamName     CFSTR("Keymote Remote Mic Feed")

static const Float64 kSupportedSampleRates[] = { 16000.0, 44100.0, 48000.0 };
static const UInt32  kSupportedSampleRateCount = (UInt32)(sizeof(kSupportedSampleRates) / sizeof(kSupportedSampleRates[0]));

// MARK: - Driver State

static AudioServerPlugInHostRef gHost = NULL;
static os_unfair_lock           gStateLock = OS_UNFAIR_LOCK_INIT;
static _Atomic UInt32           gRefCount = 0;

static UInt32                   gIOStartCount = 0;
static Float64                  gSampleRate = 48000.0;
static UInt64                   gClockSeed = 1;
static UInt64                   gAnchorHostTime = 0;
static Float64                  gHostTicksPerFrame = 0.0;

// Lock-free loopback ring buffer accessed on real-time IO threads
static Float32                  gRingBuffer[kKeymoteMic_RingBufferFrames * kKeymoteMic_ChannelCount];
static _Atomic uint32_t         gHasWrittenMix = 0;
static _Atomic int64_t          gFirstValidSampleTime = 0;
static _Atomic int64_t          gLastWriteEndSampleTime = 0;

// MARK: - Helpers

static void KeymoteMic_RecomputeClockLocked(void) {
    mach_timebase_info_data_t timebase = {0, 0};
    mach_timebase_info(&timebase);
    Float64 hostClockFreq = ((Float64)timebase.denom / (Float64)timebase.numer) * 1000000000.0;
    gHostTicksPerFrame = hostClockFreq / gSampleRate;
}

static AudioStreamBasicDescription KeymoteMic_MakeFormat(Float64 sampleRate) {
    AudioStreamBasicDescription desc;
    memset(&desc, 0, sizeof(desc));
    desc.mSampleRate       = sampleRate;
    desc.mFormatID         = kAudioFormatLinearPCM;
    desc.mFormatFlags      = kAudioFormatFlagIsFloat | kAudioFormatFlagsNativeEndian | kAudioFormatFlagIsPacked;
    desc.mBytesPerPacket   = (UInt32)(sizeof(Float32) * kKeymoteMic_ChannelCount);
    desc.mFramesPerPacket  = 1;
    desc.mBytesPerFrame    = (UInt32)(sizeof(Float32) * kKeymoteMic_ChannelCount);
    desc.mChannelsPerFrame = kKeymoteMic_ChannelCount;
    desc.mBitsPerChannel   = 32;
    return desc;
}

static AudioStreamRangedDescription KeymoteMic_MakeRangedFormat(Float64 sampleRate) {
    AudioStreamRangedDescription ranged;
    ranged.mFormat = KeymoteMic_MakeFormat(sampleRate);
    ranged.mSampleRateRange.mMinimum = sampleRate;
    ranged.mSampleRateRange.mMaximum = sampleRate;
    return ranged;
}

static Boolean KeymoteMic_IsSupportedSampleRate(Float64 rate) {
    for (UInt32 i = 0; i < kSupportedSampleRateCount; ++i) {
        if (rate == kSupportedSampleRates[i]) {
            return true;
        }
    }
    return false;
}

static void KeymoteMic_ResetRingBuffer(void) {
    atomic_store_explicit(&gHasWrittenMix, 0, memory_order_release);
    atomic_store_explicit(&gFirstValidSampleTime, 0, memory_order_release);
    atomic_store_explicit(&gLastWriteEndSampleTime, 0, memory_order_release);
    memset(gRingBuffer, 0, sizeof(gRingBuffer));
}

// MARK: - Forward Declarations (AudioServerPlugInDriverInterface)

static HRESULT  KeymoteMic_QueryInterface(void* inDriver, REFIID inUUID, LPVOID* outInterface);
static ULONG    KeymoteMic_AddRef(void* inDriver);
static ULONG    KeymoteMic_Release(void* inDriver);
static OSStatus KeymoteMic_Initialize(AudioServerPlugInDriverRef inDriver, AudioServerPlugInHostRef inHost);
static OSStatus KeymoteMic_CreateDevice(AudioServerPlugInDriverRef inDriver, CFDictionaryRef inDescription, const AudioServerPlugInClientInfo* inClientInfo, AudioObjectID* outDeviceObjectID);
static OSStatus KeymoteMic_DestroyDevice(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID);
static OSStatus KeymoteMic_AddDeviceClient(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, const AudioServerPlugInClientInfo* inClientInfo);
static OSStatus KeymoteMic_RemoveDeviceClient(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, const AudioServerPlugInClientInfo* inClientInfo);
static OSStatus KeymoteMic_PerformDeviceConfigurationChange(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt64 inChangeAction, void* inChangeInfo);
static OSStatus KeymoteMic_AbortDeviceConfigurationChange(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt64 inChangeAction, void* inChangeInfo);
static Boolean  KeymoteMic_HasProperty(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress);
static OSStatus KeymoteMic_IsPropertySettable(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, Boolean* outIsSettable);
static OSStatus KeymoteMic_GetPropertyDataSize(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, UInt32 inQualifierDataSize, const void* inQualifierData, UInt32* outDataSize);
static OSStatus KeymoteMic_GetPropertyData(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, UInt32 inQualifierDataSize, const void* inQualifierData, UInt32 inDataSize, UInt32* outDataSize, void* outData);
static OSStatus KeymoteMic_SetPropertyData(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, UInt32 inQualifierDataSize, const void* inQualifierData, UInt32 inDataSize, const void* inData);
static OSStatus KeymoteMic_StartIO(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID);
static OSStatus KeymoteMic_StopIO(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID);
static OSStatus KeymoteMic_GetZeroTimeStamp(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, Float64* outSampleTime, UInt64* outHostTime, UInt64* outSeed);
static OSStatus KeymoteMic_WillDoIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, UInt32 inOperationID, Boolean* outWillDo, Boolean* outWillDoInPlace);
static OSStatus KeymoteMic_BeginIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, UInt32 inOperationID, UInt32 inIOBufferFrameSize, const AudioServerPlugInIOCycleInfo* inIOCycleInfo);
static OSStatus KeymoteMic_DoIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, AudioObjectID inStreamObjectID, UInt32 inClientID, UInt32 inOperationID, UInt32 inIOBufferFrameSize, const AudioServerPlugInIOCycleInfo* inIOCycleInfo, void* ioMainBuffer, void* ioSecondaryBuffer);
static OSStatus KeymoteMic_EndIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, UInt32 inOperationID, UInt32 inIOBufferFrameSize, const AudioServerPlugInIOCycleInfo* inIOCycleInfo);

static AudioServerPlugInDriverInterface gDriverInterface = {
    NULL,
    KeymoteMic_QueryInterface,
    KeymoteMic_AddRef,
    KeymoteMic_Release,
    KeymoteMic_Initialize,
    KeymoteMic_CreateDevice,
    KeymoteMic_DestroyDevice,
    KeymoteMic_AddDeviceClient,
    KeymoteMic_RemoveDeviceClient,
    KeymoteMic_PerformDeviceConfigurationChange,
    KeymoteMic_AbortDeviceConfigurationChange,
    KeymoteMic_HasProperty,
    KeymoteMic_IsPropertySettable,
    KeymoteMic_GetPropertyDataSize,
    KeymoteMic_GetPropertyData,
    KeymoteMic_SetPropertyData,
    KeymoteMic_StartIO,
    KeymoteMic_StopIO,
    KeymoteMic_GetZeroTimeStamp,
    KeymoteMic_WillDoIOOperation,
    KeymoteMic_BeginIOOperation,
    KeymoteMic_DoIOOperation,
    KeymoteMic_EndIOOperation,
};

static AudioServerPlugInDriverInterface* gDriverInterfacePtr = &gDriverInterface;
static AudioServerPlugInDriverRef        gDriverRef = &gDriverInterfacePtr;

// MARK: - Factory Entry Point

__attribute__((visibility("default")))
void* KeymoteMicDriverFactory(CFAllocatorRef inAllocator, CFUUIDRef inRequestedTypeUUID) {
    (void)inAllocator;
    if (CFEqual(inRequestedTypeUUID, kAudioServerPlugInTypeUUID)) {
        KeymoteMic_AddRef(gDriverRef);
        return gDriverRef;
    }
    return NULL;
}

// MARK: - IUnknown

static HRESULT KeymoteMic_QueryInterface(void* inDriver, REFIID inUUID, LPVOID* outInterface) {
    if (inDriver != gDriverRef || outInterface == NULL) {
        return E_POINTER;
    }
    CFUUIDRef requested = CFUUIDCreateFromUUIDBytes(NULL, inUUID);
    Boolean match = CFEqual(requested, IUnknownUUID) || CFEqual(requested, kAudioServerPlugInDriverInterfaceUUID);
    CFRelease(requested);
    if (match) {
        KeymoteMic_AddRef(inDriver);
        *outInterface = gDriverRef;
        return S_OK;
    }
    *outInterface = NULL;
    return E_NOINTERFACE;
}

static ULONG KeymoteMic_AddRef(void* inDriver) {
    if (inDriver != gDriverRef) {
        return 0;
    }
    return (ULONG)(atomic_fetch_add_explicit(&gRefCount, 1, memory_order_relaxed) + 1);
}

static ULONG KeymoteMic_Release(void* inDriver) {
    if (inDriver != gDriverRef) {
        return 0;
    }
    UInt32 prev = atomic_load_explicit(&gRefCount, memory_order_relaxed);
    while (prev > 0 && !atomic_compare_exchange_weak_explicit(&gRefCount, &prev, prev - 1, memory_order_relaxed, memory_order_relaxed)) {
    }
    return (ULONG)(prev > 0 ? prev - 1 : 0);
}

// MARK: - Basic Operations

static OSStatus KeymoteMic_Initialize(AudioServerPlugInDriverRef inDriver, AudioServerPlugInHostRef inHost) {
    if (inDriver != gDriverRef || inHost == NULL) {
        return kAudioHardwareBadObjectError;
    }
    os_unfair_lock_lock(&gStateLock);
    gHost = inHost;
    KeymoteMic_RecomputeClockLocked();
    KeymoteMic_ResetRingBuffer();
    os_unfair_lock_unlock(&gStateLock);
    return kAudioHardwareNoError;
}

static OSStatus KeymoteMic_CreateDevice(AudioServerPlugInDriverRef inDriver, CFDictionaryRef inDescription, const AudioServerPlugInClientInfo* inClientInfo, AudioObjectID* outDeviceObjectID) {
    (void)inDriver; (void)inDescription; (void)inClientInfo; (void)outDeviceObjectID;
    return kAudioHardwareUnsupportedOperationError;
}

static OSStatus KeymoteMic_DestroyDevice(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID) {
    (void)inDriver; (void)inDeviceObjectID;
    return kAudioHardwareUnsupportedOperationError;
}

static OSStatus KeymoteMic_AddDeviceClient(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, const AudioServerPlugInClientInfo* inClientInfo) {
    (void)inDriver; (void)inClientInfo;
    return (inDeviceObjectID == kObjectID_Device) ? kAudioHardwareNoError : kAudioHardwareBadObjectError;
}

static OSStatus KeymoteMic_RemoveDeviceClient(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, const AudioServerPlugInClientInfo* inClientInfo) {
    (void)inDriver; (void)inClientInfo;
    return (inDeviceObjectID == kObjectID_Device) ? kAudioHardwareNoError : kAudioHardwareBadObjectError;
}

static OSStatus KeymoteMic_PerformDeviceConfigurationChange(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt64 inChangeAction, void* inChangeInfo) {
    (void)inDriver; (void)inChangeInfo;
    if (inDeviceObjectID != kObjectID_Device) {
        return kAudioHardwareBadObjectError;
    }
    Float64 newRate = (Float64)inChangeAction;
    if (!KeymoteMic_IsSupportedSampleRate(newRate)) {
        return kAudioDeviceUnsupportedFormatError;
    }
    os_unfair_lock_lock(&gStateLock);
    gSampleRate = newRate;
    gClockSeed += 1;
    KeymoteMic_RecomputeClockLocked();
    KeymoteMic_ResetRingBuffer();
    os_unfair_lock_unlock(&gStateLock);
    return kAudioHardwareNoError;
}

static OSStatus KeymoteMic_AbortDeviceConfigurationChange(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt64 inChangeAction, void* inChangeInfo) {
    (void)inDriver; (void)inDeviceObjectID; (void)inChangeAction; (void)inChangeInfo;
    return kAudioHardwareNoError;
}

// MARK: - Property Dispatch: PlugIn

static Boolean PlugIn_HasProperty(const AudioObjectPropertyAddress* addr) {
    switch (addr->mSelector) {
        case kAudioObjectPropertyBaseClass:
        case kAudioObjectPropertyClass:
        case kAudioObjectPropertyOwner:
        case kAudioObjectPropertyManufacturer:
        case kAudioObjectPropertyOwnedObjects:
        case kAudioPlugInPropertyDeviceList:
        case kAudioPlugInPropertyTranslateUIDToDevice:
        case kAudioPlugInPropertyResourceBundle:
            return true;
        default:
            return false;
    }
}

static OSStatus PlugIn_GetPropertyDataSize(const AudioObjectPropertyAddress* addr, UInt32* outSize) {
    switch (addr->mSelector) {
        case kAudioObjectPropertyBaseClass:
        case kAudioObjectPropertyClass:
            *outSize = sizeof(AudioClassID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyOwner:
        case kAudioObjectPropertyOwnedObjects:
        case kAudioPlugInPropertyDeviceList:
        case kAudioPlugInPropertyTranslateUIDToDevice:
            *outSize = sizeof(AudioObjectID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyManufacturer:
        case kAudioPlugInPropertyResourceBundle:
            *outSize = sizeof(CFStringRef);
            return kAudioHardwareNoError;
        default:
            return kAudioHardwareUnknownPropertyError;
    }
}

static OSStatus PlugIn_GetPropertyData(const AudioObjectPropertyAddress* addr, UInt32 qualSize, const void* qualData, UInt32 inSize, UInt32* outSize, void* outData) {
    switch (addr->mSelector) {
        case kAudioObjectPropertyBaseClass:
            if (inSize < sizeof(AudioClassID)) return kAudioHardwareBadPropertySizeError;
            *((AudioClassID*)outData) = kAudioObjectClassID;
            *outSize = sizeof(AudioClassID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyClass:
            if (inSize < sizeof(AudioClassID)) return kAudioHardwareBadPropertySizeError;
            *((AudioClassID*)outData) = kAudioPlugInClassID;
            *outSize = sizeof(AudioClassID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyOwner:
            if (inSize < sizeof(AudioObjectID)) return kAudioHardwareBadPropertySizeError;
            *((AudioObjectID*)outData) = kAudioObjectUnknown;
            *outSize = sizeof(AudioObjectID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyManufacturer:
            if (inSize < sizeof(CFStringRef)) return kAudioHardwareBadPropertySizeError;
            *((CFStringRef*)outData) = CFRetain(kKeymoteMic_Manufacturer);
            *outSize = sizeof(CFStringRef);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyOwnedObjects:
        case kAudioPlugInPropertyDeviceList:
            if (inSize < sizeof(AudioObjectID)) {
                *outSize = 0;
                return kAudioHardwareNoError;
            }
            *((AudioObjectID*)outData) = kObjectID_Device;
            *outSize = sizeof(AudioObjectID);
            return kAudioHardwareNoError;
        case kAudioPlugInPropertyTranslateUIDToDevice: {
            if (inSize < sizeof(AudioObjectID) || qualSize < sizeof(CFStringRef) || qualData == NULL) {
                return kAudioHardwareBadPropertySizeError;
            }
            CFStringRef uid = *((const CFStringRef*)qualData);
            *((AudioObjectID*)outData) = (uid != NULL && CFEqual(uid, kKeymoteMic_DeviceUID))
                ? kObjectID_Device : kAudioObjectUnknown;
            *outSize = sizeof(AudioObjectID);
            return kAudioHardwareNoError;
        }
        case kAudioPlugInPropertyResourceBundle:
            if (inSize < sizeof(CFStringRef)) return kAudioHardwareBadPropertySizeError;
            *((CFStringRef*)outData) = CFRetain(CFSTR(""));
            *outSize = sizeof(CFStringRef);
            return kAudioHardwareNoError;
        default:
            return kAudioHardwareUnknownPropertyError;
    }
}

// MARK: - Property Dispatch: Device

static Boolean Device_HasProperty(const AudioObjectPropertyAddress* addr) {
    switch (addr->mSelector) {
        case kAudioObjectPropertyBaseClass:
        case kAudioObjectPropertyClass:
        case kAudioObjectPropertyOwner:
        case kAudioObjectPropertyName:
        case kAudioObjectPropertyManufacturer:
        case kAudioObjectPropertyOwnedObjects:
        case kAudioDevicePropertyDeviceUID:
        case kAudioDevicePropertyModelUID:
        case kAudioDevicePropertyTransportType:
        case kAudioDevicePropertyRelatedDevices:
        case kAudioDevicePropertyClockDomain:
        case kAudioDevicePropertyDeviceIsAlive:
        case kAudioDevicePropertyDeviceIsRunning:
        case kAudioDevicePropertyDeviceCanBeDefaultDevice:
        case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice:
        case kAudioDevicePropertyLatency:
        case kAudioDevicePropertyStreams:
        case kAudioObjectPropertyControlList:
        case kAudioDevicePropertySafetyOffset:
        case kAudioDevicePropertyNominalSampleRate:
        case kAudioDevicePropertyAvailableNominalSampleRates:
        case kAudioDevicePropertyIsHidden:
        case kAudioDevicePropertyPreferredChannelsForStereo:
        case kAudioDevicePropertyPreferredChannelLayout:
        case kAudioDevicePropertyZeroTimeStampPeriod:
            return true;
        default:
            return false;
    }
}

static OSStatus Device_IsPropertySettable(const AudioObjectPropertyAddress* addr, Boolean* outSettable) {
    if (addr->mSelector == kAudioDevicePropertyNominalSampleRate) {
        *outSettable = true;
        return kAudioHardwareNoError;
    }
    *outSettable = false;
    return kAudioHardwareNoError;
}

static OSStatus Device_GetPropertyDataSize(const AudioObjectPropertyAddress* addr, UInt32* outSize) {
    switch (addr->mSelector) {
        case kAudioObjectPropertyBaseClass:
        case kAudioObjectPropertyClass:
            *outSize = sizeof(AudioClassID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyOwner:
        case kAudioDevicePropertyRelatedDevices:
            *outSize = sizeof(AudioObjectID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyName:
        case kAudioObjectPropertyManufacturer:
        case kAudioDevicePropertyDeviceUID:
        case kAudioDevicePropertyModelUID:
            *outSize = sizeof(CFStringRef);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyOwnedObjects:
        case kAudioDevicePropertyStreams:
            if (addr->mScope == kAudioObjectPropertyScopeGlobal) {
                *outSize = 2 * sizeof(AudioObjectID);
            } else if (addr->mScope == kAudioObjectPropertyScopeInput || addr->mScope == kAudioObjectPropertyScopeOutput) {
                *outSize = sizeof(AudioObjectID);
            } else {
                *outSize = 0;
            }
            return kAudioHardwareNoError;
        case kAudioObjectPropertyControlList:
            *outSize = 0;
            return kAudioHardwareNoError;
        case kAudioDevicePropertyTransportType:
        case kAudioDevicePropertyClockDomain:
        case kAudioDevicePropertyDeviceIsAlive:
        case kAudioDevicePropertyDeviceIsRunning:
        case kAudioDevicePropertyDeviceCanBeDefaultDevice:
        case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice:
        case kAudioDevicePropertyLatency:
        case kAudioDevicePropertySafetyOffset:
        case kAudioDevicePropertyIsHidden:
        case kAudioDevicePropertyZeroTimeStampPeriod:
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyNominalSampleRate:
            *outSize = sizeof(Float64);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyAvailableNominalSampleRates:
            *outSize = kSupportedSampleRateCount * sizeof(AudioValueRange);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyPreferredChannelsForStereo:
            *outSize = 2 * sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyPreferredChannelLayout:
            *outSize = (UInt32)(offsetof(AudioChannelLayout, mChannelDescriptions) +
                                kKeymoteMic_ChannelCount * sizeof(AudioChannelDescription));
            return kAudioHardwareNoError;
        default:
            return kAudioHardwareUnknownPropertyError;
    }
}

static OSStatus Device_GetPropertyData(const AudioObjectPropertyAddress* addr, UInt32 inSize, UInt32* outSize, void* outData) {
    switch (addr->mSelector) {
        case kAudioObjectPropertyBaseClass:
            if (inSize < sizeof(AudioClassID)) return kAudioHardwareBadPropertySizeError;
            *((AudioClassID*)outData) = kAudioObjectClassID;
            *outSize = sizeof(AudioClassID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyClass:
            if (inSize < sizeof(AudioClassID)) return kAudioHardwareBadPropertySizeError;
            *((AudioClassID*)outData) = kAudioDeviceClassID;
            *outSize = sizeof(AudioClassID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyOwner:
            if (inSize < sizeof(AudioObjectID)) return kAudioHardwareBadPropertySizeError;
            *((AudioObjectID*)outData) = kObjectID_PlugIn;
            *outSize = sizeof(AudioObjectID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyName:
            if (inSize < sizeof(CFStringRef)) return kAudioHardwareBadPropertySizeError;
            *((CFStringRef*)outData) = CFRetain(kKeymoteMic_DeviceName);
            *outSize = sizeof(CFStringRef);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyManufacturer:
            if (inSize < sizeof(CFStringRef)) return kAudioHardwareBadPropertySizeError;
            *((CFStringRef*)outData) = CFRetain(kKeymoteMic_Manufacturer);
            *outSize = sizeof(CFStringRef);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyDeviceUID:
            if (inSize < sizeof(CFStringRef)) return kAudioHardwareBadPropertySizeError;
            *((CFStringRef*)outData) = CFRetain(kKeymoteMic_DeviceUID);
            *outSize = sizeof(CFStringRef);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyModelUID:
            if (inSize < sizeof(CFStringRef)) return kAudioHardwareBadPropertySizeError;
            *((CFStringRef*)outData) = CFRetain(kKeymoteMic_ModelUID);
            *outSize = sizeof(CFStringRef);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyTransportType:
            if (inSize < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            *((UInt32*)outData) = kAudioDeviceTransportTypeUSB;
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyRelatedDevices:
            if (inSize < sizeof(AudioObjectID)) { *outSize = 0; return kAudioHardwareNoError; }
            *((AudioObjectID*)outData) = kObjectID_Device;
            *outSize = sizeof(AudioObjectID);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyClockDomain:
            if (inSize < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            *((UInt32*)outData) = 0;
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyDeviceIsAlive:
            if (inSize < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            *((UInt32*)outData) = 1;
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyDeviceIsRunning:
            if (inSize < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            os_unfair_lock_lock(&gStateLock);
            *((UInt32*)outData) = (gIOStartCount > 0) ? 1 : 0;
            os_unfair_lock_unlock(&gStateLock);
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyDeviceCanBeDefaultDevice:
            if (inSize < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            *((UInt32*)outData) = 1;
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice:
            if (inSize < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            *((UInt32*)outData) = 0;
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyLatency:
        case kAudioDevicePropertySafetyOffset:
        case kAudioDevicePropertyIsHidden:
            if (inSize < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            *((UInt32*)outData) = 0;
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyZeroTimeStampPeriod:
            if (inSize < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            *((UInt32*)outData) = kKeymoteMic_ZeroTimeStampPeriod;
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyControlList:
            *outSize = 0;
            return kAudioHardwareNoError;
        case kAudioObjectPropertyOwnedObjects:
        case kAudioDevicePropertyStreams: {
            UInt32 maxItems = inSize / sizeof(AudioObjectID);
            AudioObjectID* list = (AudioObjectID*)outData;
            UInt32 count = 0;
            if (addr->mScope == kAudioObjectPropertyScopeGlobal) {
                if (count < maxItems) list[count++] = kObjectID_Stream_Input;
                if (count < maxItems) list[count++] = kObjectID_Stream_Output;
            } else if (addr->mScope == kAudioObjectPropertyScopeInput) {
                if (count < maxItems) list[count++] = kObjectID_Stream_Input;
            } else if (addr->mScope == kAudioObjectPropertyScopeOutput) {
                if (count < maxItems) list[count++] = kObjectID_Stream_Output;
            }
            *outSize = count * sizeof(AudioObjectID);
            return kAudioHardwareNoError;
        }
        case kAudioDevicePropertyNominalSampleRate:
            if (inSize < sizeof(Float64)) return kAudioHardwareBadPropertySizeError;
            os_unfair_lock_lock(&gStateLock);
            *((Float64*)outData) = gSampleRate;
            os_unfair_lock_unlock(&gStateLock);
            *outSize = sizeof(Float64);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyAvailableNominalSampleRates: {
            UInt32 maxItems = inSize / sizeof(AudioValueRange);
            UInt32 count = (maxItems < kSupportedSampleRateCount) ? maxItems : kSupportedSampleRateCount;
            AudioValueRange* ranges = (AudioValueRange*)outData;
            for (UInt32 i = 0; i < count; ++i) {
                ranges[i].mMinimum = kSupportedSampleRates[i];
                ranges[i].mMaximum = kSupportedSampleRates[i];
            }
            *outSize = count * sizeof(AudioValueRange);
            return kAudioHardwareNoError;
        }
        case kAudioDevicePropertyPreferredChannelsForStereo:
            if (inSize < 2 * sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            ((UInt32*)outData)[0] = 1;
            ((UInt32*)outData)[1] = 2;
            *outSize = 2 * sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioDevicePropertyPreferredChannelLayout: {
            UInt32 needed = (UInt32)(offsetof(AudioChannelLayout, mChannelDescriptions) +
                                     kKeymoteMic_ChannelCount * sizeof(AudioChannelDescription));
            if (inSize < needed) return kAudioHardwareBadPropertySizeError;
            AudioChannelLayout* layout = (AudioChannelLayout*)outData;
            memset(layout, 0, needed);
            layout->mChannelLayoutTag = kAudioChannelLayoutTag_UseChannelDescriptions;
            layout->mNumberChannelDescriptions = kKeymoteMic_ChannelCount;
            layout->mChannelDescriptions[0].mChannelLabel = kAudioChannelLabel_Left;
            layout->mChannelDescriptions[1].mChannelLabel = kAudioChannelLabel_Right;
            *outSize = needed;
            return kAudioHardwareNoError;
        }
        default:
            return kAudioHardwareUnknownPropertyError;
    }
}

static OSStatus Device_SetPropertyData(const AudioObjectPropertyAddress* addr, UInt32 inSize, const void* inData) {
    if (addr->mSelector == kAudioDevicePropertyNominalSampleRate) {
        if (inSize < sizeof(Float64) || inData == NULL) {
            return kAudioHardwareBadPropertySizeError;
        }
        Float64 requested = *((const Float64*)inData);
        if (!KeymoteMic_IsSupportedSampleRate(requested)) {
            return kAudioDeviceUnsupportedFormatError;
        }
        os_unfair_lock_lock(&gStateLock);
        Float64 current = gSampleRate;
        AudioServerPlugInHostRef host = gHost;
        os_unfair_lock_unlock(&gStateLock);
        if (requested != current && host != NULL) {
            host->RequestDeviceConfigurationChange(host, kObjectID_Device, (UInt64)requested, NULL);
        }
        return kAudioHardwareNoError;
    }
    return kAudioHardwareUnknownPropertyError;
}

// MARK: - Property Dispatch: Stream

static Boolean Stream_HasProperty(const AudioObjectPropertyAddress* addr) {
    switch (addr->mSelector) {
        case kAudioObjectPropertyBaseClass:
        case kAudioObjectPropertyClass:
        case kAudioObjectPropertyOwner:
        case kAudioObjectPropertyName:
        case kAudioStreamPropertyIsActive:
        case kAudioStreamPropertyDirection:
        case kAudioStreamPropertyTerminalType:
        case kAudioStreamPropertyStartingChannel:
        case kAudioStreamPropertyLatency:
        case kAudioStreamPropertyVirtualFormat:
        case kAudioStreamPropertyAvailableVirtualFormats:
        case kAudioStreamPropertyPhysicalFormat:
        case kAudioStreamPropertyAvailablePhysicalFormats:
            return true;
        default:
            return false;
    }
}

static OSStatus Stream_IsPropertySettable(const AudioObjectPropertyAddress* addr, Boolean* outSettable) {
    if (addr->mSelector == kAudioStreamPropertyVirtualFormat ||
        addr->mSelector == kAudioStreamPropertyPhysicalFormat) {
        *outSettable = true;
        return kAudioHardwareNoError;
    }
    *outSettable = false;
    return kAudioHardwareNoError;
}

static OSStatus Stream_GetPropertyDataSize(const AudioObjectPropertyAddress* addr, UInt32* outSize) {
    switch (addr->mSelector) {
        case kAudioObjectPropertyBaseClass:
        case kAudioObjectPropertyClass:
            *outSize = sizeof(AudioClassID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyOwner:
            *outSize = sizeof(AudioObjectID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyName:
            *outSize = sizeof(CFStringRef);
            return kAudioHardwareNoError;
        case kAudioStreamPropertyIsActive:
        case kAudioStreamPropertyDirection:
        case kAudioStreamPropertyTerminalType:
        case kAudioStreamPropertyStartingChannel:
        case kAudioStreamPropertyLatency:
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioStreamPropertyVirtualFormat:
        case kAudioStreamPropertyPhysicalFormat:
            *outSize = sizeof(AudioStreamBasicDescription);
            return kAudioHardwareNoError;
        case kAudioStreamPropertyAvailableVirtualFormats:
        case kAudioStreamPropertyAvailablePhysicalFormats:
            *outSize = kSupportedSampleRateCount * sizeof(AudioStreamRangedDescription);
            return kAudioHardwareNoError;
        default:
            return kAudioHardwareUnknownPropertyError;
    }
}

static OSStatus Stream_GetPropertyData(AudioObjectID objID, const AudioObjectPropertyAddress* addr, UInt32 inSize, UInt32* outSize, void* outData) {
    Boolean isInput = (objID == kObjectID_Stream_Input);
    switch (addr->mSelector) {
        case kAudioObjectPropertyBaseClass:
            if (inSize < sizeof(AudioClassID)) return kAudioHardwareBadPropertySizeError;
            *((AudioClassID*)outData) = kAudioObjectClassID;
            *outSize = sizeof(AudioClassID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyClass:
            if (inSize < sizeof(AudioClassID)) return kAudioHardwareBadPropertySizeError;
            *((AudioClassID*)outData) = kAudioStreamClassID;
            *outSize = sizeof(AudioClassID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyOwner:
            if (inSize < sizeof(AudioObjectID)) return kAudioHardwareBadPropertySizeError;
            *((AudioObjectID*)outData) = kObjectID_Device;
            *outSize = sizeof(AudioObjectID);
            return kAudioHardwareNoError;
        case kAudioObjectPropertyName:
            if (inSize < sizeof(CFStringRef)) return kAudioHardwareBadPropertySizeError;
            *((CFStringRef*)outData) = CFRetain(isInput ? kKeymoteMic_InputStreamName : kKeymoteMic_OutputStreamName);
            *outSize = sizeof(CFStringRef);
            return kAudioHardwareNoError;
        case kAudioStreamPropertyIsActive:
            if (inSize < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            *((UInt32*)outData) = 1;
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioStreamPropertyDirection:
            if (inSize < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            // CoreAudio: 1 = input, 0 = output
            *((UInt32*)outData) = isInput ? 1 : 0;
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioStreamPropertyTerminalType:
            if (inSize < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            *((UInt32*)outData) = isInput ? kAudioStreamTerminalTypeMicrophone : kAudioStreamTerminalTypeSpeaker;
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioStreamPropertyStartingChannel:
            if (inSize < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            *((UInt32*)outData) = 1;
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioStreamPropertyLatency:
            if (inSize < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            *((UInt32*)outData) = 0;
            *outSize = sizeof(UInt32);
            return kAudioHardwareNoError;
        case kAudioStreamPropertyVirtualFormat:
        case kAudioStreamPropertyPhysicalFormat:
            if (inSize < sizeof(AudioStreamBasicDescription)) return kAudioHardwareBadPropertySizeError;
            os_unfair_lock_lock(&gStateLock);
            *((AudioStreamBasicDescription*)outData) = KeymoteMic_MakeFormat(gSampleRate);
            os_unfair_lock_unlock(&gStateLock);
            *outSize = sizeof(AudioStreamBasicDescription);
            return kAudioHardwareNoError;
        case kAudioStreamPropertyAvailableVirtualFormats:
        case kAudioStreamPropertyAvailablePhysicalFormats: {
            UInt32 maxItems = inSize / sizeof(AudioStreamRangedDescription);
            UInt32 count = (maxItems < kSupportedSampleRateCount) ? maxItems : kSupportedSampleRateCount;
            AudioStreamRangedDescription* list = (AudioStreamRangedDescription*)outData;
            for (UInt32 i = 0; i < count; ++i) {
                list[i] = KeymoteMic_MakeRangedFormat(kSupportedSampleRates[i]);
            }
            *outSize = count * sizeof(AudioStreamRangedDescription);
            return kAudioHardwareNoError;
        }
        default:
            return kAudioHardwareUnknownPropertyError;
    }
}

static OSStatus Stream_SetPropertyData(const AudioObjectPropertyAddress* addr, UInt32 inSize, const void* inData) {
    if (addr->mSelector == kAudioStreamPropertyVirtualFormat ||
        addr->mSelector == kAudioStreamPropertyPhysicalFormat) {
        if (inSize < sizeof(AudioStreamBasicDescription) || inData == NULL) {
            return kAudioHardwareBadPropertySizeError;
        }
        const AudioStreamBasicDescription* requested = (const AudioStreamBasicDescription*)inData;
        if (requested->mFormatID != kAudioFormatLinearPCM ||
            requested->mChannelsPerFrame != kKeymoteMic_ChannelCount ||
            !KeymoteMic_IsSupportedSampleRate(requested->mSampleRate)) {
            return kAudioDeviceUnsupportedFormatError;
        }
        os_unfair_lock_lock(&gStateLock);
        Float64 current = gSampleRate;
        AudioServerPlugInHostRef host = gHost;
        os_unfair_lock_unlock(&gStateLock);
        if (requested->mSampleRate != current && host != NULL) {
            host->RequestDeviceConfigurationChange(host, kObjectID_Device, (UInt64)requested->mSampleRate, NULL);
        }
        return kAudioHardwareNoError;
    }
    return kAudioHardwareUnknownPropertyError;
}

// MARK: - Top-Level Property Entry Points

static Boolean KeymoteMic_HasProperty(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress) {
    (void)inClientProcessID;
    if (inDriver != gDriverRef || inAddress == NULL) return false;
    switch (inObjectID) {
        case kObjectID_PlugIn:        return PlugIn_HasProperty(inAddress);
        case kObjectID_Device:        return Device_HasProperty(inAddress);
        case kObjectID_Stream_Input:
        case kObjectID_Stream_Output: return Stream_HasProperty(inAddress);
        default:                      return false;
    }
}

static OSStatus KeymoteMic_IsPropertySettable(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, Boolean* outIsSettable) {
    (void)inClientProcessID;
    if (inDriver != gDriverRef || inAddress == NULL || outIsSettable == NULL) return kAudioHardwareBadObjectError;
    switch (inObjectID) {
        case kObjectID_PlugIn:
            *outIsSettable = false;
            return kAudioHardwareNoError;
        case kObjectID_Device:
            return Device_IsPropertySettable(inAddress, outIsSettable);
        case kObjectID_Stream_Input:
        case kObjectID_Stream_Output:
            return Stream_IsPropertySettable(inAddress, outIsSettable);
        default:
            return kAudioHardwareBadObjectError;
    }
}

static OSStatus KeymoteMic_GetPropertyDataSize(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, UInt32 inQualifierDataSize, const void* inQualifierData, UInt32* outDataSize) {
    (void)inClientProcessID; (void)inQualifierDataSize; (void)inQualifierData;
    if (inDriver != gDriverRef || inAddress == NULL || outDataSize == NULL) return kAudioHardwareBadObjectError;
    switch (inObjectID) {
        case kObjectID_PlugIn:        return PlugIn_GetPropertyDataSize(inAddress, outDataSize);
        case kObjectID_Device:        return Device_GetPropertyDataSize(inAddress, outDataSize);
        case kObjectID_Stream_Input:
        case kObjectID_Stream_Output: return Stream_GetPropertyDataSize(inAddress, outDataSize);
        default:                      return kAudioHardwareBadObjectError;
    }
}

static OSStatus KeymoteMic_GetPropertyData(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, UInt32 inQualifierDataSize, const void* inQualifierData, UInt32 inDataSize, UInt32* outDataSize, void* outData) {
    (void)inClientProcessID;
    if (inDriver != gDriverRef || inAddress == NULL || outDataSize == NULL || (inDataSize > 0 && outData == NULL)) {
        return kAudioHardwareBadObjectError;
    }
    switch (inObjectID) {
        case kObjectID_PlugIn:
            return PlugIn_GetPropertyData(inAddress, inQualifierDataSize, inQualifierData, inDataSize, outDataSize, outData);
        case kObjectID_Device:
            return Device_GetPropertyData(inAddress, inDataSize, outDataSize, outData);
        case kObjectID_Stream_Input:
        case kObjectID_Stream_Output:
            return Stream_GetPropertyData(inObjectID, inAddress, inDataSize, outDataSize, outData);
        default:
            return kAudioHardwareBadObjectError;
    }
}

static OSStatus KeymoteMic_SetPropertyData(AudioServerPlugInDriverRef inDriver, AudioObjectID inObjectID, pid_t inClientProcessID, const AudioObjectPropertyAddress* inAddress, UInt32 inQualifierDataSize, const void* inQualifierData, UInt32 inDataSize, const void* inData) {
    (void)inClientProcessID; (void)inQualifierDataSize; (void)inQualifierData;
    if (inDriver != gDriverRef || inAddress == NULL) return kAudioHardwareBadObjectError;
    switch (inObjectID) {
        case kObjectID_Device:
            return Device_SetPropertyData(inAddress, inDataSize, inData);
        case kObjectID_Stream_Input:
        case kObjectID_Stream_Output:
            return Stream_SetPropertyData(inAddress, inDataSize, inData);
        default:
            return kAudioHardwareUnsupportedOperationError;
    }
}

// MARK: - Real-Time IO Operations

static OSStatus KeymoteMic_StartIO(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID) {
    (void)inClientID;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) {
        return kAudioHardwareBadObjectError;
    }
    os_unfair_lock_lock(&gStateLock);
    if (gIOStartCount == 0) {
        gAnchorHostTime = mach_absolute_time();
        KeymoteMic_RecomputeClockLocked();
        KeymoteMic_ResetRingBuffer();
    }
    gIOStartCount += 1;
    os_unfair_lock_unlock(&gStateLock);
    return kAudioHardwareNoError;
}

static OSStatus KeymoteMic_StopIO(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID) {
    (void)inClientID;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) {
        return kAudioHardwareBadObjectError;
    }
    os_unfair_lock_lock(&gStateLock);
    if (gIOStartCount > 0) {
        gIOStartCount -= 1;
        if (gIOStartCount == 0) {
            KeymoteMic_ResetRingBuffer();
        }
    }
    os_unfair_lock_unlock(&gStateLock);
    return kAudioHardwareNoError;
}

static OSStatus KeymoteMic_GetZeroTimeStamp(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, Float64* outSampleTime, UInt64* outHostTime, UInt64* outSeed) {
    (void)inClientID;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) {
        return kAudioHardwareBadObjectError;
    }
    UInt64 now = mach_absolute_time();
    Float64 ticksPerPeriod = gHostTicksPerFrame * (Float64)kKeymoteMic_ZeroTimeStampPeriod;
    UInt64 periods = (ticksPerPeriod > 0.0 && now >= gAnchorHostTime)
        ? (UInt64)((Float64)(now - gAnchorHostTime) / ticksPerPeriod)
        : 0;
    *outSampleTime = (Float64)(periods * (UInt64)kKeymoteMic_ZeroTimeStampPeriod);
    *outHostTime   = gAnchorHostTime + (UInt64)((Float64)periods * ticksPerPeriod);
    *outSeed       = gClockSeed;
    return kAudioHardwareNoError;
}

static OSStatus KeymoteMic_WillDoIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, UInt32 inOperationID, Boolean* outWillDo, Boolean* outWillDoInPlace) {
    (void)inClientID;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device) {
        return kAudioHardwareBadObjectError;
    }
    Boolean willDo = (inOperationID == kAudioServerPlugInIOOperationReadInput ||
                      inOperationID == kAudioServerPlugInIOOperationWriteMix);
    if (outWillDo != NULL) *outWillDo = willDo;
    if (outWillDoInPlace != NULL) *outWillDoInPlace = true;
    return kAudioHardwareNoError;
}

static OSStatus KeymoteMic_BeginIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, UInt32 inOperationID, UInt32 inIOBufferFrameSize, const AudioServerPlugInIOCycleInfo* inIOCycleInfo) {
    (void)inDriver; (void)inDeviceObjectID; (void)inClientID; (void)inOperationID; (void)inIOBufferFrameSize; (void)inIOCycleInfo;
    return kAudioHardwareNoError;
}

static OSStatus KeymoteMic_DoIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, AudioObjectID inStreamObjectID, UInt32 inClientID, UInt32 inOperationID, UInt32 inIOBufferFrameSize, const AudioServerPlugInIOCycleInfo* inIOCycleInfo, void* ioMainBuffer, void* ioSecondaryBuffer) {
    (void)inClientID; (void)ioSecondaryBuffer;
    if (inDriver != gDriverRef || inDeviceObjectID != kObjectID_Device || ioMainBuffer == NULL || inIOCycleInfo == NULL) {
        return kAudioHardwareBadObjectError;
    }

    Float32* samples = (Float32*)ioMainBuffer;

    if (inOperationID == kAudioServerPlugInIOOperationWriteMix && inStreamObjectID == kObjectID_Stream_Output) {
        int64_t startSample = (int64_t)inIOCycleInfo->mOutputTime.mSampleTime;
        uint32_t hadWritten = atomic_load_explicit(&gHasWrittenMix, memory_order_acquire);
        int64_t prevEnd = atomic_load_explicit(&gLastWriteEndSampleTime, memory_order_acquire);

        if (!hadWritten || (startSample - prevEnd) >= (int64_t)kKeymoteMic_RingBufferFrames || startSample < prevEnd) {
            memset(gRingBuffer, 0, sizeof(gRingBuffer));
            atomic_store_explicit(&gFirstValidSampleTime, startSample, memory_order_release);
        } else if (startSample > prevEnd) {
            for (int64_t s = prevEnd; s < startSample; ++s) {
                UInt32 idx = ((UInt32)((uint64_t)s & kKeymoteMic_RingBufferMask)) * kKeymoteMic_ChannelCount;
                gRingBuffer[idx]     = 0.0f;
                gRingBuffer[idx + 1] = 0.0f;
            }
        }

        for (UInt32 i = 0; i < inIOBufferFrameSize; ++i) {
            UInt32 ringIdx = ((UInt32)((uint64_t)(startSample + (int64_t)i) & kKeymoteMic_RingBufferMask)) * kKeymoteMic_ChannelCount;
            UInt32 bufIdx  = i * kKeymoteMic_ChannelCount;
            gRingBuffer[ringIdx]     = samples[bufIdx];
            gRingBuffer[ringIdx + 1] = samples[bufIdx + 1];
        }

        atomic_store_explicit(&gLastWriteEndSampleTime, startSample + (int64_t)inIOBufferFrameSize, memory_order_release);
        atomic_store_explicit(&gHasWrittenMix, 1, memory_order_release);
        return kAudioHardwareNoError;
    }

    if (inOperationID == kAudioServerPlugInIOOperationReadInput && inStreamObjectID == kObjectID_Stream_Input) {
        int64_t startSample = (int64_t)inIOCycleInfo->mInputTime.mSampleTime;
        uint32_t hasWritten = atomic_load_explicit(&gHasWrittenMix, memory_order_acquire);
        int64_t firstValid  = atomic_load_explicit(&gFirstValidSampleTime, memory_order_acquire);
        int64_t lastEnd     = atomic_load_explicit(&gLastWriteEndSampleTime, memory_order_acquire);

        for (UInt32 i = 0; i < inIOBufferFrameSize; ++i) {
            int64_t s = startSample + (int64_t)i;
            UInt32 bufIdx = i * kKeymoteMic_ChannelCount;
            if (hasWritten && s >= firstValid && s < lastEnd && (lastEnd - s) <= (int64_t)kKeymoteMic_RingBufferFrames) {
                UInt32 ringIdx = ((UInt32)((uint64_t)s & kKeymoteMic_RingBufferMask)) * kKeymoteMic_ChannelCount;
                samples[bufIdx]     = gRingBuffer[ringIdx];
                samples[bufIdx + 1] = gRingBuffer[ringIdx + 1];
            } else {
                samples[bufIdx]     = 0.0f;
                samples[bufIdx + 1] = 0.0f;
            }
        }
        return kAudioHardwareNoError;
    }

    return kAudioHardwareNoError;
}

static OSStatus KeymoteMic_EndIOOperation(AudioServerPlugInDriverRef inDriver, AudioObjectID inDeviceObjectID, UInt32 inClientID, UInt32 inOperationID, UInt32 inIOBufferFrameSize, const AudioServerPlugInIOCycleInfo* inIOCycleInfo) {
    (void)inDriver; (void)inDeviceObjectID; (void)inClientID; (void)inOperationID; (void)inIOBufferFrameSize; (void)inIOCycleInfo;
    return kAudioHardwareNoError;
}
