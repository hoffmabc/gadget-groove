#import "BearBluetooth.h"
#import "AGTProtocol.h"
#import "Logger.h"
#import <IOBluetooth/IOBluetooth.h>

static NSString *const kPrefSelectedAddress = @"GGSelectedDeviceAddress";
static NSString *const kPrefSelectedName = @"GGSelectedDeviceName";
static const BluetoothRFCOMMChannelID kGadgetRFCOMMChannel = 4;
static const NSTimeInterval kKeepaliveInterval = 8.0;
static const NSTimeInterval kAsleepBackoffSeconds = 10.0;

@implementation GGDeviceInfo
@end

@interface BearBluetooth () <IOBluetoothRFCOMMChannelDelegate>
@property (nonatomic, strong, nullable) IOBluetoothDevice *device;
@property (nonatomic, strong, nullable) IOBluetoothRFCOMMChannel *channel;
@property (nonatomic, assign) BOOL channelClosed;
@property (nonatomic, assign) GGConnectionState connectionState;
@property (nonatomic, assign) BOOL isDancing;
@property (nonatomic, assign) NSInteger currentBPM;
@property (nonatomic, copy, nullable) NSString *selectedAddress;
@property (nonatomic, copy, nullable) NSString *selectedName;
@property (nonatomic, strong, nullable) NSTimer *keepaliveTimer;
@property (nonatomic, assign) NSTimeInterval lastAsleepFailureTime;
@end

@implementation BearBluetooth

- (instancetype)init {
    self = [super init];
    if (self) {
        _connectionState = GGConnectionStateDisconnected;
        _currentBPM = 128;
        _channelClosed = YES;
        _selectedAddress = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefSelectedAddress];
        _selectedName = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefSelectedName];
        [self refreshPairedDevices];
    }
    return self;
}

- (void)dealloc {
    [self.keepaliveTimer invalidate];
    self.keepaliveTimer = nil;
}

+ (void)pumpRunLoop:(NSTimeInterval)seconds {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([until timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
    }
}

+ (BOOL)isAlexaGadgetDevice:(IOBluetoothDevice *)dev {
    NSString *name = dev.name ?: @"";
    NSString *lower = [name lowercaseString];
    NSArray<NSString *> *keywords = @[
        @"twerking", @"billy", @"bass", @"echo", @"gadget", @"gemmy", @"wall clock"
    ];
    for (NSString *kw in keywords) {
        if ([lower containsString:kw]) {
            return YES;
        }
    }
    // Check SDP service UUID 0x1201 (Generic Networking, used by Alexa Gadgets on Ch 4)
    IOBluetoothSDPUUID *uuid1201 = [IOBluetoothSDPUUID uuid16:0x1201];
    if (uuid1201 && [dev getServiceRecordForUUID:uuid1201] != nil) {
        return YES;
    }
    return NO;
}

- (NSArray<GGDeviceInfo *> *)refreshPairedDevices {
    NSArray *paired = [IOBluetoothDevice pairedDevices];
    NSMutableArray<GGDeviceInfo *> *result = [NSMutableArray array];

    GGDeviceInfo *firstGadget = nil;
    GGDeviceInfo *twerkingBear = nil;

    for (id obj in paired) {
        if (![obj isKindOfClass:[IOBluetoothDevice class]]) continue;
        IOBluetoothDevice *dev = (IOBluetoothDevice *)obj;
        NSString *addr = dev.addressString;
        if (!addr || addr.length == 0) continue;

        GGDeviceInfo *info = [[GGDeviceInfo alloc] init];
        info.name = (dev.name && dev.name.length > 0) ? dev.name : addr;
        info.address = addr;
        info.isConnected = [dev isConnected];
        info.isAlexaGadget = [BearBluetooth isAlexaGadgetDevice:dev];
        [result addObject:info];

        if (info.isAlexaGadget) {
            if (!firstGadget) firstGadget = info;
            if ([[info.name lowercaseString] containsString:@"twerking"]) {
                twerkingBear = info;
            }
        }
    }

    // Sort Alexa Gadgets first, then alphabetically
    [result sortUsingComparator:^NSComparisonResult(GGDeviceInfo *a, GGDeviceInfo *b) {
        if (a.isAlexaGadget != b.isAlexaGadget) {
            return a.isAlexaGadget ? NSOrderedAscending : NSOrderedDescending;
        }
        return [a.name localizedCaseInsensitiveCompare:b.name];
    }];

    // Auto-select if none saved yet
    if (!self.selectedAddress || self.selectedAddress.length == 0) {
        GGDeviceInfo *pick = twerkingBear ?: firstGadget;
        if (pick) {
            [self selectDeviceWithAddress:pick.address name:pick.name];
            GGLog(@"Auto-selected Alexa Gadget: %@ (%@)", pick.name, pick.address);
        }
    } else {
        // Refresh display name if matched
        for (GGDeviceInfo *info in result) {
            if ([info.address caseInsensitiveCompare:self.selectedAddress] == NSOrderedSame) {
                self.selectedName = info.name;
                break;
            }
        }
    }

    return result;
}

- (void)selectDeviceWithAddress:(NSString *)address name:(nullable NSString *)name {
    BOOL changed = !self.selectedAddress ||
                   ([self.selectedAddress caseInsensitiveCompare:address] != NSOrderedSame);
    if (changed && self.channel) {
        [self disconnect];
    }
    self.selectedAddress = address;
    self.selectedName = name ?: address;
    self.lastAsleepFailureTime = 0;
    [[NSUserDefaults standardUserDefaults] setObject:self.selectedAddress forKey:kPrefSelectedAddress];
    [[NSUserDefaults standardUserDefaults] setObject:self.selectedName forKey:kPrefSelectedName];
    GGLog(@"Selected device: %@ (%@)", self.selectedName, self.selectedAddress);
}

- (void)setConnectionStateAndNotify:(GGConnectionState)state {
    if (_connectionState != state) {
        _connectionState = state;
        if ([self.delegate respondsToSelector:@selector(bearBluetooth:didChangeConnectionState:)]) {
            [self.delegate bearBluetooth:self didChangeConnectionState:state];
        }
    }
}

- (void)setDancingAndNotify:(BOOL)dancing bpm:(NSInteger)bpm {
    BOOL changed = (_isDancing != dancing) || (_currentBPM != bpm);
    _isDancing = dancing;
    _currentBPM = bpm;
    if (changed && [self.delegate respondsToSelector:@selector(bearBluetooth:didChangeDancing:bpm:)]) {
        [self.delegate bearBluetooth:self didChangeDancing:dancing bpm:bpm];
    }
}

- (BOOL)ensureConnectedForceRetry:(BOOL)forceRetry {
    if (self.channel && !self.channelClosed && [self.channel isOpen]) {
        [self setConnectionStateAndNotify:GGConnectionStateConnected];
        return YES;
    }

    if (!self.selectedAddress || self.selectedAddress.length == 0) {
        GGLog(@"No Bluetooth device selected.");
        [self setConnectionStateAndNotify:GGConnectionStateDisconnected];
        return NO;
    }

    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (!forceRetry && self.lastAsleepFailureTime > 0 &&
        (now - self.lastAsleepFailureTime) < kAsleepBackoffSeconds) {
        return NO;
    }

    if (self.channel) {
        [self.channel closeChannel];
        self.channel = nil;
    }

    [self setConnectionStateAndNotify:GGConnectionStateConnecting];

    self.device = [IOBluetoothDevice deviceWithAddressString:self.selectedAddress];
    if (!self.device) {
        GGLog(@"Device not found for address %@", self.selectedAddress);
        self.lastAsleepFailureTime = now;
        [self setConnectionStateAndNotify:GGConnectionStateAsleep];
        return NO;
    }

    if (![self.device isConnected]) {
        IOReturn connStatus = [self.device openConnection];
        GGLog(@"openConnection(%@) -> %d", self.selectedAddress, connStatus);
        [BearBluetooth pumpRunLoop:0.4];
    }

    self.channelClosed = NO;
    IOBluetoothRFCOMMChannel *ch = nil;
    IOReturn st = kIOReturnError;
    for (int attempt = 1; attempt <= 3; attempt++) {
        st = [self.device openRFCOMMChannelSync:&ch
                                  withChannelID:kGadgetRFCOMMChannel
                                       delegate:self];
        GGLog(@"openRFCOMM(ch=%d, attempt=%d) -> %d", kGadgetRFCOMMChannel, attempt, st);
        if (st == kIOReturnSuccess && ch != nil) {
            break;
        }
        [BearBluetooth pumpRunLoop:0.6];
    }

    if (st != kIOReturnSuccess || !ch) {
        GGLog(@"Failed to open RFCOMM ch=%d (status=%d). Gadget may be asleep.", kGadgetRFCOMMChannel, st);
        self.channelClosed = YES;
        self.lastAsleepFailureTime = [NSDate timeIntervalSinceReferenceDate];
        [self setConnectionStateAndNotify:GGConnectionStateAsleep];
        return NO;
    }

    self.channel = ch;
    self.lastAsleepFailureTime = 0;
    [BearBluetooth pumpRunLoop:0.3];

    BOOL ok = [self sendFrame:[AGTProtocol discoverFrame] label:@"Discover"];
    if (!ok) {
        [self setConnectionStateAndNotify:GGConnectionStateAsleep];
        return NO;
    }
    [BearBluetooth pumpRunLoop:0.4];
    [self setConnectionStateAndNotify:GGConnectionStateConnected];
    return YES;
}

- (BOOL)sendFrame:(NSData *)frame label:(NSString *)label {
    if (!self.channel || self.channelClosed) {
        return NO;
    }
    // writeSync:length: takes non-const void *
    NSMutableData *mutableCopy = [frame mutableCopy];
    IOReturn r = [self.channel writeSync:mutableCopy.mutableBytes
                                  length:(UInt16)mutableCopy.length];
    GGLog(@"TX %@ (%luB) -> %d", label, (unsigned long)frame.length, r);
    if (r != kIOReturnSuccess) {
        self.channelClosed = YES;
        [self setConnectionStateAndNotify:GGConnectionStateDisconnected];
        return NO;
    }
    return YES;
}

- (void)startKeepaliveTimer {
    [self.keepaliveTimer invalidate];
    self.keepaliveTimer = [NSTimer timerWithTimeInterval:kKeepaliveInterval
                                                  target:self
                                                selector:@selector(handleKeepaliveTimer:)
                                                userInfo:nil
                                                 repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:self.keepaliveTimer forMode:NSRunLoopCommonModes];
}

- (void)handleKeepaliveTimer:(NSTimer *)timer {
    (void)timer;
    if (!self.isDancing) {
        [self.keepaliveTimer invalidate];
        self.keepaliveTimer = nil;
        return;
    }
    if (![self ensureConnectedForceRetry:NO]) {
        return;
    }
    [self sendFrame:[AGTProtocol timerActiveFrame] label:@"keepalive timers=active"];
    [BearBluetooth pumpRunLoop:0.15];
    [self sendFrame:[AGTProtocol tempoFrameWithBPM:self.currentBPM]
              label:[NSString stringWithFormat:@"keepalive Tempo(%ld)", (long)self.currentBPM]];
}

- (BOOL)startDancingWithBPM:(NSInteger)bpm forceReconnect:(BOOL)forceReconnect {
    if (bpm < 60) bpm = 128;
    if (bpm > 200) bpm = 200;

    if (![self ensureConnectedForceRetry:forceReconnect]) {
        return NO;
    }

    BOOL ok1 = [self sendFrame:[AGTProtocol timerActiveFrame] label:@"timers=active"];
    [BearBluetooth pumpRunLoop:0.15];
    BOOL ok2 = [self sendFrame:[AGTProtocol tempoFrameWithBPM:bpm]
                         label:[NSString stringWithFormat:@"Tempo(%ld)", (long)bpm]];

    if (ok1 && ok2) {
        [self setDancingAndNotify:YES bpm:bpm];
        [self startKeepaliveTimer];
        return YES;
    }
    return NO;
}

- (void)updateDancingBPM:(NSInteger)bpm {
    if (!self.isDancing) return;
    if (bpm < 60) bpm = 128;
    if (bpm > 200) bpm = 200;

    NSInteger delta = labs(bpm - self.currentBPM);
    [self setDancingAndNotify:YES bpm:bpm];
    if (delta >= 15 && self.channel && !self.channelClosed) {
        [self sendFrame:[AGTProtocol tempoFrameWithBPM:bpm]
                  label:[NSString stringWithFormat:@"TempoUpdate(%ld)", (long)bpm]];
    }
}

- (void)stopDancing {
    [self.keepaliveTimer invalidate];
    self.keepaliveTimer = nil;

    if (self.channel && !self.channelClosed) {
        [self sendFrame:[AGTProtocol timerClearedFrame] label:@"timers=cleared"];
        [BearBluetooth pumpRunLoop:0.1];
        [self sendFrame:[AGTProtocol tempoFrameWithBPM:0] label:@"Tempo(0)"];
    }
    [self setDancingAndNotify:NO bpm:self.currentBPM];
}

- (BOOL)sendMouthTalk {
    if (![self ensureConnectedForceRetry:YES]) {
        return NO;
    }
    // Proven Test 4 lip-sync sequence: wakeword=active -> 16 single-viseme VISEME frames (~180ms apart) -> wakeword=cleared
    BOOL ok = [self sendFrame:[AGTProtocol wakewordActiveFrame] label:@"wakeword=active"];
    NSArray<NSString *> *visemes = @[
        @"a", @"sil", @"o", @"sil", @"a", @"u", @"sil", @"o",
        @"a", @"sil", @"e", @"sil", @"o", @"a", @"u", @"sil"
    ];
    for (NSUInteger i = 0; i < visemes.count; i++) {
        NSString *v = visemes[i];
        double delaySec = 0.25 + (double)i * 0.18;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delaySec * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (self.channel && !self.channelClosed) {
                [self sendFrame:[AGTProtocol singleVisemeFrame:v] label:[NSString stringWithFormat:@"Viseme(%@)", v]];
            }
        });
    }
    double endDelay = 0.25 + (double)visemes.count * 0.18 + 0.15;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(endDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.channel && !self.channelClosed) {
            [self sendFrame:[AGTProtocol wakewordClearedFrame] label:@"wakeword=cleared"];
        }
    });
    return ok;
}

- (BOOL)beginLipSync {
    if (self.isDancing) {
        [self stopDancing];
    }
    if (![self ensureConnectedForceRetry:YES]) {
        return NO;
    }
    return [self sendFrame:[AGTProtocol wakewordActiveFrame] label:@"lipsync wakeword=active"];
}

- (void)sendLipSyncViseme:(NSString *)viseme {
    if (!self.channel || self.channelClosed) return;
    [self sendFrame:[AGTProtocol singleVisemeFrame:viseme]
              label:[NSString stringWithFormat:@"lipsync Viseme(%@)", viseme]];
}

- (void)endLipSync {
    if (!self.channel || self.channelClosed) return;
    [self sendFrame:[AGTProtocol singleVisemeFrame:@"sil"] label:@"lipsync Viseme(sil)"];
    [BearBluetooth pumpRunLoop:0.1];
    [self sendFrame:[AGTProtocol wakewordClearedFrame] label:@"lipsync wakeword=cleared"];
}

- (void)disconnect {
    [self stopDancing];
    if (self.channel) {
        [self.channel closeChannel];
        self.channel = nil;
    }
    self.channelClosed = YES;
    if (self.device && [self.device isConnected]) {
        [self.device closeConnection];
    }
    [self setConnectionStateAndNotify:GGConnectionStateDisconnected];
}

#pragma mark - IOBluetoothRFCOMMChannelDelegate

- (void)rfcommChannelOpenComplete:(IOBluetoothRFCOMMChannel *)rfcommChannel status:(IOReturn)error {
    (void)rfcommChannel;
    GGLog(@"rfcommChannelOpenComplete status=%d", error);
}

- (void)rfcommChannelClosed:(IOBluetoothRFCOMMChannel *)rfcommChannel {
    (void)rfcommChannel;
    GGLog(@"rfcommChannelClosed");
    self.channelClosed = YES;
    self.channel = nil;
    [self.keepaliveTimer invalidate];
    self.keepaliveTimer = nil;
    [self setDancingAndNotify:NO bpm:self.currentBPM];
    [self setConnectionStateAndNotify:GGConnectionStateDisconnected];
}

- (void)rfcommChannelData:(IOBluetoothRFCOMMChannel *)rfcommChannel
                     data:(void *)dataPointer
                   length:(size_t)dataLength {
    (void)rfcommChannel;
    (void)dataPointer;
    GGLog(@"RX %zu bytes from gadget", dataLength);
}

@end
