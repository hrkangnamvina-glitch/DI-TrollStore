#import <Foundation/Foundation.h>
NSArray<NSDictionary<NSString *, id> *> *DIInstalledApps(void);
#import <notify.h>
void DIStartTouch(void);
void DIOpenApp(NSString *bundleID);
void DIEndCall(void);
void DIToggleMute(void);
BOOL DIHotspot(void);
void DISpawnHUD(void);
void DIRespring(void);
