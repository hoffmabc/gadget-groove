#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Encodes an Alexa Gadgets Toolkit (AGT) SPP frame over RFCOMM.
/// Frame format: 0xF0 | cmd=0x02 | err=0x00 | seq | escaped(payload + csum_hi + csum_lo) | 0xF1
@interface AGTProtocol : NSObject

+ (NSData *)frameForPayload:(const uint8_t *)payload length:(size_t)length;
+ (NSData *)discoverFrame;
+ (NSData *)timerActiveFrame;
+ (NSData *)timerClearedFrame;
+ (NSData *)wakewordActiveFrame;
+ (NSData *)wakewordClearedFrame;
+ (NSData *)tempoFrameWithBPM:(NSInteger)bpm;
+ (NSData *)speechmarksTalkFrame;
+ (NSData *)singleVisemeFrame:(NSString *)viseme;
+ (NSData *)speechmarksFrameWithChunk:(NSUInteger)chunkIndex;

@end

NS_ASSUME_NONNULL_END
