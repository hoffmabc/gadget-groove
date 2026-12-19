#import "Logger.h"
#include <stdio.h>

@implementation GGLogger

static NSFileHandle *g_logHandle = nil;
static NSDateFormatter *g_formatter = nil;
static dispatch_queue_t g_logQueue = nil;

+ (void)initialize {
    if (self == [GGLogger class]) {
        g_logQueue = dispatch_queue_create("com.hoffman.gadgetgroove.log", DISPATCH_QUEUE_SERIAL);
        g_formatter = [[NSDateFormatter alloc] init];
        g_formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";

        NSString *path = [self logFilePath];
        NSString *dir = [path stringByDeletingLastPathComponent];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
        if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
            [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
        }
        g_logHandle = [NSFileHandle fileHandleForWritingAtPath:path];
        [g_logHandle seekToEndOfFile];
    }
}

+ (NSString *)logFilePath {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Logs/GadgetGroove.log"];
}

+ (void)log:(NSString *)format, ... {
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);

    dispatch_async(g_logQueue, ^{
        NSString *ts = [g_formatter stringFromDate:[NSDate date]];
        NSString *line = [NSString stringWithFormat:@"[%@] %@\n", ts, msg];
        fprintf(stderr, "%s", [line UTF8String]);
        fflush(stderr);
        if (g_logHandle) {
            NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
            if (data) {
                @try {
                    [g_logHandle writeData:data];
                } @catch (NSException *ex) {
                    (void)ex;
                }
            }
        }
    });
}

@end
