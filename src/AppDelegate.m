#import "AppDelegate.h"
#import "BearBluetooth.h"
#import "AudioTap.h"
#import "MediaWatcher.h"
#import "Logger.h"
#import <AVFoundation/AVFoundation.h>

static NSString *const kPrefMode = @"GGMode";
static NSString *const kPrefSensitivity = @"GGSensitivity";

@interface AppDelegate () <NSMenuDelegate, BearBluetoothDelegate, SystemAudioMonitorDelegate, MediaWatcherDelegate, AVSpeechSynthesizerDelegate>

@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) NSMenu *mainMenu;

@property (nonatomic, strong) NSMenuItem *statusMenuItem;
@property (nonatomic, strong) NSMenuItem *levelMenuItem;
@property (nonatomic, strong) NSMenuItem *retryAudioMenuItem;
@property (nonatomic, strong) NSMenuItem *danceToggleMenuItem;
@property (nonatomic, strong) NSMenuItem *mouthTalkMenuItem;
@property (nonatomic, strong) NSMenuItem *speakTextMenuItem;
@property (nonatomic, strong) NSMenuItem *stopSpeakingMenuItem;
@property (nonatomic, strong) NSMenu *modeSubmenu;
@property (nonatomic, strong) NSMenu *sensitivitySubmenu;
@property (nonatomic, strong) NSMenu *deviceSubmenu;

@property (nonatomic, strong) BearBluetooth *bluetooth;
@property (nonatomic, strong) SystemAudioMonitor *audioMonitor;
@property (nonatomic, strong) MediaWatcher *mediaWatcher;

@property (nonatomic, assign) GGMode currentMode;
@property (nonatomic, assign) BOOL manualDanceOverride;
@property (nonatomic, assign) BOOL menuIsOpen;
@property (nonatomic, assign) BOOL iconAnimFrame;
@property (nonatomic, strong, nullable) NSTimer *iconAnimTimer;

// Speak Text lip-sync
@property (nonatomic, strong, nullable) AVSpeechSynthesizer *synthesizer;
@property (nonatomic, assign) BOOL isSpeaking;
@property (nonatomic, assign) NSUInteger speakGeneration;
@property (nonatomic, strong) NSMutableArray<dispatch_block_t> *pendingVisemeBlocks;
@property (nonatomic, copy, nullable) NSString *lastSpokenText;

@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    GGLog(@"=== GadgetGroove 1.0.0 launching ===");

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    self.currentMode = (GGMode)[ud integerForKey:kPrefMode];
    if (self.currentMode < GGModeSystemAudio || self.currentMode > GGModeManual) {
        self.currentMode = GGModeSystemAudio;
    }

    GGSensitivity sens = GGSensitivityMedium;
    if ([ud objectForKey:kPrefSensitivity] != nil) {
        sens = (GGSensitivity)[ud integerForKey:kPrefSensitivity];
    }

    self.bluetooth = [[BearBluetooth alloc] init];
    self.bluetooth.delegate = self;

    self.audioMonitor = [[SystemAudioMonitor alloc] init];
    self.audioMonitor.delegate = self;
    self.audioMonitor.sensitivity = sens;

    self.mediaWatcher = [[MediaWatcher alloc] init];
    self.mediaWatcher.delegate = self;

    [self setupStatusItemAndMenu];
    [self applyCurrentMode];
    [self updateUI];
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    (void)notification;
    GGLog(@"GadgetGroove terminating — shutting down cleanly.");
    [self.iconAnimTimer invalidate];
    [self.audioMonitor stop];
    [self.mediaWatcher stop];
    if (self.synthesizer.isSpeaking) {
        [self.synthesizer stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    }
    [self cancelPendingVisemes];
    [self.bluetooth disconnect];
}

#pragma mark - Menu Bar Setup

- (void)setupStatusItemAndMenu {
    self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    [self updateStatusBarIcon];

    self.mainMenu = [[NSMenu alloc] initWithTitle:@"GadgetGroove"];
    self.mainMenu.delegate = self;
    self.mainMenu.autoenablesItems = NO;

    self.statusMenuItem = [[NSMenuItem alloc] initWithTitle:@"GadgetGroove" action:nil keyEquivalent:@""];
    self.statusMenuItem.enabled = NO;
    [self.mainMenu addItem:self.statusMenuItem];

    self.levelMenuItem = [[NSMenuItem alloc] initWithTitle:@"Audio: ░░░░░░░░░░░░░░░░" action:nil keyEquivalent:@""];
    self.levelMenuItem.enabled = NO;
    [self.mainMenu addItem:self.levelMenuItem];

    self.retryAudioMenuItem = [[NSMenuItem alloc] initWithTitle:@"Retry System Audio Tap"
                                                         action:@selector(retryAudioTap:)
                                                  keyEquivalent:@""];
    self.retryAudioMenuItem.target = self;
    self.retryAudioMenuItem.hidden = YES;
    [self.mainMenu addItem:self.retryAudioMenuItem];

    [self.mainMenu addItem:[NSMenuItem separatorItem]];

    self.danceToggleMenuItem = [[NSMenuItem alloc] initWithTitle:@"Dance Now"
                                                          action:@selector(toggleDance:)
                                                   keyEquivalent:@"d"];
    self.danceToggleMenuItem.target = self;
    [self.mainMenu addItem:self.danceToggleMenuItem];

    self.mouthTalkMenuItem = [[NSMenuItem alloc] initWithTitle:@"Mouth Talk (Test)"
                                                        action:@selector(triggerMouthTalk:)
                                                 keyEquivalent:@"t"];
    self.mouthTalkMenuItem.target = self;
    [self.mainMenu addItem:self.mouthTalkMenuItem];

    self.speakTextMenuItem = [[NSMenuItem alloc] initWithTitle:@"Speak Text…"
                                                        action:@selector(speakText:)
                                                 keyEquivalent:@"s"];
    self.speakTextMenuItem.target = self;
    [self.mainMenu addItem:self.speakTextMenuItem];

    self.stopSpeakingMenuItem = [[NSMenuItem alloc] initWithTitle:@"Stop Speaking"
                                                           action:@selector(stopSpeaking:)
                                                    keyEquivalent:@""];
    self.stopSpeakingMenuItem.target = self;
    self.stopSpeakingMenuItem.hidden = YES;
    [self.mainMenu addItem:self.stopSpeakingMenuItem];

    [self.mainMenu addItem:[NSMenuItem separatorItem]];

    // Mode submenu
    NSMenuItem *modeItem = [[NSMenuItem alloc] initWithTitle:@"Mode" action:nil keyEquivalent:@""];
    self.modeSubmenu = [[NSMenu alloc] initWithTitle:@"Mode"];
    [self addModeItemWithTitle:@"System Audio (Any App)" tag:GGModeSystemAudio];
    [self addModeItemWithTitle:@"Apple Music & Spotify" tag:GGModeMusicApps];
    [self addModeItemWithTitle:@"Manual Only" tag:GGModeManual];
    modeItem.submenu = self.modeSubmenu;
    [self.mainMenu addItem:modeItem];

    // Sensitivity submenu
    NSMenuItem *sensItem = [[NSMenuItem alloc] initWithTitle:@"Sensitivity" action:nil keyEquivalent:@""];
    self.sensitivitySubmenu = [[NSMenu alloc] initWithTitle:@"Sensitivity"];
    [self addSensitivityItemWithTitle:@"High (Quiet Audio)" tag:GGSensitivityHigh];
    [self addSensitivityItemWithTitle:@"Medium (Default)" tag:GGSensitivityMedium];
    [self addSensitivityItemWithTitle:@"Low (Loud Only)" tag:GGSensitivityLow];
    sensItem.submenu = self.sensitivitySubmenu;
    [self.mainMenu addItem:sensItem];

    // Device submenu
    NSMenuItem *devItem = [[NSMenuItem alloc] initWithTitle:@"Device" action:nil keyEquivalent:@""];
    self.deviceSubmenu = [[NSMenu alloc] initWithTitle:@"Device"];
    devItem.submenu = self.deviceSubmenu;
    [self.mainMenu addItem:devItem];
    [self rebuildDeviceSubmenu];

    [self.mainMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *logsItem = [[NSMenuItem alloc] initWithTitle:@"Open Logs"
                                                      action:@selector(openLogs:)
                                               keyEquivalent:@"l"];
    logsItem.target = self;
    [self.mainMenu addItem:logsItem];

    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"Quit GadgetGroove"
                                                      action:@selector(quitApp:)
                                               keyEquivalent:@"q"];
    quitItem.target = self;
    [self.mainMenu addItem:quitItem];

    self.statusItem.menu = self.mainMenu;
}

- (void)addModeItemWithTitle:(NSString *)title tag:(GGMode)tag {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title
                                                  action:@selector(selectMode:)
                                           keyEquivalent:@""];
    item.target = self;
    item.tag = tag;
    [self.modeSubmenu addItem:item];
}

- (void)addSensitivityItemWithTitle:(NSString *)title tag:(GGSensitivity)tag {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title
                                                  action:@selector(selectSensitivity:)
                                           keyEquivalent:@""];
    item.target = self;
    item.tag = tag;
    [self.sensitivitySubmenu addItem:item];
}

- (void)rebuildDeviceSubmenu {
    [self.deviceSubmenu removeAllItems];
    NSArray<GGDeviceInfo *> *devices = [self.bluetooth refreshPairedDevices];

    if (devices.count == 0) {
        NSMenuItem *none = [[NSMenuItem alloc] initWithTitle:@"No Paired Bluetooth Devices"
                                                      action:nil
                                               keyEquivalent:@""];
        none.enabled = NO;
        [self.deviceSubmenu addItem:none];
    } else {
        for (GGDeviceInfo *dev in devices) {
            NSString *prefix = dev.isAlexaGadget ? @"★ " : @"";
            NSString *title = [NSString stringWithFormat:@"%@%@ (%@)", prefix, dev.name, dev.address];
            NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title
                                                          action:@selector(selectDevice:)
                                                   keyEquivalent:@""];
            item.target = self;
            item.representedObject = dev;
            if (self.bluetooth.selectedAddress &&
                [self.bluetooth.selectedAddress caseInsensitiveCompare:dev.address] == NSOrderedSame) {
                item.state = NSControlStateValueOn;
            }
            [self.deviceSubmenu addItem:item];
        }
    }

    [self.deviceSubmenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *reconnect = [[NSMenuItem alloc] initWithTitle:@"Reconnect Now"
                                                       action:@selector(reconnectDevice:)
                                                keyEquivalent:@""];
    reconnect.target = self;
    [self.deviceSubmenu addItem:reconnect];

    NSMenuItem *refresh = [[NSMenuItem alloc] initWithTitle:@"Refresh Paired Devices"
                                                     action:@selector(refreshDevices:)
                                              keyEquivalent:@""];
    refresh.target = self;
    [self.deviceSubmenu addItem:refresh];
}

#pragma mark - Mode Management

- (void)applyCurrentMode {
    self.manualDanceOverride = NO;

    switch (self.currentMode) {
        case GGModeSystemAudio:
            [self.mediaWatcher stop];
            [self.audioMonitor start];
            break;
        case GGModeMusicApps:
            [self.audioMonitor stop];
            [self.mediaWatcher start];
            break;
        case GGModeManual:
            [self.audioMonitor stop];
            [self.mediaWatcher stop];
            if (self.bluetooth.isDancing) {
                [self.bluetooth stopDancing];
            }
            break;
    }
    [self updateUI];
}

#pragma mark - UI Updates

- (void)updateStatusBarIcon {
    NSStatusBarButton *btn = self.statusItem.button;
    if (!btn) return;

    NSString *symbolName = @"pawprint";
    if (self.bluetooth.isDancing) {
        symbolName = self.iconAnimFrame ? @"waveform.circle.fill" : @"music.note";
    } else if (self.bluetooth.connectionState == GGConnectionStateConnected) {
        symbolName = @"pawprint.fill";
    } else {
        symbolName = @"pawprint";
    }

    NSImage *img = [NSImage imageWithSystemSymbolName:symbolName
                             accessibilityDescription:@"GadgetGroove"];
    if (img) {
        img.template = YES;
        btn.image = img;
        btn.title = self.bluetooth.isDancing ? @" ♫" : @"";
    } else {
        btn.title = self.bluetooth.isDancing ? @"🐻♫" : @"🐻";
    }
}

- (void)syncIconAnimationTimer {
    if (self.bluetooth.isDancing) {
        if (!self.iconAnimTimer) {
            self.iconAnimTimer = [NSTimer timerWithTimeInterval:0.55
                                                         target:self
                                                       selector:@selector(handleIconAnimTick:)
                                                       userInfo:nil
                                                        repeats:YES];
            [[NSRunLoop mainRunLoop] addTimer:self.iconAnimTimer forMode:NSRunLoopCommonModes];
        }
    } else {
        [self.iconAnimTimer invalidate];
        self.iconAnimTimer = nil;
        self.iconAnimFrame = NO;
    }
    [self updateStatusBarIcon];
}

- (void)handleIconAnimTick:(NSTimer *)timer {
    (void)timer;
    self.iconAnimFrame = !self.iconAnimFrame;
    [self updateStatusBarIcon];
}

- (NSString *)audioMeterStringForLevel:(float)level bpm:(NSInteger)bpm {
    const int bars = 16;
    int filled = (int)lroundf(level * (float)bars);
    if (filled < 0) filled = 0;
    if (filled > bars) filled = bars;

    NSMutableString *meter = [NSMutableString stringWithCapacity:48];
    [meter appendString:@"Audio: "];
    for (int i = 0; i < bars; i++) {
        [meter appendString:(i < filled) ? @"█" : @"░"];
    }
    [meter appendFormat:@"  %ld BPM", (long)bpm];
    return meter;
}

- (void)updateUI {
    [self syncIconAnimationTimer];

    NSString *gadgetName = self.bluetooth.selectedName ?: @"No Gadget";
    NSString *statusLine = nil;

    if (self.bluetooth.isDancing) {
        if (self.manualDanceOverride || self.currentMode == GGModeManual) {
            statusLine = [NSString stringWithFormat:@"🐻 Dancing · Manual (%ld BPM)",
                          (long)self.bluetooth.currentBPM];
        } else if (self.currentMode == GGModeSystemAudio) {
            statusLine = [NSString stringWithFormat:@"🐻 Dancing · System Audio (%ld BPM)",
                          (long)self.bluetooth.currentBPM];
        } else {
            NSString *src = self.mediaWatcher.trackSource ?: @"Music";
            statusLine = [NSString stringWithFormat:@"🐻 Dancing · %@ (%ld BPM)",
                          src, (long)self.bluetooth.currentBPM];
        }
    } else {
        switch (self.bluetooth.connectionState) {
            case GGConnectionStateConnecting:
                statusLine = [NSString stringWithFormat:@"🐻 Connecting to %@...", gadgetName];
                break;
            case GGConnectionStateConnected:
                if (self.currentMode == GGModeSystemAudio) {
                    statusLine = @"🐻 Connected · Listening to System Audio...";
                } else if (self.currentMode == GGModeMusicApps) {
                    statusLine = @"🐻 Connected · Waiting for Music / Spotify...";
                } else {
                    statusLine = [NSString stringWithFormat:@"🐻 Connected · %@ (Manual)", gadgetName];
                }
                break;
            case GGConnectionStateAsleep:
                statusLine = @"🐻 Bear asleep — tap button to wake";
                break;
            case GGConnectionStateDisconnected:
                if (self.bluetooth.selectedAddress.length == 0) {
                    statusLine = @"🐻 Pair & select an Alexa Gadget";
                } else if (self.currentMode == GGModeSystemAudio) {
                    statusLine = [NSString stringWithFormat:@"🐻 Ready (%@) · Listening...", gadgetName];
                } else if (self.currentMode == GGModeMusicApps) {
                    statusLine = [NSString stringWithFormat:@"🐻 Ready (%@) · Waiting for Music...", gadgetName];
                } else {
                    statusLine = [NSString stringWithFormat:@"🐻 Ready (%@) · Manual", gadgetName];
                }
                break;
        }
    }
    self.statusMenuItem.title = statusLine;

    // Audio level line
    if (self.currentMode == GGModeSystemAudio) {
        self.levelMenuItem.hidden = NO;
        if (self.audioMonitor.isRunning) {
            self.levelMenuItem.title = [self audioMeterStringForLevel:self.audioMonitor.currentLevel
                                                                  bpm:self.audioMonitor.estimatedBPM];
            self.retryAudioMenuItem.hidden = YES;
        } else {
            self.levelMenuItem.title = @"Audio Tap: Needs System Audio permission";
            self.retryAudioMenuItem.hidden = NO;
        }
    } else if (self.currentMode == GGModeMusicApps && self.mediaWatcher.trackTitle.length > 0) {
        self.levelMenuItem.hidden = NO;
        self.levelMenuItem.title = [NSString stringWithFormat:@"Track: %@", self.mediaWatcher.trackTitle];
        self.retryAudioMenuItem.hidden = YES;
    } else {
        self.levelMenuItem.hidden = YES;
        self.retryAudioMenuItem.hidden = YES;
    }

    self.danceToggleMenuItem.title = self.bluetooth.isDancing ? @"Stop Dancing" : @"Dance Now";

    for (NSMenuItem *item in self.modeSubmenu.itemArray) {
        item.state = (item.tag == self.currentMode) ? NSControlStateValueOn : NSControlStateValueOff;
    }
    for (NSMenuItem *item in self.sensitivitySubmenu.itemArray) {
        item.state = (item.tag == self.audioMonitor.sensitivity) ? NSControlStateValueOn : NSControlStateValueOff;
    }
}

#pragma mark - Actions

- (void)toggleDance:(id)sender {
    (void)sender;
    if (self.bluetooth.isDancing) {
        self.manualDanceOverride = NO;
        [self.bluetooth stopDancing];
    } else {
        self.manualDanceOverride = YES;
        NSInteger bpm = (self.currentMode == GGModeSystemAudio)
            ? self.audioMonitor.estimatedBPM
            : 128;
        [self.bluetooth startDancingWithBPM:bpm forceReconnect:YES];
    }
    [self updateUI];
}

- (void)triggerMouthTalk:(id)sender {
    (void)sender;
    [self.bluetooth sendMouthTalk];
    [self updateUI];
}

#pragma mark - Speak Text (real-time lip-sync)

/// Maps a spoken word to 1–3 AWS Polly visemes based on its vowels/consonants.
+ (NSArray<NSString *> *)visemesForWord:(NSString *)word {
    NSString *w = [[word lowercaseString] stringByTrimmingCharactersInSet:
                   [[NSCharacterSet letterCharacterSet] invertedSet]];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    NSUInteger n = w.length;
    BOOL prevVowel = NO;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [w characterAtIndex:i];
        unichar next = (i + 1 < n) ? [w characterAtIndex:i + 1] : 0;
        NSString *v = nil;
        BOOL isVowel = NO;
        if (c == 't' && next == 'h') { v = @"t"; i++; }
        else if ((c == 's' || c == 'c') && next == 'h') { v = @"s"; i++; }
        else if (c == 'o' && (next == 'o' || next == 'u')) { v = @"u"; isVowel = YES; i++; }
        else if (c == 'e' && next == 'w') { v = @"u"; isVowel = YES; i++; }
        else if (c == 'e' && (next == 'e' || next == 'a')) { v = @"i"; isVowel = YES; i++; }
        else if (c == 'o' && next == 'a') { v = @"o"; isVowel = YES; i++; }
        else if (c == 'a' && (next == 'i' || next == 'y')) { v = @"e"; isVowel = YES; i++; }
        else {
            switch (c) {
                case 'a': v = @"a"; isVowel = YES; break;
                case 'e':
                    if (i == n - 1 && n > 2 && prevVowel) { v = nil; } // silent trailing e
                    else { v = @"e"; isVowel = YES; }
                    break;
                case 'i': v = @"i"; isVowel = YES; break;
                case 'o': v = @"o"; isVowel = YES; break;
                case 'u': v = @"u"; isVowel = YES; break;
                case 'y': v = @"i"; isVowel = (i != 0); break;
                case 'p': case 'b': case 'm': v = @"p"; break;
                case 'f': case 'v': v = @"f"; break;
                case 'w': v = @"u"; break;
                case 'r': v = @"r"; break;
                case 's': case 'z': case 'x': case 'j': v = @"s"; break;
                case 'c': case 'g': v = (next == 'e' || next == 'i' || next == 'y') ? @"s" : @"k"; break;
                case 'k': case 'q': v = @"k"; break;
                case 't': case 'd': case 'n': case 'l': v = @"t"; break;
                default: v = nil; break;
            }
        }
        if (isVowel) prevVowel = YES;
        if (v && ![v isEqualToString:out.lastObject]) {
            [out addObject:v];
        }
    }
    if (out.count == 0) {
        [out addObject:@"a"];
    }
    if (out.count > 3) {
        return @[out.firstObject, out[out.count / 2], out.lastObject];
    }
    return out;
}

- (void)cancelPendingVisemes {
    for (dispatch_block_t b in self.pendingVisemeBlocks) {
        dispatch_block_cancel(b);
    }
    [self.pendingVisemeBlocks removeAllObjects];
}

- (void)speakText:(id)sender {
    (void)sender;
    [NSApp activateIgnoringOtherApps:YES];

    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"Speak Text";
    alert.informativeText = @"Type something for your Mac to say. Your gadget will lip-sync along in real time.";
    [alert addButtonWithTitle:@"Speak"];
    [alert addButtonWithTitle:@"Cancel"];

    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 340, 24)];
    field.placeholderString = @"Hello! I'm ready to groove.";
    if (self.lastSpokenText.length > 0) field.stringValue = self.lastSpokenText;
    alert.accessoryView = field;
    alert.window.initialFirstResponder = field;

    NSModalResponse resp = [alert runModal];
    if (resp != NSAlertFirstButtonReturn) return;

    NSString *text = [field.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (text.length == 0) return;
    self.lastSpokenText = text;
    [self startSpeakingText:text];
}

- (void)startSpeakingText:(NSString *)text {
    if (!self.synthesizer) {
        self.synthesizer = [[AVSpeechSynthesizer alloc] init];
        self.synthesizer.delegate = self;
    }
    if (!self.pendingVisemeBlocks) {
        self.pendingVisemeBlocks = [NSMutableArray array];
    }
    if (self.synthesizer.isSpeaking || self.synthesizer.isPaused) {
        [self.synthesizer stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    }
    [self cancelPendingVisemes];

    self.speakGeneration++;
    self.isSpeaking = YES;
    self.stopSpeakingMenuItem.hidden = NO;

    if (self.bluetooth.isDancing) {
        self.manualDanceOverride = NO;
        [self.bluetooth stopDancing];
    }
    BOOL connected = [self.bluetooth beginLipSync];
    GGLog(@"Speak Text: \"%@\" (gadget %@)", text, connected ? @"ready" : @"not connected");

    AVSpeechUtterance *u = [AVSpeechUtterance speechUtteranceWithString:text];
    AVSpeechSynthesisVoice *voice = [AVSpeechSynthesisVoice voiceWithLanguage:@"en-US"];
    if (voice) u.voice = voice;
    u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9f;
    [self.synthesizer speakUtterance:u];
    [self updateUI];
}

- (void)stopSpeaking:(id)sender {
    (void)sender;
    if (self.synthesizer.isSpeaking || self.synthesizer.isPaused) {
        [self.synthesizer stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    } else if (self.isSpeaking) {
        [self finishSpeakingSession];
    }
}

- (void)finishSpeakingSession {
    [self cancelPendingVisemes];
    [self.bluetooth endLipSync];
    NSUInteger gen = self.speakGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (gen != self.speakGeneration) return; // a new utterance started
        self.isSpeaking = NO;
        self.stopSpeakingMenuItem.hidden = YES;
        GGLog(@"Speak Text: finished — audio-driven dancing resumed.");
        [self updateUI];
    });
}

#pragma mark - AVSpeechSynthesizerDelegate

- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer
willSpeakRangeOfSpeechString:(NSRange)characterRange
                utterance:(AVSpeechUtterance *)utterance {
    (void)synthesizer;
    if (!self.isSpeaking) return;
    NSString *full = utterance.speechString;
    if (NSMaxRange(characterRange) > full.length) return;
    NSString *word = [full substringWithRange:characterRange];
    NSArray<NSString *> *visemes = [AppDelegate visemesForWord:word];

    [self cancelPendingVisemes];
    NSUInteger gen = self.speakGeneration;
    const double spacing = 0.13;
    NSMutableArray<NSString *> *seq = [visemes mutableCopy];
    [seq addObject:@"sil"];
    for (NSUInteger i = 0; i < seq.count; i++) {
        NSString *v = seq[i];
        if (i == 0) {
            [self.bluetooth sendLipSyncViseme:v];
            continue;
        }
        dispatch_block_t block = dispatch_block_create((dispatch_block_flags_t)0, ^{
            if (gen != self.speakGeneration || !self.isSpeaking) return;
            [self.bluetooth sendLipSyncViseme:v];
        });
        [self.pendingVisemeBlocks addObject:block];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(spacing * i * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), block);
    }
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didFinishSpeechUtterance:(AVSpeechUtterance *)utterance {
    (void)synthesizer; (void)utterance;
    [self finishSpeakingSession];
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didCancelSpeechUtterance:(AVSpeechUtterance *)utterance {
    (void)synthesizer; (void)utterance;
    NSUInteger gen = self.speakGeneration;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gen != self.speakGeneration) return; // replaced by a newer utterance
        if (self.synthesizer.isSpeaking) return;
        [self finishSpeakingSession];
    });
}

- (void)selectMode:(NSMenuItem *)sender {
    GGMode newMode = (GGMode)sender.tag;
    if (newMode != self.currentMode) {
        self.currentMode = newMode;
        [[NSUserDefaults standardUserDefaults] setInteger:newMode forKey:kPrefMode];
        GGLog(@"Mode changed to %ld", (long)newMode);
        [self applyCurrentMode];
    }
}

- (void)selectSensitivity:(NSMenuItem *)sender {
    GGSensitivity newSens = (GGSensitivity)sender.tag;
    self.audioMonitor.sensitivity = newSens;
    [[NSUserDefaults standardUserDefaults] setInteger:newSens forKey:kPrefSensitivity];
    GGLog(@"Sensitivity changed to %ld", (long)newSens);
    [self updateUI];
}

- (void)selectDevice:(NSMenuItem *)sender {
    GGDeviceInfo *info = sender.representedObject;
    if (![info isKindOfClass:[GGDeviceInfo class]]) return;
    [self.bluetooth selectDeviceWithAddress:info.address name:info.name];
    [self rebuildDeviceSubmenu];
    [self updateUI];
}

- (void)reconnectDevice:(id)sender {
    (void)sender;
    [self.bluetooth ensureConnectedForceRetry:YES];
    [self updateUI];
}

- (void)refreshDevices:(id)sender {
    (void)sender;
    [self rebuildDeviceSubmenu];
    [self updateUI];
}

- (void)retryAudioTap:(id)sender {
    (void)sender;
    [self.audioMonitor stop];
    [self.audioMonitor start];
    [self updateUI];
}

- (void)openLogs:(id)sender {
    (void)sender;
    NSURL *url = [NSURL fileURLWithPath:[GGLogger logFilePath]];
    [[NSWorkspace sharedWorkspace] openURL:url];
}

- (void)quitApp:(id)sender {
    (void)sender;
    [NSApp terminate:nil];
}

#pragma mark - NSMenuDelegate

- (void)menuWillOpen:(NSMenu *)menu {
    (void)menu;
    self.menuIsOpen = YES;
    [self rebuildDeviceSubmenu];
    [self updateUI];
}

- (void)menuDidClose:(NSMenu *)menu {
    (void)menu;
    self.menuIsOpen = NO;
}

#pragma mark - BearBluetoothDelegate

- (void)bearBluetooth:(BearBluetooth *)bt didChangeConnectionState:(GGConnectionState)state {
    (void)bt;
    (void)state;
    [self updateUI];
}

- (void)bearBluetooth:(BearBluetooth *)bt didChangeDancing:(BOOL)dancing bpm:(NSInteger)bpm {
    (void)bt;
    (void)dancing;
    (void)bpm;
    [self updateUI];
}

#pragma mark - SystemAudioMonitorDelegate

- (void)audioMonitor:(SystemAudioMonitor *)monitor didUpdateLevel:(float)normalizedLevel bpm:(NSInteger)bpm {
    (void)monitor;
    if (self.menuIsOpen && self.currentMode == GGModeSystemAudio) {
        self.levelMenuItem.title = [self audioMeterStringForLevel:normalizedLevel bpm:bpm];
    }
    if (self.currentMode == GGModeSystemAudio && self.bluetooth.isDancing && !self.manualDanceOverride) {
        [self.bluetooth updateDancingBPM:bpm];
    }
}

- (void)audioMonitor:(SystemAudioMonitor *)monitor didChangeAudioActive:(BOOL)active bpm:(NSInteger)bpm {
    (void)monitor;
    if (self.currentMode != GGModeSystemAudio) return;
    if (self.manualDanceOverride) return;
    if (self.isSpeaking) {
        // Suppress dance while the Mac is speaking so the bear keeps lip-syncing
        // instead of switching to twerking to its own spoken audio.
        if (self.bluetooth.isDancing) [self.bluetooth stopDancing];
        return;
    }

    if (active) {
        [self.bluetooth startDancingWithBPM:bpm forceReconnect:NO];
    } else {
        [self.bluetooth stopDancing];
    }
    [self updateUI];
}

#pragma mark - MediaWatcherDelegate

- (void)mediaWatcher:(MediaWatcher *)watcher
    didChangePlaying:(BOOL)playing
                 bpm:(NSInteger)bpm
               title:(nullable NSString *)title
              source:(nullable NSString *)source {
    (void)watcher;
    (void)title;
    (void)source;
    if (self.currentMode != GGModeMusicApps) return;
    if (self.manualDanceOverride) return;
    if (self.isSpeaking) {
        if (self.bluetooth.isDancing) [self.bluetooth stopDancing];
        return;
    }

    if (playing) {
        if (self.bluetooth.isDancing) {
            [self.bluetooth updateDancingBPM:bpm];
        } else {
            [self.bluetooth startDancingWithBPM:bpm forceReconnect:NO];
        }
    } else {
        [self.bluetooth stopDancing];
    }
    [self updateUI];
}

@end
