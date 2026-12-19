#import "AudioTap.h"
#import "Logger.h"
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#include <math.h>
#include <stdatomic.h>
#include <string.h>
#include <mach/mach_time.h>

#define GG_ENERGY_HISTORY_LEN 43
#define GG_BEAT_HISTORY_LEN   12

typedef struct {
    _Atomic float rms;
    _Atomic float normalizedLevel;
    _Atomic int32_t bpm;
    double sampleRate;

    // Onset / beat tracking (audio thread only)
    double accumEnergy;
    uint32_t accumFrames;
    uint32_t windowFrames;
    double energyHistory[GG_ENERGY_HISTORY_LEN];
    int energyIdx;
    int energyCount;

    double beatTimes[GG_BEAT_HISTORY_LEN];
    int beatIdx;
    int beatCount;
    double lastBeatTime;

    mach_timebase_info_data_t timebase;
} GGAudioDSPState;

static double ggMonotonicSeconds(const mach_timebase_info_data_t *tb) {
    uint64_t t = mach_absolute_time();
    double ns = (double)t * (double)tb->numer / (double)tb->denom;
    return ns * 1e-9;
}

static int compareDouble(const void *a, const void *b) {
    double da = *(const double *)a;
    double db = *(const double *)b;
    if (da < db) return -1;
    if (da > db) return 1;
    return 0;
}

static void ggProcessEnergyWindow(GGAudioDSPState *st, double windowEnergy, double nowSec) {
    double avgEnergy = 0.0;
    if (st->energyCount > 0) {
        double sum = 0.0;
        for (int i = 0; i < st->energyCount; i++) {
            sum += st->energyHistory[i];
        }
        avgEnergy = sum / (double)st->energyCount;
    }

    st->energyHistory[st->energyIdx] = windowEnergy;
    st->energyIdx = (st->energyIdx + 1) % GG_ENERGY_HISTORY_LEN;
    if (st->energyCount < GG_ENERGY_HISTORY_LEN) {
        st->energyCount++;
    }

    // Detect energy onset with 330ms refractory period (~180 BPM max)
    if (st->energyCount >= 10 &&
        windowEnergy > 0.00001 &&
        windowEnergy > avgEnergy * 1.45 &&
        (nowSec - st->lastBeatTime) >= 0.33) {

        st->lastBeatTime = nowSec;
        st->beatTimes[st->beatIdx] = nowSec;
        st->beatIdx = (st->beatIdx + 1) % GG_BEAT_HISTORY_LEN;
        if (st->beatCount < GG_BEAT_HISTORY_LEN) {
            st->beatCount++;
        }

        // Collect recent beats within the last 8 seconds
        double recent[GG_BEAT_HISTORY_LEN];
        int nRecent = 0;
        for (int i = 0; i < st->beatCount; i++) {
            if ((nowSec - st->beatTimes[i]) <= 8.0) {
                recent[nRecent++] = st->beatTimes[i];
            }
        }

        if (nRecent >= 4) {
            qsort(recent, (size_t)nRecent, sizeof(double), compareDouble);
            double ibis[GG_BEAT_HISTORY_LEN];
            int nIbi = 0;
            for (int i = 1; i < nRecent; i++) {
                double dt = recent[i] - recent[i - 1];
                if (dt >= 0.33 && dt <= 1.25) {
                    ibis[nIbi++] = dt;
                }
            }
            if (nIbi >= 3) {
                qsort(ibis, (size_t)nIbi, sizeof(double), compareDouble);
                double medianIBI = ibis[nIbi / 2];
                double rawBPM = 60.0 / medianIBI;
                while (rawBPM < 80.0) rawBPM *= 2.0;
                while (rawBPM > 160.0) rawBPM *= 0.5;
                int32_t clamped = (int32_t)llround(rawBPM);
                if (clamped < 80) clamped = 80;
                if (clamped > 160) clamped = 160;
                atomic_store_explicit(&st->bpm, clamped, memory_order_relaxed);
            }
        }
    }
}

static OSStatus ggAudioTapIOProc(AudioObjectID inDevice,
                                 const AudioTimeStamp *inNow,
                                 const AudioBufferList *inInputData,
                                 const AudioTimeStamp *inInputTime,
                                 AudioBufferList *outOutputData,
                                 const AudioTimeStamp *inOutputTime,
                                 void *inClientData) {
    (void)inDevice;
    (void)inNow;
    (void)inInputTime;
    (void)outOutputData;
    (void)inOutputTime;

    GGAudioDSPState *st = (GGAudioDSPState *)inClientData;
    if (!st || !inInputData) {
        return noErr;
    }

    double sumSq = 0.0;
    uint32_t totalSamples = 0;
    uint32_t maxFrames = 0;

    for (UInt32 b = 0; b < inInputData->mNumberBuffers; b++) {
        const AudioBuffer *buf = &inInputData->mBuffers[b];
        if (!buf->mData || buf->mDataByteSize == 0) continue;
        const float *samples = (const float *)buf->mData;
        uint32_t count = buf->mDataByteSize / (uint32_t)sizeof(float);
        uint32_t ch = (buf->mNumberChannels > 0) ? buf->mNumberChannels : 1;
        uint32_t frames = count / ch;
        if (frames > maxFrames) maxFrames = frames;

        for (uint32_t i = 0; i < count; i++) {
            double s = (double)samples[i];
            sumSq += s * s;
        }
        totalSamples += count;
    }

    if (totalSamples == 0) {
        return noErr;
    }

    double meanSq = sumSq / (double)totalSamples;
    float rms = (float)sqrt(meanSq);

    // Map dBFS (-55 dB .. -6 dB) to 0.0 .. 1.0 for smooth visual meter
    float db = (rms > 1e-6f) ? (20.0f * log10f(rms)) : -120.0f;
    float norm = (db + 55.0f) / 49.0f;
    if (norm < 0.0f) norm = 0.0f;
    if (norm > 1.0f) norm = 1.0f;

    float prevNorm = atomic_load_explicit(&st->normalizedLevel, memory_order_relaxed);
    float smoothNorm = prevNorm * 0.65f + norm * 0.35f;

    atomic_store_explicit(&st->rms, rms, memory_order_relaxed);
    atomic_store_explicit(&st->normalizedLevel, smoothNorm, memory_order_relaxed);

    // Feed ~20ms onset energy detector
    st->accumEnergy += meanSq * (double)maxFrames;
    st->accumFrames += maxFrames;
    if (st->accumFrames >= st->windowFrames && st->windowFrames > 0) {
        double winEnergy = st->accumEnergy / (double)st->accumFrames;
        double nowSec = ggMonotonicSeconds(&st->timebase);
        ggProcessEnergyWindow(st, winEnergy, nowSec);
        st->accumEnergy = 0.0;
        st->accumFrames = 0;
    }

    return noErr;
}

@interface SystemAudioMonitor ()
@property (nonatomic, assign) AudioObjectID tapID;
@property (nonatomic, assign) AudioObjectID aggregateDeviceID;
@property (nonatomic, assign, nullable) AudioDeviceIOProcID ioProcID;
@property (nonatomic, assign) BOOL isRunning;
@property (nonatomic, assign) BOOL isAudioActive;
@property (nonatomic, assign) float currentLevel;
@property (nonatomic, assign) NSInteger estimatedBPM;
@property (nonatomic, copy, nullable) NSString *lastError;
@property (nonatomic, strong, nullable) NSTimer *pollTimer;
@property (nonatomic, assign) NSTimeInterval aboveThresholdSince;
@property (nonatomic, assign) NSTimeInterval belowThresholdSince;
@end

@implementation SystemAudioMonitor {
    GGAudioDSPState _dsp;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _sensitivity = GGSensitivityMedium;
        _tapID = kAudioObjectUnknown;
        _aggregateDeviceID = kAudioObjectUnknown;
        _estimatedBPM = 128;
        memset(&_dsp, 0, sizeof(_dsp));
        mach_timebase_info(&_dsp.timebase);
        atomic_init(&_dsp.rms, 0.0f);
        atomic_init(&_dsp.normalizedLevel, 0.0f);
        atomic_init(&_dsp.bpm, 128);
        _dsp.sampleRate = 48000.0;
        _dsp.windowFrames = 960;
    }
    return self;
}

- (void)dealloc {
    [self stop];
}

- (float)rmsThreshold {
    switch (self.sensitivity) {
        case GGSensitivityHigh:   return 0.0025f; // ~ -52 dBFS
        case GGSensitivityMedium: return 0.0080f; // ~ -42 dBFS
        case GGSensitivityLow:    return 0.0250f; // ~ -32 dBFS
    }
    return 0.0080f;
}

- (BOOL)start {
    if (self.isRunning) return YES;
    self.lastError = nil;

    if (@available(macOS 14.2, *)) {
        CATapDescription *tapDesc =
            [[CATapDescription alloc] initStereoGlobalTapButExcludeProcesses:@[]];
        tapDesc.name = @"GadgetGroove System Audio Tap";
        tapDesc.UUID = [NSUUID UUID];
        tapDesc.privateTap = YES;
        tapDesc.muteBehavior = CATapUnmuted;

        AudioObjectID tapID = kAudioObjectUnknown;
        OSStatus status = AudioHardwareCreateProcessTap(tapDesc, &tapID);
        if (status != noErr || tapID == kAudioObjectUnknown) {
            self.lastError = [NSString stringWithFormat:
                @"AudioHardwareCreateProcessTap failed (%d). Grant System Audio Recording permission.",
                (int)status];
            GGLog(@"%@", self.lastError);
            return NO;
        }
        self.tapID = tapID;

        NSString *tapUID = tapDesc.UUID.UUIDString;
        NSString *aggUID = [NSString stringWithFormat:@"com.hoffman.gadgetgroove.tap.%@", tapUID];

        NSDictionary *aggDesc = @{
            @kAudioAggregateDeviceNameKey: @"GadgetGroove Audio Tap",
            @kAudioAggregateDeviceUIDKey: aggUID,
            @kAudioAggregateDeviceIsPrivateKey: @YES,
            @kAudioAggregateDeviceTapAutoStartKey: @YES,
            @kAudioAggregateDeviceTapListKey: @[
                @{
                    @kAudioSubTapUIDKey: tapUID,
                    @kAudioSubTapDriftCompensationKey: @YES
                }
            ]
        };

        AudioObjectID aggID = kAudioObjectUnknown;
        status = AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)aggDesc, &aggID);
        if (status != noErr || aggID == kAudioObjectUnknown) {
            self.lastError = [NSString stringWithFormat:
                @"AudioHardwareCreateAggregateDevice failed (%d).", (int)status];
            GGLog(@"%@", self.lastError);
            [self stop];
            return NO;
        }
        self.aggregateDeviceID = aggID;

        // Query stream format for accurate sample rate
        AudioStreamBasicDescription asbd;
        memset(&asbd, 0, sizeof(asbd));
        UInt32 propSize = sizeof(asbd);
        AudioObjectPropertyAddress fmtAddr = {
            kAudioDevicePropertyStreamFormat,
            kAudioObjectPropertyScopeInput,
            kAudioObjectPropertyElementMain
        };
        if (AudioObjectGetPropertyData(aggID, &fmtAddr, 0, NULL, &propSize, &asbd) == noErr &&
            asbd.mSampleRate > 0) {
            _dsp.sampleRate = asbd.mSampleRate;
            _dsp.windowFrames = (uint32_t)(asbd.mSampleRate * 0.02);
            if (_dsp.windowFrames < 128) _dsp.windowFrames = 128;
            GGLog(@"Core Audio Process Tap format: %.0f Hz, %u ch, flags=0x%x",
                  asbd.mSampleRate, (unsigned)asbd.mChannelsPerFrame, (unsigned)asbd.mFormatFlags);
        } else {
            _dsp.sampleRate = 48000.0;
            _dsp.windowFrames = 960;
        }

        AudioDeviceIOProcID procID = NULL;
        status = AudioDeviceCreateIOProcID(aggID, ggAudioTapIOProc, &_dsp, &procID);
        if (status != noErr || procID == NULL) {
            self.lastError = [NSString stringWithFormat:
                @"AudioDeviceCreateIOProcID failed (%d).", (int)status];
            GGLog(@"%@", self.lastError);
            [self stop];
            return NO;
        }
        self.ioProcID = procID;

        status = AudioDeviceStart(aggID, procID);
        if (status != noErr) {
            self.lastError = [NSString stringWithFormat:
                @"AudioDeviceStart failed (%d).", (int)status];
            GGLog(@"%@", self.lastError);
            [self stop];
            return NO;
        }

        self.isRunning = YES;
        self.aboveThresholdSince = 0;
        self.belowThresholdSince = 0;

        self.pollTimer = [NSTimer timerWithTimeInterval:0.1
                                                 target:self
                                               selector:@selector(handlePollTimer:)
                                               userInfo:nil
                                                repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:self.pollTimer forMode:NSRunLoopCommonModes];

        GGLog(@"System Audio Process Tap started (tapID=%u, aggID=%u).",
              (unsigned)self.tapID, (unsigned)self.aggregateDeviceID);
        return YES;
    } else {
        self.lastError = @"System Audio Tap requires macOS 14.2 or later.";
        GGLog(@"%@", self.lastError);
        return NO;
    }
}

- (void)stop {
    [self.pollTimer invalidate];
    self.pollTimer = nil;

    if (self.aggregateDeviceID != kAudioObjectUnknown && self.ioProcID != NULL) {
        AudioDeviceStop(self.aggregateDeviceID, self.ioProcID);
        AudioDeviceDestroyIOProcID(self.aggregateDeviceID, self.ioProcID);
        self.ioProcID = NULL;
    }
    if (self.aggregateDeviceID != kAudioObjectUnknown) {
        AudioHardwareDestroyAggregateDevice(self.aggregateDeviceID);
        self.aggregateDeviceID = kAudioObjectUnknown;
    }
    if (self.tapID != kAudioObjectUnknown) {
        if (@available(macOS 14.2, *)) {
            AudioHardwareDestroyProcessTap(self.tapID);
        }
        self.tapID = kAudioObjectUnknown;
    }

    self.isRunning = NO;
    self.currentLevel = 0.0f;
    atomic_store_explicit(&_dsp.rms, 0.0f, memory_order_relaxed);
    atomic_store_explicit(&_dsp.normalizedLevel, 0.0f, memory_order_relaxed);

    if (self.isAudioActive) {
        self.isAudioActive = NO;
        if ([self.delegate respondsToSelector:@selector(audioMonitor:didChangeAudioActive:bpm:)]) {
            [self.delegate audioMonitor:self didChangeAudioActive:NO bpm:self.estimatedBPM];
        }
    }
}

- (void)handlePollTimer:(NSTimer *)timer {
    (void)timer;
    float rms = atomic_load_explicit(&_dsp.rms, memory_order_relaxed);
    float norm = atomic_load_explicit(&_dsp.normalizedLevel, memory_order_relaxed);
    int32_t bpm = atomic_load_explicit(&_dsp.bpm, memory_order_relaxed);
    if (bpm < 80 || bpm > 160) bpm = 128;

    self.currentLevel = norm;
    self.estimatedBPM = (NSInteger)bpm;

    if ([self.delegate respondsToSelector:@selector(audioMonitor:didUpdateLevel:bpm:)]) {
        [self.delegate audioMonitor:self didUpdateLevel:norm bpm:self.estimatedBPM];
    }

    float thresh = [self rmsThreshold];
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];

    if (rms >= thresh) {
        self.belowThresholdSince = 0;
        if (!self.isAudioActive) {
            if (self.aboveThresholdSince == 0) {
                self.aboveThresholdSince = now;
            } else if ((now - self.aboveThresholdSince) >= 0.35) {
                self.isAudioActive = YES;
                self.aboveThresholdSince = 0;
                GGLog(@"System audio active (rms=%.4f, bpm=%ld)", rms, (long)self.estimatedBPM);
                if ([self.delegate respondsToSelector:@selector(audioMonitor:didChangeAudioActive:bpm:)]) {
                    [self.delegate audioMonitor:self didChangeAudioActive:YES bpm:self.estimatedBPM];
                }
            }
        }
    } else {
        self.aboveThresholdSince = 0;
        if (self.isAudioActive) {
            if (self.belowThresholdSince == 0) {
                self.belowThresholdSince = now;
            } else if ((now - self.belowThresholdSince) >= 2.0) {
                self.isAudioActive = NO;
                self.belowThresholdSince = 0;
                GGLog(@"System audio silent for 2.0s -> idle");
                if ([self.delegate respondsToSelector:@selector(audioMonitor:didChangeAudioActive:bpm:)]) {
                    [self.delegate audioMonitor:self didChangeAudioActive:NO bpm:self.estimatedBPM];
                }
            }
        }
    }
}

@end
