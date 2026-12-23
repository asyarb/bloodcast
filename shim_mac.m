// The macOS calls Blood's packages do not offer. Keep this file small.
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <CoreServices/CoreServices.h>
#include <stdatomic.h>
#include <sys/attr.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/vnode.h>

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

// macOS works out which languages the keyboard can type on the first key press, which takes about 7 ms. Asking here
// makes it do so before anyone types.
void bloodcast_prepare_typing(void) {
    TISInputSourceRef keyboard = TISCopyCurrentKeyboardInputSource();
    if (!keyboard) return;
    TISGetInputSourceProperty(keyboard, kTISPropertyInputSourceLanguages);
    CFRelease(keyboard);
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

// Sleeps until folders have changed, then writes them into `out`: whether to look below it too (1 byte), the length
// of the path (2), and the path. Returns the number of bytes. What does not fit is kept for the next call.
uint64_t bloodcast_watch_next(uint8_t *out, uint64_t out_len) {
    @autoreleasepool {
        uint64_t used = 0;
        [folderChanged lock];
        while (changedFolders.count == 0) [folderChanged wait];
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
