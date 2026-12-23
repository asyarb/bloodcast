// The macOS calls Blood's packages do not offer. Keep this file small.
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <CoreServices/CoreServices.h>
#import <ServiceManagement/ServiceManagement.h>
#include <signal.h>
#include <stdatomic.h>
#include <sys/file.h>
#include <sys/attr.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/vnode.h>

// Blood's `ui` makes every program a regular app as it opens the first window, which shows a Dock
// icon until the program can hide it again. This class refuses, so no icon ever appears.
@interface BloodcastApplication : NSApplication
@end

// What the shim has to tell the main loop goes through a pipe, one byte each: 'q' to quit, 'o' if the app was opened
// again, 'p' to open the panel, 's' if the shortcuts of macOS may have changed, 'k' for a recorded key, 'f' for a chosen folder.
static int reports = -1;
static void report(char what) { if (reports >= 0) (void)write(reports, &what, 1); }

static bool recording;
static uint8_t recordedKey[6];
static NSString *chosenFolder;

// A shortcut as the key's number (2 bytes) and Carbon's modifiers (4).
static void put_shortcut(uint8_t *to, uint16_t key, uint32_t mods) {
    memcpy(to, &key, 2);
    memcpy(to + 2, &mods, 4);
}

@implementation BloodcastApplication
- (BOOL)setActivationPolicy:(NSApplicationActivationPolicy)policy {
    (void)policy;
    return [super setActivationPolicy:NSApplicationActivationPolicyAccessory];
}
// `ui` answers macOS with "not now" when asked to quit, which would also stop a logout. Bloodcast always agrees: the main
// loop saves what it has to and ends the program.
- (void)terminate:(id)sender {
    if (reports >= 0) report('q');
    else [super terminate:sender];
}
- (void)quitEvent:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply {
    (void)event, (void)reply;
    report('q');
}
- (void)reopenEvent:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply {
    (void)event, (void)reply;
    report('o');
}
- (void)openPanel:(id)sender { (void)sender, report('p'); }
- (void)openSettings:(id)sender { (void)sender, report('o'); }
- (void)appWentBack:(NSNotification *)note {
    NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
    if ([app.bundleIdentifier isEqualToString:@"com.apple.systempreferences"]) report('s');
}
// While a shortcut is recorded, keys go nowhere else. Otherwise Cmd+W would close the window, for example. `ui` gives no
// key numbers, which a shortcut needs.
- (NSEvent *)nextEventMatchingMask:(NSEventMask)mask untilDate:(NSDate *)until inMode:(NSRunLoopMode)mode dequeue:(BOOL)dequeue {
    NSEvent *event = [super nextEventMatchingMask:mask untilDate:until inMode:mode dequeue:dequeue];
    while (recording && dequeue && event.type == NSEventTypeKeyDown) {
        NSEventModifierFlags held = event.modifierFlags;
        uint32_t mods = (held & NSEventModifierFlagCommand ? cmdKey : 0) | (held & NSEventModifierFlagShift ? shiftKey : 0) |
                        (held & NSEventModifierFlagOption ? optionKey : 0) | (held & NSEventModifierFlagControl ? controlKey : 0);
        if (!event.isARepeat) {
            put_shortcut(recordedKey, event.keyCode, mods);
            report('k');
        }
        event = [super nextEventMatchingMask:mask untilDate:NSDate.distantPast inMode:mode dequeue:dequeue];
    }
    return event;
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

// macOS works out which languages the keyboard can type on the first key press, which takes about 7 ms. Asking here
// makes it do so before anyone types.
void bloodcast_prepare_typing(void) {
    TISInputSourceRef keyboard = TISCopyCurrentKeyboardInputSource();
    if (!keyboard) return;
    TISGetInputSourceProperty(keyboard, kTISPropertyInputSourceLanguages);
    CFRelease(keyboard);
}

// Makes this the only copy that uses the data folder `dir`. Returns 1 if it is, or if the folder cannot be used, and 0 if
// there is another, which is then asked to show itself. The lock goes when the program ends, however it ends.
int32_t bloodcast_be_the_only_copy(const uint8_t *dir, uint64_t dir_len) {
    // Until the main loop listens, a second copy must not end this one.
    signal(SIGUSR1, SIG_IGN);
    @autoreleasepool {
        NSString *folder = [[NSString alloc] initWithBytes:dir length:dir_len encoding:NSUTF8StringEncoding];
        if (!folder) return 1;
        [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES
                                                 attributes:@{ NSFilePosixPermissions : @0700 } error:NULL];
        int fd = open([folder stringByAppendingPathComponent:@"running.lock"].fileSystemRepresentation,
                      O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0600);
        if (fd < 0) return 1;
        char text[16] = {0};
        if (flock(fd, LOCK_EX | LOCK_NB) == 0) {
            int length = snprintf(text, sizeof text, "%d", getpid());
            ftruncate(fd, 0);
            pwrite(fd, text, (size_t)length, 0);
            return 1;  // The lock lasts as long as `fd` is open.
        }
        bool taken = errno == EWOULDBLOCK;
        // The other copy may have started just now and not have written its number yet.
        for (int i = 0; taken && i < 20 && pread(fd, text, sizeof text - 1, 0) <= 0; i++) usleep(10000);
        pid_t other = atoi(text);
        close(fd);
        if (!taken) return 1;
        if (other > 1) kill(other, SIGUSR1);
        return 0;
    }
}

// The menu bar icon: `assets/icon/menubar/BloodcastTemplate.svg`, drawn here so that a bare program has it too.
static NSImage *menu_bar_glyph(void) {
    NSImage *glyph = [NSImage imageWithSize:NSMakeSize(18, 18) flipped:YES drawingHandler:^BOOL(NSRect bounds) {
        (void)bounds;
        NSBezierPath *bar = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1, 2, 16, 7) xRadius:3.5 yRadius:3.5];
        [bar appendBezierPathWithRoundedRect:NSMakeRect(4, 3.5, 2, 4) xRadius:1 yRadius:1];
        bar.windingRule = NSWindingRuleEvenOdd;  // The caret is a hole.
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
    glyph.template = YES;  // macOS picks the colour.
    glyph.accessibilityDescription = @"Bloodcast";
    return glyph;
}

static NSStatusItem *menuBarItem;

static void add_menu_bar_item(void) {
    NSMenu *menu = [NSMenu new];
    [menu addItemWithTitle:@"Open Bloodcast" action:@selector(openPanel:) keyEquivalent:@""];
    [menu addItemWithTitle:@"Settings…" action:@selector(openSettings:) keyEquivalent:@","];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"Quit Bloodcast" action:@selector(terminate:) keyEquivalent:@"q"];
    for (NSMenuItem *item in menu.itemArray) item.target = NSApp;
    menuBarItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    menuBarItem.button.image = menu_bar_glyph();
    menuBarItem.menu = menu;
}

// Adds the menu bar icon, and starts writing to `fd` what the main loop has to know. Call once a window is open, because `ui` sets up the menu then.
void bloodcast_report_to(int32_t fd) {
    @autoreleasepool {
        reports = fd;
        NSAppleEventManager *events = NSAppleEventManager.sharedAppleEventManager;
        [events setEventHandler:NSApp andSelector:@selector(quitEvent:reply:) forEventClass:kCoreEventClass andEventID:kAEQuitApplication];
        [events setEventHandler:NSApp andSelector:@selector(reopenEvent:reply:) forEventClass:kCoreEventClass andEventID:kAEReopenApplication];
        for (NSMenuItem *item in NSApp.mainMenu.itemArray.firstObject.submenu.itemArray) {
            if (![item.keyEquivalent isEqualToString:@"q"]) continue;
            item.target = NSApp;
            item.action = @selector(terminate:);
        }
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:NSApp selector:@selector(appWentBack:)
                                                               name:NSWorkspaceDidDeactivateApplicationNotification object:nil];
        static dispatch_source_t again;
        again = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(again, ^{ report('o'); });
        dispatch_resume(again);
        add_menu_bar_item();
    }
}

// The shortcuts of macOS that are turned on, as a record each. Only reads them. Returns the number of bytes.
uint64_t bloodcast_system_shortcuts(uint8_t *out, uint64_t out_len) {
    @autoreleasepool {
        CFArrayRef copied = NULL;
        if (CopySymbolicHotKeys(&copied) != noErr || !copied) return 0;
        uint64_t used = 0;
        for (NSDictionary *entry in (NSArray *)CFBridgingRelease(copied)) {
            if (![entry[(__bridge NSString *)kHISymbolicHotKeyEnabled] boolValue] || used + 6 > out_len) continue;
            put_shortcut(out + used, [entry[(__bridge NSString *)kHISymbolicHotKeyCode] unsignedShortValue],
                         [entry[(__bridge NSString *)kHISymbolicHotKeyModifiers] unsignedIntValue]);
            used += 6;
        }
        return used;
    }
}

// Whether the next keys are for a new shortcut.
void bloodcast_record_keys(int32_t on) { recording = on != 0; }

// The last recorded key, as a record of 6 bytes.
void bloodcast_recorded_key(uint8_t *out, uint64_t out_len) { if (out_len >= 6) memcpy(out, recordedKey, 6); }

static uint64_t put_text(NSString *text, uint8_t *out, uint64_t out_len) {
    NSData *utf8 = [text dataUsingEncoding:NSUTF8StringEncoding];
    if (utf8.length > out_len) return 0;
    memcpy(out, utf8.bytes, utf8.length);
    return utf8.length;
}

// What the key types on its own with the current keyboard layout, in capitals. Returns the length, or 0.
uint64_t bloodcast_key_label(uint32_t key, uint8_t *out, uint64_t out_len) {
    @autoreleasepool {
        TISInputSourceRef source = TISCopyCurrentKeyboardLayoutInputSource();
        if (!source) return 0;
        CFDataRef layout = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData);
        UInt32 dead = 0;
        UniChar typed[8];
        UniCharCount count = 0;
        OSStatus status = !layout ? paramErr
            : UCKeyTranslate((const UCKeyboardLayout *)CFDataGetBytePtr(layout), (UInt16)key, kUCKeyActionDisplay, 0,
                             LMGetKbdType(), kUCKeyTranslateNoDeadKeysMask, &dead, 8, &count, typed);
        CFRelease(source);
        if (status != noErr || count == 0 || typed[0] <= ' ') return 0;
        return put_text([NSString stringWithCharacters:typed length:count].uppercaseString, out, out_len);
    }
}

static NSWindow *settings_window(void) {
    for (NSWindow *window in NSApp.windows)
        if ((window.styleMask & NSWindowStyleMaskTitled) && ![window isKindOfClass:[NSPanel class]]) return window;
    return nil;
}

// Brings the settings window to the front, with its title showing.
void bloodcast_raise_settings(void) {
    @autoreleasepool {
        NSWindow *window = settings_window();
        window.titleVisibility = NSWindowTitleVisible;
        window.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace | NSWindowCollectionBehaviorFullScreenNone;
        if (window.miniaturized) [window deminiaturize:nil];
        [NSApp activateIgnoringOtherApps:YES];
        [window makeKeyAndOrderFront:nil];
        [window orderFrontRegardless];  // macOS may not let a program in the background activate itself.
    }
}

// Asks the user for a folder, starting in `start`. Reports 'f' if one was chosen.
void bloodcast_choose_folder(const uint8_t *start, uint64_t start_len) {
    @autoreleasepool {
        NSWindow *window = settings_window();
        if (!window || window.attachedSheet) return;
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.canChooseFiles = NO;
        panel.canChooseDirectories = YES;
        panel.message = @"Bloodcast will no longer find this folder or anything inside it.";
        panel.prompt = @"Leave Out";
        NSString *first = [[NSString alloc] initWithBytes:start length:start_len encoding:NSUTF8StringEncoding];
        if (first) panel.directoryURL = [NSURL fileURLWithPath:first isDirectory:YES];
        [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse answer) {
            if (answer != NSModalResponseOK || !panel.URL.path) return;
            char real[PATH_MAX];  // The panel shortens some paths, such as /private/tmp to /tmp.
            NSString *path = realpath(panel.URL.fileSystemRepresentation, real) ? @(real) : panel.URL.path;
            chosenFolder = path.precomposedStringWithCanonicalMapping;
            report('f');
        }];
    }
}

uint64_t bloodcast_chosen_folder(uint8_t *out, uint64_t out_len) {
    @autoreleasepool { return chosenFolder ? put_text(chosenFolder, out, out_len) : 0; }
}

// Whether macOS starts Bloodcast at login: 0 no, 1 yes, 2 the user has to allow it first, -1 this copy is not in an
// Applications folder, -2 it is not an app.
int32_t bloodcast_login_state(void) {
    @autoreleasepool {
        NSBundle *app = NSBundle.mainBundle;
        if (!app.bundleIdentifier || ![app.bundlePath.pathExtension isEqualToString:@"app"]) return -2;
        switch (SMAppService.mainAppService.status) {
            case SMAppServiceStatusEnabled: return 1;
            case SMAppServiceStatusRequiresApproval: return 2;
            default: break;
        }
        NSString *own = [NSHomeDirectory() stringByAppendingPathComponent:@"Applications/"];
        bool installed = [app.bundlePath hasPrefix:@"/Applications/"] || [app.bundlePath hasPrefix:[own stringByAppendingString:@"/"]];
        return installed ? 0 : -1;
    }
}

// Turns starting at login on or off. Writes what went wrong into `out` and returns its length, or 0.
uint64_t bloodcast_set_login(int32_t on, uint8_t *out, uint64_t out_len) {
    @autoreleasepool {
        NSError *error = nil;
        SMAppService *app = SMAppService.mainAppService;
        if (on ? [app registerAndReturnError:&error] : [app unregisterAndReturnError:&error]) return 0;
        // Waiting for approval is reported as an error too; `bloodcast_login_state` tells.
        if (on && app.status == SMAppServiceStatusRequiresApproval) return 0;
        return put_text(error.localizedDescription ?: @"macOS gave no reason.", out, out_len);
    }
}

// Opens a page of System Settings: 0 keyboard, 1 files and folders, 2 pasting from other apps, 3 login items.
void bloodcast_visit(int32_t place) {
    @autoreleasepool {
        if (place == 3) {
            [SMAppService openSystemSettingsLoginItems];
            return;
        }
        NSString *page = place == 0 ? @"com.apple.Keyboard-Settings.extension"
            : place == 1 ? @"com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders"
                         : @"com.apple.settings.PrivacySecurity.extension?Privacy_Pasteboard";
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:[@"x-apple.systempreferences:" stringByAppendingString:page]]];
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

// Lists a folder with one system call per few hundred items, which also gives their kinds and dates; Blood's own
// listing needs a call for each. Writes one record per item into `out`, numbers in the machine's byte order:
//   kind (1 byte: 0 file, 1 folder, 2 folder on another disk), hidden (1), changed (4, seconds since 1970),
//   node (4), length of the name (2), and the name as composed UTF-8, which is how people type accents.
// Returns the number of bytes, or a negative errno; -ERANGE means `out` is too small.
int64_t bloodcast_list_folder(const uint8_t *path, uint64_t path_len, uint8_t *out, uint64_t out_len) {
    static _Thread_local bool prepared;
    if (!prepared) {
        // Never download a folder that iCloud has moved off this Mac just to list it.
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF);
        prepared = true;
    }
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

            size_t text_len = strlen(text);
            NSData *composed = nil;
            for (size_t c = 0; c < text_len; c++) {
                if ((uint8_t)text[c] < 128) continue;
                @autoreleasepool {
                    composed = [@(text).precomposedStringWithCanonicalMapping dataUsingEncoding:NSUTF8StringEncoding];
                }
                break;
            }
            uint16_t name_len = composed ? (uint16_t)composed.length : (uint16_t)text_len;
            if (used + 12 + name_len > out_len) {
                close(fd);
                return -ERANGE;
            }
            uint32_t when = changed.tv_sec > 0 && changed.tv_sec < UINT32_MAX ? (uint32_t)changed.tv_sec : 0;
            uint32_t node_low = (uint32_t)node;
            uint8_t *to = out + used;
            to[0] = type != VDIR ? 0 : mount ? 2 : 1;
            to[1] = (flags & UF_HIDDEN) != 0;
            memcpy(to + 2, &when, 4);
            memcpy(to + 6, &node_low, 4);
            memcpy(to + 10, &name_len, 2);
            memcpy(to + 12, composed ? composed.bytes : text, name_len);
            used += 12 + name_len;
        }
    }
    close(fd);
    return result;
}

// Folders whose contents changed, for the one thread that waits for them. The value is whether everything below
// the folder may have changed too. A set, so a folder that changes a thousand times is reported once.
static NSMutableDictionary<NSString *, NSNumber *> *changedFolders;
static NSCondition *folderChanged;
static NSString *watchedRoot;
// Set to end the wait without a change.
static bool wakeWatcher;
// Past this many it is quicker to look at everything.
static const NSUInteger MOST_CHANGED_FOLDERS = 5000;

static void on_folder_events(ConstFSEventStreamRef stream, void *info, size_t count, void *paths,
                             const FSEventStreamEventFlags flags[], const FSEventStreamEventId ids[]) {
    (void)stream, (void)info, (void)ids;
    @autoreleasepool {
        [folderChanged lock];
        for (size_t i = 0; i < count; i++) {
            NSString *path = @(((char **)paths)[i]).precomposedStringWithCanonicalMapping;
            while (path.length > 1 && [path hasSuffix:@"/"]) path = [path substringToIndex:path.length - 1];
            if (![path hasPrefix:watchedRoot]) path = watchedRoot;
            // Hidden folders are not indexed, and some change all the time.
            else if ([[path substringFromIndex:watchedRoot.length] containsString:@"/."]) continue;
            bool below = (flags[i] & kFSEventStreamEventFlagMustScanSubDirs) != 0;
            changedFolders[path] = @(below || changedFolders[path].boolValue);
        }
        if (changedFolders.count > MOST_CHANGED_FOLDERS) {
            [changedFolders removeAllObjects];
            changedFolders[watchedRoot] = @YES;
        }
        if (changedFolders.count > 0) [folderChanged signal];
        [folderChanged unlock];
    }
}

// Starts collecting changes below `root`, a real path, except in its Library. Returns 1 on success. Call once.
int32_t bloodcast_watch_start(const uint8_t *root, uint64_t root_len) {
    @autoreleasepool {
        watchedRoot = [[NSString alloc] initWithBytes:root length:root_len encoding:NSUTF8StringEncoding];
        if (!watchedRoot) return 0;
        changedFolders = [NSMutableDictionary new];
        folderChanged = [NSCondition new];
        // Half a second gathers most of what one command changes. Without file events, macOS reports folders.
        FSEventStreamRef stream = FSEventStreamCreate(NULL, on_folder_events, NULL, (__bridge CFArrayRef)@[ watchedRoot ],
                                                      kFSEventStreamEventIdSinceNow, 0.5, kFSEventStreamCreateFlagNone);
        if (!stream) return 0;
        FSEventStreamSetExclusionPaths(stream, (__bridge CFArrayRef)@[ [watchedRoot stringByAppendingString:@"/Library"] ]);
        FSEventStreamSetDispatchQueue(stream, dispatch_queue_create("bloodcast.folders", DISPATCH_QUEUE_SERIAL));
        return FSEventStreamStart(stream) ? 1 : 0;
    }
}

// Makes `bloodcast_watch_next` return now, or as soon as it is called. Does nothing if nobody watches.
void bloodcast_watch_wake(void) {
    [folderChanged lock];
    wakeWatcher = true;
    [folderChanged signal];
    [folderChanged unlock];
}

// Sleeps until folders have changed or `bloodcast_watch_wake` is called, then writes them into `out`: whether to look below it too (1 byte), the length
// of the path (2), and the path. Returns the number of bytes. What does not fit is kept for the next call.
uint64_t bloodcast_watch_next(uint8_t *out, uint64_t out_len) {
    @autoreleasepool {
        uint64_t used = 0;
        [folderChanged lock];
        while (changedFolders.count == 0 && !wakeWatcher) [folderChanged wait];
        wakeWatcher = false;
        for (NSString *path in changedFolders.allKeys) {
            NSData *utf8 = [path dataUsingEncoding:NSUTF8StringEncoding];
            uint16_t length = (uint16_t)utf8.length;
            if (used + 3 + length > out_len) break;
            out[used] = changedFolders[path].boolValue;
            memcpy(out + used + 1, &length, 2);
            memcpy(out + used + 3, utf8.bytes, length);
            used += 3 + length;
            [changedFolders removeObjectForKey:path];
        }
        [folderChanged unlock];
        return used;
    }
}

// The clipboard, for the one thread that watches it. That thread may wait for a long time in `bloodcast_clip_read`, while
// macOS asks the user or while the other app prepares its copy. It must not share AppKit's NSPasteboard with the window's
// thread, which uses it for copying: two threads in there at once crash. So contents are read through a PasteboardRef of
// its own. Here NSPasteboard is asked only for the counter, which is safe, and on the main thread for the permission.
static PasteboardRef clipboard;

// How many times the contents have changed. Says nothing about them, and needs no permission. Safe on any thread.
int64_t bloodcast_clip_count(void) {
    @autoreleasepool { return NSPasteboard.generalPasteboard.changeCount; }
}

// 0 if macOS will ask the user at the first read, 1 if it asks at every read, 2 if reading is allowed, 3 if it is denied,
// -1 if that is not known yet. While macOS asks for this permission, AppKit waits for another process in here, and ends the
// program if that is not on the main thread. So the main thread looks, and this returns what it saw last, without waiting:
// the main thread may itself be waiting for the caller, to quit.
int32_t bloodcast_clip_access(void) {
    static _Atomic int32_t seen = -1;
    static atomic_bool looking;
    if (!atomic_exchange(&looking, true)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            int32_t now = 2;
            if (@available(macOS 15.4, *)) now = (int32_t)NSPasteboard.generalPasteboard.accessBehavior;
            atomic_store(&seen, now);
            atomic_store(&looking, false);
        });
    }
    return atomic_load(&seen);
}

// Passes over what is on the clipboard now without looking at it.
void bloodcast_clip_skip(void) {
    if (!clipboard && PasteboardCreate(kPasteboardClipboard, &clipboard) != noErr) clipboard = NULL;
    if (clipboard) PasteboardSynchronize(clipboard);
}

// The markers of nspasteboard.org, and those that some apps used before there was an agreement.
static bool is_private(CFArrayRef kinds) {
    static const CFStringRef markers[] = {
        CFSTR("org.nspasteboard.ConcealedType"), CFSTR("org.nspasteboard.TransientType"),
        CFSTR("org.nspasteboard.AutoGeneratedType"), CFSTR("com.agilebits.onepassword"),
        CFSTR("de.petermaurer.TransientPasteboardType"), CFSTR("com.typeit4me.clipping"),
        CFSTR("Pasteboard generator type"), CFSTR("net.antelle.keeweb"),
    };
    CFRange all = CFRangeMake(0, CFArrayGetCount(kinds));
    for (size_t i = 0; i < sizeof markers / sizeof *markers; i++)
        if (CFArrayContainsValue(kinds, all, markers[i])) return true;
    return false;
}

// Writes the copied text into `out` as UTF-8 and returns its length. Several items are joined by line breaks, as when they
// are pasted. An item without text but with a web address gives the address. Otherwise returns
//    0  there is nothing to keep: no text, more than fits, files, or an item marked as private, which is not read;
//   -1  the new contents have not arrived, or were replaced while reading: try again later;
//   -2  there is text, but macOS did not hand it over.
int64_t bloodcast_clip_read(uint8_t *out, uint64_t out_len) {
    @autoreleasepool {
        if (!clipboard || !(PasteboardSynchronize(clipboard) & kPasteboardModified)) return -1;
        ItemCount count = 0;
        if (PasteboardGetItemCount(clipboard, &count) != noErr) return -1;
        static const CFStringRef readable[] = {
            CFSTR("public.utf8-plain-text"), CFSTR("public.utf16-plain-text"), CFSTR("public.utf16-external-plain-text"),
            CFSTR("public.url"),
        };
        NSMutableArray *chosen = [NSMutableArray new];
        // Every item's kinds are checked before the contents of any are read.
        for (ItemCount i = 1; i <= count; i++) {
            PasteboardItemID item;
            CFArrayRef copied = NULL;
            if (PasteboardGetItemIdentifier(clipboard, i, &item) != noErr) return -1;
            if (PasteboardCopyItemFlavors(clipboard, item, &copied) != noErr || !copied) return -1;
            NSArray *kinds = CFBridgingRelease(copied);
            if (is_private((__bridge CFArrayRef)kinds) || [kinds containsObject:@"public.file-url"]) return 0;
            for (size_t k = 0; k < sizeof readable / sizeof *readable; k++) {
                if (![kinds containsObject:(__bridge NSString *)readable[k]]) continue;
                [chosen addObject:@[ @((uintptr_t)item), @(k) ]];
                break;
            }
        }
        uint64_t used = 0;
        for (NSArray *choice in chosen) {
            size_t kind = [choice[1] unsignedLongValue];
            CFDataRef copied = NULL;
            OSStatus status = PasteboardCopyItemFlavorData(clipboard, (PasteboardItemID)[choice[0] unsignedLongValue],
                                                           readable[kind], &copied);
            // A newer copy makes the old items unknown.
            if (status == badPasteboardSyncErr || status == badPasteboardItemErr) return -1;
            if (status != noErr || !copied) return -2;
            NSData *bytes = CFBridgingRelease(copied);
            if (kind == 1 || kind == 2) {
                NSStringEncoding wide = kind == 1 ? NSUTF16LittleEndianStringEncoding : NSUTF16StringEncoding;
                bytes = [[[NSString alloc] initWithData:bytes encoding:wide] dataUsingEncoding:NSUTF8StringEncoding];
            }
            bool more = used > 0;
            if (used + more + bytes.length > out_len) return 0;
            if (more) out[used++] = '\n';
            memcpy(out + used, bytes.bytes, bytes.length);
            used += bytes.length;
        }
        return (int64_t)used;
    }
}
