#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <spawn.h>
#import <signal.h>
#import <mach-o/dyld.h>
#import <sys/sysctl.h>
#import "DI-Bridge.h"
#import "DI-Swift.h"

// API riêng tư: khai báo để trình biên dịch hiểu, nạp symbol lúc chạy bằng dlsym
extern char **environ;
extern int posix_spawnattr_set_persona_np(const posix_spawnattr_t *, uid_t, uint32_t);
extern int posix_spawnattr_set_persona_uid_np(const posix_spawnattr_t *, uid_t);
extern int posix_spawnattr_set_persona_gid_np(const posix_spawnattr_t *, gid_t);
@interface UIApplication (Private)
- (void)__completeAndRunAsPlugin;
- (void)_accessibilityInit;
@end
@interface UIWindow (Private)
- (unsigned int)_contextId;
@end
static void *sym(const char *n) { return dlsym(RTLD_DEFAULT, n); }

void DISpawnHUD(void) {
    char path[4096]; uint32_t n = sizeof(path);
    _NSGetExecutablePath(path, &n);
    posix_spawnattr_t a; posix_spawnattr_init(&a);
    posix_spawnattr_set_persona_np(&a, 99, 1);   // chạy HUD bằng root
    posix_spawnattr_set_persona_uid_np(&a, 0);
    posix_spawnattr_set_persona_gid_np(&a, 0);
    posix_spawnattr_setpgroup(&a, 0);            // sống tiếp khi app bị đóng
    posix_spawnattr_setflags(&a, POSIX_SPAWN_SETPGROUP);
    char *argv[] = { path, "-hud", NULL };
    pid_t pid;
    posix_spawn(&pid, path, NULL, &a, argv, environ);
    posix_spawnattr_destroy(&a);
}

void DIRespring(void) {
    int mib[] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL };
    size_t len = 0;
    if (sysctl(mib, 3, NULL, &len, NULL, 0)) return;
    struct kinfo_proc *p = malloc(len);
    if (!sysctl(mib, 3, p, &len, NULL, 0))
        for (size_t i = 0; i < len / sizeof(*p); i++)
            if (!strcmp(p[i].kp_proc.p_comm, "SpringBoard")) kill(p[i].kp_proc.p_pid, SIGKILL);
    free(p);
}

@interface DIWindow : UIWindow @end
@implementation DIWindow
+ (BOOL)_isSystemWindow { return YES; }
- (BOOL)_isWindowServerHostingManaged { return NO; }
- (BOOL)_ignoresHitTest { return NO; }   // phải NO để nhận được chạm
@end

@interface DIHUDDelegate : NSObject <UIApplicationDelegate>
@property (strong, nonatomic) UIWindow *window;
@property (strong, nonatomic) id host;
@end
@implementation DIHUDDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts {
    self.window = [[DIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [DIHUDFactory make];
    self.window.windowLevel = 10000010;
    [self.window makeKeyAndVisible];

    self.host = [NSClassFromString(@"SBSAccessibilityWindowHostingController") new];
    unsigned int cid = [self.window _contextId];
    double level = self.window.windowLevel;
    NSInvocation *i = [NSInvocation invocationWithMethodSignature:[NSMethodSignature signatureWithObjCTypes:"v@:Id"]];
    i.target = self.host;
    i.selector = NSSelectorFromString(@"registerWindowWithContextID:atLevel:");
    [i setArgument:&cid atIndex:2];
    [i setArgument:&level atIndex:3];
    [i invoke];
    return YES;
}
@end

static int RunHUD(void) {
    dlopen("/System/Library/PrivateFrameworks/GraphicsServices.framework/GraphicsServices", RTLD_NOW);
    dlopen("/System/Library/PrivateFrameworks/BackBoardServices.framework/BackBoardServices", RTLD_NOW);
    dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices", RTLD_NOW);
    // Nâng giới hạn bộ nhớ để giảm nguy cơ bị jetsam
    ((int (*)(uint32_t, int32_t, uint32_t, void *, size_t))sym("memorystatus_control"))(6, getpid(), 256, NULL, 0);

    [UIScreen initialize];
    CFRunLoopGetCurrent();
    ((void (*)(void))sym("GSInitialize"))();
    ((void (*)(void))sym("BKSDisplayServicesStart"))();
    ((void (*)(void))sym("UIApplicationInitialize"))();
    ((void (*)(Class))sym("UIApplicationInstantiateSingleton"))([UIApplication class]);

    static DIHUDDelegate *delegate;
    delegate = [DIHUDDelegate new];
    UIApplication.sharedApplication.delegate = delegate;
    [UIApplication.sharedApplication _accessibilityInit];
    [NSRunLoop currentRunLoop];
    DIStartTouch();
    ((void (*)(Boolean))sym("GSEventInitialize"))(0);
    ((void (*)(CFStringRef))sym("GSEventPushRunLoopMode"))(kCFRunLoopDefaultMode);
    [UIApplication.sharedApplication __completeAndRunAsPlugin];

    // Sau respring, đăng ký lại bằng tiến trình HUD mới
    int token;
    notify_register_dispatch("SBSpringBoardDidLaunchNotification", &token, dispatch_get_main_queue(), ^(int t) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            DISpawnHUD(); exit(0);
        });
    });
    CFRunLoopRun();
    return 0;
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        if (argc > 1 && !strcmp(argv[1], "-hud")) return RunHUD();
        return UIApplicationMain(argc, argv, nil, @"DIAppDelegate");
    }
}
