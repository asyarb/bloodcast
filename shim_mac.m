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

int32_t bloodcast_is_dark(void) {
    @autoreleasepool {
        NSAppearanceName match = [NSApp.effectiveAppearance
            bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
        return [match isEqualToString:NSAppearanceNameDarkAqua] ? 1 : 0;
    }
}

// Finder's name for a file can differ from its file name: "FindMy.app" is "Find My". Composed, because
// that is how people type accents.
uint64_t bloodcast_display_name(const uint8_t *path, uint64_t path_len, uint8_t *out, uint64_t out_len) {
    @autoreleasepool {
        NSString *p = [[NSString alloc] initWithBytes:path length:path_len encoding:NSUTF8StringEncoding];
        if (!p) return 0;
        NSString *name = [NSFileManager.defaultManager displayNameAtPath:p].precomposedStringWithCanonicalMapping;
        NSData *utf8 = [name dataUsingEncoding:NSUTF8StringEncoding];
        if (utf8.length > out_len) return 0;
        memcpy(out, utf8.bytes, utf8.length);
        return utf8.length;
    }
}
