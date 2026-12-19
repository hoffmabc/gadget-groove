#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface GGLogger : NSObject
+ (NSString *)logFilePath;
+ (void)log:(NSString *)format, ... NS_FORMAT_FUNCTION(1, 2);
@end

#define GGLog(fmt, ...) [GGLogger log:(fmt), ##__VA_ARGS__]

NS_ASSUME_NONNULL_END
