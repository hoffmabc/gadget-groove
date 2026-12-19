#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, GGMode) {
    GGModeSystemAudio = 0,
    GGModeMusicApps = 1,
    GGModeManual = 2
};

@interface AppDelegate : NSObject <NSApplicationDelegate>
@end

NS_ASSUME_NONNULL_END
