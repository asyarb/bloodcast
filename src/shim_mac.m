#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <CoreServices/CoreServices.h>
#import <IOKit/pwr_mgt/IOPMLib.h>
#import <Security/Security.h>
#import <ServiceManagement/ServiceManagement.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <signal.h>
#include <stdatomic.h>
#include <libproc.h>
#include <sys/attr.h>
#include <sys/mount.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/vnode.h>
#include <sys/xattr.h>

#define countof(array) (sizeof(array) / sizeof *(array))

typedef enum : char {
    REPORT_QUIT = 'q',
    REPORT_OPENED_AGAIN = 'o',
    REPORT_OPEN_PANEL = 'p',
    REPORT_SHORTCUTS_MAY_HAVE_CHANGED = 's',
    REPORT_KEY_RECORDED = 'k',
    REPORT_FOLDER_CHOSEN = 'f',
    REPORT_UPDATE_ANSWERED = 'u',
    REPORT_UPDATE_NOT_INSTALLED = 'i',
} Report;

static int mainLoop = -1;
static bool main_loop_listens(void) { return mainLoop >= 0; }
static void report(Report what) { if (main_loop_listens()) (void)write(mainLoop, &what, sizeof what); }

typedef struct __attribute__((packed)) {
    uint16_t key;
    uint32_t carbonModifiers;
} ShortcutRecord;
_Static_assert(sizeof(ShortcutRecord) == 6, "keys.read_system reads 6 bytes");

static bool recordingShortcut;
static ShortcutRecord recordedShortcut;
static NSString *chosenFolder;

static uint32_t carbon_modifiers(NSEventModifierFlags held) {
    return (held & NSEventModifierFlagCommand ? cmdKey : 0) | (held & NSEventModifierFlagShift ? shiftKey : 0) |
           (held & NSEventModifierFlagOption ? optionKey : 0) | (held & NSEventModifierFlagControl ? controlKey : 0);
}

static NSString *composed_as_people_type_accents(NSString *text) { return text.precomposedStringWithCanonicalMapping; }

static NSString *text_from(const uint8_t *utf8, uint64_t length) {
    return [[NSString alloc] initWithBytes:utf8 length:length encoding:NSUTF8StringEncoding];
}

static uint64_t put_text(NSString *text, uint8_t *out, uint64_t out_len) {
    NSData *utf8 = [text dataUsingEncoding:NSUTF8StringEncoding];
    if (utf8.length > out_len) return 0;
    memcpy(out, utf8.bytes, utf8.length);
    return utf8.length;
}

@interface BloodcastApplication : NSApplication
@end

@implementation BloodcastApplication
- (BOOL)setActivationPolicy:(NSApplicationActivationPolicy)regularPolicyWithDockIconFromUi {
    (void)regularPolicyWithDockIconFromUi;
    return [super setActivationPolicy:NSApplicationActivationPolicyAccessory];
}
- (void)agreeToQuitSoThatLogoutGoesOn { report(REPORT_QUIT); }
- (void)terminate:(id)sender {
    if (main_loop_listens()) [self agreeToQuitSoThatLogoutGoesOn];
    else [super terminate:sender];
}
- (void)quitEvent:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply {
    (void)event, (void)reply;
    [self agreeToQuitSoThatLogoutGoesOn];
}
- (void)reopenEvent:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply {
    (void)event, (void)reply;
    report(REPORT_OPENED_AGAIN);
}
- (void)openPanel:(id)sender { (void)sender, report(REPORT_OPEN_PANEL); }
- (void)openSettings:(id)sender { (void)sender, report(REPORT_OPENED_AGAIN); }
- (void)appWentBack:(NSNotification *)note {
    NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
    if ([app.bundleIdentifier isEqualToString:@"com.apple.systempreferences"]) report(REPORT_SHORTCUTS_MAY_HAVE_CHANGED);
}
- (NSEvent *)nextEventMatchingMask:(NSEventMask)mask untilDate:(NSDate *)until inMode:(NSRunLoopMode)mode dequeue:(BOOL)dequeue {
    NSEvent *event = [super nextEventMatchingMask:mask untilDate:until inMode:mode dequeue:dequeue];
    while (recordingShortcut && dequeue && event.type == NSEventTypeKeyDown) {
        [self recordInsteadOfActing:event];
        event = [super nextEventMatchingMask:mask untilDate:NSDate.distantPast inMode:mode dequeue:dequeue];
    }
    return event;
}
- (void)recordInsteadOfActing:(NSEvent *)keyDown {
    if (keyDown.isARepeat) return;
    recordedShortcut = (ShortcutRecord){ keyDown.keyCode, carbon_modifiers(keyDown.modifierFlags) };
    report(REPORT_KEY_RECORDED);
}
@end

int32_t bloodcast_create_app_before_ui_does(void) {
    @autoreleasepool {
        NSApplication *firstOneAskedFor = [BloodcastApplication sharedApplication];
        return [firstOneAskedFor isKindOfClass:[BloodcastApplication class]] ? 1 : 0;
    }
}

void bloodcast_stop_animating_open_windows(void) {
    @autoreleasepool {
        for (NSWindow *window in NSApp.windows) window.animationBehavior = NSWindowAnimationBehaviorNone;
    }
}

void bloodcast_look_up_keyboard_languages_before_first_key(void) {
    TISInputSourceRef keyboard = TISCopyCurrentKeyboardInputSource();
    if (!keyboard) return;
    (void)TISGetInputSourceProperty(keyboard, kTISPropertyInputSourceLanguages);
    CFRelease(keyboard);
}

enum { SHOW_YOURSELF = SIGUSR1, YOUR_UPDATE_HAS_STARTED = SIGUSR2 };

static void survive_other_copies_until_main_loop_listens(void) {
    signal(SHOW_YOURSELF, SIG_IGN);
    signal(YOUR_UPDATE_HAS_STARTED, SIG_IGN);
}

static NSString *const AFTER_UPDATE = @"--after-update";
static const uint64_t LONGER_THAN_QUITTING_TAKES = 15 * NSEC_PER_SEC;

int32_t bloodcast_was_started_by_update(void) {
    @autoreleasepool { return [NSProcessInfo.processInfo.arguments containsObject:AFTER_UPDATE] ? 1 : 0; }
}

static int open_lock_kept_until_exit(NSString *folder) {
    [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES
                                             attributes:@{ NSFilePosixPermissions : @0700 } error:NULL];
    return open([folder stringByAppendingPathComponent:@"running.lock"].fileSystemRepresentation,
                O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0600);
}

static struct flock whole_file(void) { return (struct flock){ .l_type = F_WRLCK, .l_whence = SEEK_SET }; }

int32_t bloodcast_is_only_copy_or_show_the_other(const uint8_t *dir, uint64_t dir_len) {
    survive_other_copies_until_main_loop_listens();
    @autoreleasepool {
        NSString *folder = text_from(dir, dir_len);
        int lock = folder ? open_lock_kept_until_exit(folder) : -1;
        bool replacesTheOther = bloodcast_was_started_by_update();
        bool hasToldTheOther = false;
        uint64_t started = clock_gettime_nsec_np(CLOCK_MONOTONIC);
        while (lock >= 0) {
            struct flock mine = whole_file(), holder = whole_file();
            if (fcntl(lock, F_SETLK, &mine) == 0) return 1;
            bool anotherHoldsIt = errno == EAGAIN || errno == EACCES;
            if (!anotherHoldsIt || fcntl(lock, F_GETLK, &holder) != 0) break;
            if (holder.l_type == F_UNLCK) continue;
            bool holderIsOneProcess = holder.l_pid > 1;
            if (!replacesTheOther) {
                if (holderIsOneProcess) kill(holder.l_pid, SHOW_YOURSELF);
                return 0;
            }
            if (holderIsOneProcess && !hasToldTheOther) kill(holder.l_pid, YOUR_UPDATE_HAS_STARTED);
            hasToldTheOther = true;
            if (clock_gettime_nsec_np(CLOCK_MONOTONIC) - started > LONGER_THAN_QUITTING_TAKES) return 0;
            usleep(20000);
        }
        return 1;
    }
}

static NSImage *menu_bar_glyph(void) {
    NSImage *glyph = [NSImage imageWithSize:NSMakeSize(18, 18) flipped:YES drawingHandler:^BOOL(NSRect bounds) {
        (void)bounds;
        NSBezierPath *bar = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1, 2, 16, 7) xRadius:3.5 yRadius:3.5];
        NSRect caretHole = NSMakeRect(4, 3.5, 2, 4);
        [bar appendBezierPathWithRoundedRect:caretHole xRadius:1 yRadius:1];
        bar.windingRule = NSWindingRuleEvenOdd;
        [bar fill];
        NSBezierPath *drop = [NSBezierPath bezierPath];
        [drop moveToPoint:NSMakePoint(12, 10)];
        [drop curveToPoint:NSMakePoint(12.7, 10.58) controlPoint1:NSMakePoint(12.3, 10) controlPoint2:NSMakePoint(12.5, 10.25)];
        [drop curveToPoint:NSMakePoint(14, 13.9) controlPoint1:NSMakePoint(13.35, 11.65) controlPoint2:NSMakePoint(14, 12.7)];
        [drop appendBezierPathWithArcWithCenter:NSMakePoint(12, 13.9) radius:2 startAngle:0 endAngle:180];
        [drop curveToPoint:NSMakePoint(11.3, 10.58) controlPoint1:NSMakePoint(10, 12.7) controlPoint2:NSMakePoint(10.65, 11.65)];
        [drop curveToPoint:NSMakePoint(12, 10) controlPoint1:NSMakePoint(11.5, 10.25) controlPoint2:NSMakePoint(11.7, 10)];
        [drop fill];
        return YES;
    }];
    glyph.template = YES;
    glyph.accessibilityDescription = @"Bloodcast";
    return glyph;
}

// `ui.desktop` has no menu bar icons: https://github.com/anomalyco/blood/issues/169
static NSStatusItem *menuBarItem;
static NSMenu *menuBarMenu;

static void make_menu_bar_menu(void) {
    NSMenu *menu = [NSMenu new];
    [menu addItemWithTitle:@"Open Bloodcast" action:@selector(openPanel:) keyEquivalent:@""];
    [menu addItemWithTitle:@"Settings…" action:@selector(openSettings:) keyEquivalent:@","];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"Quit Bloodcast" action:@selector(terminate:) keyEquivalent:@"q"];
    for (NSMenuItem *item in menu.itemArray) item.target = NSApp;
    menuBarMenu = menu;
}

void bloodcast_show_menu_bar_icon(int32_t on) {
    @autoreleasepool {
        if (menuBarItem) [NSStatusBar.systemStatusBar removeStatusItem:menuBarItem];
        menuBarItem = nil;
        if (!on) return;
        menuBarItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
        menuBarItem.button.image = menu_bar_glyph();
        menuBarItem.menu = menuBarMenu;
    }
}

enum { UPDATE_ITEM_TAG = 1 };

void bloodcast_offer_update_in_menu(const uint8_t *title, uint64_t title_len) {
    @autoreleasepool {
        NSMenu *menu = menuBarMenu;
        for (NSMenuItem *old; (old = [menu itemWithTag:UPDATE_ITEM_TAG]);) [menu removeItem:old];
        if (title_len == 0) return;
        NSMenuItem *update = [[NSMenuItem alloc] initWithTitle:text_from(title, title_len) action:@selector(openSettings:) keyEquivalent:@""];
        update.target = NSApp;
        NSMenuItem *line = NSMenuItem.separatorItem;
        update.tag = line.tag = UPDATE_ITEM_TAG;
        [menu insertItem:update atIndex:0];
        [menu insertItem:line atIndex:1];
    }
}

static void make_quit_items_of_ui_agree(void) {
    for (NSMenuItem *item in NSApp.mainMenu.itemArray.firstObject.submenu.itemArray) {
        if (![item.keyEquivalent isEqualToString:@"q"]) continue;
        item.target = NSApp;
        item.action = @selector(terminate:);
    }
}

void bloodcast_report_to_once_window_is_open(int32_t fd) {
    @autoreleasepool {
        mainLoop = fd;
        NSAppleEventManager *events = NSAppleEventManager.sharedAppleEventManager;
        [events setEventHandler:NSApp andSelector:@selector(quitEvent:reply:) forEventClass:kCoreEventClass andEventID:kAEQuitApplication];
        [events setEventHandler:NSApp andSelector:@selector(reopenEvent:reply:) forEventClass:kCoreEventClass andEventID:kAEReopenApplication];
        make_quit_items_of_ui_agree();
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:NSApp selector:@selector(appWentBack:)
                                                               name:NSWorkspaceDidDeactivateApplicationNotification object:nil];
        // `ui.app` does not notice a second launch: https://github.com/anomalyco/blood/issues/355
        static dispatch_source_t secondCopy;
        secondCopy = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SHOW_YOURSELF, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(secondCopy, ^{ report(REPORT_OPENED_AGAIN); });
        dispatch_resume(secondCopy);
        make_menu_bar_menu();
    }
}

uint64_t bloodcast_enabled_system_shortcuts(uint8_t *out, uint64_t out_len) {
    @autoreleasepool {
        CFArrayRef copied = NULL;
        if (CopySymbolicHotKeys(&copied) != noErr || !copied) return 0;
        uint64_t used = 0;
        for (NSDictionary *entry in (NSArray *)CFBridgingRelease(copied)) {
            if (![entry[(__bridge NSString *)kHISymbolicHotKeyEnabled] boolValue]) continue;
            ShortcutRecord shortcut = { [entry[(__bridge NSString *)kHISymbolicHotKeyCode] unsignedShortValue],
                                        [entry[(__bridge NSString *)kHISymbolicHotKeyModifiers] unsignedIntValue] };
            if (used + sizeof shortcut > out_len) break;
            memcpy(out + used, &shortcut, sizeof shortcut);
            used += sizeof shortcut;
        }
        return used;
    }
}

void bloodcast_record_keys(int32_t on) { recordingShortcut = on != 0; }

void bloodcast_recorded_key(uint8_t *out, uint64_t out_len) {
    if (out_len >= sizeof recordedShortcut) memcpy(out, &recordedShortcut, sizeof recordedShortcut);
}

uint64_t bloodcast_capital_on_key(uint32_t key, uint8_t *out, uint64_t out_len) {
    @autoreleasepool {
        TISInputSourceRef source = TISCopyCurrentKeyboardLayoutInputSource();
        if (!source) return 0;
        CFDataRef layout = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData);
        const UInt32 noModifiers = 0;
        UInt32 dead = 0;
        UniChar typed[8];
        UniCharCount count = 0;
        OSStatus status = !layout ? paramErr
            : UCKeyTranslate((const UCKeyboardLayout *)CFDataGetBytePtr(layout), (UInt16)key, kUCKeyActionDisplay, noModifiers,
                             LMGetKbdType(), kUCKeyTranslateNoDeadKeysMask, &dead, 8, &count, typed);
        CFRelease(source);
        bool typesNothingVisible = count == 0 || typed[0] <= ' ';
        if (status != noErr || typesNothingVisible) return 0;
        return put_text([NSString stringWithCharacters:typed length:count].uppercaseString, out, out_len);
    }
}

static NSWindow *settings_window(void) {
    for (NSWindow *window in NSApp.windows)
        if ((window.styleMask & NSWindowStyleMaskTitled) && ![window isKindOfClass:[NSPanel class]]) return window;
    return nil;
}

static void bring_forward_even_from_the_background(NSWindow *window) {
    [NSApp activateIgnoringOtherApps:YES];
    [window makeKeyAndOrderFront:nil];
    [window orderFrontRegardless];
}

void bloodcast_raise_settings(void) {
    @autoreleasepool {
        NSWindow *window = settings_window();
        window.titleVisibility = NSWindowTitleVisible;
        window.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace | NSWindowCollectionBehaviorFullScreenNone;
        if (window.miniaturized) [window deminiaturize:nil];
        bring_forward_even_from_the_background(window);
    }
}

static NSString *real_path_not_shortened_by_panel(NSURL *chosen) {
    char real[PATH_MAX];
    return realpath(chosen.fileSystemRepresentation, real) ? @(real) : chosen.path;
}

void bloodcast_choose_folder_to_leave_out(const uint8_t *start, uint64_t start_len) {
    @autoreleasepool {
        NSWindow *window = settings_window();
        if (!window || window.attachedSheet) return;
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.canChooseFiles = NO;
        panel.canChooseDirectories = YES;
        panel.message = @"Bloodcast will no longer find this folder or anything inside it.";
        panel.prompt = @"Leave Out";
        NSString *first = text_from(start, start_len);
        if (first) panel.directoryURL = [NSURL fileURLWithPath:first isDirectory:YES];
        [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse answer) {
            if (answer != NSModalResponseOK || !panel.URL.path) return;
            chosenFolder = composed_as_people_type_accents(real_path_not_shortened_by_panel(panel.URL));
            report(REPORT_FOLDER_CHOSEN);
        }];
    }
}

uint64_t bloodcast_chosen_folder(uint8_t *out, uint64_t out_len) {
    @autoreleasepool { return chosenFolder ? put_text(chosenFolder, out, out_len) : 0; }
}

typedef enum : int32_t {
    LOGIN_NOT_AN_APP = -2,
    LOGIN_NOT_IN_APPLICATIONS_FOLDER = -1,
    LOGIN_OFF = 0,
    LOGIN_ON = 1,
    LOGIN_WAITS_FOR_USER_APPROVAL = 2,
} LoginState;

static bool is_in_applications_folder(NSString *path) {
    NSString *own = [NSHomeDirectory() stringByAppendingString:@"/Applications/"];
    return [path hasPrefix:@"/Applications/"] || [path hasPrefix:own];
}

int32_t bloodcast_login_state(void) {
    @autoreleasepool {
        NSBundle *app = NSBundle.mainBundle;
        if (!app.bundleIdentifier || ![app.bundlePath.pathExtension isEqualToString:@"app"]) return LOGIN_NOT_AN_APP;
        switch (SMAppService.mainAppService.status) {
            case SMAppServiceStatusEnabled: return LOGIN_ON;
            case SMAppServiceStatusRequiresApproval: return LOGIN_WAITS_FOR_USER_APPROVAL;
            default: return is_in_applications_folder(app.bundlePath) ? LOGIN_OFF : LOGIN_NOT_IN_APPLICATIONS_FOLDER;
        }
    }
}

uint64_t bloodcast_set_login_or_explain(int32_t on, uint8_t *out, uint64_t out_len) {
    @autoreleasepool {
        NSError *error = nil;
        SMAppService *app = SMAppService.mainAppService;
        if (on ? [app registerAndReturnError:&error] : [app unregisterAndReturnError:&error]) return 0;
        bool onlyWaitsForApproval = on && app.status == SMAppServiceStatusRequiresApproval;
        if (onlyWaitsForApproval) return 0;
        return put_text(error.localizedDescription ?: @"macOS gave no reason.", out, out_len);
    }
}

static void open_system_settings(NSString *page) {
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:[@"x-apple.systempreferences:" stringByAppendingString:page]]];
}

typedef enum : int32_t {
    VISIT_KEYBOARD = 0,
    VISIT_FILES_AND_FOLDERS = 1,
    VISIT_PASTE_FROM_OTHER_APPS = 2,
    VISIT_LOGIN_ITEMS = 3,
} SettingsPage;

void bloodcast_visit(int32_t page) {
    @autoreleasepool {
        switch ((SettingsPage)page) {
            case VISIT_KEYBOARD: open_system_settings(@"com.apple.Keyboard-Settings.extension"); break;
            case VISIT_FILES_AND_FOLDERS: open_system_settings(@"com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders"); break;
            case VISIT_PASTE_FROM_OTHER_APPS: open_system_settings(@"com.apple.settings.PrivacySecurity.extension?Privacy_Pasteboard"); break;
            case VISIT_LOGIN_ITEMS: [SMAppService openSystemSettingsLoginItems]; break;
        }
    }
}

int32_t bloodcast_is_dark(void) {
    @autoreleasepool {
        NSAppearanceName match = [NSApp.effectiveAppearance
            bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
        return [match isEqualToString:NSAppearanceNameDarkAqua] ? 1 : 0;
    }
}

uint64_t bloodcast_finder_name(const uint8_t *path, uint64_t path_len, uint8_t *out, uint64_t out_len) {
    @autoreleasepool {
        NSString *p = text_from(path, path_len);
        return p ? put_text(composed_as_people_type_accents([NSFileManager.defaultManager displayNameAtPath:p]), out, out_len) : 0;
    }
}

typedef enum : uint8_t { LISTED_FILE = 0, LISTED_FOLDER = 1, LISTED_FOLDER_ON_ANOTHER_DISK = 2 } ListedKind;

typedef struct __attribute__((packed)) {
    ListedKind kind;
    uint8_t hidden;
    uint32_t changedSince1970;
    uint32_t lowHalfOfNode;
    uint16_t nameLength;
} ListedItem;
_Static_assert(sizeof(ListedItem) == 12, "files.RECORD is 12 bytes, followed by the name");

static void never_download_folders_from_icloud_to_list_them(void) {
    static _Thread_local bool prepared;
    if (prepared) return;
    setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF);
    prepared = true;
}

static bool is_ascii(const char *text) {
    while (*text) if ((uint8_t)*text++ >= 128) return false;
    return true;
}

// `std.sys.Fs.list` gives no dates and no node numbers: https://github.com/anomalyco/blood/issues/1205
int64_t bloodcast_list_folder(const uint8_t *path, uint64_t path_len, uint8_t *out, uint64_t out_len) {
    never_download_folders_from_icloud_to_list_them();
    char name[PATH_MAX];
    if (path_len >= sizeof name) return -ENAMETOOLONG;
    memcpy(name, path, path_len);
    name[path_len] = 0;
    int fd = open(name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return -errno;

    struct attrlist wanted = {
        .bitmapcount = ATTR_BIT_MAP_COUNT,
        .commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_NAME | ATTR_CMN_OBJTYPE | ATTR_CMN_MODTIME | ATTR_CMN_FLAGS |
                      ATTR_CMN_FILEID | ATTR_CMN_ERROR,
        .dirattr = ATTR_DIR_MOUNTSTATUS,
    };
    _Alignas(8) char buffer[65536];
    uint64_t used = 0;
    int64_t result = 0;
    for (;;) {
        int count = getattrlistbulk(fd, &wanted, buffer, sizeof buffer, 0);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) {
            result = count < 0 ? -errno : (int64_t)used;
            break;
        }
        const char *record = buffer;
        for (int i = 0; i < count; i++) {
            const char *at = record;
            uint32_t length;
            memcpy(&length, at, 4);
            at += 4;
            record += length;
            attribute_set_t has;
            memcpy(&has, at, sizeof has);
            at += sizeof has;
            uint32_t error = 0, type = 0, flags = 0, mount = 0;
            struct timespec changed = {0};
            uint64_t node = 0;
            if (has.commonattr & ATTR_CMN_ERROR) { memcpy(&error, at, 4); at += 4; }
            if (error || !(has.commonattr & ATTR_CMN_NAME)) continue;
            attrreference_t ref;
            memcpy(&ref, at, sizeof ref);
            const char *text = at + ref.attr_dataoffset;
            at += sizeof ref;
            if (has.commonattr & ATTR_CMN_OBJTYPE) { memcpy(&type, at, 4); at += 4; }
            if (has.commonattr & ATTR_CMN_MODTIME) { memcpy(&changed, at, sizeof changed); at += sizeof changed; }
            if (has.commonattr & ATTR_CMN_FLAGS) { memcpy(&flags, at, 4); at += 4; }
            if (has.commonattr & ATTR_CMN_FILEID) { memcpy(&node, at, 8); at += 8; }
            if (has.dirattr & ATTR_DIR_MOUNTSTATUS) memcpy(&mount, at, 4);
            if (type != VREG && type != VDIR && type != VLNK) continue;

            NSData *composed = nil;
            if (!is_ascii(text)) {
                @autoreleasepool {
                    composed = [composed_as_people_type_accents(@(text)) dataUsingEncoding:NSUTF8StringEncoding];
                }
            }
            ListedItem item = {
                .kind = type != VDIR ? LISTED_FILE : mount ? LISTED_FOLDER_ON_ANOTHER_DISK : LISTED_FOLDER,
                .hidden = (flags & UF_HIDDEN) != 0,
                .changedSince1970 = changed.tv_sec > 0 && changed.tv_sec < UINT32_MAX ? (uint32_t)changed.tv_sec : 0,
                .lowHalfOfNode = (uint32_t)node,
                .nameLength = (uint16_t)(composed ? composed.length : strlen(text)),
            };
            if (used + sizeof item + item.nameLength > out_len) {
                close(fd);
                return -ERANGE;
            }
            memcpy(out + used, &item, sizeof item);
            memcpy(out + used + sizeof item, composed ? composed.bytes : text, item.nameLength);
            used += sizeof item + item.nameLength;
        }
    }
    close(fd);
    return result;
}

static NSMutableDictionary<NSString *, NSNumber *> *changedFolders;
static NSCondition *watcherHasNews;
static NSString *watchedRoot;
static bool watcherIsWokenWithoutChange;
static const NSUInteger MOST_FOLDERS_BEFORE_LOOKING_AT_ALL = 5000;
static const CFTimeInterval GATHER_CHANGES_S = 0.5;

static bool is_in_hidden_folder(NSString *pathBelowRoot) {
    return [[pathBelowRoot substringFromIndex:watchedRoot.length] containsString:@"/."];
}

static void on_folder_events(ConstFSEventStreamRef stream, void *info, size_t count, void *paths,
                             const FSEventStreamEventFlags flags[], const FSEventStreamEventId ids[]) {
    (void)stream, (void)info, (void)ids;
    @autoreleasepool {
        [watcherHasNews lock];
        for (size_t i = 0; i < count; i++) {
            NSString *path = composed_as_people_type_accents(@(((char **)paths)[i]));
            while (path.length > 1 && [path hasSuffix:@"/"]) path = [path substringToIndex:path.length - 1];
            if (![path hasPrefix:watchedRoot]) path = watchedRoot;
            else if (is_in_hidden_folder(path)) continue;
            bool below = (flags[i] & kFSEventStreamEventFlagMustScanSubDirs) != 0;
            changedFolders[path] = @(below || changedFolders[path].boolValue);
        }
        if (changedFolders.count > MOST_FOLDERS_BEFORE_LOOKING_AT_ALL) {
            [changedFolders removeAllObjects];
            changedFolders[watchedRoot] = @YES;
        }
        if (changedFolders.count > 0) [watcherHasNews signal];
        [watcherHasNews unlock];
    }
}

int32_t bloodcast_watch_start_once(const uint8_t *real_root, uint64_t root_len) {
    @autoreleasepool {
        watchedRoot = text_from(real_root, root_len);
        if (!watchedRoot) return 0;
        changedFolders = [NSMutableDictionary new];
        watcherHasNews = [NSCondition new];
        const FSEventStreamCreateFlags reportFoldersNotFiles = kFSEventStreamCreateFlagNone;
        FSEventStreamRef stream = FSEventStreamCreate(NULL, on_folder_events, NULL, (__bridge CFArrayRef)@[ watchedRoot ],
                                                      kFSEventStreamEventIdSinceNow, GATHER_CHANGES_S, reportFoldersNotFiles);
        if (!stream) return 0;
        FSEventStreamSetExclusionPaths(stream, (__bridge CFArrayRef)@[ [watchedRoot stringByAppendingString:@"/Library"] ]);
        FSEventStreamSetDispatchQueue(stream, dispatch_queue_create("bloodcast.folders", DISPATCH_QUEUE_SERIAL));
        return FSEventStreamStart(stream) ? 1 : 0;
    }
}

void bloodcast_watch_wake(void) {
    [watcherHasNews lock];
    watcherIsWokenWithoutChange = true;
    [watcherHasNews signal];
    [watcherHasNews unlock];
}

typedef struct __attribute__((packed)) {
    uint8_t mayHaveChangedBelowToo;
    uint16_t pathLength;
} ChangedFolder;
_Static_assert(sizeof(ChangedFolder) == 3, "files.read_changed reads 3 bytes, followed by the path");

uint64_t bloodcast_watch_next(uint8_t *out, uint64_t out_len) {
    @autoreleasepool {
        uint64_t used = 0;
        [watcherHasNews lock];
        while (changedFolders.count == 0 && !watcherIsWokenWithoutChange) [watcherHasNews wait];
        watcherIsWokenWithoutChange = false;
        for (NSString *path in changedFolders.allKeys) {
            NSData *utf8 = [path dataUsingEncoding:NSUTF8StringEncoding];
            ChangedFolder folder = { changedFolders[path].boolValue, (uint16_t)utf8.length };
            bool leftForNextCall = used + sizeof folder + folder.pathLength > out_len;
            if (leftForNextCall) break;
            memcpy(out + used, &folder, sizeof folder);
            memcpy(out + used + sizeof folder, utf8.bytes, folder.pathLength);
            used += sizeof folder + folder.pathLength;
            [changedFolders removeObjectForKey:path];
        }
        [watcherHasNews unlock];
        return used;
    }
}

static PasteboardRef clipboardOfRecorderThread;

int64_t bloodcast_clip_count_on_any_thread(void) {
    @autoreleasepool { return NSPasteboard.generalPasteboard.changeCount; }
}

typedef enum : int32_t {
    CLIP_ACCESS_NOT_KNOWN_YET = -1,
    CLIP_ACCESS_ASKS_AT_FIRST_READ = 0,
    CLIP_ACCESS_ASKS_AT_EVERY_READ = 1,
    CLIP_ACCESS_ALLOWED = 2,
    CLIP_ACCESS_DENIED = 3,
} ClipAccess;

static ClipAccess clip_access_which_ends_the_program_off_the_main_thread(void) {
    NSCAssert(NSThread.isMainThread, @"AppKit traps here while macOS asks about the clipboard");
    if (@available(macOS 15.4, *)) {
        switch (NSPasteboard.generalPasteboard.accessBehavior) {
            case NSPasteboardAccessBehaviorDefault: return CLIP_ACCESS_ASKS_AT_FIRST_READ;
            case NSPasteboardAccessBehaviorAsk: return CLIP_ACCESS_ASKS_AT_EVERY_READ;
            case NSPasteboardAccessBehaviorAlwaysAllow: return CLIP_ACCESS_ALLOWED;
            case NSPasteboardAccessBehaviorAlwaysDeny: return CLIP_ACCESS_DENIED;
        }
    }
    return CLIP_ACCESS_ALLOWED;
}

int32_t bloodcast_clip_access_last_seen_by_main_thread(void) {
    static _Atomic int32_t seen = CLIP_ACCESS_NOT_KNOWN_YET;
    static atomic_bool looking;
    if (!atomic_exchange(&looking, true)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            atomic_store(&seen, clip_access_which_ends_the_program_off_the_main_thread());
            atomic_store(&looking, false);
        });
    }
    return atomic_load(&seen);
}

void bloodcast_clip_skip(void) {
    if (!clipboardOfRecorderThread && PasteboardCreate(kPasteboardClipboard, &clipboardOfRecorderThread) != noErr)
        clipboardOfRecorderThread = NULL;
    if (clipboardOfRecorderThread) PasteboardSynchronize(clipboardOfRecorderThread);
}

static bool is_private(CFArrayRef kinds) {
    static const CFStringRef markersOfNspasteboardOrgAndOlderApps[] = {
        CFSTR("org.nspasteboard.ConcealedType"), CFSTR("org.nspasteboard.TransientType"),
        CFSTR("org.nspasteboard.AutoGeneratedType"), CFSTR("com.agilebits.onepassword"),
        CFSTR("de.petermaurer.TransientPasteboardType"), CFSTR("com.typeit4me.clipping"),
        CFSTR("Pasteboard generator type"), CFSTR("net.antelle.keeweb"),
    };
    CFRange all = CFRangeMake(0, CFArrayGetCount(kinds));
    for (size_t i = 0; i < countof(markersOfNspasteboardOrgAndOlderApps); i++)
        if (CFArrayContainsValue(kinds, all, markersOfNspasteboardOrgAndOlderApps[i])) return true;
    return false;
}

typedef enum : int64_t {
    CLIP_NOTHING_TO_KEEP = 0,
    CLIP_TRY_AGAIN_LATER = -1,
    CLIP_TEXT_NOT_HANDED_OVER = -2,
} ClipOutcome;

typedef enum { TEXT_UTF8, TEXT_UTF16_LITTLE_ENDIAN, TEXT_UTF16_WITH_BYTE_ORDER_MARK, TEXT_WEB_ADDRESS } TextKind;

static const CFStringRef textKindsBestFirst[] = {
    [TEXT_UTF8] = CFSTR("public.utf8-plain-text"),
    [TEXT_UTF16_LITTLE_ENDIAN] = CFSTR("public.utf16-plain-text"),
    [TEXT_UTF16_WITH_BYTE_ORDER_MARK] = CFSTR("public.utf16-external-plain-text"),
    [TEXT_WEB_ADDRESS] = CFSTR("public.url"),
};

typedef struct {
    PasteboardItemID item;
    TextKind kind;
} ReadableItem;

static bool can_choose_items_without_reading_them(NSMutableArray<NSValue *> *chosen) {
    ItemCount count = 0;
    if (PasteboardGetItemCount(clipboardOfRecorderThread, &count) != noErr) return false;
    for (ItemCount i = 1; i <= count; i++) {
        ReadableItem readable;
        CFArrayRef copied = NULL;
        if (PasteboardGetItemIdentifier(clipboardOfRecorderThread, i, &readable.item) != noErr) return false;
        if (PasteboardCopyItemFlavors(clipboardOfRecorderThread, readable.item, &copied) != noErr || !copied) return false;
        NSArray *kinds = CFBridgingRelease(copied);
        if (is_private((__bridge CFArrayRef)kinds) || [kinds containsObject:@"public.file-url"]) {
            [chosen removeAllObjects];
            return true;
        }
        for (size_t k = 0; k < countof(textKindsBestFirst); k++) {
            if (![kinds containsObject:(__bridge NSString *)textKindsBestFirst[k]]) continue;
            readable.kind = (TextKind)k;
            [chosen addObject:[NSValue valueWithBytes:&readable objCType:@encode(ReadableItem)]];
            break;
        }
    }
    return true;
}

static NSData *utf8_from(NSData *bytes, TextKind kind) {
    if (kind == TEXT_UTF8 || kind == TEXT_WEB_ADDRESS) return bytes;
    NSStringEncoding wide = kind == TEXT_UTF16_LITTLE_ENDIAN ? NSUTF16LittleEndianStringEncoding : NSUTF16StringEncoding;
    return [[[NSString alloc] initWithData:bytes encoding:wide] dataUsingEncoding:NSUTF8StringEncoding];
}

static bool was_replaced_by_newer_copy(OSStatus status) { return status == badPasteboardSyncErr || status == badPasteboardItemErr; }

int64_t bloodcast_clip_read_may_wait_for_user(uint8_t *out, uint64_t out_len) {
    @autoreleasepool {
        if (!clipboardOfRecorderThread) return CLIP_TRY_AGAIN_LATER;
        bool newContentsArrived = PasteboardSynchronize(clipboardOfRecorderThread) & kPasteboardModified;
        if (!newContentsArrived) return CLIP_TRY_AGAIN_LATER;
        NSMutableArray<NSValue *> *chosen = [NSMutableArray new];
        if (!can_choose_items_without_reading_them(chosen)) return CLIP_TRY_AGAIN_LATER;
        uint64_t used = 0;
        for (NSValue *choice in chosen) {
            ReadableItem readable;
            [choice getValue:&readable size:sizeof readable];
            CFDataRef copied = NULL;
            OSStatus status = PasteboardCopyItemFlavorData(clipboardOfRecorderThread, readable.item, textKindsBestFirst[readable.kind], &copied);
            if (was_replaced_by_newer_copy(status)) return CLIP_TRY_AGAIN_LATER;
            if (status != noErr || !copied) return CLIP_TEXT_NOT_HANDED_OVER;
            NSData *utf8 = utf8_from(CFBridgingRelease(copied), readable.kind);
            bool needsLineBreak = used > 0;
            if (used + needsLineBreak + utf8.length > out_len) return CLIP_NOTHING_TO_KEEP;
            if (needsLineBreak) out[used++] = '\n';
            memcpy(out + used, utf8.bytes, utf8.length);
            used += utf8.length;
        }
        return (int64_t)used;
    }
}

static dispatch_time_t hiddenPanelCanDraw = DISPATCH_TIME_NOW;

void bloodcast_hold_update_answer_while_hidden_panel_draws(void) {
    hiddenPanelCanDraw = dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC);
}

static void report_once_hidden_panel_can_draw(Report what, dispatch_block_t remember) {
    dispatch_async(dispatch_get_main_queue(), ^{
        dispatch_after(hiddenPanelCanDraw, dispatch_get_main_queue(), ^{
            remember();
            report(what);
        });
    });
}

static dispatch_queue_t update_queue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.asyarb.bloodcast.update", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

typedef void (^Received)(NSData *);

@interface UpdateRequest : NSObject <NSURLSessionDataDelegate>
@end

@implementation UpdateRequest {
    NSUInteger most;
    Received then;
    NSMutableData *received;
}
- (instancetype)initWithMost:(NSUInteger)bytes then:(Received)block {
    if ((self = [super init])) most = bytes, then = block, received = [NSMutableData new];
    return self;
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    (void)session;
    [received appendData:data];
    if (received.length > most) [task cancel];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    [session finishTasksAndInvalidate];
    NSHTTPURLResponse *response = (NSHTTPURLResponse *)task.response;
    bool found = !error && [response isKindOfClass:NSHTTPURLResponse.class] && response.statusCode == 200;
    NSData *whole = found ? received : nil;
    dispatch_async(update_queue(), ^{ then(whole); });
}
@end

static NSURLSessionConfiguration *request_that_says_nothing_about_the_user(void) {
    NSURLSessionConfiguration *how = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    how.HTTPAdditionalHeaders = @{ @"User-Agent" : @"Bloodcast", @"Accept-Language" : @"en" };
    how.HTTPCookieStorage = nil;
    how.HTTPShouldSetCookies = NO;
    how.URLCredentialStorage = nil;
    how.URLCache = nil;
    how.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    how.timeoutIntervalForRequest = 15;
    return how;
}

static void receive(NSURL *address, NSUInteger most, NSTimeInterval limit, Received then) {
    NSURLSessionConfiguration *how = request_that_says_nothing_about_the_user();
    how.timeoutIntervalForResource = limit;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:how delegate:[[UpdateRequest alloc] initWithMost:most then:then] delegateQueue:nil];
    [[session dataTaskWithURL:address] resume];
}

static NSString *const GENUINE = @"anchor apple generic and identifier \"com.asyarb.bloodcast\" and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"D3MWLH4B8P\" and notarized";

static NSString *version_if_genuine(NSURL *app) {
    SecStaticCodeRef code = NULL;
    SecRequirementRef rule = NULL;
    CFDictionaryRef signedFacts = NULL;
    NSString *version = nil;
    const SecCSFlags everything = kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode | kSecCSRestrictSymlinks;
    if (SecRequirementCreateWithString((__bridge CFStringRef)GENUINE, kSecCSDefaultFlags, &rule) == errSecSuccess &&
        SecStaticCodeCreateWithPath((__bridge CFURLRef)app, kSecCSDefaultFlags, &code) == errSecSuccess &&
        SecStaticCodeCheckValidityWithErrors(code, everything, rule, NULL) == errSecSuccess &&
        SecCodeCopySigningInformation(code, kSecCSSigningInformation, &signedFacts) == errSecSuccess) {
        NSDictionary *info = ((__bridge NSDictionary *)signedFacts)[(__bridge NSString *)kSecCodeInfoPList];
        version = info[@"CFBundleShortVersionString"];
    }
    if (signedFacts) CFRelease(signedFacts);
    if (code) CFRelease(code);
    if (rule) CFRelease(rule);
    return [version isKindOfClass:NSString.class] ? version : nil;
}

typedef enum : int32_t {
    OBSTACLE_NONE = 0,
    OBSTACLE_RUNNING_COPY_NOT_FROM_US = 1,
    OBSTACLE_NOT_IN_APPLICATIONS = 2,
    OBSTACLE_NOT_WRITABLE = 3,
} UpdateObstacle;

static UpdateObstacle obstacle_to_replacing_this_app(void) {
    NSURL *app = NSBundle.mainBundle.bundleURL;
    struct statfs disk;
    if (!version_if_genuine(app)) return OBSTACLE_RUNNING_COPY_NOT_FROM_US;
    if (!is_in_applications_folder(app.path)) return OBSTACLE_NOT_IN_APPLICATIONS;
    bool writable = access(app.fileSystemRepresentation, W_OK) == 0 &&
                    access(app.URLByDeletingLastPathComponent.fileSystemRepresentation, W_OK) == 0 &&
                    statfs(app.fileSystemRepresentation, &disk) == 0 && !(disk.f_flags & MNT_RDONLY);
    return writable ? OBSTACLE_NONE : OBSTACLE_NOT_WRITABLE;
}

static NSData *updateAnswer;
static UpdateObstacle updateObstacle;

int32_t bloodcast_update_obstacle(void) { return updateObstacle; }

static void ask_for_update(NSURL *address) {
    receive(address, 4096, 30, ^(NSData *answer) {
        UpdateObstacle obstacle = answer ? obstacle_to_replacing_this_app() : OBSTACLE_NONE;
        report_once_hidden_panel_can_draw(REPORT_UPDATE_ANSWERED, ^{
            updateAnswer = answer;
            updateObstacle = obstacle;
        });
    });
}

void bloodcast_look_for_update(const uint8_t *address, uint64_t address_len) {
    @autoreleasepool {
        NSURL *url = [NSURL URLWithString:text_from(address, address_len)];
        dispatch_async(update_queue(), ^{ ask_for_update(url); });
    }
}

typedef enum : int32_t {
    INSTALL_UNREACHABLE = 0,
    INSTALL_NOT_UNPACKED = 1,
    INSTALL_NOT_GENUINE = 2,
    INSTALL_NOT_REPLACED = 3,
    INSTALL_DID_NOT_START = 4,
} InstallProblem;

static InstallProblem installProblem;

int32_t bloodcast_install_problem(void) { return installProblem; }

static void give_up_installing(InstallProblem why, NSURL *work) {
    if (work) [NSFileManager.defaultManager removeItemAtURL:work error:NULL];
    report_once_hidden_panel_can_draw(REPORT_UPDATE_NOT_INSTALLED, ^{ installProblem = why; });
}

static uint64_t bytes_inside(NSURL *folder) {
    uint64_t all = 0;
    for (NSURL *item in [NSFileManager.defaultManager enumeratorAtURL:folder includingPropertiesForKeys:@[ NSURLFileSizeKey ] options:0 errorHandler:nil]) {
        NSNumber *size = nil;
        if ([item getResourceValue:&size forKey:NSURLFileSizeKey error:NULL]) all += size.unsignedLongLongValue;
    }
    return all;
}

static const uint64_t MOST_DOWNLOADED_BYTES = 64 << 20;
static const uint64_t MOST_UNPACKED_BYTES = 256 << 20;

static bool unpack(NSURL *zip, NSURL *into) {
    NSTask *ditto = [NSTask new];
    ditto.executableURL = [NSURL fileURLWithPath:@"/usr/bin/ditto"];
    ditto.arguments = @[ @"-x", @"-k", zip.path, into.path ];
    ditto.standardError = NSFileHandle.fileHandleWithNullDevice;
    if (![ditto launchAndReturnError:NULL]) return false;
    while (ditto.running) {
        if (bytes_inside(into) > MOST_UNPACKED_BYTES) [ditto terminate];
        usleep(20000);
    }
    return ditto.terminationReason == NSTaskTerminationReasonExit && ditto.terminationStatus == 0;
}

static bool is_marked_as_quarantined(NSURL *app) {
    const char *mark = "com.apple.quarantine";
    if (getxattr(app.fileSystemRepresentation, mark, NULL, 0, 0, XATTR_NOFOLLOW) >= 0) return true;
    for (NSURL *item in [NSFileManager.defaultManager enumeratorAtURL:app includingPropertiesForKeys:nil options:0 errorHandler:nil])
        if (getxattr(item.fileSystemRepresentation, mark, NULL, 0, 0, XATTR_NOFOLLOW) >= 0) return true;
    return false;
}

static bool is_the_offered_version(NSURL *app, NSString *version) {
    struct stat found;
    return lstat(app.fileSystemRepresentation, &found) == 0 && S_ISDIR(found.st_mode) && !is_marked_as_quarantined(app) &&
           [version_if_genuine(app) isEqualToString:version];
}

static bool exchange(NSURL *one, NSURL *other) {
    return renamex_np(one.fileSystemRepresentation, other.fileSystemRepresentation, RENAME_SWAP) == 0;
}

static NSArray<NSNumber *> *own_processes_running(NSURL *app) {
    NSString *program = [app URLByAppendingPathComponent:@"Contents/MacOS/Bloodcast"].path;
    char wanted[PATH_MAX], path[PROC_PIDPATHINFO_MAXSIZE];
    if (!realpath(program.fileSystemRepresentation, wanted)) return @[];
    NSMutableArray<NSNumber *> *found = [NSMutableArray new];
    NSMutableData *all = [NSMutableData dataWithLength:(NSUInteger)(proc_listallpids(NULL, 0) + 64) * sizeof(pid_t)];
    int count = proc_listallpids(all.mutableBytes, (int)all.length);
    const pid_t *pids = all.bytes;
    for (int i = 0; i < count; i++) {
        bool own = pids[i] > 0 && pids[i] != getpid() && kill(pids[i], 0) == 0;
        if (own && proc_pidpath(pids[i], path, sizeof path) > 0 && strcmp(path, wanted) == 0) [found addObject:@(pids[i])];
    }
    return found;
}

static bool waitsForNewCopy;
static bool newCopyWasStarted;

static void go_back_to(NSURL *old, NSURL *place, NSURL *work) {
    waitsForNewCopy = false;
    for (NSNumber *pid in own_processes_running(place)) kill(pid.intValue, SIGKILL);
    bool oldIsBack = exchange(old, place);
    give_up_installing(INSTALL_DID_NOT_START, oldIsBack ? work : nil);
}

static const uint64_t NEW_COPY_STARTS_WITHIN = 10 * NSEC_PER_SEC;

static void go_back_unless_new_copy_starts(NSURL *old, NSURL *place, NSURL *work, dispatch_time_t limit) {
    if (!waitsForNewCopy) return;
    bool runs = own_processes_running(place).count > 0;
    bool ended = newCopyWasStarted && !runs;
    newCopyWasStarted = newCopyWasStarted || runs;
    if (ended || dispatch_time(DISPATCH_TIME_NOW, 0) > limit) return go_back_to(old, place, work);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), update_queue(),
                   ^{ go_back_unless_new_copy_starts(old, place, work, limit); });
}

static void quit_once_new_copy_has_started(NSURL *work) {
    static dispatch_source_t started;
    if (started) dispatch_source_cancel(started);
    started = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, YOUR_UPDATE_HAS_STARTED, 0, update_queue());
    dispatch_source_set_event_handler(started, ^{
        if (!waitsForNewCopy) return;
        waitsForNewCopy = false;
        [NSFileManager.defaultManager removeItemAtURL:work error:NULL];
        dispatch_async(dispatch_get_main_queue(), ^{ report(REPORT_QUIT); });
    });
    dispatch_resume(started);
}

static NSWorkspaceOpenConfiguration *beside_this_copy_with_the_same_data(void) {
    NSWorkspaceOpenConfiguration *how = [NSWorkspaceOpenConfiguration configuration];
    how.createsNewApplicationInstance = YES;
    how.addsToRecentItems = NO;
    how.arguments = @[ AFTER_UPDATE ];
    NSMutableDictionary *same = [NSMutableDictionary new];
    for (NSString *name in @[ @"HOME", @"BLOODCAST_DATA" ]) same[name] = NSProcessInfo.processInfo.environment[name];
    how.environment = same;
    return how;
}

static void start_new_copy(NSURL *old, NSURL *place, NSURL *work) {
    waitsForNewCopy = true;
    newCopyWasStarted = false;
    quit_once_new_copy_has_started(work);
    [NSWorkspace.sharedWorkspace openApplicationAtURL:place configuration:beside_this_copy_with_the_same_data()
                                    completionHandler:^(NSRunningApplication *app, NSError *refused) {
        (void)app;
        dispatch_async(update_queue(), ^{
            if (!waitsForNewCopy) return;
            newCopyWasStarted = true;
            if (refused) go_back_to(old, place, work);
        });
    }];
    go_back_unless_new_copy_starts(old, place, work, dispatch_time(DISPATCH_TIME_NOW, NEW_COPY_STARTS_WITHIN));
}

static void install(NSData *download, NSString *version) {
    if (!download) return give_up_installing(INSTALL_UNREACHABLE, nil);
    NSURL *place = NSBundle.mainBundle.bundleURL;
    if (obstacle_to_replacing_this_app() != OBSTACLE_NONE) return give_up_installing(INSTALL_NOT_REPLACED, nil);
    NSURL *work = [NSFileManager.defaultManager URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask
                                              appropriateForURL:place create:YES error:NULL];
    if (!work) return give_up_installing(INSTALL_NOT_REPLACED, nil);
    NSURL *zip = [work URLByAppendingPathComponent:@"download.zip"];
    NSURL *unpacked = [work URLByAppendingPathComponent:@"unpacked" isDirectory:YES];
    if (![download writeToURL:zip atomically:NO] || !unpack(zip, unpacked)) return give_up_installing(INSTALL_NOT_UNPACKED, work);
    NSURL *app = [unpacked URLByAppendingPathComponent:@"Bloodcast.app" isDirectory:YES];
    if (!is_the_offered_version(app, version)) return give_up_installing(INSTALL_NOT_GENUINE, work);
    if (!exchange(app, place)) return give_up_installing(INSTALL_NOT_REPLACED, work);
    NSURL *old = app;
    bool stillGenuineInPlace = is_the_offered_version(place, version);
    if (stillGenuineInPlace) return start_new_copy(old, place, work);
    bool oldIsBack = exchange(old, place);
    give_up_installing(INSTALL_NOT_GENUINE, oldIsBack ? work : nil);
}

void bloodcast_install_update(const uint8_t *address, uint64_t address_len, const uint8_t *version, uint64_t version_len) {
    @autoreleasepool {
        NSURL *url = [NSURL URLWithString:text_from(address, address_len)];
        NSString *offered = text_from(version, version_len);
        const NSTimeInterval tenMinutes = 600;
        dispatch_async(update_queue(), ^{ receive(url, MOST_DOWNLOADED_BYTES, tenMinutes, ^(NSData *download) { install(download, offered); }); });
    }
}

int64_t bloodcast_update_answer(uint8_t *out, uint64_t out_len) {
    if (!updateAnswer || updateAnswer.length > out_len) return -1;
    memcpy(out, updateAnswer.bytes, updateAnswer.length);
    return (int64_t)updateAnswer.length;
}

static NSBackgroundActivityScheduler *dailyCheck;

void bloodcast_never_look_for_update_by_itself(void) {
    [dailyCheck invalidate];
    dailyCheck = nil;
}

void bloodcast_look_for_update_by_itself_after(uint64_t seconds, const uint8_t *address, uint64_t address_len) {
    @autoreleasepool {
        bloodcast_never_look_for_update_by_itself();
        NSURL *url = [NSURL URLWithString:text_from(address, address_len)];
        static unsigned timesScheduled;
        NSString *nameMacosHasNotJustCancelled = [NSString stringWithFormat:@"com.asyarb.bloodcast.updates.%u", ++timesScheduled];
        dailyCheck = [[NSBackgroundActivityScheduler alloc] initWithIdentifier:nameMacosHasNotJustCancelled];
        const double anHour = 60 * 60;
        dailyCheck.tolerance = MIN(seconds / 2.0, anHour);
        dailyCheck.interval = seconds + dailyCheck.tolerance;
        dailyCheck.qualityOfService = NSQualityOfServiceUtility;
        [dailyCheck scheduleWithBlock:^(NSBackgroundActivityCompletionHandler done) {
            ask_for_update(url);
            done(NSBackgroundActivityResultFinished);
        }];
    }
}

uint64_t bloodcast_macos_version(uint8_t *out, uint64_t out_len) {
    @autoreleasepool {
        NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
        return put_text([NSString stringWithFormat:@"%ld.%ld.%ld", (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion], out, out_len);
    }
}

typedef enum : int32_t {
    POWER_DONE = 0,
    POWER_NOT_ALLOWED = 1,
    POWER_FAILED = 2,
} PowerAnswer;

int32_t bloodcast_lock_screen(void) {
    void *login = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY);
    int (*lock)(void) = login ? (int (*)(void))dlsym(login, "SACLockScreenImmediate") : NULL;
    if (!lock) return POWER_FAILED;
    lock();
    return POWER_DONE;
}

int32_t bloodcast_sleep(void) {
    io_connect_t power = IOPMFindPowerManagement(MACH_PORT_NULL);
    if (power == MACH_PORT_NULL) return POWER_FAILED;
    IOReturn slept = IOPMSleepSystem(power);
    IOServiceClose(power);
    return slept == kIOReturnSuccess ? POWER_DONE : POWER_FAILED;
}

static PowerAnswer show_dialog_of_macos(AEEventID dialog) {
    @autoreleasepool {
        NSAppleEventDescriptor *loginwindow = [NSAppleEventDescriptor descriptorWithBundleIdentifier:@"com.apple.loginwindow"];
        const bool asksUserTheFirstTime = true;
        OSStatus allowed = AEDeterminePermissionToAutomateTarget(loginwindow.aeDesc, kCoreEventClass, dialog, asksUserTheFirstTime);
        if (allowed == errAEEventNotPermitted) return POWER_NOT_ALLOWED;
        if (allowed != noErr) return POWER_FAILED;
        NSAppleEventDescriptor *event = [NSAppleEventDescriptor appleEventWithEventClass:kCoreEventClass eventID:dialog targetDescriptor:loginwindow
                                                                                returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
        NSError *refused = nil;
        [event sendEventWithOptions:NSAppleEventSendNoReply timeout:kAEDefaultTimeout error:&refused];
        return refused ? POWER_FAILED : POWER_DONE;
    }
}

int32_t bloodcast_ask_to_log_out_may_wait_for_user(void) { return show_dialog_of_macos(kAELogOut); }
int32_t bloodcast_ask_to_restart_may_wait_for_user(void) { return show_dialog_of_macos(kAEShowRestartDialog); }
int32_t bloodcast_ask_to_shut_down_may_wait_for_user(void) { return show_dialog_of_macos(kAEShowShutdownDialog); }
