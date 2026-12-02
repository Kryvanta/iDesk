#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// An iOS app running in a process of its own (the GuestProcess extension), shown in a desktop window.
///
/// Test path next to GuestRuntime (which loads apps into iDesk's own process): a crash only ends that app, quitting it
/// frees its memory, and apps can't disturb each other. The app's screen is a scene of the other process hosted in
/// `view` (FrontBoard scene hosting); pointer and keyboard go over a loopback socket.
@interface GuestProcess : NSObject

/// Whether this iDesk has the extension and the system has the scene-hosting API it needs (iOS 18+).
@property (class, nonatomic, readonly) BOOL isAvailable;

/// Starts the app at `bundlePath`. `completion` runs on the main queue with the running app, or an error.
+ (void)startBundleAtPath:(NSString *)bundlePath
                    screen:(UIScreen *)screen
                      size:(CGSize)size
                completion:(void (^)(GuestProcess *_Nullable process, NSError *_Nullable error))completion;

/// The app's screen; put it in a view and keep it at the app's size with `resize:`.
@property (nonatomic, readonly) UIView *view;
@property (nonatomic, readonly) pid_t pid;
@property (nonatomic, readonly) BOOL isRunning;
/// Runs on the main queue when the app's process ends (quit, crash, killed by iOS).
@property (nonatomic, copy, nullable) void (^onExit)(void);

- (void)resize:(CGSize)size;

/// Input, in points of the app's screen.
- (void)touchDownAt:(CGPoint)point;
- (void)touchMoveTo:(CGPoint)point;
- (void)touchUp;
- (void)scrollAt:(CGPoint)point dx:(CGFloat)dx dy:(CGFloat)dy;
- (void)zoomAt:(CGPoint)point scale:(CGFloat)scale;
- (void)insertText:(NSString *)text;
- (void)deleteBackward;

/// Ends the app's process (SIGTERM, then SIGKILL after 3 s).
- (void)terminate;

@end

NS_ASSUME_NONNULL_END
