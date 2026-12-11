#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <ifaddrs.h>
#import <sys/socket.h>
#import "DI-Bridge.h"

// Khai báo chữ ký API riêng tư; class thật được lấy lúc chạy
@interface DIPrivate : NSObject
+ (id)representationWithHIDEvent:(void *)e hidStreamIdentifier:(NSString *)s;
+ (id)defaultWorkspace;
+ (id)sharedInstance;
- (CGPoint)location;
- (BOOL)isTouchDown;
- (BOOL)isLift;
- (BOOL)isCancel;
- (NSArray *)allInstalledApplications;
- (NSString *)applicationIdentifier;
- (NSString *)localizedName;
- (NSString *)applicationType;
- (BOOL)isMove;
- (BOOL)isInRange;
- (BOOL)isInRangeLift;
- (BOOL)openApplicationWithBundleID:(NSString *)b;
- (NSArray *)currentAudioAndVideoCalls;
- (void)disconnectAllCalls;
- (BOOL)isUplinkMuted;
- (void)setUplinkMuted:(BOOL)m;
@end

@interface UIImage (DIIcon)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)b format:(int)f scale:(CGFloat)s;
@end

static id cls(NSString *n) { return NSClassFromString(n); }
static void load(NSString *n) {
    dlopen([NSString stringWithFormat:@"/System/Library/PrivateFrameworks/%@.framework/%@", n, n].UTF8String, RTLD_NOW);
}

static void DITouch(void *a, void *b, void *c, void *event) {
    DIPrivate *r = [cls(@"AXEventRepresentation") representationWithHIDEvent:event hidStreamIdentifier:@"UIApplicationEvents"];
    int phase = [r isTouchDown] ? 0 : [r isMove] ? 1 : ([r isLift] || [r isCancel] || [r isInRange] || [r isInRangeLift]) ? 2 : -1;
    if (phase < 0) return;
    CGPoint p = [r location];
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:@"DITouch" object:nil
            userInfo:@{ @"x": @(p.x), @"y": @(p.y), @"phase": @(phase) }];
    });
}

void DIStartTouch(void) {
    load(@"AccessibilityUtilities");
    load(@"TelephonyUtilities");
    void (*reg)(void *) = (void (*)(void *))dlsym(RTLD_DEFAULT, "BKSHIDEventRegisterEventCallback");
    if (reg) reg((void *)DITouch);
}

void DIOpenApp(NSString *bundleID) {
    [(DIPrivate *)[cls(@"LSApplicationWorkspace") defaultWorkspace] openApplicationWithBundleID:bundleID];
}

void DIEndCall(void) {
    [(DIPrivate *)[cls(@"TUCallCenter") sharedInstance] disconnectAllCalls];
}

void DIToggleMute(void) {
    DIPrivate *center = [cls(@"TUCallCenter") sharedInstance];
    for (DIPrivate *call in [center currentAudioAndVideoCalls])
        [call setUplinkMuted:![call isUplinkMuted]];
}

BOOL DIHotspot(void) {   // bridge100 xuất hiện khi có máy đang dùng Hotspot
    struct ifaddrs *list = NULL;
    BOOL on = NO;
    if (getifaddrs(&list)) return NO;
    for (struct ifaddrs *i = list; i; i = i->ifa_next)
        if (!strncmp(i->ifa_name, "bridge", 6) && i->ifa_addr && i->ifa_addr->sa_family == AF_INET) on = YES;
    freeifaddrs(list);
    return on;
}

NSArray<NSDictionary<NSString *, id> *> *DIInstalledApps(void) {
    NSArray *system = @[@"com.apple.mobilephone", @"com.apple.MobileSMS", @"com.apple.mobilemail", @"com.apple.facetime",
                        @"com.apple.Maps", @"com.apple.mobilecal", @"com.apple.reminders"];
    NSMutableArray *out = [NSMutableArray array];
    DIPrivate *workspace = [cls(@"LSApplicationWorkspace") defaultWorkspace];
    for (DIPrivate *app in [workspace allInstalledApplications]) {
        NSString *bid = [app applicationIdentifier], *name = [app localizedName];
        if (!bid || !name || !([[app applicationType] isEqualToString:@"User"] || [system containsObject:bid])) continue;
        UIImage *icon = [UIImage _applicationIconImageForBundleIdentifier:bid format:2 scale:UIScreen.mainScreen.scale];
        [out addObject:icon ? @{ @"id": bid, @"name": name, @"icon": icon } : @{ @"id": bid, @"name": name }];
    }
    return out;
}
