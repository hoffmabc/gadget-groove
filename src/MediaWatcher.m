#import "MediaWatcher.h"
#import "Logger.h"
#import <Cocoa/Cocoa.h>

@interface MediaWatcher ()
@property (nonatomic, assign) BOOL isRunning;
@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, assign) NSInteger trackBPM;
@property (nonatomic, copy, nullable) NSString *trackTitle;
@property (nonatomic, copy, nullable) NSString *trackSource;
@property (nonatomic, strong, nullable) NSTimer *pollTimer;
@end

@implementation MediaWatcher

- (instancetype)init {
    self = [super init];
    if (self) {
        _trackBPM = 128;
    }
    return self;
}

- (void)dealloc {
    [self stop];
}

- (void)start {
    if (self.isRunning) return;
    self.isRunning = YES;
    self.pollTimer = [NSTimer timerWithTimeInterval:2.0
                                             target:self
                                           selector:@selector(pollPlayers:)
                                           userInfo:nil
                                            repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:self.pollTimer forMode:NSRunLoopCommonModes];
    [self pollPlayers:nil];
}

- (void)stop {
    [self.pollTimer invalidate];
    self.pollTimer = nil;
    self.isRunning = NO;
    if (self.isPlaying) {
        self.isPlaying = NO;
        self.trackTitle = nil;
        self.trackSource = nil;
        if ([self.delegate respondsToSelector:@selector(mediaWatcher:didChangePlaying:bpm:title:source:)]) {
            [self.delegate mediaWatcher:self didChangePlaying:NO bpm:128 title:nil source:nil];
        }
    }
}

+ (BOOL)isAppRunningWithBundleID:(NSString *)bundleID {
    NSArray<NSRunningApplication *> *apps =
        [NSRunningApplication runningApplicationsWithBundleIdentifier:bundleID];
    return apps.count > 0;
}

+ (nullable NSString *)runAppleScript:(NSString *)source {
    NSAppleScript *script = [[NSAppleScript alloc] initWithSource:source];
    NSDictionary *err = nil;
    NSAppleEventDescriptor *desc = [script executeAndReturnError:&err];
    if (err || !desc) {
        return nil;
    }
    return desc.stringValue;
}

- (void)pollPlayers:(nullable NSTimer *)timer {
    (void)timer;
    BOOL playing = NO;
    NSInteger bpm = 128;
    NSString *title = nil;
    NSString *source = nil;

    if ([MediaWatcher isAppRunningWithBundleID:@"com.apple.Music"]) {
        NSString *res = [MediaWatcher runAppleScript:
            @"tell application \"Music\"\n"
             "  if player state is playing then\n"
             "    set tName to name of current track\n"
             "    set tBpm to bpm of current track\n"
             "    return \"PLAYING|\" & tBpm & \"|\" & tName\n"
             "  else\n"
             "    return \"IDLE\"\n"
             "  end if\n"
             "end tell"];
        if ([res hasPrefix:@"PLAYING|"]) {
            NSArray<NSString *> *parts = [res componentsSeparatedByString:@"|"];
            playing = YES;
            source = @"Apple Music";
            if (parts.count >= 2) {
                NSInteger parsed = [parts[1] integerValue];
                if (parsed >= 60 && parsed <= 200) bpm = parsed;
            }
            if (parts.count >= 3) {
                title = [[parts subarrayWithRange:NSMakeRange(2, parts.count - 2)]
                         componentsJoinedByString:@"|"];
            }
        }
    }

    if (!playing && [MediaWatcher isAppRunningWithBundleID:@"com.spotify.client"]) {
        NSString *res = [MediaWatcher runAppleScript:
            @"tell application \"Spotify\"\n"
             "  if player state is playing then\n"
             "    return \"PLAYING|\" & (name of current track)\n"
             "  else\n"
             "    return \"IDLE\"\n"
             "  end if\n"
             "end tell"];
        if ([res hasPrefix:@"PLAYING|"]) {
            playing = YES;
            source = @"Spotify";
            bpm = 128;
            title = [res substringFromIndex:8];
        }
    }

    BOOL changed = (playing != self.isPlaying) ||
                   (bpm != self.trackBPM) ||
                   (title != self.trackTitle && ![title isEqualToString:self.trackTitle]);

    self.isPlaying = playing;
    self.trackBPM = bpm;
    self.trackTitle = title;
    self.trackSource = source;

    if (changed && [self.delegate respondsToSelector:@selector(mediaWatcher:didChangePlaying:bpm:title:source:)]) {
        [self.delegate mediaWatcher:self didChangePlaying:playing bpm:bpm title:title source:source];
    }
}

@end
