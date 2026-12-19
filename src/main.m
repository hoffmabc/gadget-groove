#import <Cocoa/Cocoa.h>
#import "AppDelegate.h"
#import "AGTProtocol.h"
#import "BearBluetooth.h"
#include <stdio.h>
#include <string.h>

static int runSelfCheck(void) {
    NSData *disc = [AGTProtocol discoverFrame];
    NSData *tOn  = [AGTProtocol timerActiveFrame];
    NSData *tOff = [AGTProtocol timerClearedFrame];
    NSData *bpm  = [AGTProtocol tempoFrameWithBPM:128];
    NSData *talk = [AGTProtocol speechmarksTalkFrame];

    printf("GadgetGroove self-check:\n");
    printf("  Discover frame:     %lu bytes\n", (unsigned long)disc.length);
    printf("  TimerActive frame:  %lu bytes\n", (unsigned long)tOn.length);
    printf("  TimerCleared frame: %lu bytes\n", (unsigned long)tOff.length);
    printf("  Tempo(128) frame:   %lu bytes\n", (unsigned long)bpm.length);
    printf("  Speechmarks frame:  %lu bytes (MTU 123 check: %s)\n",
           (unsigned long)talk.length, talk.length <= 123 ? "PASS" : "FAIL");

    if (disc.length != 38 || tOn.length != 72 || tOff.length != 73 || bpm.length != 53 || talk.length > 123) {
        fprintf(stderr, "ERROR: AGT frame length assertion failed!\n");
        return 1;
    }

    BearBluetooth *bt = [[BearBluetooth alloc] init];
    NSArray<GGDeviceInfo *> *devs = [bt refreshPairedDevices];
    printf("  Paired devices found: %lu\n", (unsigned long)devs.count);
    for (GGDeviceInfo *d in devs) {
        printf("    %s %s (%s) connected=%d\n",
               d.isAlexaGadget ? "[GADGET]" : "[other] ",
               [d.name UTF8String],
               [d.address UTF8String],
               d.isConnected ? 1 : 0);
    }
    printf("  Auto-selected: %s (%s)\n",
           bt.selectedName ? [bt.selectedName UTF8String] : "(none)",
           bt.selectedAddress ? [bt.selectedAddress UTF8String] : "(none)");
    printf("Self-check PASSED.\n");
    return 0;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc > 1 && strcmp(argv[1], "--self-check") == 0) {
            return runSelfCheck();
        }
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        AppDelegate *delegate = [[AppDelegate alloc] init];
        [app setDelegate:delegate];
        [app run];
    }
    return 0;
}
