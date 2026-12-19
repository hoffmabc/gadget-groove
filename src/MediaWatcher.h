#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class MediaWatcher;

@protocol MediaWatcherDelegate <NSObject>
@optional
- (void)mediaWatcher:(MediaWatcher *)watcher
    didChangePlaying:(BOOL)playing
                 bpm:(NSInteger)bpm
               title:(nullable NSString *)title
              source:(nullable NSString *)source;
@end

@interface MediaWatcher : NSObject

@property (nonatomic, weak, nullable) id<MediaWatcherDelegate> delegate;
@property (nonatomic, readonly) BOOL isRunning;
@property (nonatomic, readonly) BOOL isPlaying;
@property (nonatomic, readonly) NSInteger trackBPM;
@property (nonatomic, readonly, copy, nullable) NSString *trackTitle;
@property (nonatomic, readonly, copy, nullable) NSString *trackSource;

- (void)start;
- (void)stop;

@end

NS_ASSUME_NONNULL_END
