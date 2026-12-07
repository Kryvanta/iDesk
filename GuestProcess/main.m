// GuestProcess: an app extension that runs one iOS app (from an IPA) in a process of its own.
//
// iDesk starts this extension with the app's bundle path (GuestProcess.m in iDesk). The extension's normal start
// (NSExtensionMain) would make it a UIKit extension. Instead, the call it makes to UIApplicationMain is caught, the
// app becomes this process's main bundle, and the app's own main() runs: it calls the real UIApplicationMain and
// becomes an ordinary app, whose scene iDesk shows in a desktop window. Pointer and keyboard input come from iDesk
// over a loopback socket (InputServer below).

#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <objc/runtime.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <netinet/tcp.h>
#import <arpa/inet.h>
#import "DyldHook.h"
#import "GuestRuntime.h"

/// GuestTouch.m (shared with iDesk) asks for this: here every window takes real hit tests.
BOOL GuestSyntheticHitTest = NO;

static NSDictionary *gRequest;
static NSBundle *gGuestBundle;
static char **gEnvp, **gApple;

@interface GuestProcessHandler : NSObject <NSExtensionRequestHandling>
@end

@implementation GuestProcessHandler
- (void)beginRequestWithExtensionContext:(NSExtensionContext *)context {
    gRequest = ((NSExtensionItem *)context.inputItems.firstObject).userInfo;
    CFRunLoopStop(CFRunLoopGetMain());          // back to GuestProcessMain
}
@end

#pragma mark Input from iDesk

/// The app's window that is on top at `point` (an alert, a sheet, etc.), else its key window.
static UIWindow *TouchWindow(CGPoint point) {
    NSMutableArray<UIWindow *> *windows = [NSMutableArray array];
    UIApplication *app = [UIApplication valueForKey:@"sharedApplication"];   // not callable directly in an extension
    for (UIScene *scene in app.connectedScenes) {
        if ([scene isKindOfClass:UIWindowScene.class]) [windows addObjectsFromArray:((UIWindowScene *)scene).windows];
    }
    [windows sortUsingComparator:^NSComparisonResult(UIWindow *a, UIWindow *b) {
        return a.windowLevel < b.windowLevel ? NSOrderedAscending : a.windowLevel > b.windowLevel ? NSOrderedDescending : NSOrderedSame;
    }];
    UIWindow *key = nil, *top = nil;
    for (UIWindow *w in windows.reverseObjectEnumerator) {
        if (w.isHidden || w.alpha < 0.01) continue;
        if (!top) top = w;
        if (w.isKeyWindow) key = w;
        if ([w hitTest:[w convertPoint:point fromWindow:nil] withEvent:nil]) return w;
    }
    return key ?: top;
}

/// One command per line: "down x y", "move x y", "up", "scroll x y dx dy", "zoom x y scale", "text <base64>",
/// "delete", "enter". Coordinates are points in the app's screen.
static void HandleLine(NSString *line) {
    NSArray<NSString *> *f = [line componentsSeparatedByString:@" "];
    NSString *cmd = f.firstObject;
    CGPoint p = f.count >= 3 ? CGPointMake(f[1].doubleValue, f[2].doubleValue) : CGPointZero;
    UIWindow *w = TouchWindow(p);
    if (!w) return;
    CGPoint local = [w convertPoint:p fromWindow:nil];
    if ([cmd isEqualToString:@"down"]) [GuestTouch beginAt:local inWindow:w];
    else if ([cmd isEqualToString:@"move"]) [GuestTouch moveTo:local];
    else if ([cmd isEqualToString:@"up"]) [GuestTouch end];
    else if ([cmd isEqualToString:@"scroll"] && f.count >= 5) [GuestTouch scrollAt:local inWindow:w dx:f[3].doubleValue dy:f[4].doubleValue];
    else if ([cmd isEqualToString:@"zoom"] && f.count >= 4) [GuestTouch zoomAt:local inWindow:w scale:f[3].doubleValue];
    else if ([cmd isEqualToString:@"text"] && f.count >= 2) {
        NSData *data = [[NSData alloc] initWithBase64EncodedString:f[1] options:0];
        NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        if (text) [GuestTouch insertText:text inWindow:w];
    }
    else if ([cmd isEqualToString:@"delete"]) [GuestTouch deleteBackwardInWindow:w];
    else if ([cmd isEqualToString:@"enter"]) [GuestTouch insertText:@"\n" inWindow:w];
}

/// Listens on 127.0.0.1:port for iDesk (one connection at a time) and runs each line on the main queue.
static void StartInputServer(int port) {
    int server = socket(AF_INET, SOCK_STREAM, 0);
    if (server < 0) return;
    int yes = 1;
    setsockopt(server, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof yes);
    struct sockaddr_in addr = { .sin_len = sizeof addr, .sin_family = AF_INET, .sin_port = htons(port) };
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(server, (struct sockaddr *)&addr, sizeof addr) != 0 || listen(server, 1) != 0) {
        NSLog(@"[GuestProcess] input server failed on port %d (%d)", port, errno);
        close(server);
        return;
    }
    [NSThread detachNewThreadWithBlock:^{
        for (;;) {
            int client = accept(server, NULL, NULL);
            if (client < 0) continue;
            setsockopt(client, IPPROTO_TCP, TCP_NODELAY, &yes, sizeof yes);
            NSMutableData *pending = [NSMutableData data];
            char buffer[4096];
            ssize_t n;
            while ((n = read(client, buffer, sizeof buffer)) > 0) {
                if (pending.length + (NSUInteger)n > 64 * 1024) break;
                [pending appendBytes:buffer length:n];
                const char *bytes = pending.bytes;
                NSUInteger start = 0;
                for (NSUInteger i = 0; i < pending.length; i++) {
                    if (bytes[i] != '\n') continue;
                    NSString *line = [[NSString alloc] initWithBytes:bytes + start length:i - start encoding:NSUTF8StringEncoding];
                    start = i + 1;
                    if (line.length) dispatch_async(dispatch_get_main_queue(), ^{ HandleLine(line); });
                }
                [pending replaceBytesInRange:NSMakeRange(0, start) withBytes:NULL length:0];
            }
            close(client);
        }
    }];
}

#pragma mark Becoming the app

static NSBundle *GuestMainBundle(id self, SEL _cmd) { return gGuestBundle; }

static int (*FindMain(NSString *executable))(int, char **, char **, char **) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name || strcmp(name, executable.fileSystemRepresentation) != 0) continue;
        const struct mach_header_64 *header = (const void *)_dyld_get_image_header(i);
        if (!header || header->magic != MH_MAGIC_64) continue;
        const struct load_command *cmd = (const void *)(header + 1);
        for (uint32_t c = 0; c < header->ncmds; c++) {
            if (cmd->cmd == LC_MAIN) return (void *)((const uint8_t *)header + ((const struct entry_point_command *)cmd)->entryoff);
            cmd = (const void *)((const uint8_t *)cmd + cmd->cmdsize);
        }
    }
    return NULL;
}

static int GuestProcessMain(int argc, char *argv[]) {
    // Let the extension finish connecting to iDesk: beginRequestWithExtensionContext stops this run loop.
    CFRunLoopRun();
    NSString *bundlePath = gRequest[@"bundlePath"];
    gGuestBundle = [NSBundle bundleWithPath:bundlePath];
    if (!gGuestBundle.executablePath) {
        NSLog(@"[GuestProcess] cannot read the app at %@", bundlePath);
        return 1;
    }
    NSLog(@"[GuestProcess] %d runs %@", getpid(), gGuestBundle.bundleIdentifier);

    // The app's files: a home of its own in this extension's container.
    NSString *home = [NSHomeDirectory() stringByAppendingPathComponent:
                      [@"Apps" stringByAppendingPathComponent:gGuestBundle.bundleIdentifier ?: @"app"]];
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *dir in @[@"Documents", @"Library/Caches", @"Library/Preferences", @"tmp"]) {
        [fm createDirectoryAtPath:[home stringByAppendingPathComponent:dir] withIntermediateDirectories:YES attributes:nil error:nil];
    }
    setenv("HOME", home.fileSystemRepresentation, 1);
    setenv("CFFIXED_USER_HOME", home.fileSystemRepresentation, 1);
    setenv("TMPDIR", [[home stringByAppendingPathComponent:@"tmp"] stringByAppendingString:@"/"].fileSystemRepresentation, 1);

    // UIKit reads the scene manifest, the app's name and its resources from the main bundle.
    method_setImplementation(class_getClassMethod(NSBundle.class, @selector(mainBundle)), (IMP)GuestMainBundle);

    int port = [gRequest[@"port"] intValue];
    if (port > 0) StartInputServer(port);

    NSString *executable = gGuestBundle.executablePath;
    if (!dlopen(executable.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL)) {
        NSLog(@"[GuestProcess] could not load the app: %s", dlerror());
        return 1;
    }
    int (*appMain)(int, char **, char **, char **) = FindMain(executable);
    if (!appMain) {
        NSLog(@"[GuestProcess] the app has no entry point");
        return 1;
    }
    argv[0] = (char *)executable.fileSystemRepresentation;
    return appMain(argc, argv, gEnvp, gApple);
}

/// NSExtensionMain loads UIKit and calls UIApplicationMain from it. The dlopen hook below makes that lookup find
/// this function in the extension's own executable.
__attribute__((visibility("default")))
int UIApplicationMain(int argc, char *argv[], NSString *principalClassName, NSString *delegateClassName) {
    return GuestProcessMain(argc, argv);
}

static void *(*OriginalDlopen)(void *api, const char *path, int mode);
static void *HookedDlopen(void *api, const char *path, int mode) {
    static const char UIKit[] = "/System/Library/Frameworks/UIKit.framework/UIKit";
    if (path && strncmp(path, UIKit, sizeof UIKit - 1) == 0) {
        GuestHookDyldAPI("dlopen", 2, NULL, OriginalDlopen);     // only this once
        return RTLD_MAIN_ONLY;
    }
    return OriginalDlopen(api, path, mode);
}

/// The extension's entry point (an app extension links with -e _NSExtensionMain); the system's one runs after the hook.
int NSExtensionMain(int argc, char *argv[], char *envp[], char *apple[]) {
    gEnvp = envp;
    gApple = apple;
    if (!GuestHookDyldAPI("dlopen", 2, (void **)&OriginalDlopen, HookedDlopen)) {
        NSLog(@"[GuestProcess] dyld hook failed");
        return 1;
    }
    int (*systemMain)(int, char *[]) = dlsym(RTLD_NEXT, "NSExtensionMain");
    return systemMain(argc, argv);
}
