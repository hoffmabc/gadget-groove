#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, GGSensitivity) {
    GGSensitivityHigh = 0,   // Quiet audio
    GGSensitivityMedium = 1, // Default
    GGSensitivityLow = 2     // Loud only
};

@class SystemAudioMonitor;

@protocol SystemAudioMonitorDelegate <NSObject>
@optional
- (void)audioMonitor:(SystemAudioMonitor *)monitor didUpdateLevel:(float)normalizedLevel bpm:(NSInteger)bpm;
- (void)audioMonitor:(SystemAudioMonitor *)monitor didChangeAudioActive:(BOOL)active bpm:(NSInteger)bpm;
@end

@interface SystemAudioMonitor : NSObject

@property (nonatomic, weak, nullable) id<SystemAudioMonitorDelegate> delegate;
@property (nonatomic, assign) GGSensitivity sensitivity;
@property (nonatomic, readonly) BOOL isRunning;
@property (nonatomic, readonly) BOOL isAudioActive;
@property (nonatomic, readonly) float currentLevel; // 0.0 .. 1.0
@property (nonatomic, readonly) NSInteger estimatedBPM;
@property (nonatomic, readonly, copy, nullable) NSString *lastError;

- (BOOL)start;
- (void)stop;

@end

NS_ASSUME_NONNULL_END
