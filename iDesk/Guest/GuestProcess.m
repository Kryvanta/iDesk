#import "GuestProcess.h"
#import "GuestShims.h"
#import <objc/runtime.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <netinet/tcp.h>
#import <signal.h>

// Private scene-hosting API: NSExtension
// starts the process, RunningBoard names it, FrontBoard hosts its scene.
@interface NSObject (iDeskGuestProcess)
+ (instancetype)extensionWithIdentifier:(NSString *)identifier error:(NSError **)error;
- (void)beginExtensionRequestWithInputItems:(NSArray *)items completion:(void (^)(NSUUID *identifier))completion;
- (pid_t)pidForRequestIdentifier:(NSUUID *)identifier;
- (void)setRequestCancellationBlock:(void (^)(NSUUID *identifier, NSError *error))block;
- (void)setRequestInterruptionBlock:(void (^)(NSUUID *identifier))block;
- (void)setPreferredLanguages:(NSArray *)languages;
- (void)_kill:(int)signal;

+ (instancetype)predicateMatchingIdentifier:(NSNumber *)pid;
+ (instancetype)handleForPredicate:(id)predicate error:(NSError **)error;
- (audit_token_t)auditToken;
+ (instancetype)sharedInstance;
- (void)registerProcessForAuditToken:(audit_token_t)token;
+ (instancetype)specification;

- (instancetype)initWithProcessIdentity:(id)identity;
- (void)setSceneSpecification:(id)specification;
- (void)setAdditionalExtensions:(NSOrderedSet *)extensions;
- (instancetype)initWithAdvancedConfiguration:(id)configuration;
- (UIViewController *)sceneViewController;
- (void)invalidate;
- (id)scene;
- (void)configureParameters:(void (^)(id parameters))block;
- (void)updateSettingsWithBlock:(void (^)(id settings))block;
- (void)updateClientSettingsWithBlock:(void (^)(id settings))block;
- (void)setFrame:(CGRect)frame;
- (void)setForeground:(BOOL)foreground;
- (void)setLevel:(double)level;
- (void)setCanShowAlerts:(BOOL)canShow;
- (void)setStatusBarDisabled:(BOOL)disabled;
- (void)setPersistenceIdentifier:(NSString *)identifier;
- (void)setDisplayConfiguration:(id)configuration;
- (id)displayConfiguration;
- (void)setInterfaceOrientation:(UIInterfaceOrientation)orientation;
- (void)setDeviceOrientation:(UIDeviceOrientation)orientation;
@end

static NSError *ProcessError(NSString *message) {
    return [NSError errorWithDomain:@"iDesk.GuestProcess" code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

/// The extension's bundle ID as installed (a signing app may have changed iDesk's).
static NSString *ExtensionIdentifier(void) {
    NSURL *appex = [GuestShimsHostBundle().builtInPlugInsURL URLByAppendingPathComponent:@"GuestProcess.appex"];
    return [NSBundle bundleWithURL:appex].bundleIdentifier;
}

/// A free loopback port for the app's input server.
static int FreePort(void) {
    int s = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in addr = { .sin_len = sizeof addr, .sin_family = AF_INET, .sin_port = 0 };
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    socklen_t len = sizeof addr;
    int port = 0;
    if (bind(s, (struct sockaddr *)&addr, sizeof addr) == 0 && getsockname(s, (struct sockaddr *)&addr, &len) == 0) {
        port = ntohs(addr.sin_port);
    }
    close(s);
    return port;
}

@interface GuestProcess ()
@property (nonatomic) id extension;
@property (nonatomic) NSUUID *request;
@property (nonatomic) id hosting;
@property (nonatomic) id presenter;
@property (nonatomic) UIView *view;
@property (nonatomic) pid_t pid;
@property (nonatomic) int port;
@property (nonatomic) int socket;
@property (nonatomic) dispatch_queue_t inputQueue;
@property (nonatomic) NSMutableArray<NSString *> *unsent;
@property (nonatomic) NSTimer *watch;
@property BOOL ended;
@end

@implementation GuestProcess

+ (BOOL)isAvailable {
    if (@available(iOS 18.0, *)) {
        return ExtensionIdentifier() != nil && NSClassFromString(@"_UISceneHostingController") != nil;
    }
    return NO;
}

+ (void)startBundleAtPath:(NSString *)bundlePath screen:(UIScreen *)screen size:(CGSize)size
               completion:(void (^)(GuestProcess *, NSError *))completion {
    if (!self.isAvailable) {
        completion(nil, ProcessError(NSLocalizedString(@"Separate processes need iOS 18 or later, and an iDesk that still has its extension (keep extensions when signing).", nil)));
        return;
    }
    NSError *error = nil;
    id extension = [NSClassFromString(@"NSExtension") extensionWithIdentifier:ExtensionIdentifier() error:&error];
    if (!extension) {
        completion(nil, error ?: ProcessError(@"NSExtension not found"));
        return;
    }
    [extension setPreferredLanguages:@[]];
    GuestProcess *process = [GuestProcess new];
    process.extension = extension;
    process.port = FreePort();
    process.socket = -1;
    process.inputQueue = dispatch_queue_create("iDesk.GuestProcess.input", DISPATCH_QUEUE_SERIAL);
    process.unsent = [NSMutableArray array];

    __weak GuestProcess *weak = process;
    [extension setRequestCancellationBlock:^(NSUUID *identifier, NSError *cancelError) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weak ended:@"cancelled"]; });
    }];
    [extension setRequestInterruptionBlock:^(NSUUID *identifier) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weak ended:@"interrupted"]; });
    }];
    NSExtensionItem *item = [NSExtensionItem new];
    item.userInfo = @{@"bundlePath": bundlePath, @"port": @(process.port)};
    [extension beginExtensionRequestWithInputItems:@[item] completion:^(NSUUID *identifier) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!identifier) {
                completion(nil, ProcessError(NSLocalizedString(@"The app's process did not start.", nil)));
                return;
            }
            process.request = identifier;
            process.pid = [extension pidForRequestIdentifier:identifier];
            NSLog(@"[iDesk] %@ runs in process %d", bundlePath.lastPathComponent, process.pid);
            NSError *hostError = nil;
            if (@available(iOS 18.0, *)) hostError = [process hostSceneOn:screen size:size];
            if (hostError) {
                [process terminate];
                completion(nil, hostError);
                return;
            }
            [process startWatching];
            completion(process, nil);
        });
    }];
}

- (NSError *)hostSceneOn:(UIScreen *)screen size:(CGSize)size API_AVAILABLE(ios(18.0)) {
    id predicate = [NSClassFromString(@"RBSProcessPredicate") predicateMatchingIdentifier:@(self.pid)];
    id handle = [NSClassFromString(@"RBSProcessHandle") handleForPredicate:predicate error:nil];
    if (!handle) return ProcessError(@"RunningBoard does not know the app's process");
    [[NSClassFromString(@"FBProcessManager") sharedInstance] registerProcessForAuditToken:[handle auditToken]];

    id configuration = [[NSClassFromString(@"_UISceneHostingControllerAdvancedConfiguration") alloc] initWithProcessIdentity:[handle valueForKey:@"identity"]];
    [configuration setSceneSpecification:[NSClassFromString(@"UIApplicationSceneSpecification") specification]];
    if (@available(iOS 27.0, *)) {} else {
        Class deferring = NSClassFromString(@"_UISceneHostingEventDeferringExtension");
        if (deferring) [configuration setAdditionalExtensions:[NSOrderedSet orderedSetWithObject:deferring]];
    }
    self.hosting = [[NSClassFromString(@"_UISceneHostingController") alloc] initWithAdvancedConfiguration:configuration];
    UIViewController *controller = [self.hosting sceneViewController];
    self.view = controller.view;
    if (!self.view) return ProcessError(@"No scene view");
    @try {
        self.presenter = [self.view valueForKey:@"_scenePresenter"];
    } @catch (NSException *exception) {
        return ProcessError(@"No scene presenter");
    }
    id displayConfiguration = [screen respondsToSelector:@selector(displayConfiguration)] ? [screen displayConfiguration] : nil;
    NSString *persistence = NSUUID.UUID.UUIDString;
    [[self.presenter scene] configureParameters:^(id parameters) {
        [parameters updateSettingsWithBlock:^(id settings) {
            [settings setCanShowAlerts:YES];
            if (displayConfiguration) [settings setDisplayConfiguration:displayConfiguration];
            [settings setForeground:YES];
            [settings setLevel:1];
            [settings setPersistenceIdentifier:persistence];
            [settings setStatusBarDisabled:YES];
            [settings setFrame:CGRectMake(0, 0, size.width, size.height)];
            [settings setInterfaceOrientation:UIInterfaceOrientationPortrait];
        }];
        [parameters updateClientSettingsWithBlock:^(id settings) {
            [settings setInterfaceOrientation:UIInterfaceOrientationPortrait];
        }];
    }];
    self.view.frame = CGRectMake(0, 0, size.width, size.height);
    return nil;
}

- (void)resize:(CGSize)size {
    if (!self.presenter || size.width < 1 || size.height < 1) return;
    [[self.presenter scene] updateSettingsWithBlock:^(id settings) {
        [settings setFrame:CGRectMake(0, 0, size.width, size.height)];
    }];
    self.view.frame = CGRectMake(0, 0, size.width, size.height);
}

- (void)startWatching {
    __weak GuestProcess *weak = self;
    self.watch = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        GuestProcess *process = weak;
        if (!process) { [timer invalidate]; return; }
        if (process.pid > 0 && kill(process.pid, 0) != 0) [process ended:@"gone"];
    }];
}

- (void)ended:(NSString *)why {
    if (self.ended) return;
    self.ended = YES;
    NSLog(@"[iDesk] process %d ended (%@)", self.pid, why);
    [self.watch invalidate];
    [self.hosting invalidate];
    self.hosting = nil;
    self.presenter = nil;
    dispatch_async(self.inputQueue, ^{
        if (self.socket >= 0) {
            close(self.socket);
            self.socket = -1;
        }
        [self.unsent removeAllObjects];
    });
    if (self.onExit) self.onExit();
}

- (void)terminate {
    if (self.ended) return;
    id extension = self.extension;
    pid_t pid = self.pid;
    [extension _kill:SIGTERM];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (pid > 0 && kill(pid, 0) == 0) [extension _kill:SIGKILL];
    });
    [self ended:@"terminated"];
}

#pragma mark Input

/// Sends one line to the app's input server, connecting first (the app may still be starting: lines wait).
- (void)send:(NSString *)line {
    if (self.ended) return;
    NSData *data = [[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
    dispatch_async(self.inputQueue, ^{
        if (self.ended) return;
        if (self.socket < 0 && ![self connect]) {
            [self.unsent addObject:line];
            if (self.unsent.count > 50) [self.unsent removeObjectAtIndex:0];
            return;
        }
        for (NSString *old in self.unsent) {
            NSData *d = [[old stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
            write(self.socket, d.bytes, d.length);
        }
        [self.unsent removeAllObjects];
        if (write(self.socket, data.bytes, data.length) < 0) {
            close(self.socket);
            self.socket = -1;
        }
    });
}

- (BOOL)connect {
    int s = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in addr = { .sin_len = sizeof addr, .sin_family = AF_INET, .sin_port = htons(self.port) };
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (connect(s, (struct sockaddr *)&addr, sizeof addr) != 0) { close(s); return NO; }
    int yes = 1;
    setsockopt(s, IPPROTO_TCP, TCP_NODELAY, &yes, sizeof yes);
    setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof yes);
    self.socket = s;
    return YES;
}

- (void)touchDownAt:(CGPoint)p { [self send:[NSString stringWithFormat:@"down %.1f %.1f", p.x, p.y]]; }
- (void)touchMoveTo:(CGPoint)p { [self send:[NSString stringWithFormat:@"move %.1f %.1f", p.x, p.y]]; }
- (void)touchUp { [self send:@"up"]; }
- (void)scrollAt:(CGPoint)p dx:(CGFloat)dx dy:(CGFloat)dy {
    [self send:[NSString stringWithFormat:@"scroll %.1f %.1f %.2f %.2f", p.x, p.y, dx, dy]];
}
- (void)zoomAt:(CGPoint)p scale:(CGFloat)scale { [self send:[NSString stringWithFormat:@"zoom %.1f %.1f %.4f", p.x, p.y, scale]]; }
- (void)insertText:(NSString *)text {
    NSString *encoded = [[text dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
    [self send:[@"text " stringByAppendingString:encoded]];
}
- (void)deleteBackward { [self send:@"delete"]; }

@end
