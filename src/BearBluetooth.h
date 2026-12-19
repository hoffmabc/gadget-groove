#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, GGConnectionState) {
    GGConnectionStateDisconnected = 0,
    GGConnectionStateConnecting,
    GGConnectionStateConnected,
    GGConnectionStateAsleep
};

@interface GGDeviceInfo : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *address;
@property (nonatomic, assign) BOOL isConnected;
@property (nonatomic, assign) BOOL isAlexaGadget;
@end

@class BearBluetooth;

@protocol BearBluetoothDelegate <NSObject>
@optional
- (void)bearBluetooth:(BearBluetooth *)bt didChangeConnectionState:(GGConnectionState)state;
- (void)bearBluetooth:(BearBluetooth *)bt didChangeDancing:(BOOL)dancing bpm:(NSInteger)bpm;
@end

@interface BearBluetooth : NSObject

@property (nonatomic, weak, nullable) id<BearBluetoothDelegate> delegate;
@property (nonatomic, readonly) GGConnectionState connectionState;
@property (nonatomic, readonly) BOOL isDancing;
@property (nonatomic, readonly) NSInteger currentBPM;
@property (nonatomic, readonly, copy, nullable) NSString *selectedAddress;
@property (nonatomic, readonly, copy, nullable) NSString *selectedName;

- (NSArray<GGDeviceInfo *> *)refreshPairedDevices;
- (void)selectDeviceWithAddress:(NSString *)address name:(nullable NSString *)name;

/// Connects to the selected gadget (if not already connected) and sends Discover.
/// If forceRetry is NO, respects a short cooldown after an "asleep" failure.
- (BOOL)ensureConnectedForceRetry:(BOOL)forceRetry;

- (BOOL)startDancingWithBPM:(NSInteger)bpm forceReconnect:(BOOL)forceReconnect;
- (void)updateDancingBPM:(NSInteger)bpm;
- (void)stopDancing;
- (BOOL)sendMouthTalk;

/// Real-time lip-sync (Speak Text). All calls are main-thread.
/// Connects if needed, stops any dancing, sends wakeword=active.
- (BOOL)beginLipSync;
/// Sends one single-viseme VISEME directive (e.g. @"a", @"o", @"sil").
- (void)sendLipSyncViseme:(NSString *)viseme;
/// Sends viseme "sil", then wakeword=cleared.
- (void)endLipSync;
- (void)disconnect;

@end

NS_ASSUME_NONNULL_END
