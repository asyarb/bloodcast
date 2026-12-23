// The macOS calls Blood's packages do not offer. Keep this file small.
#import <AppKit/AppKit.h>

// Blood's `ui` makes every program a regular app as it opens the first window, which shows a Dock
// icon until the program can hide it again. This class refuses, so no icon ever appears.
@interface BloodcastApplication : NSApplication
@end

@implementation BloodcastApplication
- (BOOL)setActivationPolicy:(NSApplicationActivationPolicy)policy {
    (void)policy;
    return [super setActivationPolicy:NSApplicationActivationPolicyAccessory];
}
@end

// Must run on the main thread before `ui` opens a window: the first class to be asked for the shared
// application is the one AppKit creates. Returns 1 if that was this one.
int32_t bloodcast_start_as_accessory(void) {
    @autoreleasepool {
        return [[BloodcastApplication sharedApplication] isKindOfClass:[BloodcastApplication class]] ? 1 : 0;
    }
}

// macOS scales a panel in for about a quarter of a second and fades it out as slowly. Turns that off
// for every window open now, so showing and hiding take effect at once.
void bloodcast_stop_window_animations(void) {
    @autoreleasepool {
        for (NSWindow *window in NSApp.windows) window.animationBehavior = NSWindowAnimationBehaviorNone;
    }
}
