// Loads the built ADIFLint.dylib the way Nextpad++ does (dlopen + the five C
// exports) and drives it against a simulated host and Scintilla document, so
// the editor glue can be tested without restarting the real editor.
//
//   host_harness path/to/ADIFLint.dylib
//
// The simulated host answers only the messages the plugin sends; any other
// message is reported as a failure so new dependencies on the host are noticed.
#include <sys/stat.h>
#include <unistd.h>

#include <functional>
#include <tuple>
#include "NppPluginInterfaceMac.h"
#include "Scintilla.h"

#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include "tqsl_fixture.h"
#include "adif_layout.h"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

#include <dlfcn.h>
#include <algorithm>
#include <cstdlib>
#include <cstdio>
#include <cstring>
#include <map>
#include <set>
#include <string>
#include <vector>

static int gFailures = 0, gChecks = 0;
#define CHECK(cond, ...)                                              \
    do {                                                              \
        ++gChecks;                                                    \
        if (!(cond)) {                                                \
            ++gFailures;                                              \
            std::printf("FAIL line %d: ", __LINE__);                  \
            std::printf(__VA_ARGS__);                                 \
            std::printf("\n");                                        \
        }                                                             \
    } while (0)

enum : uintptr_t { kNpp = 1, kSciMain = 2, kSciSecond = 3 };

static struct Host {
    std::string doc;
    bool modified = false;  // the document has changes not saved (SCI_GETMODIFY)
    std::string path = "/tmp/test.adi";
    std::string configDir;
    intptr_t pos = 0;
    intptr_t selStart = -1, selEnd = -1;  // -1: an empty selection at the caret
    int indicatorCurrent = 0;
    std::map<int, std::vector<std::pair<intptr_t, intptr_t>>> fills;  // indicator -> [start, end)
    std::string tip;
    int undoDepth = 0, undoActions = 0;
    intptr_t targetStart = 0, targetEnd = 0;
    std::map<uintptr_t, intptr_t> dwell;
    std::map<uintptr_t, intptr_t> checks;  // cmdID -> checked
    // autocompletion
    bool acActive = false;
    char acSeparator = ' ';
    std::string acList;
    intptr_t acEntered = 0;
    int acShows = 0, acCancels = 0;
    // docking panel
    NSView *panelView = nil;
    NSWindow *panelWindow = nil;
    std::vector<std::pair<uintptr_t, std::string>> toolbar;  // NPPM_ADDTOOLBARICON_FORDARKMODE: command, icon hint
    std::vector<std::string> opened;     // NPPM_DOOPEN requests
    std::vector<std::string> openFiles;  // what NPPM_GETOPENFILENAMES lists besides the active document
    intptr_t bufferId = 1;               // NPPM_GETCURRENTBUFFERID: the active document's (a test may open another)
    std::vector<uint32_t> unknown;
} H;

static intptr_t lineStart(intptr_t line) {
    intptr_t l = 0, p = 0;
    while (l < line && p < (intptr_t)H.doc.size()) {
        if (H.doc[(size_t)p] == '\n') ++l;
        ++p;
    }
    return p;
}

static intptr_t lineOf(intptr_t pos) {
    return (intptr_t)std::count(H.doc.begin(), H.doc.begin() + std::min<intptr_t>(pos, (intptr_t)H.doc.size()), '\n');
}

static void clearFills(int indicator, intptr_t from, intptr_t to) {
    std::vector<std::pair<intptr_t, intptr_t>> kept;
    for (auto r : H.fills[indicator]) {
        if (r.second <= from || r.first >= to) kept.push_back(r);
        else {
            if (r.first < from) kept.push_back({r.first, from});
            if (r.second > to) kept.push_back({to, r.second});
        }
    }
    H.fills[indicator] = kept;
}

static void notify(unsigned code, int ch = 0, intptr_t position = 0, int modType = 0, int updated = 0, const char *text = nullptr);

static intptr_t sendMessage(uintptr_t handle, uint32_t msg, uintptr_t w, intptr_t l) {
    if (handle == kNpp) {
        switch (msg) {
            case NPPM_GETCURRENTSCINTILLA: *(int *)l = 0; return 0;
            case NPPM_GETCURRENTBUFFERID: return H.bufferId;
            case NPPM_GETFULLCURRENTPATH: std::strncpy((char *)l, H.path.c_str(), 1023); return 0;
            case NPPM_GETPLUGINSCONFIGDIR: std::strncpy((char *)l, H.configDir.c_str(), 1023); return (intptr_t)H.configDir.size();
            case NPPM_ALLOCATEINDICATOR: *(int *)l = 9; return w == 7;
            case NPPM_SETMENUITEMCHECK: H.checks[w] = l; return 1;
            case NPPM_ISDARKMODEENABLED: return 0;
            case NPPM_DMM_REGISTERPANEL: H.panelView = (__bridge NSView *)(void *)w; return 1;
            case NPPM_DMM_SHOWPANEL:
                if (!H.panelWindow) {
                    H.panelWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 360, 440)
                                                                styleMask:NSWindowStyleMaskTitled
                                                                  backing:NSBackingStoreBuffered
                                                                    defer:YES];
                    H.panelWindow.releasedWhenClosed = NO;
                }
                H.panelWindow.contentView = H.panelView;
                return 1;
            case NPPM_DMM_HIDEPANEL: H.panelWindow.contentView = [[NSView alloc] init]; return 1;
            case NPPM_DMM_UNREGISTERPANEL: return 1;
            case NPPM_ADDTOOLBARICON_FORDARKMODE: H.toolbar.push_back({w, l ? (const char *)l : ""}); return 1;
            case NPPM_DOOPEN: {  // as the host: the file becomes the active document a moment later
                std::string file = l ? (const char *)l : "";
                H.opened.push_back(file);
                dispatch_async(dispatch_get_main_queue(), ^{
                    NSData *data = [NSData dataWithContentsOfFile:@(file.c_str())];
                    H.doc = data ? std::string((const char *)data.bytes, data.length) : std::string();
                    H.path = file;
                    H.pos = 0;
                    notify(NPPN_BUFFERACTIVATED);
                    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                });
                return 1;
            }
            case NPPM_SAVECURRENTFILEAS: {  // as the host: the document written there, and now that file
                std::string file = l ? (const char *)l : "";
                [[NSData dataWithBytes:H.doc.data() length:H.doc.size()] writeToFile:@(file.c_str()) atomically:YES];
                H.path = file;
                return 1;
            }
            case NPPM_GETNBOPENFILES: return (intptr_t)H.openFiles.size() + (H.path.empty() ? 0 : 1);
            case NPPM_GETOPENFILENAMES: {
                char **files = (char **)w;
                std::vector<std::string> all = H.openFiles;
                if (!H.path.empty()) all.insert(all.begin(), H.path);
                intptr_t n = 0;
                for (; n < l && n < (intptr_t)all.size(); ++n) std::strncpy(files[n], all[(size_t)n].c_str(), 1023);
                return n;
            }
        }
    } else if (handle == kSciMain || handle == kSciSecond) {
        switch (msg) {
            case SCI_GETLENGTH: return (intptr_t)H.doc.size();
            case SCI_GETMODIFY: return H.modified;
            case SCI_GETCHARACTERPOINTER: return (intptr_t)H.doc.c_str();
            case SCI_GETCODEPAGE: return SC_CP_UTF8;
            case SCI_GETEOLMODE: return SC_EOL_LF;
            case SCI_INDICSETSTYLE: case SCI_INDICSETFORE: case SCI_INDICSETUNDER: return 0;
            case SCI_GETINDICATORCURRENT: return H.indicatorCurrent;
            case SCI_SETINDICATORCURRENT: H.indicatorCurrent = (int)w; return 0;
            case SCI_INDICATORCLEARRANGE: clearFills(H.indicatorCurrent, (intptr_t)w, (intptr_t)w + l); return 0;
            case SCI_INDICATORFILLRANGE: H.fills[H.indicatorCurrent].push_back({(intptr_t)w, (intptr_t)w + l}); return 0;
            case SCI_CALLTIPSHOW: H.tip = (const char *)l; return 0;
            case SCI_CALLTIPCANCEL: H.tip.clear(); return 0;
            case SCI_GETCURRENTPOS: return H.pos;
            case SCI_GOTOPOS: H.pos = (intptr_t)w; return 0;
            case SCI_SETSEL: H.pos = l; return 0;
            case SCI_GETSELECTIONSTART: return H.selStart < 0 ? H.pos : H.selStart;
            case SCI_GETSELECTIONEND: return H.selEnd < 0 ? H.pos : H.selEnd;
            case SCI_SCROLLCARET: return 0;
            case SCI_ENSUREVISIBLEENFORCEPOLICY: return 0;
            case SCI_GRABFOCUS: return 0;
            case SCI_GETREADONLY: return 0;
            case SCI_BEGINUNDOACTION: ++H.undoDepth; ++H.undoActions; return 0;
            case SCI_ENDUNDOACTION: --H.undoDepth; return 0;
            case SCI_SETTARGETRANGE: H.targetStart = (intptr_t)w; H.targetEnd = l; return 0;
            case SCI_TARGETWHOLEDOCUMENT: H.targetStart = 0; H.targetEnd = (intptr_t)H.doc.size(); return 0;
            case SCI_REPLACETARGET: {
                std::string text((const char *)l, w);
                H.doc.replace((size_t)H.targetStart, (size_t)(H.targetEnd - H.targetStart), text);
                intptr_t delta = (intptr_t)text.size() - (H.targetEnd - H.targetStart);
                if (H.pos >= H.targetEnd) H.pos += delta;  // Scintilla keeps the caret after the edit
                else if (H.pos > H.targetStart) H.pos = H.targetStart + (intptr_t)text.size();
                return (intptr_t)w;
            }
            case SCI_SETMOUSEDWELLTIME: H.dwell[handle] = (intptr_t)w; return 0;
            case SCI_GETFIRSTVISIBLELINE: return 0;
            case SCI_SETFIRSTVISIBLELINE: return 0;
            case SCI_LINESONSCREEN: return 40;
            case SCI_DOCLINEFROMVISIBLE: return (intptr_t)w;
            case SCI_POSITIONFROMLINE: return lineStart((intptr_t)w);
            case SCI_GETLINEENDPOSITION: {
                intptr_t p = lineStart((intptr_t)w);
                while (p < (intptr_t)H.doc.size() && H.doc[(size_t)p] != '\n') ++p;
                return p;
            }
            case SCI_LINEFROMPOSITION: return lineOf((intptr_t)w);
            case SCI_AUTOCSETSEPARATOR: H.acSeparator = (char)w; return 0;
            case SCI_AUTOCSETIGNORECASE: return 0;
            case SCI_AUTOCSHOW: H.acActive = true; H.acEntered = (intptr_t)w; H.acList = (const char *)l; ++H.acShows; return 0;
            case SCI_AUTOCCANCEL: H.acActive = false; ++H.acCancels; return 0;
            case SCI_AUTOCACTIVE: return H.acActive;
        }
    }
    H.unknown.push_back(msg);
    return 0;
}

// Network senders for the Monitor tests: what WSJT-X, N1MM or GridTracker would send.
static void sendUdp(int port, const std::string &bytes) {
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    sockaddr_in a{};
    a.sin_len = sizeof a;
    a.sin_family = AF_INET;
    a.sin_port = htons((uint16_t)port);
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    sendto(fd, bytes.data(), bytes.size(), 0, (sockaddr *)&a, sizeof a);
    close(fd);
}
static bool sendTcp(int port, const std::string &bytes) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    sockaddr_in a{};
    a.sin_len = sizeof a;
    a.sin_family = AF_INET;
    a.sin_port = htons((uint16_t)port);
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    bool ok = connect(fd, (sockaddr *)&a, sizeof a) == 0 && send(fd, bytes.data(), bytes.size(), 0) == (ssize_t)bytes.size();
    close(fd);
    return ok;
}
// WSJT-X's NetworkMessage.hpp layout: big endian, utf8 = length + bytes, QDateTime = Julian day, ms, timespec.
static void bigEndian(std::string &o, uint64_t v, int n) {
    for (int i = n - 1; i >= 0; --i) o.push_back((char)((v >> (8 * i)) & 0xff));
}
static std::string qString(const std::string &s) {
    std::string o;
    bigEndian(o, s.size(), 4);
    return o + s;
}
static std::string wsjtxMessage(uint32_t type) {
    std::string o;
    bigEndian(o, 0xadbccbda, 4);
    bigEndian(o, 3, 4);
    bigEndian(o, type, 4);
    return o + qString("WSJT-X");
}
static std::string qDateTime(uint32_t ms) {  // 2026-10-09 (Julian day 2461323), UTC
    std::string o;
    bigEndian(o, 2461323, 8);
    bigEndian(o, ms, 4);
    bigEndian(o, 1, 1);
    return o;
}
static std::string wsjtxQsoLogged(const std::string &call, const std::string &mode, uint64_t hz, uint32_t onMs) {
    std::string o = wsjtxMessage(5) + qDateTime(onMs + 60000) + qString(call) + qString("FN31");
    bigEndian(o, hz, 8);
    o += qString(mode) + qString("-10") + qString("-12") + qString("30") + qString("") + qString("");
    o += qDateTime(onMs) + qString("") + qString("KW9D") + qString("EN52") + qString("") + qString("") + qString("");
    return o;
}
static std::string fileText(const std::string &path) {
    NSData *d = [NSData dataWithContentsOfFile:@(path.c_str())];
    return d ? std::string((const char *)d.bytes, d.length) : std::string();
}

static void pump(double seconds) {
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static PBENOTIFIED gNotify;

static void notify(unsigned code, int ch, intptr_t position, int modType, int updated, const char *text) {
    SCNotification n{};
    n.nmhdr.code = code;
    n.ch = ch;
    n.position = position;
    n.modificationType = modType;
    n.updated = updated;
    n.text = text;
    gNotify(&n);
}

// Type one character at the caret as Scintilla would: insert, SCN_MODIFIED, SCN_CHARADDED.
static void type(char c) {
    H.doc.insert((size_t)H.pos, 1, c);
    ++H.pos;
    notify(SCN_MODIFIED, 0, H.pos - 1, SC_MOD_INSERTTEXT);
    notify(SCN_CHARADDED, (unsigned char)c);
}

static void typeString(const char *s) {
    for (; *s; ++s) {
        type(*s);
        pump(0.01);
    }
}

static bool filledAt(int indicator, intptr_t pos) {
    for (auto r : H.fills[indicator])
        if (r.first <= pos && pos < r.second) return true;
    return false;
}

static size_t countFills(int indicator) { return H.fills[indicator].size(); }

static bool listHas(const char *item) {
    std::string sep(1, H.acSeparator), hay = sep + H.acList + sep, needle = sep + item + sep;
    return hay.find(needle) != std::string::npos;
}

static NSTableView *findTable(NSView *v) {
    if ([v isKindOfClass:NSTableView.class]) return (NSTableView *)v;
    for (NSView *s in v.subviews)
        if (NSTableView *t = findTable(s)) return t;
    return nil;
}

static NSString *findTitle(NSView *v) {
    for (NSView *s in v.subviews)
        if ([s isKindOfClass:NSTextField.class] && ((NSTextField *)s).font.pointSize > NSFont.smallSystemFontSize &&
            !((NSTextField *)s).editable)
            return ((NSTextField *)s).stringValue;
    return @"";
}

static NSString *cell(NSTableView *t, NSInteger row, NSString *column) {
    NSTableColumn *col = [t tableColumnWithIdentifier:column];
    NSView *v = [t.delegate tableView:t viewForTableColumn:col row:row];
    return [v isKindOfClass:NSTextField.class] ? ((NSTextField *)v).stringValue : @"";
}

static NSGridView *findGrid(NSView *v) {
    if ([v isKindOfClass:NSGridView.class]) return (NSGridView *)v;
    for (NSView *s in v.subviews)
        if (NSGridView *g = findGrid(s)) return g;
    return nil;
}

static NSButton *findButton(NSView *v, NSString *title) {
    if ([v isKindOfClass:NSButton.class] && [((NSButton *)v).title isEqualToString:title]) return (NSButton *)v;
    for (NSView *s in v.subviews)
        if (NSButton *b = findButton(s, title)) return b;
    return nil;
}

static NSTextField *summaryLabel(NSView *v) {  // the wrapping label under the grid
    for (NSView *s in v.subviews)
        if ([s isKindOfClass:NSTextField.class] && !((NSTextField *)s).editable && ((NSTextField *)s).maximumNumberOfLines == 4)
            return (NSTextField *)s;
    return nil;
}

static NSView *panelView(NSWindow *w);
static bool panelShown(NSWindow *w);

// The New QSO window's control for a field (its view asked of the panel: docked under containment its window has none).
static NSTextField *qsoControl(NSWindow *w, NSString *name) {
    NSGridView *grid = findGrid(panelView(w));
    for (NSInteger r = 0; r < grid.numberOfRows; ++r) {
        NSTextField *label = (NSTextField *)[grid cellAtColumnIndex:0 rowIndex:r].contentView;
        if ([label.stringValue isEqualToString:name]) return (NSTextField *)[grid cellAtColumnIndex:1 rowIndex:r].contentView;
    }
    return nil;
}

static NSWindow *qsoWindow() {
    for (NSWindow *w in NSApp.windows)
        if ([w.title isEqualToString:@"QSO"]) return w;
    return nil;
}

static void collect(NSView *v, Class cls, NSMutableArray *out);

static NSView *viewWithIdentifier(NSView *v, NSString *ident);

// The New QSO "Look up:" row (label and popup) and the line under it.
static NSStackView *lookupRow(NSWindow *w) {
    NSMutableArray *stacks = [NSMutableArray array];
    collect(panelView(w), NSStackView.class, stacks);
    for (NSStackView *s in stacks) {
        NSArray *v = s.arrangedSubviews;
        if (v.count >= 2 && [v[0] isKindOfClass:NSTextField.class] && [((NSTextField *)v[0]).stringValue isEqualToString:@"Look up:"])
            return s;
    }
    return nil;
}
// A lookup's facts, "Name: fact" each, " | " between: QSO Details' (`qsodetails.facts`), or New QSO's
// message (`qso.facts`).
static std::string lookupInfo(NSWindow *w, NSString *grid = @"qso.facts") {
    NSGridView *g = (NSGridView *)viewWithIdentifier(panelView(w), grid);
    if (!g) return "(no lookup facts)";
    std::string out;
    for (NSInteger r = 0; r < g.numberOfRows; ++r) {
        NSTextField *name = (NSTextField *)[g cellAtColumnIndex:0 rowIndex:r].contentView, *value = (NSTextField *)[g cellAtColumnIndex:1 rowIndex:r].contentView;
        std::string n = [name isKindOfClass:NSTextField.class] ? name.stringValue.UTF8String : "";
        std::string v = [value isKindOfClass:NSTextField.class] ? value.stringValue.UTF8String : "";
        out += (out.empty() ? "" : " | ") + (n.empty() ? v : n + ": " + v);
    }
    return out;
}

// A panel shown from the Panels menu ("clocks", "contactmap"...), as a person would; then its window.
static NSWindow *showPanel(NSString *panel, NSString *title) {
    for (NSWindow *w in NSApp.windows)  // shown already: the menu would hide it
        if ([w.title isEqualToString:title] && w.visible) return w;
    NSMenuItem *show = nil;
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:[@"org.nextpad.adiflint.panels." stringByAppendingString:panel]]) show = mi;
            if (mi.submenu) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    if (show) [show.menu performActionForItemAtIndex:[show.menu indexOfItem:show]];
    pump(0.3);
    for (NSWindow *w in NSApp.windows)
        if ([w.title isEqualToString:title] && w.visible) return w;
    return nil;
}

// The lookup's facts, where they are now: QSO Details (opened from the Panels menu when it isn't;
// it works them out while it is open).
static std::string detailsFacts() {
    auto details = []() -> NSWindow * {
        for (NSWindow *w in NSApp.windows)
            if ([w.title isEqualToString:@"QSO Details"] && panelShown(w)) return w;
        return nil;
    };
    NSWindow *dw = details();
    if (!dw) {
        NSMenuItem *show = nil;
        std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
            for (NSMenuItem *mi in m.itemArray) {
                if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.qsodetails"]) show = mi;
                if (mi.submenu) seek(mi.submenu);
            }
        };
        seek(NSApp.mainMenu);
        if (show) [show.menu performActionForItemAtIndex:[show.menu indexOfItem:show]];
        pump(0.3);
        dw = details();
    }
    return dw ? lookupInfo(dw, @"qsodetails.facts") : std::string("(no QSO Details)");
}

static std::string utcDate() {
    time_t now = time(nullptr);
    struct tm t;
    gmtime_r(&now, &t);
    char b[16];
    strftime(b, sizeof b, "%Y%m%d", &t);
    return b;
}

static NSWindow *windowTitled(NSString *title) {
    for (NSWindow *w in NSApp.windows)
        if ([w.title isEqualToString:title]) return w;
    return nil;
}

static NSWindow *windowIdentified(NSString *ident) {
    for (NSWindow *w in NSApp.windows)
        if ([w.identifier isEqualToString:ident]) return w;
    return nil;
}

// A panel's view controller while the console holds it under containment (windowing::containment(), PanelHost.h): a child of
// the console window's, titled as its panel is. Its own window then has no content and says it is hidden (G2), so a check
// asks the panel, not the window. None with containment off, or for a panel not contained.
static NSViewController *containedController(NSWindow *w) {
    for (NSViewController *vc in windowIdentified(@"console.window").contentViewController.childViewControllers)
        if (w && [vc.title isEqualToString:w.title]) return vc;
    return nil;
}

// A panel's view, asked of the panel: its view controller's while the console holds it under containment (behind a tab too),
// else its window's content, which the console answers for while it is docked without containment.
static NSView *panelView(NSWindow *w) {
    NSViewController *vc = containedController(w);
    return vc ? vc.view : w.contentView;
}

// Whether a panel shows, asked of the panel: in the console (its frame, or behind a tab) while the console holds it under
// containment, else its window's answer, which the console gives while it is docked without containment.
static bool panelShown(NSWindow *w) {
    return containedController(w) ? windowIdentified(@"console.window").visible : w.visible;
}

// The window a panel is docked in, asked of the panel: contained, its view controller's parent's (its window's dockHost stays nil,
// G2); else its window's dockHost, which the console sets while it is docked without containment.
static NSWindow *dockedIn(NSWindow *w) {
    if (NSViewController *vc = containedController(w)) return vc.parentViewController.view.window;
    return w && [w respondsToSelector:NSSelectorFromString(@"dockHost")] ? [w valueForKey:@"dockHost"] : nil;
}

// The timers +[NSTimer timerWithTimeInterval:repeats:block:] makes while captureTimers is on (ui::every's, in the common modes): a
// check fires a panel's own timer (Activations & Spots' minute) rather than wait for it.
static NSMutableArray<NSTimer *> *gTimersMade;
@interface NSTimer (HarnessCapture)
@end
@implementation NSTimer (HarnessCapture)
+ (NSTimer *)harness_timerWithTimeInterval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *timer))block {
    NSTimer *t = [self harness_timerWithTimeInterval:interval repeats:repeats block:block];  // NSTimer's own: the two are exchanged
    [gTimersMade addObject:t];
    return t;
}
@end
static void captureTimers(bool on) {
    static bool capturing = false;
    if (on == capturing) return;
    capturing = on;
    if (on) gTimersMade = [NSMutableArray array];
    method_exchangeImplementations(class_getClassMethod(NSTimer.class, @selector(timerWithTimeInterval:repeats:block:)),
                                   class_getClassMethod(NSTimer.class, @selector(harness_timerWithTimeInterval:repeats:block:)));
}

// The window the plugin is told is key while keyWindowIs gives one (the harness's application is never active, so it has none): a
// check of the field being typed in, which the console finds in the key window.
static NSWindow *gKeyWindow;
@interface NSApplication (HarnessKey)
@end
@implementation NSApplication (HarnessKey)
- (NSWindow *)harness_keyWindow {
    return gKeyWindow ?: [self harness_keyWindow];  // NSApplication's own: the two are exchanged
}
@end
static void keyWindowIs(NSWindow *w) {
    static bool exchanged = false;
    gKeyWindow = w;
    if ((w != nil) == exchanged) return;
    exchanged = w != nil;
    method_exchangeImplementations(class_getInstanceMethod(NSApplication.class, @selector(keyWindow)),
                                   class_getInstanceMethod(NSApplication.class, @selector(harness_keyWindow)));
}

// The popup offering `item` (a window can have several).
static NSPopUpButton *findPopupWith(NSView *v, NSString *item) {
    if ([v isKindOfClass:NSPopUpButton.class] && [(NSPopUpButton *)v itemWithTitle:item]) return (NSPopUpButton *)v;
    for (NSView *s in v.subviews)
        if (NSPopUpButton *p = findPopupWith(s, item)) return p;
    return nil;
}

static NSPopUpButton *findPopup(NSView *v) {
    if ([v isKindOfClass:NSPopUpButton.class]) return (NSPopUpButton *)v;
    for (NSView *s in v.subviews)
        if (NSPopUpButton *p = findPopup(s)) return p;
    return nil;
}

// A visible label containing `text`, or nil.
// The switch in the row of the setting named `title` (a toggle row: its name, then its switch).
static NSSwitch *toggleBeside(NSView *v, NSString *title) {
    if ([v isKindOfClass:NSTextField.class] && [((NSTextField *)v).stringValue isEqualToString:title])
        for (NSView *sibling in v.superview.subviews)
            if ([sibling isKindOfClass:NSSwitch.class]) return (NSSwitch *)sibling;
    for (NSView *child in v.subviews)
        if (NSSwitch *found = toggleBeside(child, title)) return found;
    return nil;
}

// The ? beside a card's explanation (its details are in a popover).
static NSButton *infoButtonIn(NSView *v) {
    if ([v isKindOfClass:NSButton.class] && [v.accessibilityLabel isEqualToString:@"More information"]) return (NSButton *)v;
    for (NSView *child in v.subviews)
        if (NSButton *found = infoButtonIn(child)) return found;
    return nil;
}

static NSString *labelContaining(NSView *v, NSString *text) {
    if (v.hidden || [v isKindOfClass:NSTableView.class]) return nil;  // a table's cells aren't labels
    if ([v.identifier isEqualToString:@"map.contact.title"]) return nil;  // the Map's contact title repeats its description's subject
    if ([v isKindOfClass:NSTextField.class] && [((NSTextField *)v).stringValue containsString:text]) return ((NSTextField *)v).stringValue;
    for (NSView *s in v.subviews)
        if (NSString *found = labelContaining(s, text)) return found;
    return nil;
}

static NSString *labelWithLines(NSView *v, NSInteger lines) {  // the status label (wrapping, N lines)
    for (NSView *s in v.subviews)
        if ([s isKindOfClass:NSTextField.class] && !((NSTextField *)s).editable && ((NSTextField *)s).maximumNumberOfLines == lines)
            return ((NSTextField *)s).stringValue;
    return @"";
}

// The review table as "record CALL FIELD=value" strings.
static std::vector<std::string> reviewRows(NSTableView *t) {
    std::vector<std::string> out;
    NSInteger n = [t.dataSource numberOfRowsInTableView:t];
    for (NSInteger r = 0; r < n; ++r) {
        auto text = [&](NSString *col) {
            NSView *v = [t.delegate tableView:t viewForTableColumn:[t tableColumnWithIdentifier:col] row:r];
            return std::string(((NSTextField *)v).stringValue.UTF8String);
        };
        out.push_back(text(@"record") + " " + text(@"call") + " " + text(@"field") + "=" + text(@"value"));
    }
    return out;
}

static bool hasRow(const std::vector<std::string> &rows, const std::string &row) {
    return std::find(rows.begin(), rows.end(), row) != rows.end();
}

static void waitForStatus(NSWindow *w, NSString *needle, double seconds) {
    for (int i = 0; i < (int)(seconds / 0.05) && ![labelWithLines(w.contentView, 3) containsString:needle]; ++i) pump(0.05);
}

static void collect(NSView *v, Class cls, NSMutableArray *out) {
    if ([v isKindOfClass:cls]) [out addObject:v];
    for (NSView *s in v.subviews) collect(s, cls, out);
}

// An account's card in the Accounts list: its username and password fields, its status pill and its title.
struct SettingsRow {
    NSTextField *user = nil;
    NSSecureTextField *secret = nil;
    NSTextField *pill = nil;  // the group's status pill, in its heading
    NSTextField *title = nil;
    NSView *box = nil;
};
static NSView *viewWithIdentifier(NSView *v, NSString *ident) {
    if ([v.identifier isEqualToString:ident]) return v;
    for (NSView *s in v.subviews)
        if (NSView *f = viewWithIdentifier(s, ident)) return f;
    return nil;
}
// Settings: its own window (it was a card in the Map), and done with it (the window closed).
static NSWindow *settingsWindow() {
    for (NSWindow *w in NSApp.windows)
        if ([w.identifier isEqualToString:@"settings.window"] && viewWithIdentifier(w.contentView, @"settings")) return w;
    return nil;
}
static void doneWithSettings() { [settingsWindow() orderOut:nil]; }
static void closeSettings() { doneWithSettings(); }
// Select the sidebar category containing a settings group ("settings.station", "settings.account.qrz-xml"...).
static void openSettingsGroup(NSWindow *w, NSString *ident) {
    NSString *category = [ident hasPrefix:@"settings.station"] ? @"station"
                         : [ident hasPrefix:@"settings.profile"] || [ident hasPrefix:@"settings.tqsl"] ? @"profiles"
                         : [ident hasPrefix:@"settings.editor"] ? @"editor"
                         : [ident hasPrefix:@"settings.accounts"] || [ident hasPrefix:@"settings.account."] ? @"accounts"
                         : [ident hasPrefix:@"settings.country"] || [ident hasPrefix:@"settings.lotwusers"] || [ident hasPrefix:@"settings.iota"] ? @"data"
                         : [ident hasPrefix:@"settings.pota"] || [ident hasPrefix:@"settings.outlines"] ? @"pota"
                         : [ident hasPrefix:@"settings.mapdetail"] ? @"map"
                         : [ident hasPrefix:@"settings.spots"] ? @"spot-sources"
                         : [ident hasPrefix:@"settings.applications"] || [ident hasPrefix:@"settings.apps."] ? @"applications"
                                                                  : @"application";
    NSButton *button = w ? (NSButton *)viewWithIdentifier(w.contentView, [@"settings.nav." stringByAppendingString:category]) : nil;
    [button performClick:nil];
    [w.contentView layoutSubtreeIfNeeded];
}
// An account's card, by its identifier ("settings.account.qrz-xml", or "settings.account.qrz-logbook.W1AW" for a log's): in
// Settings' lists, or in Add Account's sheet (".new" for the one being set up).
static SettingsRow accountRow(NSWindow *w, NSString *ident) {
    SettingsRow r;
    r.box = viewWithIdentifier(w.contentView, ident);
    if (!r.box) return r;
    r.user = (NSTextField *)viewWithIdentifier(r.box, @"account.user");
    r.secret = (NSSecureTextField *)viewWithIdentifier(r.box, @"account.secret");
    r.pill = (NSTextField *)viewWithIdentifier(r.box, @"account.pill");
    r.title = (NSTextField *)viewWithIdentifier(r.box, @"account.title");
    return r;
}
// The integration catalog's id for each of the plugin's sources (Lookup.h's ADIFSource; data/integrations/catalog.json).
static NSString *integrationId(NSInteger source) {
    switch (source) {
        case 0: return @"qrz-xml";
        case 1: return @"hamqth";
        case 2: return @"lotw";
        case 3: return @"qrz-logbook";
        case 4: return @"clublog";
        case 6: return @"eqsl";
        case 7: return @"tqsl";
        case 8: return @"wrl";
        case 9: return @"hrdlog";
    }
    return @"";
}
static SettingsRow settingsRow(NSWindow *w, NSInteger source) {
    return accountRow(w, [@"settings.account." stringByAppendingString:integrationId(source)]);
}
// Opens a card as a click on its chevron does, if it is closed.
static void openAccount(const SettingsRow &r) {
    NSView *body = viewWithIdentifier(r.box, @"account.body");
    if (body && body.hidden) [(NSButton *)viewWithIdentifier(r.box, @"account.chevron") performClick:nil];
}

// With ADIFLINT_SNAPSHOT_DIR set, save a window as a PNG (dark appearance, like
// the user's setup) so its layout can be looked at without the real editor.
// A sample log for the documentation's screenshots: a few hundred QSOs with stations in
// cities worldwide (approximate places), generated calls, bands, modes and confirmations
// from a fixed seed so the pictures don't change from run to run. No real log.
static std::string demoLog() {
    struct City {
        double lat, lon;
        const char *prefix;
        int weight;  // how many QSOs, at most
    };
    static const City cities[] = {
        {47.6, -122.3, "K7", 6},    {45.5, -122.7, "W7", 5},    {37.8, -122.4, "W6", 7},    {34.05, -118.25, "K6", 8},  {32.7, -117.2, "N6", 4},
        {33.45, -112.07, "K7", 5},  {39.74, -104.99, "W0", 6},  {40.76, -111.89, "N7", 3},  {32.78, -96.8, "K5", 6},   {29.76, -95.37, "W5", 6},
        {30.27, -97.74, "N5", 4},   {39.1, -94.58, "K0", 5},    {44.98, -93.27, "W0", 6},   {38.63, -90.2, "K0", 5},    {29.95, -90.07, "W5", 3},
        {33.75, -84.39, "K4", 7},   {25.76, -80.19, "W4", 5},   {27.95, -82.46, "K4", 4},   {35.23, -80.84, "N4", 5},   {36.16, -86.78, "W4", 5},
        {42.33, -83.05, "K8", 6},   {41.5, -81.69, "W8", 5},    {40.44, -79.99, "N3", 5},   {38.9, -77.04, "K3", 6},    {39.95, -75.17, "W3", 6},
        {40.71, -74.0, "K2", 8},    {42.36, -71.06, "W1", 7},   {44.48, -73.21, "N1", 3},   {35.08, -106.65, "K5", 3},  {43.6, -116.2, "W7", 3},
        {46.87, -96.79, "K0", 3},   {41.26, -95.94, "W0", 3},   {43.07, -89.4, "K9", 6},    {39.77, -86.16, "W9", 5},   {41.88, -87.63, "N9", 7},
        {61.2, -149.9, "KL7", 2},   {21.3, -157.86, "KH6", 2},  {43.65, -79.38, "VE3", 5},  {45.5, -73.57, "VE2", 3},   {49.28, -123.12, "VE7", 3},
        {51.05, -114.07, "VE6", 3}, {49.9, -97.14, "VE4", 2},   {44.65, -63.57, "VE1", 2},  {19.43, -99.13, "XE1", 3},  {20.67, -103.35, "XE2", 2},
        {18.47, -66.1, "KP4", 2},   {23.11, -82.37, "CO2", 2},  {18.49, -69.93, "HI8", 2},  {18.0, -76.8, "6Y5", 1},    {4.71, -74.07, "HK3", 2},
        {10.48, -66.9, "YV5", 2},   {-12.05, -77.04, "OA4", 2}, {-0.18, -78.47, "HC1", 1},  {-33.45, -70.67, "CE3", 2}, {-34.6, -58.38, "LU2", 3},
        {-34.9, -56.16, "CX2", 1},  {-23.55, -46.63, "PY2", 3}, {-22.9, -43.2, "PY1", 2},   {-15.8, -47.9, "PY7", 1},   {51.5, -0.13, "G4", 5},
        {53.48, -2.24, "M0", 3},    {55.86, -4.25, "GM4", 2},   {53.35, -6.26, "EI4", 2},   {48.86, 2.35, "F5", 4},     {45.76, 4.84, "F6", 2},
        {40.42, -3.7, "EA4", 3},    {41.39, 2.17, "EA3", 3},    {38.72, -9.14, "CT1", 2},   {41.9, 12.5, "I0", 3},      {45.46, 9.19, "I2", 3},
        {52.52, 13.4, "DL1", 4},    {48.14, 11.58, "DL5", 3},   {53.55, 9.99, "DL2", 3},    {52.37, 4.9, "PA3", 3},     {50.85, 4.35, "ON4", 2},
        {47.38, 8.54, "HB9", 2},    {48.21, 16.37, "OE1", 2},   {50.08, 14.44, "OK1", 2},   {52.23, 21.01, "SP5", 3},   {47.5, 19.04, "HA5", 2},
        {59.33, 18.07, "SM0", 2},   {59.91, 10.75, "LA2", 2},   {60.17, 24.94, "OH2", 2},   {55.68, 12.57, "OZ1", 2},   {37.98, 23.73, "SV1", 2},
        {44.43, 26.1, "YO3", 2},    {50.45, 30.52, "UR5", 2},   {55.75, 37.62, "UA3", 3},   {59.94, 30.31, "UA1", 2},   {64.15, -21.94, "TF3", 1},
        {41.01, 28.98, "TA1", 2},   {-33.92, 18.42, "ZS1", 2},  {-26.2, 28.05, "ZS6", 2},   {-1.29, 36.82, "5Z4", 1},   {30.04, 31.24, "SU1", 1},
        {33.57, -7.59, "CN8", 1},   {14.72, -17.47, "6W1", 1},  {6.52, 3.38, "5N7", 1},     {28.1, -15.41, "EA8", 2},   {35.68, 139.69, "JA1", 4},
        {34.69, 135.5, "JA3", 3},   {37.57, 126.98, "HL1", 2},  {39.9, 116.4, "BY1", 1},    {22.32, 114.17, "VR2", 1},  {25.03, 121.56, "BV2", 1},
        {14.6, 120.98, "DU1", 1},   {13.76, 100.5, "HS0", 1},   {1.35, 103.82, "9V1", 1},   {3.14, 101.69, "9M2", 1},   {-6.2, 106.85, "YB0", 1},
        {28.61, 77.21, "VU2", 1},   {25.2, 55.27, "A61", 1},    {32.08, 34.78, "4X4", 1},   {55.03, 82.92, "UA9", 1},   {43.24, 76.95, "UN7", 1},
        {-33.87, 151.21, "VK2", 3}, {-37.81, 144.96, "VK3", 2}, {-27.47, 153.03, "VK4", 2}, {-31.95, 115.86, "VK6", 1}, {-36.85, 174.76, "ZL1", 2},
        {-41.29, 174.78, "ZL2", 1}, {-18.14, 178.44, "3D2", 1}, {-17.53, -149.57, "FO5", 1}, {13.44, 144.79, "KH2", 1}};
    unsigned seed = 73;
    auto next = [&]() { return seed = seed * 1103515245u + 12345u, (seed >> 16) & 0x7FFF; };
    auto field = [](const char *name, const std::string &v) { return "<" + std::string(name) + ":" + std::to_string(v.size()) + ">" + v + " "; };
    auto grid = [](double lat, double lon) {
        double x = lon + 180, y = lat + 90;
        std::string g;
        g += (char)('A' + (int)(x / 20)), g += (char)('A' + (int)(y / 10));
        g += (char)('0' + (int)std::fmod(x, 20) / 2), g += (char)('0' + (int)std::fmod(y, 10));
        g += (char)('a' + (int)(std::fmod(x, 2) * 12)), g += (char)('a' + (int)(std::fmod(y, 1) * 24));
        return g;
    };
    static const char *const bands[] = {"20m", "20m", "20m", "20m", "20m", "40m", "40m", "40m", "40m", "15m", "15m", "15m",
                                        "17m", "17m", "30m", "30m", "10m", "10m", "80m", "80m", "12m", "160m", "6m"};
    static const char *const modes[] = {"FT8", "FT8", "FT8", "CW", "CW", "SSB", "SSB", "FT4"};
    std::string out = "Sample log for the ADIF Lint documentation\n" + field("ADIF_VER", "3.1.7") + field("PROGRAMID", "ADIF Lint") + "<EOH>\n";
    for (const City &c : cities) {
        int n = 1 + (int)(next() % c.weight);
        for (int k = 0; k < n; ++k) {
            double lat = c.lat + ((int)(next() % 200) - 100) / 100.0, lon = c.lon + ((int)(next() % 200) - 100) / 100.0;
            std::string call = std::string(c.prefix) + (char)('A' + next() % 26) + (char)('A' + next() % 26) + (char)('Q' + next() % 10);
            if (std::isdigit((unsigned char)call[call.size() - 4]) == 0 && std::strlen(c.prefix) < 3) call.insert(std::strlen(c.prefix), "1");
            int day = (int)(next() % 1000);  // from 2024-01-01
            int y = 2024 + day / 365, doy = day % 365, m = 1 + doy / 31, d = 1 + doy % 28;
            if (m > 12) m = 12;
            char date[9], time[5];
            snprintf(date, sizeof date, "%04d%02d%02d", y > 2026 ? 2026 : y, m, d);
            snprintf(time, sizeof time, "%02d%02d", (int)(next() % 24), (int)(next() % 60));
            const char *band = bands[next() % (sizeof bands / sizeof *bands)], *mode = modes[next() % (sizeof modes / sizeof *modes)];
            std::string rec = field("QSO_DATE", date) + field("TIME_ON", time) + field("CALL", call) + field("BAND", band);
            if (std::string(mode) == "FT4") rec += field("MODE", "MFSK") + field("SUBMODE", "FT4");
            else if (std::string(mode) == "SSB") rec += field("MODE", "SSB") + field("SUBMODE", std::string(band) == "40m" || std::string(band) == "80m" || std::string(band) == "160m" ? "LSB" : "USB");
            else rec += field("MODE", mode);
            rec += field("GRIDSQUARE", grid(lat, lon)) + field("STATION_CALLSIGN", "KW9D") + field("MY_GRIDSQUARE", "EN52wa");
            if (next() % 100 < 55) rec += field("LOTW_QSL_RCVD", "Y");
            if (c.prefix[0] == 'K' || c.prefix[0] == 'W' || c.prefix[0] == 'N') {
                if (next() % 100 < 12) rec += field("SIG", "POTA") + field("SIG_INFO", "US-" + std::to_string(1000 + next() % 9000));
            }
            out += rec + "<EOR>\n";
        }
    }
    return out;
}

static void snapshotView(NSView *v, const char *name);
static void snapshot(NSWindow *w, const char *name) {
    if (!getenv("ADIFLINT_SNAPSHOT_DIR") || !w) return;
    w.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    snapshotView(w.contentView, name);
}

// A view as a PNG, all of it (scrolled out of sight or not), in its window's appearance.
static void snapshotView(NSView *v, const char *name) {
    const char *dir = getenv("ADIFLINT_SNAPSHOT_DIR");
    if (!dir || !v) return;
    [v layoutSubtreeIfNeeded];
    NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
    [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
    // The window background is drawn by the window frame, not the content view:
    // compose the content over a dark-mode window colour so light text shows.
    NSBitmapImageRep *out = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:rep.pixelsWide
                                                                    pixelsHigh:rep.pixelsHigh
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSCalibratedRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    out.size = rep.size;
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:out]];
    [[NSColor colorWithCalibratedRed:0.17 green:0.17 blue:0.18 alpha:1] setFill];
    NSRectFill(NSMakeRect(0, 0, rep.size.width, rep.size.height));
    [rep drawInRect:NSMakeRect(0, 0, rep.size.width, rep.size.height)
           fromRect:NSZeroRect
          operation:NSCompositingOperationSourceOver
           fraction:1
     respectFlipped:NO
              hints:nil];
    [NSGraphicsContext restoreGraphicsState];
    NSData *png = [out representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    [png writeToFile:[NSString stringWithFormat:@"%s/%s.png", dir, name] atomically:YES];
}

// A view's area in window coordinates, clipped by the scroll views it is in:
// table rows scrolled out of sight are hidden, not overlapping.
static NSRect visibleInWindow(NSView *v) {
    NSRect r = [v convertRect:v.bounds toView:nil];
    for (NSView *p = v.superview; p; p = p.superview)
        if ([p isKindOfClass:NSClipView.class]) r = NSIntersectionRect(r, [p convertRect:p.bounds toView:nil]);
    return r;
}

// Overlapping controls are the symptom of a broken layout: no two sibling
// controls in a window may intersect.
static int overlaps(NSView *root) {
    NSMutableArray *controls = [NSMutableArray array];
    collect(root, NSControl.class, controls);
    int n = 0;
    for (NSUInteger i = 0; i < controls.count; ++i)
        for (NSUInteger j = i + 1; j < controls.count; ++j) {
            NSView *a = controls[i], *b = controls[j];
            if (a.isHiddenOrHasHiddenAncestor || b.isHiddenOrHasHiddenAncestor || [a isDescendantOf:b] || [b isDescendantOf:a]) continue;
            // Overlay scroll bars are drawn over their content by design.
            if ([a isKindOfClass:NSScroller.class] || [b isKindOfClass:NSScroller.class]) continue;
            if (!a.window || a.superview.hidden || b.superview.hidden) continue;
            NSRect ra = visibleInWindow(a), rb = visibleInWindow(b);
            if (NSIsEmptyRect(ra) || NSIsEmptyRect(rb)) continue;
            if (NSWidth(NSIntersectionRect(ra, rb)) > 1 && NSHeight(NSIntersectionRect(ra, rb)) > 1) {
                ++n;
                if (getenv("ADIFLINT_DEBUG_OVERLAPS"))
                    std::printf("  overlap: %s %s %s / %s %s %s\n", NSStringFromClass([a class]).UTF8String, NSStringFromRect(ra).UTF8String,
                                ([a isKindOfClass:NSButton.class] ? ((NSButton *)a).title : a.identifier).UTF8String, NSStringFromClass([b class]).UTF8String,
                                NSStringFromRect(rb).UTF8String, ([b isKindOfClass:NSButton.class] ? ((NSButton *)b).title : b.identifier).UTF8String);
            }
        }
    return n;
}

static std::vector<std::string> qsoRowNames(NSWindow *w) {  // New QSO's, asked of the panel (qsoControl)
    std::vector<std::string> out;
    NSGridView *grid = findGrid(panelView(w));
    for (NSInteger r = 0; r < grid.numberOfRows; ++r)
        out.push_back(((NSTextField *)[grid cellAtColumnIndex:0 rowIndex:r].contentView).stringValue.UTF8String);
    return out;
}

static NSInteger tableRowNamed(NSTableView *t, NSString *name) {
    NSInteger n = [t.dataSource numberOfRowsInTableView:t];
    for (NSInteger r = 0; r < n; ++r) {
        NSView *v = [t.delegate tableView:t viewForTableColumn:[t tableColumnWithIdentifier:@"name"] row:r];
        if ([((NSTextField *)v).stringValue isEqualToString:name]) return r;
    }
    return -1;
}

static bool contains(const std::vector<std::string> &v, const char *x) { return std::find(v.begin(), v.end(), x) != v.end(); }

// What a drag destination is told of a drag in progress: where the pointer is (in the window) and what is on the
// pasteboard. The real NSDraggingInfo comes only from a mouse drag the window server tracks.
@interface FakeDrag : NSObject
@property NSPoint draggingLocation;
@property(strong) NSPasteboard *draggingPasteboard;
@end
@implementation FakeDrag
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        // Keep test windows (New QSO) from taking focus on the desktop.
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        if (argc < 3) {
            std::fprintf(stderr, "usage: host_harness ADIFLint.dylib LOOKUP_FIXTURE_DIR\n");
            return 2;
        }
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", argv[2], 1);  // lookups read fixtures, never the network
        NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
        NSString *tqslDir = [tmp stringByAppendingPathComponent:@"tqsl-data"];  // never the developer's own TQSL data
        setenv("ADIFLINT_TEST_TQSL_DIR", tqslDir.UTF8String, 1);
        if (getenv("ADIFLINT_TEST_CONTAINMENT")) setenv("ADIFLINT_CONTAINMENT", "1", 0);  // its checks: the flag on, unless set already
        [[NSFileManager defaultManager] createDirectoryAtPath:tmp withIntermediateDirectories:YES attributes:nil error:nil];
        H.configDir = tmp.UTF8String;
        if (getenv("ADIFLINT_TEST_CONTAINMENT"))  // its checks: the owner's clocks saved before the plugin reads its settings (six,
            // digital, 12-hour without seconds, so each shows AM or PM; `face=dial` is only their analog face remembered)
            [@"clockZones=America/New_York,local,America/Denver,America/Los_Angeles,Pacific/Honolulu,UTC\n"
             @"clockLooks=America/New_York face=dial hours=12 seconds=no;local face=dial hours=12 seconds=no;America/Denver face=dial hours=12 "
             @"seconds=no;America/Los_Angeles face=dial hours=12 seconds=no;Pacific/Honolulu face=dial hours=12 seconds=no;UTC face=dial "
             @"hours=12 seconds=no\n" writeToFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] atomically:YES encoding:NSUTF8StringEncoding
                                         error:nil];
        if (getenv("ADIFLINT_TEST_UNOPENED_MAP"))  // its checks: the Chasing style saved before the plugin reads its settings
            [@"mapOperatingStyle=chasing\n" writeToFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] atomically:YES
                                                encoding:NSUTF8StringEncoding error:nil];

        void *lib = dlopen(argv[1], RTLD_LAZY | RTLD_LOCAL);
        if (!lib) {
            std::printf("FAIL dlopen: %s\n", dlerror());
            return 1;
        }
        auto setInfo = (PFUNCSETINFO)dlsym(lib, "setInfo");
        auto getName = (PFUNCGETNAME)dlsym(lib, "getName");
        auto getFuncsArray = (PFUNCGETFUNCSARRAY)dlsym(lib, "getFuncsArray");
        gNotify = (PBENOTIFIED)dlsym(lib, "beNotified");
        auto messageProc = (PMESSAGEPROC)dlsym(lib, "messageProc");
        CHECK(setInfo && getName && getFuncsArray && gNotify && messageProc, "all five exports resolve");
        if (gFailures) return 1;

        // A header and one record whose CALL length is wrong (4, data is 6 bytes).
        H.doc = "test\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                "<QSO_DATE:8>20240115 <TIME_ON:4>1830 <CALL:4>VE3AAA <BAND:3>20m <MODE:2>CW <EOR>\n";
        const intptr_t callTag = (intptr_t)H.doc.find("<CALL:4>");

        NppData data{kNpp, kSciMain, kSciSecond, sendMessage};
        setInfo(data);
        CHECK(std::strcmp(getName(), "ADIF Lint") == 0, "plugin name: %s", getName());
        int n = 0;
        FuncItem *items = getFuncsArray(&n);
        CHECK(n == 42, "42 menu entries (36 commands, 6 separators), got %d", n);
        std::map<std::string, FuncItem *> byName;
        int nextId = 22000;
        for (int i = 0; i < n; ++i) {
            if (items[i]._pFunc) items[i]._cmdID = nextId++;  // as the host does
            byName[items[i]._itemName] = &items[i];
            CHECK(items[i]._pShKey == nullptr, "no default shortcuts (host ignores them)");
        }
        auto runItem = [&](const char *name) {
            FuncItem *f = byName.count(name) ? byName[name] : nullptr;
            CHECK(f && f->_pFunc, "menu item %s exists", name);
            if (f && f->_pFunc) f->_pFunc();
        };
        // Windows reached through Import..., Export..., Upload... and Enrich Log...: the menu
        // item opens the one used last, and its popup switches (the way a user gets there).
        struct Hub {
            const char *old, *menu;
            NSString *item;
        };
        // An item only that family's popup has (Import and Upload both offer eQSL).
        auto marker = [](const char *menu) {
            return !std::strcmp(menu, "Import...") ? @"CSV file" : !std::strcmp(menu, "Export...") ? @"Cabrillo"
                   : !std::strcmp(menu, "Upload...") ? @"Club Log" : @"HamQTH";
        };
        static const Hub kHubs[] = {
            {"Import from LoTW...", "Import...", @"LoTW"},
            {"Import from QRZ.com Logbook...", "Import...", @"QRZ.com Logbook"},
            {"Import from eQSL...", "Import...", @"eQSL"},
            {"Import CSV...", "Import...", @"CSV file"},
            {"Import WSJT-X Log...", "Import...", @"WSJT-X log file"},
            {"Export Activation Logs...", "Export...", @"Activation logs (POTA, WWFF, SOTA)"},
            {"Export CSV...", "Export...", @"CSV"},
            {"Export Cabrillo...", "Export...", @"Cabrillo"},
            {"Print QSL Labels...", "Export...", @"QSL labels (PDF)"},
            {"Upload to QRZ.com Logbook...", "Uploads & Confirmations...", @"QRZ.com Logbook"},
            {"Upload to LoTW (TQSL)...", "Uploads & Confirmations...", @"LoTW (TQSL)"},
            {"Upload to Club Log...", "Uploads & Confirmations...", @"Club Log"},
            {"Upload to eQSL...", "Uploads & Confirmations...", @"eQSL"},
            {"Upload to World Radio League...", "Uploads & Confirmations...", @"World Radio League"},
            {"Upload to HRDLog.net...", "Uploads & Confirmations...", @"HRDLog.net"},
            {"Upload to HamQTH...", "Uploads & Confirmations...", @"HamQTH"},
            {"Upload to eQSL.info...", "Uploads & Confirmations...", @"eQSL.info"},
            {"Upload to ClubsOTA...", "Uploads & Confirmations...", @"ClubsOTA"},
            {"Upload to Wavelog...", "Uploads & Confirmations...", @"Wavelog"},
            {"Upload to DxQSO...", "Uploads & Confirmations...", @"DxQSO"},
            {"Upload to QRZCQ...", "Uploads & Confirmations...", @"QRZCQ"},
            {"Import from eQSL.info...", "Import...", @"eQSL.info"},
            {"Import from DxQSO...", "Import...", @"DxQSO"},
            {"Enrich from QRZ.com...", "Enrich Log...", @"QRZ.com"},
            {"Enrich from HamQTH...", "Enrich Log...", @"HamQTH"},
            {"Enrich from Country Data...", "Enrich Log...", @"Country Data (offline)"},
        };
        auto run = [&](const char *name) {
            for (const Hub &hub : kHubs) {
                if (std::strcmp(hub.old, name) != 0) continue;
                if (!std::strcmp(hub.menu, "Uploads & Confirmations...")) {  // the service's row, then Upload...
                    runItem(hub.menu);
                    pump(0.05);
                    NSWindow *qw = windowTitled(@"Uploads & Confirmations");
                    NSTableView *qt = qw ? findTable(qw.contentView) : nil;
                    NSInteger row = -1;
                    for (NSInteger i = 0; qt && i < [qt.dataSource numberOfRowsInTableView:qt]; ++i)
                        if ([cell(qt, i, @"0") isEqualToString:hub.item]) row = i;
                    CHECK(row >= 0, "%s: QSL Sync lists %s", name, hub.item.UTF8String);
                    if (row >= 0) {
                        [qt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
                        NSButton *upload = findButton(qw.contentView, @"Upload...");
                        CHECK(upload.enabled, "%s: Upload... is enabled for the selected service", name);
                        [upload performClick:nil];
                        pump(0.05);
                    }
                    [qw orderOut:nil];
                    return;
                }
                runItem(hub.menu);
                pump(0.05);
                NSPopUpButton *p = nil;
                for (NSWindow *w in NSApp.windows) {  // orderedWindows leaves out panels
                    NSPopUpButton *x = w.visible ? findPopupWith(w.contentView, marker(hub.menu)) : nil;
                    if (x && [x itemWithTitle:hub.item]) p = x;
                    if (p && w.isKeyWindow) break;
                }
                CHECK(p != nil, "%s: the %s window offers %s", name, hub.menu, hub.item.UTF8String);
                if (p && ![p.titleOfSelectedItem isEqualToString:hub.item]) {
                    [p selectItemWithTitle:hub.item];
                    [p sendAction:p.action to:p.target];
                    pump(0.05);
                }
                if (!std::strcmp(name, "Export CSV...")) {  // the window, then its Save button
                    NSWindow *cw = nil;
                    for (NSWindow *w in NSApp.windows)
                        if (w.visible && [w.title isEqualToString:@"Export CSV"]) cw = w;
                    [cw.contentView layoutSubtreeIfNeeded];
                    snapshot(cw, "export-csv");
                    CHECK(cw && overlaps(cw.contentView) == 0, "Export CSV does not overlap");
                    [findButton(cw.contentView, @"Save CSV...") performClick:nil];
                    [cw orderOut:nil];
                }
                return;
            }
            runItem(name);
        };
        // Check Log's headline (it replaced Validate Now): "No problems found." or the counts.
        auto checkLogHeadline = [&]() -> std::string {
            run("Check Log...");
            NSWindow *w = nil;
            for (NSWindow *x in NSApp.windows)
                if ([x.title isEqualToString:@"Check Log"]) w = x;
            std::string h = w ? std::string(labelWithLines(w.contentView, 2).UTF8String ?: "") : "";
            [w orderOut:nil];
            return h;
        };
        auto noErrors = [&](std::string *h) {
            *h = checkLogHeadline();
            return *h == "No problems found." || h->rfind("0 errors", 0) == 0;
        };
        auto noWarnings = [&](std::string *h) {
            *h = checkLogHeadline();
            return *h == "No problems found." || h->rfind("0 errors, 0 warnings", 0) == 0;
        };
        if (!getenv("ADIFLINT_TEST_LANG_REPORT")) {
            for (const char *name : {"New QSO...", "Spots & Hunting...", "Start Activation...", "Start Logging", "Log Table...", "Check Log...", "Fix Field Lengths", "Next Problem",
                                     "Previous Problem", "Bulk Edit...", "Shift QSO Times...", "Sort & Organize...", "Remove Duplicates...",
                                     "Compare and Merge Logs...", "Log Summary...", "Activation Tracker...", "Worked Before...", "Map & Explorer...",
                                     "Import...", "Export...", "Uploads & Confirmations...", "Enrich Log...", "Sync Activity...", "Record Panel", "Reformat: One Record per Line",
                                     "Live Map...", "Start Contest...", "Awards...", "Open Log...", "Save Log As...",
                                     "Reformat: One Field per Line", "Check ADI Files While Typing", "Offline Mode", "Settings...", "About ADIF Lint..."})
                CHECK(byName.count(name), "menu item %s", name);
            CHECK(byName.count("Check ADI Files While Typing") && byName["Check ADI Files While Typing"]->_init2Check &&
                      byName.count("Record Panel") && !byName["Record Panel"]->_init2Check && byName.count("Offline Mode") &&
                      !byName["Offline Mode"]->_init2Check,
                  "default settings");
        }

        {   // The layout check itself must catch a real overlap.
            NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                        backing:NSBackingStoreBuffered defer:YES];
            NSButton *a = [NSButton buttonWithTitle:@"A" target:nil action:nil], *b = [NSButton buttonWithTitle:@"B" target:nil action:nil];
            a.frame = NSMakeRect(10, 10, 80, 30);
            b.frame = NSMakeRect(50, 20, 80, 30);
            [w.contentView addSubview:a];
            [w.contentView addSubview:b];
            CHECK(overlaps(w.contentView) == 1, "the overlap check detects overlapping controls");
            b.frame = NSMakeRect(100, 10, 80, 30);
            CHECK(overlaps(w.contentView) == 0, "and accepts separate ones");
        }
        NSApp.mainMenu = [[NSMenu alloc] initWithTitle:@"Main"];
        NSMenuItem *pluginMenuItem = [[NSMenuItem alloc] initWithTitle:@"ADIF Lint" action:nil keyEquivalent:@""];
        NSMenu *pluginMenu = [[NSMenu alloc] initWithTitle:@"ADIF Lint"];
        pluginMenuItem.submenu = pluginMenu;
        [NSApp.mainMenu addItem:pluginMenuItem];
        for (int i = 0; i < n; ++i) {
            if (!items[i]._itemName[0]) {
                [pluginMenu addItem:NSMenuItem.separatorItem];
            } else {
                NSMenuItem *menuItem = [[NSMenuItem alloc] initWithTitle:@(items[i]._itemName) action:nil keyEquivalent:@""];
                menuItem.state = items[i]._init2Check ? NSControlStateValueOn : NSControlStateValueOff;
                [pluginMenu addItem:menuItem];
            }
        }
        setenv("ADIFLINT_TEST_WELCOME", "1", 1);  // a first run: no ADIFLint.ini yet
        notify(NPPN_READY);
        unsetenv("ADIFLINT_TEST_WELCOME");

        // The Log Table writes an edit into the record that was edited, or into none (2026-11-19). Rows that arrive while a cell is
        // edited wait for the edit to end, and the edit follows its record to them by the record's key (UI/RecordsTable's
        // rowFollowed); written, it is found again in the log as it is then (LogTableEditing.mm's recordNow). A record that went, or
        // that can't be told from another the same by its key, gets nothing, and the status line says so with the value typed. Run
        // on its own in the full harness (both modes), and docked in the containment mode; `closeFrame`, docked: its frame closed and
        // shown again.
        auto editChecks = [&](const char *where, std::function<NSView *()> paneOf, std::function<void()> closeFrame) {
            auto rec = [](const char *call, const char *time, const char *extra = "") {
                return "<QSO_DATE:8>20261006 <TIME_ON:4>" + std::string(time) + " <CALL:" + std::to_string(std::strlen(call)) + ">" + call +
                       " <BAND:3>20m <MODE:2>CW " + extra + "<EOR>\n";
            };
            const std::string was = H.doc, head = "edits\n<ADIF_VER:5>3.1.7\n<EOH>\n";
            const std::string base = head + rec("K7TDX", "1000") + rec("K7AFS", "1010") + rec("K7BKV", "1020") + rec("K7CCC", "1030");
            NSView *pane = nil;
            NSTableView *gt = nil;
            auto find = [&]() {
                pane = paneOf();
                gt = pane ? findTable(pane) : nil;
            };
            auto follow = [&](intptr_t at, int how) {  // the log changed (Scintilla's notice): the table follows it a moment later
                notify(SCN_MODIFIED, 0, at, how);
                pump(1.0);
                find();
            };
            auto callColumn = [&]() -> NSString * {
                for (NSTableColumn *c in gt.tableColumns)
                    if ([c.title isEqualToString:@"CALL"]) return c.identifier;
                return @"";
            };
            auto calls = [&]() {  // the table's rows as shown, by CALL
                std::string out;
                for (NSInteger r = 0; gt && r < [gt.dataSource numberOfRowsInTableView:gt]; ++r) out += std::string(out.empty() ? "" : " ") + cell(gt, r, callColumn()).UTF8String;
                return out;
            };
            auto editing = [&]() -> NSTextField * {  // the cell being edited: its window's field editor's delegate
                id fr = gt.window.firstResponder;
                id f = [fr isKindOfClass:NSTextView.class] ? ((NSTextView *)fr).delegate : nil;
                return [f isKindOfClass:NSTextField.class] && [(NSView *)f isDescendantOf:gt] ? (NSTextField *)f : nil;
            };
            auto editedCall = [&]() -> std::string { return editing() ? cell(gt, [gt rowForView:editing()], callColumn()).UTF8String : "(none)"; };
            auto press = [&](SEL key) {  // Return, Tab or Escape in the cell being edited, as AppKit sends it
                if (editing()) [(NSTextView *)gt.window.firstResponder doCommandBySelector:key];
                pump(0.3);
                find();
            };
            auto status = [&]() { return std::string(pane ? labelWithLines(pane, 4).UTF8String : ""); };
            const std::string notWritten = "Not written: the table changed while you typed “W7EDT”. Find its record and type it again.";
            // The log `doc`, shown; then `call`'s CALL edited (its row chosen, Return), W7EDT typed. False if no edit started.
            auto edit = [&](const std::string &doc, const char *call, int which = 0) {
                [gt.window makeFirstResponder:nil];
                H.doc = doc;
                follow(0, SC_MOD_INSERTTEXT);
                NSInteger row = -1;
                for (NSInteger r = 0; gt && r < [gt.dataSource numberOfRowsInTableView:gt]; ++r)
                    if ([cell(gt, r, callColumn()) isEqualToString:@(call)] && which-- == 0) {
                        row = r;
                        break;
                    }
                if (row < 0) return false;
                [gt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
                [(id)gt.delegate setValue:@(callColumn().integerValue) forKey:@"activeColumn"];
                [gt.window makeFirstResponder:gt];
                [gt keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:gt.window.windowNumber
                                              context:nil characters:@"\r" charactersIgnoringModifiers:@"\r" isARepeat:NO keyCode:36]];
                NSTextView *editor = editing() ? (NSTextView *)gt.window.firstResponder : nil;
                [editor selectAll:nil];
                [editor insertText:@"W7EDT" replacementRange:NSMakeRange(NSNotFound, 0)];
                return editing() != nil && [editor.string isEqualToString:@"W7EDT"];
            };
            auto arrive = [&](const std::string &record, size_t at) {  // a record added to the log at `at` while the cell is edited
                H.doc.insert(at, record);
                follow((intptr_t)at, SC_MOD_INSERTTEXT);
                return H.doc;
            };
            // `doc` with the edit in record `call` (its `which`th): the whole log as it should be.
            auto edited = [](std::string doc, const char *call, int which = 0) {
                std::string tag = "<CALL:5>" + std::string(call) + " ";
                size_t at = doc.find(tag);
                while (at != std::string::npos && which-- > 0) at = doc.find(tag, at + 1);
                if (at != std::string::npos) doc.replace(at, tag.size(), "<CALL:5>W7EDT ");
                return doc;
            };
            const size_t top = head.size();
            const size_t belowIt = top + 2 * rec("K7TDX", "1000").size();  // just after K7AFS

            // A record arriving above the edited one, below it, and at the end; Return: the edit in its record, the log otherwise as
            // it was; then the rows shown, Return gone on to the row below the edited record.
            find();
            for (int place = 0; place < 3; ++place) {
                bool started = edit(base, "K7AFS");
                std::string arrived = arrive(rec("K9NEW", place == 0 ? "0900" : place == 1 ? "1015" : "1100"),
                                             place == 0 ? top : place == 1 ? belowIt : H.doc.size());
                bool waited = editing() && editedCall() == "K7AFS" && [gt.dataSource numberOfRowsInTableView:gt] == 4;
                press(@selector(insertNewline:));
                std::string below = gt.selectedRow >= 0 ? cell(gt, gt.selectedRow, callColumn()).UTF8String : "(none)";
                CHECK(started && waited && H.doc == edited(arrived, "K7AFS") && !editing() && below == (place == 1 ? "K9NEW" : "K7BKV"),
                      "Log Table %s: a record arriving %s the edited one waits; Return writes the edit into its record (K7AFS), and nothing "
                      "else (%s), then on to the row below (%s): %s",
                      where, place == 0 ? "above" : place == 1 ? "below" : "at the end", H.doc == edited(arrived, "K7AFS") ? "so" : "not so",
                      below.c_str(), calls().c_str());
            }

            // Tab and a click on another row, a record arriving above: as Return. Tab then edits the same record's next cell.
            {
                bool started = edit(base, "K7AFS");
                std::string arrived = arrive(rec("K9NEW", "0900"), top);
                press(@selector(insertTab:));
                std::string next = editedCall();
                bool band = editing() && [[gt.tableColumns[(NSUInteger)[gt columnForView:editing()]] title] isEqualToString:@"BAND"];
                press(@selector(cancelOperation:));
                CHECK(started && H.doc == edited(arrived, "K7AFS") && next == "W7EDT" && band,
                      "Log Table %s: Tab, a record having arrived above: the edit in its record and nothing else (%s); its BAND edited next "
                      "(in %s)", where, H.doc == edited(arrived, "K7AFS") ? "so" : "not so", next.c_str());
            }
            {
                bool started = edit(base, "K7AFS");
                std::string arrived = arrive(rec("K9NEW", "0900"), top);
                NSWindow *w = gt.window;
                NSInteger other = -1;
                for (NSInteger r = 0; r < [gt.dataSource numberOfRowsInTableView:gt]; ++r)
                    if ([cell(gt, r, callColumn()) isEqualToString:@"K7CCC"]) other = r;
                NSRect r = [gt frameOfCellAtColumn:[gt columnWithIdentifier:@"0"] row:other];  // its # cell, which isn't edited
                NSPoint p = [gt convertPoint:NSMakePoint(NSMidX(r), NSMidY(r)) toView:nil];
                auto mouse = [&](NSEventType type) {
                    return [NSEvent mouseEventWithType:type location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                                          windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
                };
                [NSApp postEvent:mouse(NSEventTypeLeftMouseUp) atStart:NO];  // the table's click waits for it
                [w sendEvent:mouse(NSEventTypeLeftMouseDown)];
                pump(0.3);
                find();
                CHECK(started && other >= 0 && !editing() && H.doc == edited(arrived, "K7AFS") && [gt.dataSource numberOfRowsInTableView:gt] == 5,
                      "Log Table %s: a click on another row, a record having arrived above: the edit in its record and nothing else (%s); "
                      "the rows shown: %s", where, H.doc == edited(arrived, "K7AFS") ? "so" : "not so", calls().c_str());
            }

            // Its row's other actions while it is edited, a record having arrived above: they take the rows shown, which they find
            // among the rows given last as the edit does. Bulk Edit Selected... sets BAND in K7AFS only; Delete Rows deletes it.
            {
                bool started = edit(base, "K7AFS");
                std::string arrived = arrive(rec("K9NEW", "0900"), top);
                [findButton(pane, @"Bulk Edit Selected...") performClick:nil];
                pump(0.2);
                NSWindow *bw = windowTitled(@"Bulk Edit");
                NSMutableArray *combos = [NSMutableArray array], *fields = [NSMutableArray array], *pops = [NSMutableArray array],
                               *boxes = [NSMutableArray array];
                collect(bw.contentView, NSComboBox.class, combos);
                collect(bw.contentView, NSTextField.class, fields);
                collect(bw.contentView, NSPopUpButton.class, pops);
                collect(bw.contentView, NSButton.class, boxes);
                for (NSPopUpButton *pb in pops)
                    if ([pb indexOfItemWithTitle:@"Set a field"] >= 0) {
                        [pb selectItemWithTitle:@"Set a field"];
                        [pb sendAction:pb.action to:pb.target];
                    }
                for (NSButton *b in boxes)
                    if (([b.title isEqualToString:@"Only where"] || [b.title hasPrefix:@"Only where it is missing"]) && b.state == NSControlStateValueOn)
                        [b performClick:nil];
                for (NSComboBox *c in combos)
                    if ([c.placeholderString hasPrefix:@"e.g. MY_GRIDSQUARE"]) c.stringValue = @"BAND";
                for (NSTextField *f in fields)
                    if ([f.placeholderString isEqualToString:@"new value"]) f.stringValue = @"17m";
                [findButton(bw.contentView, @"Preview") performClick:nil];
                [findButton(bw.contentView, @"Apply 1 Change") performClick:nil];
                pump(0.2);
                [bw orderOut:nil];
                std::string banded = arrived, line = rec("K7AFS", "1010");
                banded.replace(banded.find(line), line.size(), "<QSO_DATE:8>20261006 <TIME_ON:4>1010 <CALL:5>K7AFS <BAND:3>17m <MODE:2>CW <EOR>\n");
                follow(0, SC_MOD_INSERTTEXT);
                CHECK(started && H.doc == banded && editing() && editedCall() == "K7AFS",
                      "Log Table %s: Bulk Edit Selected... while a cell is edited, a record having arrived above: BAND set in the edited "
                      "record and nothing else (%s); the edit still open (%s)",
                      where, H.doc == banded ? "so" : "not so", editedCall().c_str());
                H.doc = arrived;
                follow(0, SC_MOD_DELETETEXT);
                NSInteger del = [gt.menu indexOfItemWithTitle:@"Delete Rows"];
                if (del >= 0) [gt.menu performActionForItemAtIndex:del];
                pump(0.2);
                std::string gone = arrived;
                gone.erase(gone.find(rec("K7AFS", "1010")), rec("K7AFS", "1010").size());
                bool deleted = H.doc == gone;
                press(@selector(cancelOperation:));
                CHECK(started && del >= 0 && deleted && !editing() && calls() == "K9NEW K7TDX K7BKV K7CCC",
                      "Log Table %s: Delete Rows while a cell is edited, a record having arrived above: the edited record deleted, no other "
                      "(%s); Escape, then the rows: %s", where, deleted ? "so" : "not so", calls().c_str());
            }

            // Sort and Organize moves it while it is edited (by CALL, descending: K7AFS last).
            {
                bool started = edit(base, "K7AFS");
                run("Sort & Organize...");
                NSWindow *ow = windowTitled(@"Sort and Organize");
                NSMutableArray *combos = [NSMutableArray array], *pops = [NSMutableArray array], *boxes = [NSMutableArray array];
                collect(ow.contentView, NSComboBox.class, combos);
                collect(ow.contentView, NSPopUpButton.class, pops);
                collect(ow.contentView, NSButton.class, boxes);
                if (combos.count == 3 && pops.count == 3) {
                    ((NSComboBox *)combos[0]).stringValue = @"CALL";
                    ((NSComboBox *)combos[1]).stringValue = @"";
                    ((NSComboBox *)combos[2]).stringValue = @"";
                    [(NSPopUpButton *)pops[0] selectItemWithTitle:@"Descending"];
                }
                for (NSButton *b in boxes)
                    if ([b.title hasPrefix:@"Put the fields"] && b.state == NSControlStateValueOn) [b performClick:nil];
                [findButton(ow.contentView, @"Apply") performClick:nil];
                pump(0.2);
                [ow orderOut:nil];
                follow(0, SC_MOD_INSERTTEXT);
                std::string sorted = H.doc;
                bool moved = sorted.find("K7AFS") > sorted.find("K7BKV") && editing() && editedCall() == "K7AFS";
                press(@selector(insertNewline:));
                CHECK(started && moved && H.doc == edited(sorted, "K7AFS") && !editing(),
                      "Log Table %s: Sort and Organize moves the edited record (%s); Return writes the edit into it and nothing else (%s): %s",
                      where, moved ? "K7AFS last" : "not moved", H.doc == edited(sorted, "K7AFS") ? "so" : "not so", calls().c_str());
            }

            // The edited record deleted (in the editor, or by an undo) while it is edited: Return writes nothing, and says so.
            {
                bool started = edit(base, "K7AFS");
                size_t at = H.doc.find(rec("K7AFS", "1010"));
                H.doc.erase(at, rec("K7AFS", "1010").size());
                follow((intptr_t)at, SC_MOD_DELETETEXT);
                std::string deleted = H.doc;
                press(@selector(insertNewline:));
                CHECK(started && H.doc == deleted && !editing() && status() == notWritten,
                      "Log Table %s: the edited record deleted meanwhile: Return writes nothing (%s), and the status line says so: %s", where,
                      H.doc == deleted ? "so" : "written", status().c_str());
            }

            // Two records the same by the key (CALL, date, time, band, mode): told apart only by their order, which the log changing
            // meanwhile may change, so the edit is written into neither. Unchanged, the one edited takes it.
            {
                const std::string twins = base + rec("K7AFS", "1010", "<NAME:3>BOB ");
                bool started = edit(twins, "K7AFS", 1);
                press(@selector(insertNewline:));
                bool second = H.doc == edited(twins, "K7AFS", 1);
                started &= edit(twins, "K7AFS", 1);
                std::string arrived = arrive(rec("K7AFS", "1010", "<NAME:3>SUE "), top);
                press(@selector(insertNewline:));
                CHECK(started && second && H.doc == arrived && status() == notWritten,
                      "Log Table %s: a record the same as another by its key: edited, it takes the edit (%s); with a third arriving above "
                      "meanwhile, neither does (%s), and the status line says so: %s",
                      where, second ? "the second" : "not so", H.doc == arrived ? "nothing written" : "written", status().c_str());
            }

            // The log's fields change while it is edited (a record with a field the log hadn't): its columns are made again, which ends
            // the edit, written nowhere; the status line says so.
            {
                bool started = edit(base, "K7AFS");
                std::string arrived = arrive(rec("K9NEW", "0900", "<RST_RCVD:3>579 "), top);
                pump(0.1);
                bool columns = false;
                for (NSTableColumn *c in gt.tableColumns) columns |= [c.title isEqualToString:@"RST_RCVD"];
                CHECK(started && H.doc == arrived && !editing() && columns && calls() == "K9NEW K7TDX K7AFS K7BKV K7CCC" && status() == notWritten,
                      "Log Table %s: the log's fields changed while a cell is edited: its columns made again (%s), the edit written "
                      "nowhere (%s), and the status line says so: %s",
                      where, columns ? "with RST_RCVD" : "not", H.doc == arrived ? "so" : "written", status().c_str());
            }

            // The log changed a moment before Return, the table not following it yet: the edit is found its record in the log as it is.
            {
                bool started = edit(base, "K7AFS");
                H.doc.insert(top, rec("K9NEW", "0900"));  // no notice yet: the table shows the log as it was
                std::string changed = H.doc;
                bool before = calls() == "K7TDX K7AFS K7BKV K7CCC";
                press(@selector(insertNewline:));
                std::string below = gt.selectedRow >= 0 ? cell(gt, gt.selectedRow, callColumn()).UTF8String : "(none)";
                CHECK(started && before && H.doc == edited(changed, "K7AFS") && below == "K7BKV",
                      "Log Table %s: the log changed just before Return (the table not yet following): the edit in its record and nothing "
                      "else (%s), then on to the row below it (%s)", where, H.doc == edited(changed, "K7AFS") ? "so" : "not so", below.c_str());
                follow(0, SC_MOD_INSERTTEXT);
            }

            // Docked: its frame closed while a cell is edited, a record having arrived above: the edit written into its record.
            if (closeFrame) {
                bool started = edit(base, "K7AFS");
                std::string arrived = arrive(rec("K9NEW", "0900"), top);
                closeFrame();
                find();
                CHECK(started && H.doc == edited(arrived, "K7AFS"), "Log Table %s: its frame closed while a cell is edited, a record having arrived "
                      "above: the edit in its record and nothing else (%s)", where, H.doc == edited(arrived, "K7AFS") ? "so" : "not so");
            }

            [gt.window makeFirstResponder:nil];
            H.doc = was;
            follow(0, SC_MOD_DELETETEXT);
        };

        // Containment checks (ADIFLINT_TEST_CONTAINMENT, the test host_harness_containment): the panels moved into controller
        // containment so far (windowing::containment(); docs/WINDOWING_ARCHITECTURE.md G2, decision 6), Clocks (the pilot), Sync
        // Activity, Operating Aids, the Static Map, QSO Details, Activations & Spots, the Log Table, Spot Configuration, Your Station
        // and New QSO, on their own and in the Operating Console. No other checks run.
        // With ADIFLINT_CONTAINMENT=0 as well, the same checks show today's answers.
        if (getenv("ADIFLINT_TEST_CONTAINMENT")) {
            H.doc = demoLog();
            H.path = std::string(tmp.UTF8String) + "/sample.adi";
            notify(NPPN_BUFFERACTIVATED);
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.3);
            auto panelItem = [&](NSString *ident) {  // a panel's item in the Panels menu
                NSMenuItem *found = nil;
                std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
                    for (NSMenuItem *mi in m.itemArray) {
                        if ([mi.identifier isEqualToString:ident]) found = mi;
                        if (mi.submenu) seek(mi.submenu);
                    }
                };
                seek(NSApp.mainMenu);
                return found;
            };
            auto titleOf = [&](NSMenuItem *mi) -> std::string {  // the Panels menu's item as it opens: Show Clocks or Hide Clocks
                [mi.menu.delegate menuNeedsUpdate:mi.menu];
                return mi.title.UTF8String ?: "";
            };
            auto toggle = [&](NSMenuItem *mi) {
                if (mi) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
                pump(0.3);
            };
            NSMenuItem *clocksItem = panelItem(@"org.nextpad.adiflint.panels.clocks");
            auto menuTitle = [&]() { return titleOf(clocksItem); };
            auto toggleClocks = [&]() { toggle(clocksItem); };
            NSWindow *console = nil;
            auto frames = [&]() {
                NSMutableArray<NSView *> *out = [NSMutableArray array];
                std::function<void(NSView *)> walk = [&](NSView *v) {
                    if ([NSStringFromClass(v.class) isEqualToString:@"ADIFConsoleFrame"]) [out addObject:v];
                    for (NSView *k in v.subviews) walk(k);
                };
                if (console.visible) walk(console.contentView);
                return out;
            };
            auto frameOf = [&](NSView *v) -> NSView * {
                for (NSView *f in frames())
                    if (v && [v isDescendantOf:f]) return f;
                return nil;
            };
            auto act = [&](NSView *frame, NSString *ident, NSString *panelName) {  // a frame's actions menu: an item, or a panel in its submenu
                NSPopUpButton *more = frame ? (NSPopUpButton *)viewWithIdentifier(frame, @"frame.actions") : nil;
                [more.menu.delegate menuNeedsUpdate:more.menu];
                for (NSMenuItem *mi in more.menu.itemArray) {
                    if (![mi.identifier isEqualToString:ident]) continue;
                    if (!panelName) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
                    else if ([mi.submenu indexOfItemWithTitle:panelName] >= 0) [mi.submenu performActionForItemAtIndex:[mi.submenu indexOfItemWithTitle:panelName]];
                }
                pump(0.4);
            };
            auto filtersAbove = [](NSView *v) {  // the views from v up that have a content filter (Night Mode's red one)
                int k = 0;
                for (NSView *p = v; p; p = p.superview) k += p.contentFilters.count > 0;
                return k;
            };
            auto dark = [](NSView *v) { return [v.effectiveAppearance.name isEqualToString:NSAppearanceNameDarkAqua]; };
            auto language = [&](const char *code) {  // Nextpad++'s language changed (Settings, Preferences): ADIF Lint's follows
                setenv("ADIFLINT_TEST_HOST_LANGUAGE", code, 1);
                [NSNotificationCenter.defaultCenter postNotificationName:@"NPPLocalizationChanged" object:nil];
                pump(0.3);
            };
            struct Header {  // what a frame's header says: its menu's choice, or its tabs; its title; its close button's tooltip
                std::string choice, tabs, title, close;
                bool operator==(const Header &o) const { return choice == o.choice && tabs == o.tabs && title == o.title && close == o.close; }
                std::string said() const { return "[" + (tabs.empty() ? choice : tabs) + "] \"" + title + "\" (" + close + ")"; }
            };
            auto header = [](NSView *frame) {
                Header h;
                for (NSView *head in frame.subviews) {
                    if (![NSStringFromClass(head.class) isEqualToString:@"ADIFConsoleHeader"]) continue;
                    for (NSView *v in head.subviews) {
                        if ([v isKindOfClass:NSPopUpButton.class]) {
                            if (![v.identifier isEqualToString:@"frame.actions"] && !v.hidden)
                                h.choice = ((NSPopUpButton *)v).titleOfSelectedItem.UTF8String ?: "";
                        } else if ([v isKindOfClass:NSSegmentedControl.class]) {
                            NSSegmentedControl *t = (NSSegmentedControl *)v;
                            for (NSInteger i = 0; !t.hidden && i < t.segmentCount; ++i)
                                h.tabs += std::string(i ? "|" : "") + ([t labelForSegment:i].UTF8String ?: "");
                        } else if ([v isKindOfClass:NSButton.class]) {
                            if (((NSButton *)v).action == NSSelectorFromString(@"closePressed:")) h.close = v.toolTip.UTF8String ?: "";
                        } else if ([v isKindOfClass:NSTextField.class])
                            h.title = ((NSTextField *)v).stringValue.UTF8String ?: "";
                    }
                }
                return h;
            };
            auto typeCall = [&](NSString *call) {  // a call typed in New QSO, which Start Logging's layout holds
                NSTextField *field = qsoControl(qsoWindow(), @"CALL");
                field.stringValue = call;
                [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:field];
                pump(0.4);
                return field != nil;
            };

            // Each panel moved into containment, the same checks: on its own, docked, its frame closed, the console closed, and in its
            // frame from the layout; Night Mode docked and undocked; its own window's frame after it leaves the console; retitled while
            // docked when the language changes.
            struct Contained {
                const char *name;                           // as the menus show it
                NSString *menuItem;                         // its Panels menu item's identifier
                std::function<NSWindow *()> window;         // its own window
                std::function<NSView *(NSWindow *)> view;   // its view controller's view, found in its own window
                Class controller;                           // its view controller's class (exactly)
                NSSize least;                               // the least size its frame gives the view (the panel table's)
                bool escapeCloses;                          // Escape in it presses its Close (a tool pane's): its frame closes
                std::function<void(NSView *)> docked, hidden;  // its own checks while docked, and with its frame closed
                const char *german;                         // its name in German (data/lang/de.json; English where it has none)
                bool retitles;                              // its title follows the language (its own retitle): its frame's too
            };
            auto containedChecks = [&](const Contained &p) {
                NSMenuItem *item = panelItem(p.menuItem);
                const std::string show = std::string("Show ") + p.name, hide = std::string("Hide ") + p.name;
                auto title = [&]() { return titleOf(item); };
                auto leftover = [&](NSView *c) {  // the least sizes a frame gave the view (G18)
                    int k = 0;
                    for (NSLayoutConstraint *x in c.constraints)
                        if (x.firstItem == c && !x.secondItem && x.relation == NSLayoutRelationGreaterThanOrEqual &&
                            ((x.firstAttribute == NSLayoutAttributeWidth && x.constant == p.least.width) ||
                             (x.firstAttribute == NSLayoutAttributeHeight && x.constant == p.least.height)))
                            ++k;
                    return k;
                };
                CHECK(item && title() == show, "Containment: the Panels menu offers Show %s (%s)", p.name, title().c_str());

                // On its own: its own window, which is visible and has the panel's view controller.
                toggle(item);
                NSWindow *cw = p.window();
                NSView *panel = cw ? p.view(cw) : nil;  // the panel's view
                CHECK(cw && panel && cw.visible && panel.window == cw && cw.contentView == panel && title() == hide,
                      "Containment: %s on its own shows in its own window, which is visible (%s)", p.name, title().c_str());
                NSViewController *vc = cw.contentViewController;
                CHECK(vc && vc.view == panel && vc.class == p.controller,
                      "Containment: %s on its own: its window's content is its view controller's view (%s)", p.name,
                      vc ? NSStringFromClass(vc.class).UTF8String : "none");
                const NSRect ownFrame = cw.frame;
                {  // Night Mode on its own: its window dark, its content through the red filter, its own; off, as it was.
                    NSString *was = panel.effectiveAppearance.name;
                    run("Night Mode");
                    pump(0.2);
                    int on = filtersAbove(panel);
                    bool own = panel.contentFilters.count == 1, isDark = dark(panel) && [cw.appearance.name isEqualToString:NSAppearanceNameDarkAqua];
                    run("Night Mode");
                    pump(0.2);
                    CHECK(on == 1 && own && isDark && filtersAbove(panel) == 0 && [panel.effectiveAppearance.name isEqualToString:was],
                          "Containment: Night Mode, %s on its own: dark, tinted once, by its own window (%d, %s); off, as it was (%d, %s)", p.name, on,
                          own ? "its own" : "not its own", filtersAbove(panel), panel.effectiveAppearance.name.UTF8String);
                }
                toggle(item);
                CHECK(!cw.visible && title() == show, "Containment: %s hidden again from the Panels menu", p.name);

                // In the console: split in under a frame from that frame's actions menu.
                run("Start Logging");
                pump(0.5);
                console = windowTitled(@"Operating Console");
                CHECK(console.visible && frames().count > 0, "Containment: Start Logging opens the console (%lu frames)",
                      (unsigned long)frames().count);
                act(frames().firstObject, @"frame.actions.splitDown", @(p.name));
                CHECK(panel.window == console && frameOf(panel),
                      "Containment: %s split in from a frame's actions menu: its view is in the console's window", p.name);
                CHECK(vc && [console.contentViewController.childViewControllers containsObject:vc] &&
                          console.contentViewController.view == console.contentView && panel.nextResponder == vc && vc.nextResponder == panel.superview,
                      "Containment: %s docked: its view controller a child of the console window's, in the responder chain between its view and the frame",
                      p.name);
                CHECK(!cw.visible && !cw.contentView && ![cw valueForKey:@"dockHost"],
                      "Containment: %s docked: its own window is not visible and has no content of its own (no empty view standing in; %s, %s)",
                      p.name, cw.visible ? "visible" : "not visible", cw.contentView ? NSStringFromClass(cw.contentView.class).UTF8String : "none");
                CHECK(title() == hide, "Containment: %s docked: the Panels menu says Hide (%s)", p.name, title().c_str());
                {  // Night Mode docked: dark, and tinted once, by the console (none of its own); off, as it was.
                    NSString *was = panel.effectiveAppearance.name;
                    run("Night Mode");
                    pump(0.2);
                    int on = filtersAbove(panel);
                    bool own = panel.contentFilters.count > 0, isDark = dark(panel);
                    run("Night Mode");
                    pump(0.2);
                    CHECK(on == 1 && !own && isDark && filtersAbove(panel) == 0 && [panel.effectiveAppearance.name isEqualToString:was],
                          "Containment: Night Mode, %s docked: dark, tinted once, by the console (%d, %s); off, as it was (%d, %s)", p.name, on,
                          own ? "its own too" : "none of its own", filtersAbove(panel), panel.effectiveAppearance.name.UTF8String);
                }
                {  // Retitled while docked: the language changed (German), then back. The Panels menu follows. A panel whose title follows
                   // the language (the Static Map, QSO Details) retitles its window and its frame at once, under containment through its
                   // host, its view controller titled the same: the frame's title no longer has the English one, and its header is redone
                   // in German (its close button's tooltip). The others set their titles once, so their windows keep them and nothing
                   // retitles their frames. The frame's menu keeps the names it was made with either way (said, not checked).
                    NSView *f = frameOf(panel);
                    const Header was = header(f);
                    NSString *ownWas = [cw.title copy];
                    language("de");
                    const Header de = header(f);
                    const std::string menuDe = title();
                    NSString *ownDe = [cw.title copy], *vcDe = [vc.title copy];
                    language("en");
                    const Header en = header(f);
                    const std::string hideDe = std::string(p.german) + " ausblenden";
                    bool retitled = p.retitles ? [ownDe isEqualToString:@(p.german)] && de.title.empty() && de.tabs.empty() &&
                                                     de.close == "Diesen Rahmen schließen"
                                               : [ownDe isEqualToString:ownWas] && de.title == was.title && de.tabs == was.tabs;
                    CHECK(f && frameOf(panel) == f && menuDe == hideDe && retitled && (!vc || [vcDe isEqualToString:ownDe]) && en == was &&
                              [cw.title isEqualToString:ownWas] && title() == hide,
                          "Containment: %s docked, the language changed: the Panels menu's item (%s), its window (%s) and its frame %s %s; back: %s",
                          p.name, menuDe.c_str(), ownDe.UTF8String, p.retitles ? "retitled" : "as they were (set once)", de.said().c_str(),
                          en.said().c_str());
                }
                if (p.docked) p.docked(panel);
                {  // A control in the docked panel (a field put there for the test) becomes the console's first responder; Escape typed in
                   // it stays in its frame (the console's key routing finds the panel by its view): a tool pane's Close closes that frame.
                    NSTextField *probe = [NSTextField textFieldWithString:@""];
                    probe.frame = NSMakeRect(0, 0, 60, 22);
                    [panel addSubview:probe];
                    BOOL took = [console makeFirstResponder:probe];
                    NSResponder *fr = console.firstResponder;
                    BOOL isProbe = fr == probe || ([fr isKindOfClass:NSTextView.class] && ((NSTextView *)fr).delegate == (id)probe);
                    NSUInteger before = frames().count;
                    NSEvent *esc = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                                windowNumber:console.windowNumber context:nil characters:@"\x1b" charactersIgnoringModifiers:@"\x1b"
                                                   isARepeat:NO keyCode:53];
                    BOOL kept = [console performKeyEquivalent:esc];
                    pump(0.3);
                    bool stays = p.escapeCloses ? !frameOf(panel) && frames().count + 1 == before && title() == show
                                                : frameOf(panel) && frames().count == before;
                    CHECK(took && isProbe && kept && stays,
                          "Containment: a control in the docked %s becomes the console's first responder (%s); Escape stays in its frame (%s)", p.name,
                          NSStringFromClass(fr.class).UTF8String, p.escapeCloses ? "its Close closed the frame" : "the frame kept");
                    [console makeFirstResponder:nil];
                    [probe removeFromSuperview];
                    if (p.escapeCloses) {  // shown again, as before
                        toggle(item);
                        CHECK(panel.window == console && frameOf(panel) && frames().count == before && title() == hide,
                              "Containment: %s shown again from the Panels menu after Escape closed its frame", p.name);
                    }
                }

                // Its frame closed: hidden, back in its own window with none of the frame's least sizes, its window's frame as it was;
                // shown again, in its place.
                NSView *frame = frameOf(panel);
                NSUInteger at = [frames() indexOfObject:frame], count = frames().count;
                act(frame, @"frame.actions.close", nil);
                CHECK(console.visible && !frameOf(panel) && panel.window != console && !cw.visible && title() == show && leftover(panel) == 0 &&
                          frames().count + 1 == count,
                      "Containment: its frame closed: %s hidden, out of the console, no least sizes left (%d)", p.name, leftover(panel));
                CHECK(![console.contentViewController.childViewControllers containsObject:vc] && cw.contentViewController == vc,
                      "Containment: %s, its frame closed: its view controller no longer the console's child, its own window's content again", p.name);
                CHECK(NSEqualRects(cw.frame, ownFrame), "Containment: %s, its frame closed: its own window's frame as it was (%s, was %s)", p.name,
                      NSStringFromRect(cw.frame).UTF8String, NSStringFromRect(ownFrame).UTF8String);
                if (p.hidden) p.hidden(panel);
                toggle(item);
                NSUInteger again = [frames() indexOfObject:frameOf(panel)];
                CHECK(panel.window == console && again == at && frames().count == count && !cw.visible && title() == hide,
                      "Containment: %s shown again from the Panels menu, in its place (frame %lu, was %lu)", p.name, (unsigned long)again,
                      (unsigned long)at);

                // The console closed: not shown, its view back in its own window (as without containment), its window's frame as it was.
                [console performClose:nil];
                pump(0.3);
                CHECK(!console.visible && !cw.visible && panel.window == cw && cw.contentView == panel && title() == show && leftover(panel) == 0,
                      "Containment: the console closed: %s not shown, back in its own window, no least sizes left (%s, %s, %d)", p.name,
                      panel.window == cw ? "its window" : panel.window ? "another window" : "no window", title().c_str(), leftover(panel));
                toggle(item);
                CHECK(cw.visible && panel.window == cw && title() == hide && NSEqualRects(cw.frame, ownFrame),
                      "Containment: then %s on its own again, in its own window, its frame as it was (%s, was %s)", p.name,
                      NSStringFromRect(cw.frame).UTF8String, NSStringFromRect(ownFrame).UTF8String);
                toggle(item);

                // A layout: Start Logging again puts it in its place from the arrangement, not in its own window.
                run("Start Logging");
                pump(0.5);
                CHECK(console.visible && panel.window == console && frameOf(panel) && !cw.visible && title() == hide,
                      "Containment: Start Logging again: %s in its frame from the layout", p.name);
                [console performClose:nil];
                pump(0.3);

                // Night Mode across the moves: on while it is on its own (its window's filter), then into the console (the console's
                // filter only: its own taken off), then on its own again (its window's again).
                toggle(item);
                run("Night Mode");
                pump(0.2);
                int alone = filtersAbove(panel), aloneOwn = (int)panel.contentFilters.count;
                bool aloneDark = dark(panel);
                run("Start Logging");
                pump(0.5);
                int docked = filtersAbove(panel), dockedOwn = (int)panel.contentFilters.count;
                bool dockedDark = dark(panel) && panel.window == console;
                [console performClose:nil];
                pump(0.3);
                toggle(item);
                int back = filtersAbove(panel), backOwn = (int)panel.contentFilters.count;
                bool backDark = dark(panel) && panel.window == cw && cw.visible;
                run("Night Mode");
                pump(0.2);
                CHECK(alone == 1 && aloneOwn == 1 && aloneDark && docked == 1 && dockedOwn == 0 && dockedDark && back == 1 && backOwn == 1 &&
                          backDark && filtersAbove(panel) == 0,
                      "Containment: Night Mode on across the moves: %s on its own tinted by its window (%d, %d), docked by the console only (%d, %d), on "
                      "its own again by its window (%d, %d); off, none (%d)",
                      p.name, alone, aloneOwn, docked, dockedOwn, back, backOwn, filtersAbove(panel));
                toggle(item);
            };
            containedChecks({"Clocks", @"org.nextpad.adiflint.panels.clocks", [] { return windowIdentified(@"clocks.window"); },
                             [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"clocks.shelf").superview; }, NSViewController.class, {220, 100},
                             false, nullptr, nullptr, "Uhren", false});
            NSWindow *cw = windowIdentified(@"clocks.window");
            NSView *shelf = cw ? viewWithIdentifier(cw.contentView, @"clocks.shelf") : nil;

            // The owner's clocks (seeded above) on their own, docked and undocked, each time on screen and ticking; then one display
            // without its colour, the state the owner's crash report shows (2026-11-18): an AM/PM display that threw in drawRect, which
            // AppKit makes a crash. It draws nothing then, as its segments do, and the clocks go on.
            {
                auto displays = [&](NSWindow *in) {  // the clocks' LED displays in a window that show AM or PM, their clocks ticking
                    NSMutableArray<NSView *> *out = [NSMutableArray array];
                    std::function<void(NSView *)> walk = [&](NSView *v) {
                        if ([v.identifier isEqualToString:@"clock.digits"] && [[v valueForKey:@"meridiem"] length] == 2 &&
                            [[v.superview.superview valueForKey:@"timer"] isValid])
                            [out addObject:v];
                        for (NSView *k in v.subviews) walk(k);
                    };
                    if (in) walk(in.contentView);
                    return out;
                };
                toggleClocks();  // on its own, from the Panels menu
                pump(3);         // on screen: each display drawn again each second
                NSUInteger own = displays(cw).count;
                CHECK(cw.visible && shelf.window == cw && own == 6,  // on screen, though another app's window may cover it
                      "Containment: the owner's six 12-hour clocks on their own, on screen and ticking for 3 s (%lu showing AM or PM; %s, %s)",
                      (unsigned long)own, cw.visible ? "visible" : "not visible", shelf.window == cw ? "its window" : shelf.window ? "another window" : "no window");
                run("Start Logging");  // docked: in its frame from the layout
                pump(2);
                NSUInteger docked = displays(console).count;
                CHECK(console.visible && shelf.window == console && docked == 6, "Containment: then docked, ticking for 2 s in the console (%lu)",
                      (unsigned long)docked);
                [console performClose:nil];  // undocked: back in its own window, then shown on its own again
                pump(0.3);
                toggleClocks();
                pump(2);
                NSArray<NSView *> *undocked = displays(cw);
                CHECK(cw.visible && shelf.window == cw && undocked.count == 6 && menuTitle() == "Hide Clocks",
                      "Containment: then undocked, on its own again and ticking for 2 s (%lu)", (unsigned long)undocked.count);
                NSView *bare = undocked.firstObject;
                [bare setValue:nil forKey:@"lit"];
                [cw displayIfNeeded];  // drawn without its colour now, covered or not; then the others go on with theirs
                pump(1.5);
                CHECK(bare && bare.window == cw && ![bare valueForKey:@"lit"] && displays(cw).count == 6 && cw.visible,
                      "Containment: an AM/PM display without its colour is drawn (as nothing) and the clocks go on");
                toggleClocks();
            }

            // Sync Activity (wave 1): its content its tool pane. While it shows, docked too, it refreshes when the applications or Sync
            // change; not while its frame is closed (SyncActivity.mm's two observers). Each label is written over first: only a refresh
            // puts it back.
            auto refreshed = [](NSView *panel, NSString *ident, NSString *notification) {
                NSTextField *label = (NSTextField *)viewWithIdentifier(panel, ident);
                NSString *was = label.stringValue ?: @"";
                label.stringValue = @"(stale)";
                [NSNotificationCenter.defaultCenter postNotificationName:notification object:nil];
                pump(0.2);
                return label && was.length && [label.stringValue isEqualToString:was];
            };
            containedChecks({"Sync Activity", @"org.nextpad.adiflint.panels.activity", [] { return windowTitled(@"Sync Activity"); },
                             [](NSWindow *w) { return findTable(w.contentView).enclosingScrollView.superview; }, NSClassFromString(@"ADIFToolPane"),
                             {460, 240}, true,
                             [&](NSView *panel) {
                                 bool apps = refreshed(panel, @"monitor.applications", @"ADIFApplicationsChanged"),
                                      sync = refreshed(panel, @"activity.sync", @"ADIFSyncChangedNotification");
                                 CHECK(apps && sync,
                                       "Containment: Sync Activity docked: refreshed when the applications change (%s) and when Sync does (%s)",
                                       apps ? "yes" : "no", sync ? "yes" : "no");
                             },
                             [&](NSView *panel) {
                                 bool apps = refreshed(panel, @"monitor.applications", @"ADIFApplicationsChanged"),
                                      sync = refreshed(panel, @"activity.sync", @"ADIFSyncChangedNotification");
                                 CHECK(!apps && !sync, "Containment: Sync Activity with its frame closed: not refreshed (%s, %s)",
                                       apps ? "refreshed" : "not", sync ? "refreshed" : "not");
                             },
                             "Sync Activity", false});
            // Operating Aids (wave 1): its content its scroll view, in a plain view controller.
            containedChecks({"Operating Aids", @"org.nextpad.adiflint.panels.aids", [] { return windowIdentified(@"aids.window"); },
                             [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"aids").enclosingScrollView; }, NSViewController.class,
                             {300, 160}, false, nullptr, nullptr, "Betriebshilfen", false});
            // The Static Map (wave 2): its view kept by its module, in a plain view controller. Docked, it is drawn again when New QSO's
            // contact changes (its view's own observer), as on its own: its caption, its tooltip as it draws, written over first, so
            // only drawing puts one back.
            containedChecks({"Static Map", @"org.nextpad.adiflint.panels.contactmap", [] { return windowTitled(@"Static Map"); },
                             [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"contactmap.spotinfo").superview; }, NSViewController.class,
                             {240, 200}, false,
                             [&](NSView *panel) {
                                 bool typed = typeCall(@"JA1XYZ");
                                 [panel.window displayIfNeeded];
                                 NSString *first = [panel.toolTip copy] ?: @"";
                                 panel.toolTip = @"(stale)";
                                 typeCall(@"DL1ABC");
                                 [panel.window displayIfNeeded];
                                 NSString *now = panel.toolTip ?: @"";
                                 CHECK(typed && [first hasPrefix:@"Approximate home location: "] && [now hasPrefix:@"Approximate home location: "] &&
                                           ![now isEqualToString:first],
                                       "Containment: the Static Map docked: drawn again when New QSO's contact changes (%s, then %s)",
                                       first.UTF8String, now.UTF8String);
                                 typeCall(@"");
                             },
                             nullptr, "Statische Karte", true});
            // QSO Details (wave 2): its view kept by its module, in a plain view controller. Worked out only while it shows
            // (newqso::updateQsoDetails asks qsodetails::shown()), docked too, as on its own; not while its frame is closed.
            auto detailsCall = [](NSView *panel) {  // the call QSO Details was last worked out for
                return std::string(((NSTextField *)viewWithIdentifier(panel, @"qsodetails.call")).stringValue.UTF8String ?: "");
            };
            containedChecks({"QSO Details", @"org.nextpad.adiflint.panels.qsodetails", [] { return windowTitled(@"QSO Details"); },
                             [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"qsodetails.stack").superview; }, NSViewController.class,
                             {320, 200}, false,
                             [&](NSView *panel) {
                                 bool typed = typeCall(@"W9DOC");
                                 CHECK(typed && detailsCall(panel) == "W9DOC",
                                       "Containment: QSO Details docked: worked out for the call typed in New QSO (%s)", detailsCall(panel).c_str());
                             },
                             [&](NSView *panel) {
                                 typeCall(@"W9HID");
                                 CHECK(detailsCall(panel) == "W9DOC", "Containment: QSO Details with its frame closed: not worked out (%s, for W9HID)",
                                       detailsCall(panel).c_str());
                                 typeCall(@"");  // not worked out either: it opens again for no call, as it first showed (its window sized for that)
                             },
                             "QSO-Details", true});
            typeCall(@"");

            // Activations & Spots (wave 3): its content its tool pane. While it shows, docked too, its minute's refresh fetches the spots
            // again and a change to the log marks them again (ActivationsSpots.mm's timer and documentChanged, its host asked whether it
            // shows); neither while its frame is closed. Its minute is fired here, not waited for: its timer captured as the panel makes it.
            NSString *moreSpots = [tmp stringByAppendingPathComponent:@"containment-spots"];  // the fixture's POTA spots and a newer one, N9NEW
            {
                [[NSFileManager defaultManager] createDirectoryAtPath:[moreSpots stringByAppendingPathComponent:@"pota"]
                                          withIntermediateDirectories:YES
                                                           attributes:nil
                                                                error:nil];
                NSMutableArray *list = [[NSJSONSerialization
                    JSONObjectWithData:[NSData dataWithContentsOfFile:[@(argv[2]) stringByAppendingPathComponent:@"pota/spots.json"]]
                               options:NSJSONReadingMutableContainers
                                 error:nil] mutableCopy];
                NSMutableDictionary *newer = [list.firstObject mutableCopy];
                newer[@"spotId"] = @99;
                newer[@"activator"] = @"N9NEW";
                newer[@"spotTime"] = @"2026-10-07T21:15:00";
                if (newer) [list insertObject:newer atIndex:0];
                [[NSJSONSerialization dataWithJSONObject:list ?: @[] options:0 error:nil]
                    writeToFile:[moreSpots stringByAppendingPathComponent:@"pota/spots.json"]
                     atomically:YES];
            }
            auto spotRows = [](NSView *panel) {
                NSTableView *t = findTable(panel);
                return t ? (long)[t.dataSource numberOfRowsInTableView:t] : -1L;
            };
            auto worked = [](NSView *panel, NSString *call) -> std::string {  // a spot's Worked column: NEW, worked or today
                NSTableView *t = findTable(panel);
                for (NSInteger r = 0; t && r < [t.dataSource numberOfRowsInTableView:t]; ++r)
                    if ([cell(t, r, @"1") isEqualToString:call]) return cell(t, r, @"7").UTF8String ?: "";
                return "(no spot)";
            };
            auto minuteTimers = []() {  // the repeating timers of a minute made while captured: Activations & Spots' refresh
                int k = 0;
                for (NSTimer *t in gTimersMade) k += t.timeInterval == 60;
                return k;
            };
            auto minute = [&](NSView *panel, NSString *dir) {  // its minute's refresh, the spots read from `dir`: its rows after it
                long was = spotRows(panel);
                setenv("ADIFLINT_FAKE_LOOKUP_DIR", dir.UTF8String, 1);
                for (NSTimer *t in gTimersMade)
                    if (t.timeInterval == 60 && t.valid) [t fire];
                for (int i = 0; i < 20 && spotRows(panel) == was; ++i) pump(0.05);
                setenv("ADIFLINT_FAKE_LOOKUP_DIR", argv[2], 1);
                return spotRows(panel);
            };
            auto loggedToday = [&](NSView *panel) {  // WG0Y logged today on 20m (its spot's band): its Worked column then; the log put back
                std::string was = H.doc;
                H.doc += "<QSO_DATE:8>" + utcDate() + " <TIME_ON:4>1200 <CALL:4>WG0Y <BAND:3>20m <MODE:2>CW <EOR>\n";
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(1.2);
                std::string marked = worked(panel, @"WG0Y");
                H.doc = was;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
                pump(1.2);
                return marked;
            };
            captureTimers(true);  // its timer, as it is made (it first opens on its own)
            containedChecks({"Activations & Spots", @"org.nextpad.adiflint.panels.spots", [] { return windowTitled(@"Activations & Spots"); },
                             [](NSWindow *w) { return findTable(w.contentView).enclosingScrollView.superview; }, NSClassFromString(@"ADIFToolPane"),
                             {400, 220}, true,
                             [&](NSView *panel) {
                                 long before = spotRows(panel), after = minute(panel, moreSpots);
                                 std::string was = worked(panel, @"WG0Y"), marked = loggedToday(panel);
                                 CHECK(minuteTimers() == 1 && before == 3 && after == 4 && was == "NEW" && marked == "today",
                                       "Containment: Activations & Spots docked: its minute's refresh fetches the spots again (%ld, then %ld; %d timer), "
                                       "and a change to the log marks them again (WG0Y %s, then %s)",
                                       before, after, minuteTimers(), was.c_str(), marked.c_str());
                             },
                             [&](NSView *panel) {
                                 long before = spotRows(panel), after = minute(panel, moreSpots);
                                 std::string was = worked(panel, @"WG0Y"), marked = loggedToday(panel);
                                 CHECK(before == 3 && after == 3 && was == "NEW" && marked == "NEW",
                                       "Containment: Activations & Spots with its frame closed: neither refreshed (%ld, then %ld) nor marked again "
                                       "(WG0Y %s, then %s)",
                                       before, after, was.c_str(), marked.c_str());
                             },
                             "Aktivierungen & Spots", false});
            captureTimers(false);

            // The Log Table (wave 3): its content its tool pane, a spreadsheet. While it shows, docked too, it follows the log: its columns
            // made again when the log's fields change (LogTable.mm's tableRefresh, its host asked whether it shows); not while its frame
            // is closed. Docked, its table takes the keyboard in the console's window, keeps its selection on its record when a record
            // arrives above it, and keeps a cell's edit while rows arrive, the edit then written to the log; Add Field's name box takes
            // the keyboard and gives it back (LogTableEditing.mm, through its host). The checks for the docked spreadsheet hold off too.
            auto columnOf = [](NSTableView *t, NSString *title) -> NSInteger {  // its column's identifier (its model column), or -1
                for (NSTableColumn *c in t.tableColumns)
                    if ([c.title isEqualToString:title]) return c.identifier.integerValue;
                return -1;
            };
            auto withRecord = [&](const std::string &record, bool first) {  // a record added to the log, first or last; the log as it was
                std::string was = H.doc;
                size_t at = first ? H.doc.find("<EOH>\n") + 6 : H.doc.size();
                H.doc.insert(at, record);
                notify(SCN_MODIFIED, 0, (intptr_t)at, SC_MOD_INSERTTEXT);
                pump(1.2);
                return was;
            };
            auto putBack = [&](const std::string &was) {
                H.doc = was;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
                pump(1.2);
            };
            auto calls = [](const std::string &call) {  // the records with CALL `call`
                std::string tag = "<CALL:" + std::to_string(call.size()) + ">" + call + " ";
                size_t k = 0;
                for (size_t at = H.doc.find(tag); at != std::string::npos; at = H.doc.find(tag, at + 1)) ++k;
                return k;
            };
            const std::string rstRecord = "<QSO_DATE:8>20261001 <TIME_ON:4>1200 <CALL:4>K9RS <BAND:3>20m <MODE:2>CW <RST_RCVD:3>579 <EOR>\n";
            containedChecks({"Log Table", @"org.nextpad.adiflint.panels.logtable", [] { return windowTitled(@"Log Table"); },
                             [](NSWindow *w) { return findTable(w.contentView).enclosingScrollView.superview; }, NSClassFromString(@"ADIFToolPane"),
                             {380, 240}, true,
                             [&](NSView *panel) {
                                 NSTableView *gt = findTable(panel);
                                 id grid = gt.delegate;  // its records table (UI/RecordsTable)
                                 std::string was = withRecord(rstRecord, false);
                                 bool added = columnOf(gt, @"RST_RCVD") >= 0;
                                 putBack(was);
                                 bool gone = columnOf(gt, @"RST_RCVD") < 0;
                                 CHECK(added && gone, "Containment: the Log Table docked: its columns made again when the log's fields change (RST_RCVD %s, then %s)",
                                       added ? "added" : "not added", gone ? "gone" : "still there");

                                 // The keyboard: its table the console's first responder, in the console's window. A record arriving above the
                                 // selected one: the selection stays on its record.
                                 const NSInteger rows = [gt.dataSource numberOfRowsInTableView:gt], callColumn = columnOf(gt, @"CALL");
                                 NSString *callId = [NSString stringWithFormat:@"%ld", (long)callColumn];
                                 [gt selectRowIndexes:[NSIndexSet indexSetWithIndex:2] byExtendingSelection:NO];
                                 NSString *chosen = [cell(gt, 2, callId) copy];
                                 BOOL took = [console makeFirstResponder:gt];
                                 bool keyboard = took && gt.window == console && console.firstResponder == gt;
                                 was = withRecord("<QSO_DATE:8>20240101 <TIME_ON:4>0000 <CALL:4>K9UP <BAND:3>20m <MODE:2>CW <EOR>\n", true);
                                 bool arrived = [gt.dataSource numberOfRowsInTableView:gt] == rows + 1;
                                 bool selection = gt.numberOfSelectedRows == 1 && [cell(gt, gt.selectedRow, callId) isEqualToString:chosen] &&
                                                  console.firstResponder == gt;
                                 putBack(was);
                                 CHECK(keyboard && arrived && selection && gt.numberOfSelectedRows == 1 &&
                                           [cell(gt, gt.selectedRow, callId) isEqualToString:chosen],
                                       "Containment: the Log Table docked: its table the console's first responder (%s), its selection kept on its "
                                       "record (%s) when a record arrives above it (%s)",
                                       keyboard ? "in the console's window" : "not", chosen.UTF8String, selection ? "kept" : "lost");

                                 // Typing in it: a key starts editing the active cell (CALL) with it, the field editor the console's first
                                 // responder, and the rest is typed in. Rows that arrive meanwhile (a record logged at the end) wait for the edit,
                                 // which Return writes to the log, in the record it was typed in; then they show.
                                 [grid setValue:@(callColumn) forKey:@"activeColumn"];
                                 const size_t had = calls(chosen.UTF8String);
                                 [console sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                                                 windowNumber:console.windowNumber context:nil characters:@"W"
                                                  charactersIgnoringModifiers:@"W" isARepeat:NO keyCode:13]];
                                 auto editing = [&]() -> NSTextField * {  // the cell being edited: the console's field editor's delegate
                                     id fr = console.firstResponder;
                                     id f = [fr isKindOfClass:NSTextView.class] ? ((NSTextView *)fr).delegate : nil;
                                     return [f isKindOfClass:NSTextField.class] && [(NSView *)f isDescendantOf:gt] ? (NSTextField *)f : nil;
                                 };
                                 NSTextField *edited = editing();
                                 NSTextView *editor = edited ? (NSTextView *)console.firstResponder : nil;
                                 bool started = edited && [gt rowForView:edited] == gt.selectedRow &&
                                                [gt columnForView:edited] == [gt columnWithIdentifier:callId] && [editor.string isEqualToString:@"W"];
                                 [editor insertText:@"9MID" replacementRange:NSMakeRange(NSNotFound, 0)];
                                 was = withRecord("<QSO_DATE:8>20261002 <TIME_ON:4>1200 <CALL:5>K9ARR <BAND:3>20m <MODE:2>CW <EOR>\n", false);
                                 bool kept = edited && editing() == edited && console.firstResponder == editor && [editor.string isEqualToString:@"W9MID"] &&
                                             [gt.dataSource numberOfRowsInTableView:gt] == rows;
                                 [editor doCommandBySelector:@selector(insertNewline:)];
                                 pump(1.2);
                                 bool written = calls("W9MID") == 1 && calls(chosen.UTF8String) + 1 == had && !editing() &&
                                                console.firstResponder == gt && [gt.dataSource numberOfRowsInTableView:gt] == rows + 1;
                                 putBack(was);
                                 CHECK(started && kept && written,
                                       "Containment: the docked Log Table's cell takes typing (%s), keeps it while rows arrive (%s), and Return writes it "
                                       "to its record in the log, the rows then shown (%s)",
                                       started ? "W, the field editor the console's first responder" : "not", kept ? "W9MID" : "lost",
                                       written ? "written" : "not written");

                                 // Add Field...: its name box takes the keyboard, given back once the column is added; the column then removed
                                 // (no record has it).
                                 NSMenu *headings = gt.headerView.menu;
                                 NSInteger addItem = [headings indexOfItemWithTitle:@"Add Field..."];
                                 if (addItem >= 0) [headings performActionForItemAtIndex:addItem];
                                 pump(0.1);
                                 NSMutableArray *combos = [NSMutableArray array];
                                 collect(panel, NSComboBox.class, combos);
                                 NSComboBox *name = nil;
                                 for (NSComboBox *c in combos)
                                     if ([c.placeholderString isEqualToString:@"e.g. RST_SENT"]) name = c;
                                 id fr = console.firstResponder;
                                 bool nameKeys = name && name.window == console && [fr isKindOfClass:NSTextView.class] && ((NSTextView *)fr).delegate == (id)name;
                                 name.stringValue = @"rst_sent";
                                 [findButton(panel, @"Add Column") performClick:nil];
                                 pump(0.1);
                                 bool column = columnOf(gt, @"RST_SENT") >= 0 && console.firstResponder == console;
                                 void (^menuOpen)(NSInteger) = [grid valueForKey:@"onHeaderMenuOpen"];
                                 if (menuOpen) menuOpen(columnOf(gt, @"RST_SENT"));
                                 NSInteger removeItem = [headings indexOfItemWithTitle:@"Remove RST_SENT from Every Record"];
                                 if (removeItem >= 0) [headings performActionForItemAtIndex:removeItem];
                                 pump(0.1);
                                 CHECK(nameKeys && column && columnOf(gt, @"RST_SENT") < 0,
                                       "Containment: the docked Log Table's Add Field: its name box the console's first responder (%s), the keyboard "
                                       "given back once the column is added (%s); removed again",
                                       nameKeys ? "yes" : "no", column ? "yes" : "no");
                                 [console makeFirstResponder:nil];

                                 // An edit goes into the record edited, or into none, docked as on its own; its frame closed mid-edit too.
                                 editChecks("docked", [&]() -> NSView * { return panel; }, [&]() {
                                     act(frameOf(panel), @"frame.actions.close", nil);
                                     toggle(panelItem(@"org.nextpad.adiflint.panels.logtable"));
                                 });
                             },
                             [&](NSView *panel) {
                                 NSTableView *gt = findTable(panel);
                                 std::string was = withRecord(rstRecord, false);
                                 bool added = columnOf(gt, @"RST_RCVD") >= 0;
                                 putBack(was);
                                 CHECK(!added, "Containment: the Log Table with its frame closed: not made again (RST_RCVD %s)", added ? "added" : "not added");
                             },
                             "Logtabelle", false});

            // Spot Configuration and Your Station (wave 4): Settings' Spots and Station sections as panels of their own
            // (Settings/SectionPanels.mm), each one's content an ADIFSectionPanel. As the panel opens, docked too, the section's controls
            // move into it, and Settings says where they are (its ".away" note, with Show It); they go back to Settings, and its heading
            // offers the panel again (".openPanel"), when the panel closes: on its own, when its window closes; docked, when the console
            // closes its frame, closes, or puts it out (a layout, its frame's menu). The console tells a docked window so by its window's
            // closing notification, and a contained panel by the plugin's own (ADIFPanelClosedInConsoleNotification). Moved without
            // closing (into the console, between frames, behind a tab), the controls stay in the panel. The checks hold off too.
            struct Section {
                const char *name;   // the panel's
                NSString *group;    // its Settings group
                NSString *control;  // one of its controls
                NSString *field;    // a field in it to type in
                NSString *menuItem; // its Panels menu item
                NSString *window;   // its own window's identifier
                bool saves;         // its Save saves what is typed (Your Station's)
            };
            const Section spotsSection{"Spot Configuration", @"settings.spots", @"settings.spots.spothole", @"settings.spots.pskCall",
                                       @"org.nextpad.adiflint.panels.spotsources", @"settings.panel.spotsources", false};
            const Section stationSection{"Your Station", @"settings.station", @"settings.station.call", @"settings.station.call",
                                         @"org.nextpad.adiflint.panels.station", @"settings.panel.station", true};
            run("Settings...");  // Settings' window, where the sections are when not lent: made, then put away (its views are what is asked)
            pump(0.3);
            NSWindow *setW = settingsWindow();
            doneWithSettings();
            auto settingsHas = [&](NSString *ident) { return viewWithIdentifier(setW.contentView, ident) != nil; };
            auto lentTo = [&](const Section &s, NSView *panel) {  // its controls in the panel, Settings saying so
                return panel && viewWithIdentifier(panel, s.control) && !settingsHas(s.control) &&
                       settingsHas([s.group stringByAppendingString:@".away"]);
            };
            auto backIn = [&](const Section &s, NSView *panel) {  // its controls back in Settings, no note, its heading offering the panel
                return panel && !viewWithIdentifier(panel, s.control) && settingsHas(s.control) &&
                       !settingsHas([s.group stringByAppendingString:@".away"]) && settingsHas([s.group stringByAppendingString:@".openPanel"]);
            };
            auto said = [&](const Section &s, NSView *panel) {  // where its controls are, for the messages
                NSView *c = viewWithIdentifier(panel, s.control) ?: viewWithIdentifier(setW.contentView, s.control);
                NSString *where = !c ? @"nowhere" : [c isDescendantOf:panel] ? @"in the panel" : @"in Settings";
                return std::string(where.UTF8String) + (settingsHas([s.group stringByAppendingString:@".away"]) ? ", Settings' note" : ", no note");
            };
            auto iniValue = [&](const std::string &key) {
                NSString *f = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding
                                                           error:nil];
                std::string all = "\n" + std::string((f ?: @"").UTF8String), at = "\n" + key + "=";
                size_t i = all.find(at);
                if (i == std::string::npos) return std::string();
                i += at.size();
                return all.substr(i, all.find('\n', i) - i);
            };
            // Its controls work where they are: a field takes the keyboard of the window the panel is in and is typed in (a key, then
            // text); Your Station's Save saves what was typed. Each put back after (the field, its card closed again, the setting).
            auto works = [&](const Section &s, NSView *panel) -> std::string {
                NSWindow *in = panel.window;
                NSTextField *field = (NSTextField *)viewWithIdentifier(panel, s.field);
                NSView *card = field;  // PSKReporter's card holds its field: opened while it is typed in
                while (card && ![card respondsToSelector:NSSelectorFromString(@"setExpanded:")]) card = card.superview;
                bool opened = card && field.hiddenOrHasHiddenAncestor;
                if (opened) [card setValue:@YES forKey:@"expanded"];
                NSString *was = [field.stringValue copy] ?: @"";
                const std::string savedWas = iniValue("stationCall");
                if (!in || !field || ![in makeFirstResponder:field]) return "no keyboard";
                [in sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:in.windowNumber
                                                context:nil characters:@"K" charactersIgnoringModifiers:@"K" isARepeat:NO keyCode:40]];
                id fr = in.firstResponder;
                NSTextView *editor = [fr isKindOfClass:NSTextView.class] && ((NSTextView *)fr).delegate == (id)field ? (NSTextView *)fr : nil;
                [editor insertText:@"9TYP" replacementRange:NSMakeRange(NSNotFound, 0)];
                std::string out = editor && [field.stringValue isEqualToString:@"K9TYP"] ? "typed" : "not typed";
                if (s.saves) {
                    [findButton(panel, @"Save") performClick:nil];
                    NSTextField *status = (NSTextField *)viewWithIdentifier(panel, @"settings.station.status");
                    out += iniValue("stationCall") == "K9TYP" && [status.stringValue isEqualToString:@"Saved."] ? ", saved" : ", not saved";
                    [in makeFirstResponder:nil];
                    field.stringValue = was;
                    [findButton(panel, @"Save") performClick:nil];
                    if (iniValue("stationCall") != savedWas) out += " (not put back)";
                } else {
                    [in makeFirstResponder:nil];
                    field.stringValue = was;
                }
                if (opened) [card setValue:@NO forKey:@"expanded"];
                return out;
            };
            auto worksAll = [](const Section &s) { return std::string(s.saves ? "typed, saved" : "typed"); };
            auto sectionDocked = [&](const Section &s) {
                return [&, s](NSView *panel) {
                    std::string w = works(s, panel);
                    CHECK(lentTo(s, panel) && panel.window == console && w == worksAll(s),
                          "Containment: %s docked: its section's controls in its frame (%s), and they work there (%s)", s.name, said(s, panel).c_str(),
                          w.c_str());
                };
            };
            auto sectionHidden = [&](const Section &s) {
                return [&, s](NSView *panel) {
                    CHECK(backIn(s, panel), "Containment: %s, its frame closed: its section's controls back in Settings (%s)", s.name,
                          said(s, panel).c_str());
                };
            };
            containedChecks({"Spot Configuration", spotsSection.menuItem, [] { return windowIdentified(@"settings.panel.spotsources"); },
                             [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"settings.spots.panel").enclosingScrollView; },
                             NSClassFromString(@"ADIFSectionPanel"), {340, 300}, false, sectionDocked(spotsSection), sectionHidden(spotsSection),
                             "Spot-Konfiguration", false});
            containedChecks({"Your Station", stationSection.menuItem, [] { return windowIdentified(@"settings.panel.station"); },
                             [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"settings.station.panel").enclosingScrollView; },
                             NSClassFromString(@"ADIFSectionPanel"), {320, 220}, false, sectionDocked(stationSection), sectionHidden(stationSection),
                             "Ihre Station", false});

            // Each section panel through every way the console moves or closes it: its controls stay in it while it moves (into the
            // console from its own window, between frames, behind a tab and forward again, to a frame of its own), and go back to
            // Settings each time it is closed (another layout, the Panels menu, its frame's close, the console closed with it behind a
            // tab, and put out of its frame by its frame's menu, the other section panel chosen there). Opened docked (the layout, the
            // Panels menu, Settings' Show It and Open Panel), its controls are in its frame and work.
            NSMutableArray<NSMenuItem *> *layouts = [NSMutableArray array];  // Console Layout Options' layouts
            std::function<void(NSMenu *)> findLayouts = [&](NSMenu *m) {
                [m.delegate menuNeedsUpdate:m];
                for (NSMenuItem *mi in m.itemArray) {
                    if (mi.action == NSSelectorFromString(@"presetChosen:")) [layouts addObject:mi];
                    if (mi.submenu) findLayouts(mi.submenu);
                }
            };
            findLayouts(NSApp.mainMenu);
            auto tabs = [](NSView *frame) -> NSSegmentedControl * {
                NSSegmentedControl *t = frame ? (NSSegmentedControl *)viewWithIdentifier(frame, @"frame.tabs") : nil;
                return t.hidden ? nil : t;
            };
            auto contents = [](NSView *frame) -> NSPopUpButton * {  // a frame's menu: what it shows
                NSMutableArray *popups = [NSMutableArray array];
                if (frame) collect(frame, NSPopUpButton.class, popups);
                for (NSPopUpButton *b in popups)
                    if ([b.accessibilityLabel isEqualToString:@"Frame contents"] && !b.hidden) return b;
                return (NSPopUpButton *)nil;
            };
            auto sectionMoves = [&](const Section &s, const Section &other) {
                NSMenuItem *item = panelItem(s.menuItem), *otherItem = panelItem(other.menuItem);
                const std::string show = std::string("Show ") + s.name, hide = std::string("Hide ") + s.name;
                auto title = [&]() { return titleOf(item); };
                auto click = [&](NSString *ident) {  // a button of Settings'
                    [(NSButton *)viewWithIdentifier(setW.contentView, ident) performClick:nil];
                    pump(0.4);
                };

                // Moved without closing: on its own, then into the console (Start Logging's layout holds it), then a tab in another
                // frame, then behind that frame's first tab; Show It brings it forward; then to a frame of its own.
                toggle(item);
                NSWindow *cw = windowIdentified(s.window);
                NSView *panel = cw.contentView;  // its content's view, on its own (as in its frame later)
                CHECK(cw.visible && lentTo(s, panel) && title() == hide, "Containment: %s on its own: its section's controls in its window (%s)",
                      s.name, said(s, panel).c_str());
                run("Start Logging");
                pump(0.5);
                CHECK(console.visible && panel.window == console && frameOf(panel) && lentTo(s, panel),
                      "Containment: %s from its own window into the console (Start Logging): its section's controls stay in it (%s)", s.name,
                      said(s, panel).c_str());
                NSView *elsewhere = nil;
                for (NSView *f in frames())
                    if (f != frameOf(panel) && !elsewhere) elsewhere = f;
                act(elsewhere, @"frame.actions.addTab", @(s.name));
                NSView *shared = frameOf(panel);
                CHECK(shared && tabs(shared).segmentCount >= 2 && panel.window == console && lentTo(s, panel),
                      "Containment: %s a tab in another frame: its section's controls stay in it (%s)", s.name, said(s, panel).c_str());
                NSSegmentedControl *t = tabs(shared);
                t.selectedSegment = 0;
                [t sendAction:t.action to:t.target];
                pump(0.4);
                CHECK(!panel.window && title() == hide && lentTo(s, panel),
                      "Containment: %s behind a tab: shown, its section's controls stay in it (%s; %s)", s.name, said(s, panel).c_str(),
                      title().c_str());
                click([s.group stringByAppendingString:@".showPanel"]);
                std::string w = works(s, panel);
                CHECK(panel.window == console && frameOf(panel) && lentTo(s, panel) && w == worksAll(s),
                      "Containment: %s behind a tab, Settings' Show It: its tab in front, its section's controls there (%s), and they work (%s)",
                      s.name, said(s, panel).c_str(), w.c_str());

                // Closed with it behind a tab: the console. Its controls back in Settings; Start Logging and Show It: in front again.
                t = tabs(frameOf(panel));
                t.selectedSegment = 0;
                [t sendAction:t.action to:t.target];
                pump(0.4);
                bool behind = !panel.window && title() == hide;
                [console performClose:nil];
                pump(0.3);
                CHECK(behind && !console.visible && !cw.visible && backIn(s, panel) && title() == show,
                      "Containment: the console closed with %s behind a tab: its section's controls back in Settings (%s)", s.name,
                      said(s, panel).c_str());
                run("Start Logging");
                pump(0.5);
                bool tabbed = !panel.window && title() == hide && lentTo(s, panel);
                click([s.group stringByAppendingString:@".showPanel"]);
                CHECK(tabbed && panel.window == console && lentTo(s, panel),
                      "Containment: Start Logging: %s in its place behind a tab, its section's controls taken there; Show It: in front (%s)", s.name,
                      said(s, panel).c_str());
                act(frameOf(panel), @"frame.actions.split", nil);
                CHECK(frameOf(panel) && !tabs(frameOf(panel)) && panel.window == console && lentTo(s, panel),
                      "Containment: %s moved to a frame of its own: its section's controls stay in it (%s)", s.name, said(s, panel).c_str());

                // Another layout, without it: closed. Start Logging's layout again: in its frame, its controls taken there.
                NSMenuItem *allInOne = layouts.firstObject;
                if (allInOne) [allInOne.menu performActionForItemAtIndex:[allInOne.menu indexOfItem:allInOne]];
                pump(0.5);
                CHECK(allInOne && console.visible && !frameOf(panel) && !cw.visible && backIn(s, panel) && title() == show,
                      "Containment: another layout without %s (%s): its section's controls back in Settings (%s)", s.name, allInOne.title.UTF8String,
                      said(s, panel).c_str());
                run("Start Logging");
                pump(0.5);
                w = works(s, panel);
                CHECK(panel.window == console && frameOf(panel) && lentTo(s, panel) && w == worksAll(s),
                      "Containment: Start Logging's layout again: %s in its frame, its section's controls there (%s), and they work (%s)", s.name,
                      said(s, panel).c_str(), w.c_str());

                // Closed from the Panels menu; Settings' Open Panel opens it in its place. Its frame's close; the Panels menu opens it there.
                toggle(item);
                CHECK(console.visible && !frameOf(panel) && backIn(s, panel) && title() == show,
                      "Containment: %s hidden from the Panels menu while docked: its section's controls back in Settings (%s)", s.name,
                      said(s, panel).c_str());
                click([s.group stringByAppendingString:@".openPanel"]);
                w = works(s, panel);
                CHECK(panel.window == console && frameOf(panel) && lentTo(s, panel) && w == worksAll(s) && title() == hide,
                      "Containment: Settings' Open Panel: %s in its place in the console, its section's controls there (%s), and they work (%s)",
                      s.name, said(s, panel).c_str(), w.c_str());
                act(frameOf(panel), @"frame.actions.close", nil);
                bool closed = !frameOf(panel) && backIn(s, panel);
                toggle(item);
                w = works(s, panel);
                CHECK(closed && panel.window == console && frameOf(panel) && lentTo(s, panel) && w == worksAll(s),
                      "Containment: %s's frame closed, then shown from the Panels menu: in its place, its section's controls there (%s), and they "
                      "work (%s)", s.name, said(s, panel).c_str(), w.c_str());

                // Its frame's menu: the other section panel chosen there (not in the console: its frame closed first, when it is) puts this
                // one out, its controls back in Settings, and that one's in the frame; this one chosen in that frame, the other way round.
                if (titleOf(otherItem) == std::string("Hide ") + other.name) toggle(otherItem);
                NSPopUpButton *menu = contents(frameOf(panel));
                [menu selectItemWithTitle:@(other.name)];
                [menu sendAction:menu.action to:menu.target];
                pump(0.5);
                NSWindow *ow = windowIdentified(other.window);
                NSView *otherPanel = ow ? panelView(ow) : nil;
                CHECK(menu && !frameOf(panel) && backIn(s, panel) && title() == show && otherPanel.window == console && frameOf(otherPanel) &&
                          lentTo(other, otherPanel),
                      "Containment: %s's frame's menu, %s chosen: %s's section's controls back in Settings (%s), %s's in the frame (%s)", s.name,
                      other.name, s.name, said(s, panel).c_str(), other.name, said(other, otherPanel).c_str());
                menu = contents(frameOf(otherPanel));
                [menu selectItemWithTitle:@(s.name)];
                [menu sendAction:menu.action to:menu.target];
                pump(0.5);
                w = works(s, panel);
                CHECK(menu && !frameOf(otherPanel) && backIn(other, otherPanel) && titleOf(otherItem) == std::string("Show ") + other.name &&
                          panel.window == console && frameOf(panel) && lentTo(s, panel) && w == worksAll(s),
                      "Containment: and %s chosen back in that frame: %s's controls back in Settings (%s), %s's in the frame (%s), working (%s)",
                      s.name, other.name, said(other, otherPanel).c_str(), s.name, said(s, panel).c_str(), w.c_str());

                // The other split in again (Start Logging's layout holds both, as before); then the console closed with both in their frames:
                // both sections' controls back in Settings.
                act(frames().firstObject, @"frame.actions.splitDown", @(other.name));
                bool both = otherPanel.window == console && frameOf(otherPanel) && lentTo(other, otherPanel) &&
                            titleOf(otherItem) == std::string("Hide ") + other.name;
                [console performClose:nil];
                pump(0.3);
                CHECK(both && !console.visible && !cw.visible && panel.window == cw && backIn(s, panel) && title() == show &&
                          backIn(other, otherPanel) && titleOf(otherItem) == std::string("Show ") + other.name,
                      "Containment: the console closed with %s and %s in their frames: both sections' controls back in Settings (%s; %s)", s.name,
                      other.name, said(s, panel).c_str(), said(other, otherPanel).c_str());
            };
            sectionMoves(spotsSection, stationSection);
            sectionMoves(stationSection, spotsSection);

            // New QSO (wave 5): its content a view of its own (Panels/Qso/QsoPanel.mm) in a plain view controller; without containment, its
            // window's content view. Shown, hidden and asked through its host; what it gives the keyboard to (a field at open and after each
            // QSO, a note appended to a field, the field being edited committed before logging) goes to the window its content is in, docked
            // the console's; its clock (the current time in QSO_DATE and TIME_ON, a timer of a second) ticks while it shows and stops when
            // the console closes it, as when its own window closes (the console tells it so: ADIFPanelClosedInConsoleNotification). The checks
            // hold without containment too, but for the caret after a note appended while it is docked (G2: the window answering for its frame
            // gives its own field editor, not the console's, so the note and all before it are left selected).
            NSMenuItem *qsoItem = panelItem(@"org.nextpad.adiflint.panels.newqso");
            auto qsoPanel = []() -> id { return qsoWindow().delegate; };  // its ADIFQsoPanel: its window's delegate
            auto qsoTimer = [&]() -> NSTimer * {  // its clock's timer while it has one, as it was made (captured: ui::every's, in the common modes)
                NSTimer *t = [qsoPanel() valueForKey:@"timer"];
                return t && [gTimersMade containsObject:t] ? t : nil;
            };
            auto ticks = [&](NSTimer *t) {  // TIME_ON written over, the timer fired as the run loop would: the time of day back in it
                NSTextField *on = qsoControl(qsoWindow(), @"TIME_ON");
                on.stringValue = @"000000";
                [t fire];
                return on && on.stringValue.length >= 4 && ![on.stringValue isEqualToString:@"000000"];
            };
            auto kept = [&](NSTimer *t) { return t && t.valid && qsoTimer() == t && ticks(t); };  // its clock still that timer, ticking
            auto stopped = [&](NSTimer *t) { return t && !t.valid && ![qsoPanel() valueForKey:@"timer"] && !ticks(t); };  // and none since
            auto fieldOf = [](NSResponder *r) -> std::string {  // the New QSO field a first responder (or its field editor) is, by its row
                id d = [r isKindOfClass:NSTextView.class] && ((NSTextView *)r).isFieldEditor ? (id)((NSTextView *)r).delegate : (id)r;
                NSWindow *qw = qsoWindow();
                for (const std::string &name : qsoRowNames(qw))
                    if (qsoControl(qw, @(name.c_str())) == d) return name;
                return r ? std::string("(") + NSStringFromClass(r.class).UTF8String + ")" : std::string("(none)");
            };
            auto keyIn = [](NSWindow *in, NSString *k, unsigned short code) {  // a key typed in a window, to its first responder
                [in sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:in.windowNumber
                                                context:nil characters:k charactersIgnoringModifiers:k isARepeat:NO keyCode:code]];
            };
            // A contact typed in the docked New QSO and logged with its Log QSO button, or Return: its call typed (a key through the console's
            // window, the rest into its field editor), then a field typed into and left uncommitted (its field editor still has it). Each
            // value typed is in the record logged; the field's edit ended (it was committed) before the record was written; the call field
            // has the keyboard again, in the console's window, and the field typed into is cleared for the next contact. The log put back.
            auto logContact = [&](NSString *call, NSString *field, NSString *typed, bool withReturn) -> std::string {
                NSWindow *qw = qsoWindow();
                NSView *panel = panelView(qw);
                NSTextField *callField = qsoControl(qw, @"CALL"), *f = qsoControl(qw, field);
                if (!callField || !f || panel.window != console) return "not docked";
                const std::string was = H.doc;
                [console makeFirstResponder:callField];
                keyIn(console, [call substringToIndex:1], 40);
                NSTextView *editor = (NSTextView *)console.firstResponder;
                if (![editor isKindOfClass:NSTextView.class] || editor.delegate != (id)callField) return "the call not typed (" + fieldOf(editor) + ")";
                [editor insertText:[call substringFromIndex:1] replacementRange:NSMakeRange(NSNotFound, 0)];
                [console makeFirstResponder:f];
                editor = (NSTextView *)console.firstResponder;
                if (![editor isKindOfClass:NSTextView.class] || editor.delegate != (id)f) return "the field not typed in (" + fieldOf(editor) + ")";
                [editor selectAll:nil];
                [editor insertText:typed replacementRange:NSMakeRange(NSNotFound, 0)];
                __block bool ended = false, endedFirst = false;
                id watch = [NSNotificationCenter.defaultCenter addObserverForName:NSControlTextDidEndEditingNotification object:f queue:nil
                                                                     usingBlock:^(NSNotification *) {
                                                                         if (!ended) endedFirst = H.doc == was;  // the record not yet written
                                                                         ended = true;
                                                                     }];
                if (withReturn)
                    [console performKeyEquivalent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                                               windowNumber:console.windowNumber context:nil characters:@"\r"
                                                charactersIgnoringModifiers:@"\r" isARepeat:NO keyCode:36]];
                else
                    [findButton(panel, @"Log QSO") performClick:nil];
                pump(0.3);
                [NSNotificationCenter.defaultCenter removeObserver:watch];
                const std::string tag = "<CALL:" + std::to_string(call.length) + ">" + call.UTF8String + " ";
                const std::string value = "<" + std::string(field.UTF8String) + ":" + std::to_string(typed.length) + ">" + typed.UTF8String + " ";
                size_t at = was.find(tag) == std::string::npos ? H.doc.find(tag) : std::string::npos;
                std::string record = at == std::string::npos ? std::string() : H.doc.substr(at, H.doc.find("<EOR>", at) - at);
                NSResponder *fr = console.firstResponder;
                bool callKeys = [fr isKindOfClass:NSTextView.class] && ((NSTextView *)fr).delegate == (id)callField && callField.window == console;
                bool cleared = !f.currentEditor && ![f.stringValue isEqualToString:typed];
                H.doc = was;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
                pump(0.3);
                [console makeFirstResponder:nil];
                std::string out = record.find(value) != std::string::npos ? "logged" : "not logged (" + record + ")";
                if (!endedFirst) out += ended ? ", committed only after it was written" : ", never committed";
                if (!callKeys) out += ", the keyboard on " + fieldOf(fr) + ", not the call";
                if (!cleared) out += ", the field not cleared";
                return out;
            };
            NSTimer *qsoDockedTimer = nil;  // its clock's timer while it was docked, in the shared checks
            auto qsoDocked = [&](NSView *panel) {
                NSWindow *qw = qsoWindow();
                // Its clock: the current time, ticking while it is docked.
                qsoDockedTimer = qsoTimer();
                bool ticking = qsoDockedTimer.valid && ticks(qsoDockedTimer);
                CHECK(ticking, "Containment: QSO docked: its clock ticks (%s)", qsoDockedTimer ? "its timer fired" : "no timer");

                // Logging, with its button and with Return.
                std::string button = logContact(@"K9LOG", @"RST_SENT", @"559", false), ret = logContact(@"K9RET", @"RST_SENT", @"449", true);
                CHECK(button == "logged" && ret == "logged",
                      "Containment: QSO docked: a call and a field typed (the field not committed), Log QSO: every value typed in the QSO logged, "
                      "the field committed first, the call field the console's first responder again (%s); the same with Return (%s)",
                      button.c_str(), ret.c_str());

                // A note appended to a field (appendText:toField:, which Operating Aids' Note calls): the field the console's first responder,
                // the caret after the note, to finish it.
                NSTextField *grid = qsoControl(qw, @"GRIDSQUARE");
                grid.stringValue = @"EN52";
                ((void (*)(id, SEL, const std::string &, const std::string &))objc_msgSend)(qsoPanel(), NSSelectorFromString(@"appendText:toField:"),
                                                                                          std::string("a note"), std::string("GRIDSQUARE"));
                NSResponder *fr = console.firstResponder;
                NSTextView *editor = [fr isKindOfClass:NSTextView.class] && ((NSTextView *)fr).delegate == (id)grid ? (NSTextView *)fr : nil;
                NSRange caret = editor ? editor.selectedRange : NSMakeRange(NSNotFound, 0);
                CHECK(editor && grid.window == console && [editor.string isEqualToString:@"EN52; a note"] && caret.location == editor.string.length &&
                          caret.length == 0,
                      "Containment: QSO docked: a note appended to a field: the field the console's first responder (%s), the caret after the note "
                      "(\"%s\", %s)",
                      fieldOf(fr).c_str(), editor ? editor.string.UTF8String : "", NSStringFromRange(caret).UTF8String);
                [console makeFirstResponder:nil];
                grid.stringValue = @"";

                // Tab: from the call field, each field under it that takes typing, in turn, in the console's window (it works its key view
                // loop out again, as New QSO's own window does).
                std::vector<std::string> want, got;
                bool from = false;
                for (const std::string &name : qsoRowNames(qw)) {
                    from |= name == "CALL";
                    if (from && qsoControl(qw, @(name.c_str())).enabled) want.push_back(name);
                }
                [console makeFirstResponder:qsoControl(qw, @"CALL")];
                got.push_back(fieldOf(console.firstResponder));
                for (size_t k = 1; k < want.size(); ++k) {
                    keyIn(console, @"\t", 48);
                    got.push_back(fieldOf(console.firstResponder));
                }
                std::string said;
                for (const std::string &g : got) said += (said.empty() ? "" : " > ") + g;
                CHECK(want.size() > 3 && got == want && qsoControl(qw, @"CALL").window == console,
                      "Containment: QSO docked: Tab moves through its fields in order, in the console's window (%s)", said.c_str());
                [console makeFirstResponder:nil];
            };
            auto qsoHidden = [&](NSView *panel) {  // its frame closed: its clock stopped, none started since, and not ticking
                bool stopped = qsoDockedTimer && !qsoDockedTimer.valid && ![qsoPanel() valueForKey:@"timer"];
                CHECK(stopped && !ticks(qsoDockedTimer), "Containment: QSO, its frame closed: its clock stopped (%s)",
                      ![qsoPanel() valueForKey:@"timer"] ? "no timer" : "a timer still running");
            };
            captureTimers(true);  // its clock's timers, as they are made (it first opens on its own)
            containedChecks({"QSO", @"org.nextpad.adiflint.panels.newqso", [] { return qsoWindow(); },
                             [](NSWindow *w) { return viewWithIdentifier(w.contentView, @"newqso.note").superview; }, NSViewController.class, {420, 300},
                             true, qsoDocked, qsoHidden, "QSO", false});

            // New QSO's clock through every way the console moves or closes it (wave 4's): kept, and ticking, while New QSO moves (a tab in
            // another frame, behind that tab and in front again, a frame of its own) and started again each time it is shown (from its own
            // window into the console, or into its frame again); stopped each time the console closes it (the console closed, with it behind a
            // tab too and with it in its frame; another layout without it, here one of your own; Hide from the Panels menu; its frame's Close;
            // its frame's menu, another panel chosen there), as when its own window closes.
            {
                auto title = [&]() { return titleOf(qsoItem); };
                auto qsoView = [&]() { return panelView(qsoWindow()); };
                auto tabbedIn = [&]() -> NSView * {  // the frame with New QSO among its tabs
                    for (NSView *f in frames())
                        for (NSInteger i = 0; tabs(f) && i < tabs(f).segmentCount; ++i)
                            if ([[tabs(f) labelForSegment:i] isEqualToString:@"QSO"]) return f;
                    return nil;
                };
                auto chooseTab = [&](NSView *frame, bool qso) {  // its tab in front, or the first other
                    NSSegmentedControl *t = tabs(frame);
                    for (NSInteger i = 0; t && i < t.segmentCount; ++i)
                        if ([[t labelForSegment:i] isEqualToString:@"QSO"] == qso) {
                            t.selectedSegment = i;
                            [t sendAction:t.action to:t.target];
                            break;
                        }
                    pump(0.4);
                };
                NSMenu *options = layouts.firstObject.menu;
                auto optionsItem = [&](NSString *ident) -> NSMenuItem * {
                    [options.delegate menuNeedsUpdate:options];  // as when it opens
                    for (NSMenuItem *mi in options.itemArray)
                        if ([mi.identifier isEqualToString:ident]) return mi;
                    return nil;
                };
                auto choose = [](NSMenuItem *mi) {
                    if (mi) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
                    pump(0.5);
                };

                toggle(qsoItem);  // on its own
                NSTimer *t = qsoTimer();
                CHECK(qsoWindow().visible && title() == "Hide QSO" && kept(t), "Containment: QSO on its own: its clock ticks");
                run("Start Logging");
                pump(0.5);
                t = qsoTimer();
                CHECK(qsoView().window == console && frameOf(qsoView()) && kept(t),
                      "Containment: QSO from its own window into the console (Start Logging): its clock started again, ticking");
                NSView *elsewhere = nil;
                for (NSView *f in frames())
                    if (f != frameOf(qsoView()) && !elsewhere) elsewhere = f;
                act(elsewhere, @"frame.actions.addTab", @"QSO");
                NSView *shared = frameOf(qsoView());
                CHECK(shared && tabs(shared).segmentCount >= 2 && kept(t), "Containment: QSO a tab in another frame: its clock kept, ticking");
                chooseTab(shared, false);
                CHECK(!qsoView().window && title() == "Hide QSO" && kept(t), "Containment: QSO behind a tab: shown, its clock kept, ticking");
                chooseTab(shared, true);
                CHECK(qsoView().window == console && frameOf(qsoView()) == shared && kept(t), "Containment: QSO in front again: its clock kept, ticking");
                chooseTab(shared, false);
                bool behind = !qsoView().window && title() == "Hide QSO";
                [console performClose:nil];
                pump(0.3);
                CHECK(behind && !console.visible && title() == "Show QSO" && stopped(t),
                      "Containment: the console closed with QSO behind a tab: its clock stopped");
                run("Start Logging");
                pump(0.5);
                t = qsoTimer();
                NSView *tabbed = tabbedIn();
                bool inPlace = tabbed && !qsoView().window && title() == "Hide QSO" && kept(t);
                chooseTab(tabbed, true);
                act(frameOf(qsoView()), @"frame.actions.split", nil);
                CHECK(inPlace && frameOf(qsoView()) && !tabs(frameOf(qsoView())) && qsoView().window == console && kept(t),
                      "Containment: Start Logging: QSO in its place behind a tab, its clock ticking; to a frame of its own: kept, ticking");

                // Another layout with it (All-in-One): kept. Its frame's Close there; the console saved without it as a layout of your own
                // ("No QSO"); Map + Log (it opens in its place), then your layout: it closes.
                NSMenuItem *allInOne = nil, *mapLog = nil;
                for (NSMenuItem *mi in layouts) {
                    if ([mi.title isEqualToString:@"All-in-One"]) allInOne = mi;
                    if ([mi.title isEqualToString:@"Map + Log"]) mapLog = mi;
                }
                choose(allInOne);
                CHECK(allInOne && qsoView().window == console && frameOf(qsoView()) && kept(t),
                      "Containment: another layout with QSO in it (All-in-One): its clock kept, ticking");
                act(frameOf(qsoView()), @"frame.actions.close", nil);
                CHECK(console.visible && !frameOf(qsoView()) && title() == "Show QSO" && stopped(t), "Containment: QSO's frame's Close: its clock stopped");
                choose(optionsItem(@"org.nextpad.adiflint.layouts.save"));
                NSWindow *sheet = console.attachedSheet;
                NSTextField *name = sheet ? (NSTextField *)viewWithIdentifier(sheet.contentView, @"layouts.name") : nil;
                name.stringValue = @"No QSO";
                [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:name];
                [(NSButton *)viewWithIdentifier(sheet.contentView, @"layouts.save") performClick:nil];
                pump(0.3);
                choose(mapLog);
                t = qsoTimer();
                bool reopened = qsoView().window == console && frameOf(qsoView()) && kept(t);
                NSMenuItem *mine = optionsItem(@"org.nextpad.adiflint.layouts.mine.No QSO");
                choose(mine);
                bool closedByLayout = console.visible && !frameOf(qsoView()) && title() == "Show QSO" && stopped(t);
                NSMenuItem *remove = optionsItem(@"org.nextpad.adiflint.layouts.delete");  // yours deleted again, while it is the one chosen
                NSInteger gone = [remove.submenu indexOfItemWithTitle:@"No QSO"];
                if (gone >= 0) [remove.submenu performActionForItemAtIndex:gone];
                pump(0.2);
                bool deleted = gone >= 0 && !optionsItem(@"org.nextpad.adiflint.layouts.mine.No QSO");
                CHECK(sheet && name && mapLog && reopened && mine && closedByLayout && deleted,
                      "Containment: another layout without QSO (yours, saved with its frame closed): its clock stopped (Map + Log first: %s; your "
                      "layout %s after)",
                      reopened ? "in its frame, ticking" : "not reopened", deleted ? "deleted" : "not deleted");

                // Start Logging's layout again; Hide from the Panels menu; shown again in its place.
                run("Start Logging");
                pump(0.5);
                t = qsoTimer();
                bool opened = frameOf(qsoView()) && kept(t);
                toggle(qsoItem);
                CHECK(opened && console.visible && !frameOf(qsoView()) && title() == "Show QSO" && stopped(t),
                      "Containment: QSO hidden from the Panels menu while docked: its clock stopped");
                toggle(qsoItem);
                t = qsoTimer();
                CHECK(qsoView().window == console && frameOf(qsoView()) && title() == "Hide QSO" && kept(t),
                      "Containment: QSO shown again from the Panels menu: in its place, its clock ticking");

                // Its frame's menu: Clocks chosen there (not in the console: its frame closed first, when it shows) puts New QSO out; New QSO
                // chosen back in that frame.
                if (titleOf(clocksItem) == "Hide Clocks") toggle(clocksItem);
                NSUInteger place = [frames() indexOfObject:frameOf(qsoView())];
                NSPopUpButton *menu = contents(frameOf(qsoView()));
                [menu selectItemWithTitle:@"Clocks"];
                [menu sendAction:menu.action to:menu.target];
                pump(0.5);
                bool out = menu && !frameOf(qsoView()) && titleOf(clocksItem) == "Hide Clocks" && title() == "Show QSO" && stopped(t);
                NSView *clocksFrame = nil;
                for (NSView *f in frames())
                    if ([contents(f).titleOfSelectedItem isEqualToString:@"Clocks"]) clocksFrame = f;
                NSUInteger clocksAt = [frames() indexOfObject:clocksFrame];
                menu = contents(clocksFrame);
                [menu selectItemWithTitle:@"QSO"];
                [menu sendAction:menu.action to:menu.target];
                pump(0.5);
                t = qsoTimer();
                NSUInteger back = [frames() indexOfObject:frameOf(qsoView())];
                CHECK(out && clocksFrame && clocksAt == place && back == place && kept(t),
                      "Containment: QSO's frame's menu, Clocks chosen (not in the console): its clock stopped (%s; Clocks in frame %ld, was QSO's "
                      "%ld); QSO chosen back in that frame (%ld): ticking again (%s)",
                      out ? "yes" : "no", (long)clocksAt, (long)place, (long)back, kept(t) ? "yes" : t ? "not ticking" : "no timer");

                // The console closed with it in its frame.
                [console performClose:nil];
                pump(0.3);
                CHECK(!console.visible && title() == "Show QSO" && stopped(t), "Containment: the console closed with QSO in its frame: its clock stopped");
            }

            // Start Logging opens the console with New QSO docked (Console.mm's openPreset asks whether it opened: its window docked, or with
            // containment its host). With a document that isn't an ADIF log New QSO won't open, so the console gives up as it opens (abandon):
            // the Map and the Log Table, shown on their own before and taken into it first, back in their own windows, not shown, neither told
            // it closed; New QSO, on its own before, as it was, its clock going on.
            {
                run("Start Logging");
                pump(0.5);
                NSWindow *qw = qsoWindow();
                CHECK(console.visible && panelView(qw).window == console && frameOf(panelView(qw)) && dockedIn(qw) == console &&
                          titleOf(qsoItem) == "Hide QSO",
                      "Containment: Start Logging opens the console, QSO docked in it (%s)", console.visible ? "open" : "given up");
                [console performClose:nil];
                pump(0.3);
                run("Map & Explorer...");
                run("Log Table...");
                toggle(qsoItem);
                NSWindow *mw = windowIdentified(@"map.window"), *tw = windowTitled(@"Log Table");
                NSTimer *t = qsoTimer();
                bool before = mw.visible && panelShown(tw) && qw.visible && kept(t) && !console.visible;
                const std::string wasDoc = H.doc;
                H.doc = "Notes for tonight: not a log.\n";
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.3);
                __block int told = 0;
                id closing = [NSNotificationCenter.defaultCenter addObserverForName:NSWindowWillCloseNotification object:nil queue:nil
                                                                       usingBlock:^(NSNotification *n) { told += n.object == mw || n.object == tw || n.object == qw; }];
                id closed = [NSNotificationCenter.defaultCenter addObserverForName:@"ADIFPanelClosedInConsoleNotification" object:nil queue:nil
                                                                      usingBlock:^(NSNotification *) { ++told; }];
                run("Start Logging");
                pump(0.5);
                [NSNotificationCenter.defaultCenter removeObserver:closing];
                [NSNotificationCenter.defaultCenter removeObserver:closed];
                bool mapBack = mw && !mw.visible && viewWithIdentifier(mw.contentView, @"map.sidebar") && ![mw valueForKey:@"dockHost"];
                bool tableBack = tw && !tw.visible && !panelShown(tw) && panelView(tw).window == tw && findTable(tw.contentView);
                bool qsoAsWas = qw.visible && panelView(qw).window == qw && titleOf(qsoItem) == "Hide QSO" && kept(t);
                CHECK(before && !console.visible && mapBack && tableBack && qsoAsWas && told == 0,
                      "Containment: Start Logging with a document that isn't a log: the console given up as it opens; the Map and the Log Table back in "
                      "their own windows, not shown (%s, %s); QSO on its own as it was, its clock going on (%s); none told it closed (%d)",
                      mapBack ? "the Map" : "not the Map", tableBack ? "the Log Table" : "not the Log Table", qsoAsWas ? "yes" : "no", told);
                H.doc = wasDoc;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.3);
                toggle(qsoItem);
            }

            // Fields... while docked: the rows chosen change, and New QSO fits them as without containment: its own window (hidden) to the
            // frame's width and the rows' height, the view still filling its frame; its frame closed, on its own at that size. The log's
            // fields again after.
            {
                run("Start Logging");
                pump(0.5);
                NSWindow *qw = qsoWindow();
                NSView *qv = panelView(qw);
                std::vector<std::string> rows = qsoRowNames(qw);
                [findButton(qv, @"Fields...") performClick:nil];
                NSWindow *fw = windowTitled(@"New QSO Fields");
                NSTableView *ft = fw ? findTable(fw.contentView) : nil;
                NSInteger r = ft ? tableRowNamed(ft, @"RST_RCVD") : -1;
                if (r >= 0) [ft selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)r] byExtendingSelection:NO];
                [findButton(fw.contentView, @"Remove") performClick:nil];
                [findButton(fw.contentView, @"Save") performClick:nil];
                pump(0.3);
                std::vector<std::string> fewer = qsoRowNames(qw);
                NSSize own = [qw contentRectForFrameRect:qw.frame].size, fit = qv.fittingSize;
                bool fitted = NSWidth(qv.frame) == own.width && fit.height == own.height;
                bool fills = qv.window == console && frameOf(qv) && NSEqualSizes(qv.frame.size, qv.superview.bounds.size);
                act(frameOf(qv), @"frame.actions.close", nil);
                NSSize alone = [qw contentRectForFrameRect:qw.frame].size;
                CHECK(fw && r >= 0 && fewer.size() + 1 == rows.size() && !contains(fewer, "RST_RCVD") && fitted && fills && qv.window == qw &&
                          NSEqualSizes(alone, own) && NSEqualSizes(qv.frame.size, own),
                      "Containment: QSO docked, Fields... (RST_RCVD removed): %zu rows, then %zu; its own window fitted to them (%s, the view %s, fitting "
                      "%s), the view filling its frame (%s); its frame closed, in its own window at that size (%s)",
                      rows.size(), fewer.size(), NSStringFromSize(own).UTF8String, NSStringFromRect(qv.frame).UTF8String, NSStringFromSize(fit).UTF8String,
                      fills ? "yes" : "no", NSStringFromSize(alone).UTF8String);
                toggle(qsoItem);
                [findButton(panelView(qw), @"Fields...") performClick:nil];
                [findButton(fw.contentView, @"Use the Log's Fields") performClick:nil];
                pump(0.3);
                CHECK(qsoRowNames(qw) == rows, "Containment: QSO, Fields...: the log's fields again (%zu rows)", qsoRowNames(qw).size());
                [console performClose:nil];
                pump(0.3);
            }

            // A style arranging the panels (the console's arrangeForStyle:, as the Map's style menu calls it, here Contest's layout) while
            // New QSO's call is typed in: the field keeps the keyboard, in the console's window (Console.mm's typingField finds it in the key
            // window, the console for this check). Its layout put back after (Restore Previous Layout).
            {
                run("Start Logging");
                pump(0.5);
                NSWindow *qw = qsoWindow();
                NSTextField *call = qsoControl(qw, @"CALL");
                NSView *frameWas = frameOf(panelView(qw));
                [console makeFirstResponder:call];
                keyIn(console, @"W", 13);
                id consoleObject = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"ADIFConsole"), NSSelectorFromString(@"shared"));
                keyWindowIs(console);
                ((void (*)(id, SEL, const std::string &))objc_msgSend)(consoleObject, NSSelectorFromString(@"arrangeForStyle:"), std::string("contest"));
                pump(0.5);
                keyWindowIs(nil);
                NSResponder *fr = console.firstResponder;
                bool typing = [fr isKindOfClass:NSTextView.class] && ((NSTextView *)fr).delegate == (id)call && [((NSTextView *)fr).string isEqualToString:@"W"];
                NSView *frameNow = frameOf(panelView(qw));
                CHECK(call && frameWas && frameNow && frameNow != frameWas && call.window == console && typing,
                      "Containment: a style arranging the panels while QSO's call is typed in (Contest's layout): its frame rebuilt (%s), the call "
                      "field keeps the keyboard, in the console's window (%s)",
                      frameNow != frameWas ? "another" : "the same", fieldOf(fr).c_str());
                [console makeFirstResponder:nil];
                call.stringValue = @"";
                ((void (*)(id, SEL))objc_msgSend)(consoleObject, NSSelectorFromString(@"restoreBeforeStyle"));
                pump(0.5);
                [console performClose:nil];
                pump(0.3);
            }
            captureTimers(false);

            notify(NPPN_SHUTDOWN);
            [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
            std::printf("%d/%d host checks passed\n", gChecks - gFailures, gChecks);
            return gFailures ? 1 : 0;
        }

        // Unopened-Map checks (ADIFLINT_TEST_UNOPENED_MAP, the test host_harness_unopened_map): what the other panels ask of the
        // Map's spots (Services/Opportunities) before the Interactive Map has opened, in the Chasing style saved before the plugin
        // started. The Map makes its view when it first opens; until then each answers as a Map with no spots. No other checks
        // run, and the Map never opens.
        if (getenv("ADIFLINT_TEST_UNOPENED_MAP")) {
            H.doc = demoLog();
            H.path = std::string(tmp.UTF8String) + "/sample.adi";
            notify(NPPN_BUFFERACTIVATED);
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.3);
            auto mapMade = [&]() { return windowIdentified(@"map.window") != nil; };
            auto showPanel = [&](NSString *ident) {  // a panel from the Panels menu
                NSMenuItem *show = nil;
                std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
                    for (NSMenuItem *mi in m.itemArray) {
                        if ([mi.identifier isEqualToString:ident]) show = mi;
                        if (mi.submenu) seek(mi.submenu);
                    }
                };
                seek(NSApp.mainMenu);
                if (show) [show.menu performActionForItemAtIndex:[show.menu indexOfItem:show]];
                pump(0.3);
                return show != nil;
            };
            CHECK(!mapMade(), "Unopened Map: the Interactive Map not made at the start");

            // New QSO from its toolbar button: Operating Aids (Chasing) ask the Map for the opportunities at once, for no call.
            notify(NPPN_TBMODIFICATION);
            FuncItem *newQso = nullptr;
            for (const auto &t : H.toolbar)
                for (int i = 0; i < n; ++i)
                    if (t.second == "toolbar-newqso.png" && (uintptr_t)items[i]._cmdID == t.first) newQso = &items[i];
            if (newQso && newQso->_pFunc) newQso->_pFunc();
            pump(0.3);
            NSWindow *qw = qsoWindow();
            CHECK(newQso && qw && qw.visible, "Unopened Map: New QSO opened from its toolbar button, Chasing saved");

            // Operating Aids in their panel; a call with no grid (and none from a lookup) typed in New QSO.
            bool aidsItem = showPanel(@"org.nextpad.adiflint.panels.aids");
            NSWindow *pw = windowIdentified(@"aids.window");
            auto text = [&](NSString *ident) {
                NSControl *c = pw ? (NSControl *)viewWithIdentifier(pw.contentView, ident) : nil;
                return std::string((c ? c.stringValue : @"").UTF8String);
            };
            auto rowsSaid = [&]() {
                std::string all;
                for (int k = 0; k < 40; ++k)
                    if (NSView *v = pw ? viewWithIdentifier(pw.contentView, [NSString stringWithFormat:@"aids.row.%d", k]) : nil)
                        all += std::string(all.empty() ? "" : " | ") + ((NSTextField *)v).stringValue.UTF8String;
                return all;
            };
            auto nextLinks = [&]() {
                int links = 0;
                for (int k = 0; k < 40; ++k)
                    if (pw && viewWithIdentifier(pw.contentView, [NSString stringWithFormat:@"aids.next.%d", k])) ++links;
                return links;
            };
            auto typeCall = [&](NSString *call) {
                NSTextField *f = qsoControl(qw, @"CALL");
                f.stringValue = call;
                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:f];
                pump(0.5);
            };
            const std::string none = "No opportunities: Live shows the spots, with the Spots layer on";
            std::string empty = rowsSaid();
            CHECK(aidsItem && pw && pw.visible && text(@"aids.title") == "Operating Aids (Chasing)" && empty.find(none) != std::string::npos &&
                      nextLinks() == 0,
                  "Unopened Map: the Aids for no call say a Map with no spots' line, with no Next (%s: %s)", text(@"aids.title").c_str(), empty.c_str());
            typeCall(@"JA1XYZ");
            std::string typed = rowsSaid();
            CHECK(qsoControl(qw, @"GRIDSQUARE").stringValue.length == 0 && typed.find(none) != std::string::npos && nextLinks() == 0 &&
                      typed.find("Opportunity ") == std::string::npos && typed.find("is spotted") == std::string::npos,
                  "Unopened Map: the Aids for JA1XYZ (no grid): not spotted, the same line, no Next (%s)", typed.c_str());

            // Next, as the Aids' Next link sends it (they show none here): nothing to choose, the Aids as they were.
            NSView *aidsView = pw ? viewWithIdentifier(pw.contentView, @"aids") : nil;  // an ADIFAidsView: its links call its onAid
            void (^onAid)(NSString *, NSInteger) = [aidsView respondsToSelector:NSSelectorFromString(@"onAid")] ? [aidsView valueForKey:@"onAid"] : nil;
            if (onAid) onAid(@"next", 0);
            pump(0.3);
            CHECK(onAid && rowsSaid() == typed && !mapMade(), "Unopened Map: Next chooses nothing, the Aids as they were, the Map not opened (%s)",
                  rowsSaid().c_str());

            // The Static Map, Spot Info on: the contact placed by its country (no spot places it), no spot card.
            bool staticItem = showPanel(@"org.nextpad.adiflint.panels.contactmap");
            NSWindow *cm = windowTitled(@"Static Map");
            NSButton *spotInfo = cm ? (NSButton *)viewWithIdentifier(cm.contentView, @"contactmap.spotinfo") : nil;
            [cm setContentSize:NSMakeSize(520, 340)];
            [cm.contentView display];  // drawn: where the spot places the call asked, and its Spot Info
            NSString *caption = cm.contentView.toolTip ?: @"";
            CHECK(staticItem && cm.visible && spotInfo.state == NSControlStateValueOn && [caption hasPrefix:@"Approximate home location: "],
                  "Unopened Map: the Static Map with Spot Info on places JA1XYZ by its country (%s)", caption.UTF8String);
            [cm performClose:nil];
            pump(0.2);

            // Logged: the Map's turn after a QSO (Chasing's next opportunity) has no Map to turn; the Aids again for the cleared call.
            qsoControl(qw, @"FREQ").stringValue = @"14.025";
            qsoControl(qw, @"MODE").stringValue = @"CW";
            [findButton(qw.contentView, @"Log QSO") performClick:nil];
            pump(0.8);
            CHECK(H.doc.find("<CALL:6>JA1XYZ ") != std::string::npos && rowsSaid().find(none) != std::string::npos && !mapMade(),
                  "Unopened Map: JA1XYZ logged in Chasing; the Aids say the same line; the Map never made (%s)", rowsSaid().c_str());
            [qw orderOut:nil];

            notify(NPPN_SHUTDOWN);
            [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
            std::printf("%d/%d host checks passed\n", gChecks - gFailures, gChecks);
            return gFailures ? 1 : 0;
        }
        auto menuIndexWithIdentifier = [&](NSString *identifier) {
            for (NSInteger i = 0; i < pluginMenu.numberOfItems; ++i)
                if ([[pluginMenu itemAtIndex:i].identifier isEqualToString:identifier]) return i;
            return (NSInteger)-1;
        };
        CHECK(pluginMenu.numberOfItems > 0 && menuIndexWithIdentifier(@"org.nextpad.adiflint.section.operating") == 0 &&
                  menuIndexWithIdentifier(@"org.nextpad.adiflint.section.map") > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.operating") &&
                  menuIndexWithIdentifier(@"org.nextpad.adiflint.section.validate") > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.map") &&
                  menuIndexWithIdentifier(@"org.nextpad.adiflint.section.edit") > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.validate") &&
                  menuIndexWithIdentifier(@"org.nextpad.adiflint.section.organize") > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.edit") &&
                  menuIndexWithIdentifier(@"org.nextpad.adiflint.section.explore") > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.organize") &&
                  menuIndexWithIdentifier(@"org.nextpad.adiflint.section.integrations") > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.explore") &&
                  menuIndexWithIdentifier(@"org.nextpad.adiflint.section.preferences") < 0 &&  // its switches are in Settings now
                  menuIndexWithIdentifier(@"org.nextpad.adiflint.section.help") > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.integrations"),
              "native menu has ordered, non-command section headings");
        NSMenuItem *editMenu = menuIndexWithIdentifier(@"org.nextpad.adiflint.section.edit") >= 0
                                   ? [pluginMenu itemAtIndex:menuIndexWithIdentifier(@"org.nextpad.adiflint.section.edit")]
                                   : nil;
        NSMenuItem *reformatMenu = nil;
        for (NSMenuItem *item in editMenu.submenu.itemArray)
            if ([item.identifier isEqualToString:@"org.nextpad.adiflint.menu.reformat"]) reformatMenu = item;
        CHECK(reformatMenu && reformatMenu.submenu.numberOfItems == 2,
              "Reformat Log contains both reformat commands in a submenu of Edit & Transform");
        NSMenuItem *organizeMenu = menuIndexWithIdentifier(@"org.nextpad.adiflint.section.organize") >= 0
                                       ? [pluginMenu itemAtIndex:menuIndexWithIdentifier(@"org.nextpad.adiflint.section.organize")]
                                       : nil;
        if (!getenv("ADIFLINT_TEST_LANG_REPORT"))
            CHECK(editMenu.submenu && [editMenu.submenu itemWithTitle:@"Bulk Edit..."] && [editMenu.submenu itemWithTitle:@"Shift QSO Times..."] &&
                      ![pluginMenu itemWithTitle:@"Bulk Edit..."] && ![pluginMenu itemWithTitle:@"Shift QSO Times..."] && organizeMenu.submenu &&
                      ![organizeMenu.submenu itemWithTitle:@"Reformat Log"] && [organizeMenu.submenu itemWithTitle:@"Sort & Organize..."],
                  "Edit & Transform holds Bulk Edit, Shift QSO Times and Reformat Log; Organize & Manage Logs no longer does");
        if (!getenv("ADIFLINT_TEST_LANG_REPORT")) {
            // Logging & Operating: the ways of logging, then one QSO; Map & Spots: the Map, Live, the spots.
            auto between = [&](NSString *title, NSString *section, NSString *next) {
                NSInteger at = [pluginMenu indexOfItemWithTitle:title];
                return at > menuIndexWithIdentifier(section) && at < menuIndexWithIdentifier(next);
            };
            NSString *operating = @"org.nextpad.adiflint.section.operating", *map = @"org.nextpad.adiflint.section.map",
                     *validate = @"org.nextpad.adiflint.section.validate";
            CHECK(between(@"Start Logging", operating, map) && between(@"Start Activation...", operating, map) &&
                      between(@"Start Contest...", operating, map) && between(@"Map & Explorer...", map, validate) &&
                      between(@"Live Map...", map, validate) && between(@"Spots & Hunting...", map, validate),
                  "Logging & Operating starts each way of logging; Map & Spots opens the Map, Live and the spots");
            // New QSO isn't listed (Start Logging and the toolbar open it): hidden, kept for the toolbar and shortcuts.
            NSMenuItem *newQsoItem = [pluginMenu itemWithTitle:@"New QSO..."];
            CHECK(newQsoItem && newQsoItem.hidden, "New QSO is not in the menu (hidden: %d)", newQsoItem ? (int)newQsoItem.hidden : -1);
            // Settings sits right above About; Preferences & Appearance is gone, its switches in Settings (Editor, Preferences).
            NSInteger settingsAt = [pluginMenu indexOfItemWithTitle:@"Settings..."], aboutAt = [pluginMenu indexOfItemWithTitle:@"About ADIF Lint..."];
            std::function<bool(NSMenu *, NSString *)> inMenu = [&](NSMenu *menu, NSString *title) {
                for (NSMenuItem *mi in menu.itemArray)
                    if ([mi.title isEqualToString:title] || (mi.submenu && inMenu(mi.submenu, title))) return true;
                return false;
            };
            CHECK(settingsAt >= 0 && aboutAt == settingsAt + 1 && settingsAt > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.help") &&
                      menuIndexWithIdentifier(@"org.nextpad.adiflint.section.preferences") < 0 && !inMenu(pluginMenu, @"Night Mode") &&
                      !inMenu(pluginMenu, @"Offline Mode") && !inMenu(pluginMenu, @"Record Panel") && !inMenu(pluginMenu, @"Check ADI Files While Typing"),
                  "Settings is right above About (%ld, %ld); no Preferences & Appearance submenu, nor its four toggles", (long)settingsAt, (long)aboutAt);
            // Integrations & Sync: QSL Sync, then Awards, Enrich and the Monitor.
            NSInteger integAt = menuIndexWithIdentifier(@"org.nextpad.adiflint.section.integrations");
            NSMenu *integMenu = integAt >= 0 ? [pluginMenu itemAtIndex:integAt].submenu : nil;
            NSMutableArray *integTitles = [NSMutableArray array];
            for (NSMenuItem *mi in integMenu.itemArray)
                if (!mi.separatorItem && !mi.hidden) [integTitles addObject:mi.title];
            CHECK([[integTitles componentsJoinedByString:@"|"] isEqualToString:@"Uploads & Confirmations...|Awards...|Enrich Log...|Sync Activity..."],
                  "Integrations & Sync: %s", [integTitles componentsJoinedByString:@"|"].UTF8String);
            // The Panels menu: Show or Hide each panel, its title saying what it will do (HIG), through one controller.
            NSInteger panelsAt = menuIndexWithIdentifier(@"org.nextpad.adiflint.menu.panels");
            NSMenu *panelsMenu = panelsAt >= 0 ? [pluginMenu itemAtIndex:panelsAt].submenu : nil;
            auto panelItem = [&](NSString *id) -> NSMenuItem * {
                [panelsMenu.delegate menuNeedsUpdate:panelsMenu];  // as when it opens
                for (NSMenuItem *mi in panelsMenu.itemArray)
                    if ([mi.identifier isEqualToString:[@"org.nextpad.adiflint.panels." stringByAppendingString:id]]) return mi;
                return nil;
            };
            NSString *closedTitle = panelItem(@"logtable").title;
            [panelsMenu performActionForItemAtIndex:[panelsMenu indexOfItem:panelItem(@"logtable")]];
            pump(0.3);
            NSWindow *table = windowTitled(@"Log Table");
            bool tableNormal = table && ![table isKindOfClass:NSPanel.class] && (table.styleMask & NSWindowStyleMaskMiniaturizable);
            NSString *openTitle = panelItem(@"logtable").title;
            [panelsMenu performActionForItemAtIndex:[panelsMenu indexOfItem:panelItem(@"logtable")]];
            pump(0.3);
            CHECK(panelsAt > menuIndexWithIdentifier(operating) && panelsAt < menuIndexWithIdentifier(map) && panelsMenu.numberOfItems == 12 &&
                      [closedTitle isEqualToString:@"Show Log Table"] && table.visible == NO && [openTitle isEqualToString:@"Hide Log Table"] &&
                      [panelItem(@"logtable").title isEqualToString:@"Show Log Table"] &&
                      [panelItem(@"map").title isEqualToString:windowIdentified(@"map.window").visible ? @"Hide Interactive Map" : @"Show Interactive Map"],  // the welcome's Settings is the Map's
                  "the Panels menu in Logging & Operating: twelve panels, Show or Hide as each is (%s, then %s), the Log Table opened and closed",
                  closedTitle.UTF8String, openTitle.UTF8String);
            CHECK(tableNormal, "the Log Table: a normal window (its cells are typed in), which minimizes to the Dock");
            {  // Map Style: a panel, from the Panels menu; Settings: a window of its own (the welcome's). Both were cards in the Map.
                bool mapWas = windowIdentified(@"map.window").visible;
                [panelsMenu performActionForItemAtIndex:[panelsMenu indexOfItem:panelItem(@"mapstyle")]];
                pump(0.3);
                NSWindow *styleW = windowIdentified(@"map.style.window");
                bool shown = styleW.visible && viewWithIdentifier(styleW.contentView, @"map.style") && [panelItem(@"mapstyle").title isEqualToString:@"Hide Map Appearance"];
                [panelsMenu performActionForItemAtIndex:[panelsMenu indexOfItem:panelItem(@"mapstyle")]];
                pump(0.3);
                NSWindow *setW = windowIdentified(@"settings.window"), *mapW = windowIdentified(@"map.window");
                CHECK(shown && !styleW.visible && [panelItem(@"mapstyle").title isEqualToString:@"Show Map Appearance"] && setW &&
                          [setW.title isEqualToString:@"ADIF Lint Settings"] && viewWithIdentifier(setW.contentView, @"settings") &&
                          !viewWithIdentifier(mapW.contentView, @"map.group.settings") && !viewWithIdentifier(mapW.contentView, @"map.group.style"),
                      "Map Style: a panel, shown and hidden from the Panels menu; Settings: a window of its own; no card of either in the Map");
                if (!mapWas) [mapW performClose:nil];  // as it was
                pump(0.2);
            }
            {  // Spot Sources: Settings' Spots section in a panel of its own, its place in Settings saying so; back when it closes
                [panelsMenu performActionForItemAtIndex:[panelsMenu indexOfItem:panelItem(@"spotsources")]];
                pump(0.3);
                NSWindow *sourcesW = windowIdentified(@"settings.panel.spotsources"), *setW = windowIdentified(@"settings.window");
                bool out = sourcesW.visible && viewWithIdentifier(sourcesW.contentView, @"settings.spots.spothole") &&
                           !viewWithIdentifier(setW.contentView, @"settings.spots.spothole") && viewWithIdentifier(setW.contentView, @"settings.spots.away") &&
                           [panelItem(@"spotsources").title isEqualToString:@"Hide Spot Configuration"] && ![sourcesW isKindOfClass:NSPanel.class];
                [sourcesW performClose:nil];
                pump(0.3);
                CHECK(out && !sourcesW.visible && viewWithIdentifier(setW.contentView, @"settings.spots.spothole") &&
                          !viewWithIdentifier(setW.contentView, @"settings.spots.away") && viewWithIdentifier(setW.contentView, @"settings.spots.openPanel"),
                      "Spot Sources: Settings' Spots section in a window of its own, Settings saying where; closed, back in Settings");
            }
            {  // Your Station: Settings' Station section in a panel of its own, its place in Settings saying so; back when it closes
                [panelsMenu performActionForItemAtIndex:[panelsMenu indexOfItem:panelItem(@"station")]];
                pump(0.3);
                NSWindow *stationW = windowIdentified(@"settings.panel.station"), *setW = windowIdentified(@"settings.window");
                bool out = stationW.visible && viewWithIdentifier(stationW.contentView, @"settings.station.call") &&
                           !viewWithIdentifier(setW.contentView, @"settings.station.call") && viewWithIdentifier(setW.contentView, @"settings.station.away") &&
                           [panelItem(@"station").title isEqualToString:@"Hide Your Station"] && ![stationW isKindOfClass:NSPanel.class];
                [stationW performClose:nil];
                pump(0.3);
                CHECK(out && !stationW.visible && viewWithIdentifier(setW.contentView, @"settings.station.call") &&
                          !viewWithIdentifier(setW.contentView, @"settings.station.away") && viewWithIdentifier(setW.contentView, @"settings.station.openPanel"),
                      "Your Station: Settings' Station section in a window of its own, Settings saying where; closed, back in Settings");
            }
            {
                NSWindow *setW = windowIdentified(@"settings.window");
                NSSearchField *search = (NSSearchField *)viewWithIdentifier(setW.contentView.superview, @"settings.search");
                NSRect searchRect = [search convertRect:search.bounds toView:nil];
                CHECK(setW.titlebarAccessoryViewControllers.count > 0 && NSWidth(searchRect) > 120 && NSHeight(searchRect) > 10 &&
                          NSMinY(searchRect) >= NSMaxY(setW.contentView.frame) - 1,
                      "the search field is in the title bar at the top right, with room to type (%s)", NSStringFromRect(searchRect).UTF8String);
                search.stringValue = @"ADIF version";
                [search sendAction:search.action to:search.target];
                NSView *editorPage = viewWithIdentifier(setW.contentView, @"settings.page.editor");
                bool editorFound = !editorPage.hidden && viewWithIdentifier(editorPage, @"settings.adifversion") != nil;
                search.stringValue = @"PSKReporter";
                [search sendAction:search.action to:search.target];
                NSView *spotsPage = viewWithIdentifier(setW.contentView, @"settings.page.spot-sources");
                bool spotsFound = !spotsPage.hidden && viewWithIdentifier(spotsPage, @"settings.spots.psk") != nil;
                NSArray<NSString *> *categories = @[ @"station", @"profiles", @"editor", @"application", @"accounts", @"applications", @"sync", @"database",
                                                     @"map", @"data", @"pota", @"spot-sources" ];
                bool sidebarComplete = true;
                bool sidebarSized = true;
                for (NSString *category in categories) {
                    NSButton *button = (NSButton *)viewWithIdentifier(setW.contentView, [@"settings.nav." stringByAppendingString:category]);
                    sidebarComplete &= button != nil && viewWithIdentifier(setW.contentView, [@"settings.page." stringByAppendingString:category]) != nil;
                    sidebarSized &= button && NSWidth(button.frame) > 0;
                }
                CHECK(sidebarComplete && editorFound && spotsFound,
                      "Settings sidebar: six dedicated categories and search navigates to matching editor and spot-source settings (complete %d, editor %d, spots %d; card anywhere %d, editor hidden %d, feedback '%s')",
                      sidebarComplete, editorFound, spotsFound, viewWithIdentifier(setW.contentView, @"settings.adifversion") != nil, editorPage.hidden,
                      ((NSTextField *)viewWithIdentifier(setW.contentView, @"settings.search.feedback")).stringValue.UTF8String);
                NSView *settingsRoot = viewWithIdentifier(setW.contentView, @"settings");
                NSView *sidebar = viewWithIdentifier(setW.contentView, @"settings.sidebar");
                NSButton *stationNav = (NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.station");
                NSButton *editorNav = (NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.editor");
                CHECK(sidebarSized, "Settings sidebar category labels have visible widths (content %.1f, root %.1f, sidebar %.1f, Station %.1f, Editor %.1f)",
                      NSWidth(setW.contentView.bounds), NSWidth(settingsRoot.frame), NSWidth(sidebar.frame),
                      NSWidth(stationNav.frame), NSWidth(editorNav.frame));
                {  // Every switch in Settings is the one size: the mini one the cards use, rows and cards alike.
                    NSMutableArray *switches = [NSMutableArray array];
                    collect(setW.contentView, NSSwitch.class, switches);
                    NSMutableArray *other = [NSMutableArray array];
                    for (NSSwitch *s in switches)
                        if (s.controlSize != NSControlSizeMini) [other addObject:s.identifier ?: s.accessibilityLabel ?: @"(unnamed)"];
                    CHECK(switches.count >= 10 && other.count == 0, "Settings: all %zu switches are the mini size; not: %s", (size_t)switches.count,
                          [other componentsJoinedByString:@", "].UTF8String);
                }
                {  // The sidebar's order: Preferences after Editor, Map after Data, then POTA; Accounts named Online Accounts.
                    NSMutableArray<NSString *> *order = [NSMutableArray array];
                    std::function<void(NSView *)> navs = [&](NSView *v) {
                        if ([v.identifier hasPrefix:@"settings.nav."]) [order addObject:[v.identifier substringFromIndex:13]];
                        for (NSView *k in v.subviews) navs(k);
                    };
                    navs(sidebar);
                    NSString *accountsTitle = ((NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.accounts")).title ?: @"";
                    CHECK([[order componentsJoinedByString:@","] isEqualToString:[categories componentsJoinedByString:@","]] &&
                              [accountsTitle isEqualToString:@"Online Accounts"],
                          "the sidebar's order: %s; Accounts is %s", [order componentsJoinedByString:@","].UTF8String, accountsTitle.UTF8String);
                    // POTA Parks shows on Data and on POTA: its card goes to the page open.
                    [(NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.data") performClick:nil];
                    bool parksOnData = viewWithIdentifier(viewWithIdentifier(setW.contentView, @"settings.page.data"), @"settings.pota") != nil;
                    [(NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.pota") performClick:nil];
                    bool parksOnPota = viewWithIdentifier(viewWithIdentifier(setW.contentView, @"settings.page.pota"), @"settings.pota") != nil;
                    CHECK(parksOnData && parksOnPota, "POTA Parks is on Data (%d) and on POTA (%d)", parksOnData, parksOnPota);
                    // Preferences: Night Mode's switch; Editor: the Record Panel's.
                    [(NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.application") performClick:nil];
                    NSSwitch *night = (NSSwitch *)viewWithIdentifier(setW.contentView, @"settings.night.switch");
                    night.state = NSControlStateValueOn;
                    [night sendAction:night.action to:night.target];
                    pump(0.1);
                    bool nightOn = H.checks[(uintptr_t)byName["Night Mode"]->_cmdID] == 1;
                    // Every window of the application, not only ADIF Lint's: one the host opens now (as Nextpad++'s editor) turns red.
                    NSWindow *hostWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 120) styleMask:NSWindowStyleMaskTitled
                                                                         backing:NSBackingStoreBuffered defer:NO];
                    hostWindow.releasedWhenClosed = NO;
                    hostWindow.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];  // its own, to be kept
                    [hostWindow orderFront:nil];
                    pump(1.3);
                    bool hostRed = hostWindow.contentView.contentFilters.count > 0 &&
                                   [hostWindow.appearance.name isEqualToString:NSAppearanceNameDarkAqua];
                    // And ADIF Lint's popovers: an info button's details, shown now, are red too (the sweep skips popovers' windows).
                    NSButton *info = nil;
                    std::function<void(NSView *)> seekInfo = [&](NSView *v) {
                        if (!info && [NSStringFromClass(v.class) isEqualToString:@"ADIFInfoButton"] && !v.hiddenOrHasHiddenAncestor) info = (NSButton *)v;
                        for (NSView *k in v.subviews) seekInfo(k);
                    };
                    seekInfo(setW.contentView);
                    [info performClick:nil];
                    pump(0.2);
                    NSPopover *details = info ? [info valueForKey:@"popover"] : nil;
                    bool detailsRed = details.shown && details.contentViewController.view.contentFilters.count > 0 &&
                                      [details.appearance.name isEqualToString:NSAppearanceNameDarkAqua];
                    night.state = NSControlStateValueOff;
                    [night sendAction:night.action to:night.target];
                    pump(0.1);
                    CHECK(nightOn && H.checks[(uintptr_t)byName["Night Mode"]->_cmdID] == 0, "Night Mode, switched on and off in Preferences");
                    CHECK(hostRed && hostWindow.contentView.contentFilters.count == 0 && [hostWindow.appearance.name isEqualToString:NSAppearanceNameAqua],
                          "Night Mode: a host window opened while it is on turns red, and gets its own look back after");
                    CHECK(detailsRed && details.contentViewController.view.contentFilters.count == 0 && !details.appearance,
                          "Night Mode: an info button's popover, shown while it is on, is red, and plain again after (%s)",
                          !info ? "no info button on the page" : !details ? "no popover" : "its tint");
                    [info performClick:nil];  // its details away again
                    pump(0.2);
                    [hostWindow orderOut:nil];
                    // Slow Network Connection: on, the heavy downloads wait (Map Detail's, here), with the reason; off again after.
                    NSSwitch *slow = (NSSwitch *)viewWithIdentifier(setW.contentView, @"settings.slownet.switch");
                    slow.state = NSControlStateValueOn;
                    [slow sendAction:slow.action to:slow.target];
                    NSString *slowIni = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil] ?: @"";
                    bool slowKept = [slowIni containsString:@"slowNetwork=1\n"];
                    slow.state = NSControlStateValueOff;
                    [slow sendAction:slow.action to:slow.target];
                    CHECK(slow && slowKept && ![[NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding
                                                                             error:nil] containsString:@"slowNetwork=1"],
                          "Slow Network Connection: a switch in Preferences, kept while on");
                    [setW.contentView layoutSubtreeIfNeeded];
                    snapshot(setW, "settings-preferences");
                    NSSwitch *recordPanel = (NSSwitch *)viewWithIdentifier(setW.contentView, @"settings.recordpanel.switch");
                    recordPanel.state = NSControlStateValueOn;
                    [recordPanel sendAction:recordPanel.action to:recordPanel.target];
                    pump(0.1);
                    bool panelOn = H.checks[(uintptr_t)byName["Record Panel"]->_cmdID] == 1;
                    recordPanel.state = NSControlStateValueOff;
                    [recordPanel sendAction:recordPanel.action to:recordPanel.target];
                    pump(0.1);
                    CHECK(recordPanel && panelOn && H.checks[(uintptr_t)byName["Record Panel"]->_cmdID] == 0, "the Record Panel, shown and hidden from Editor");
                    // Keyboard Shortcuts: Add gives Log Table Control-Option-T, keys typed in its sheet; another command can't
                    // have it too; Remove takes it off.
                    auto shortcutSheet = [&](NSString *command, NSString *keys, NSEventModifierFlags modifiers) {
                        [(NSButton *)viewWithIdentifier(setW.contentView, @"settings.keyboard.add") performClick:nil];
                        pump(0.2);
                        NSWindow *sheet = setW.attachedSheet;
                        [(NSPopUpButton *)viewWithIdentifier(sheet.contentView, @"settings.keyboard.command") selectItemWithTitle:command];
                        NSEvent *e = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:modifiers timestamp:0
                                                  windowNumber:sheet.windowNumber context:nil characters:keys charactersIgnoringModifiers:keys
                                                     isARepeat:NO keyCode:0];
                        [(NSView *)viewWithIdentifier(sheet.contentView, @"settings.keyboard.recorder") keyDown:e];
                        [(NSButton *)viewWithIdentifier(sheet.contentView, @"settings.keyboard.set") performClick:nil];
                        pump(0.1);
                        return sheet;
                    };
                    const NSEventModifierFlags ctrlOpt = NSEventModifierFlagControl | NSEventModifierFlagOption;
                    shortcutSheet(@"Log Table...", @"t", ctrlOpt);
                    NSMenuItem *tableItem = nil;
                    std::function<void(NSMenu *)> seek = [&](NSMenu *menu) {
                        for (NSMenuItem *mi in menu.itemArray) {
                            if ([mi.title isEqualToString:@"Log Table..."]) tableItem = mi;
                            if (mi.submenu) seek(mi.submenu);
                        }
                    };
                    seek(pluginMenu);
                    NSTableView *kbTable = (NSTableView *)viewWithIdentifier(setW.contentView, @"settings.keyboard.table");
                    NSInteger kbRows = [kbTable.dataSource numberOfRowsInTableView:kbTable];
                    NSString *kbIni = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil];
                    CHECK(!setW.attachedSheet && [tableItem.keyEquivalent isEqualToString:@"t"] && (tableItem.keyEquivalentModifierMask & ctrlOpt) == ctrlOpt &&
                              kbRows >= 1 && [kbIni containsString:@"shortcut.Log Table...="],
                          "Keyboard Shortcuts: Log Table gets Control-Option-T, listed (%ld rows) and kept", (long)kbRows);
                    // Kept: restored on the menu item when the plugin starts (or the menus are rebuilt), whatever the item had.
                    tableItem.keyEquivalent = @"";
                    tableItem.keyEquivalentModifierMask = 0;
                    [[NSNotificationCenter defaultCenter] postNotificationName:@"NPPLocalizationChanged" object:nil];
                    pump(0.1);
                    CHECK([tableItem.keyEquivalent isEqualToString:@"t"] && (tableItem.keyEquivalentModifierMask & ctrlOpt) == ctrlOpt,
                          "the kept shortcut is restored on the menu (%s)", tableItem.keyEquivalent.UTF8String);
                    NSWindow *again = shortcutSheet(@"Log Summary...", @"t", ctrlOpt);
                    NSString *clash = ((NSTextField *)viewWithIdentifier(again.contentView, @"settings.keyboard.problem")).stringValue ?: @"";
                    CHECK(setW.attachedSheet && [clash containsString:@"Log Table..."] && [clash containsString:@"uses it already"],
                          "the same shortcut for another command is refused: %s", clash.UTF8String);
                    [(NSButton *)viewWithIdentifier(again.contentView, @"settings.keyboard.cancel") performClick:nil];
                    pump(0.1);
                    for (NSInteger r = 0; r < [kbTable.dataSource numberOfRowsInTableView:kbTable]; ++r)
                        if ([[(NSTextField *)[kbTable.delegate tableView:kbTable viewForTableColumn:kbTable.tableColumns[0] row:r] stringValue] isEqualToString:@"Log Table..."])
                            [kbTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)r] byExtendingSelection:NO];
                    [(NSButton *)viewWithIdentifier(setW.contentView, @"settings.keyboard.remove") performClick:nil];
                    pump(0.1);
                    CHECK(tableItem.keyEquivalent.length == 0 && !setW.attachedSheet, "Remove takes Log Table's shortcut off");
                    // Database: a local logbook added, named, filled from the open log and exported; spots recorded and kept
                    // a week; a backup made, the logbook deleted, and the backup restored.
                    [(NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.database") performClick:nil];
                    NSView *dbPage = viewWithIdentifier(setW.contentView, @"settings.page.database");
                    CHECK(dbPage && !dbPage.hidden && viewWithIdentifier(dbPage, @"settings.database.none") &&
                              viewWithIdentifier(dbPage, @"settings.db.card.db.spots") && viewWithIdentifier(dbPage, @"settings.db.card.db.backup"),
                          "Database: no logbook yet; Recorded Spots and Backup & Restore");
                    [(NSButton *)viewWithIdentifier(dbPage, @"settings.database.add") performClick:nil];
                    pump(0.1);
                    NSTextField *bookName = (NSTextField *)viewWithIdentifier(dbPage, @"settings.db.book.1.name");
                    CHECK([bookName.stringValue isEqualToString:@"New Logbook"], "Add makes a logbook, its card open to name it (%s)", bookName.stringValue.UTF8String);
                    bookName.stringValue = @"Home";
                    [(NSButton *)viewWithIdentifier(dbPage, @"settings.db.book.1.rename") performClick:nil];
                    pump(0.1);
                    NSView *bookCard = viewWithIdentifier(dbPage, @"settings.db.card.db.book.1");
                    CHECK(bookCard && labelContaining(bookCard, @"Home") != nil, "renamed Home");
                    [(NSButton *)viewWithIdentifier(dbPage, @"settings.db.book.1.addlog") performClick:nil];
                    pump(0.1);
                    NSString *added = ((NSTextField *)viewWithIdentifier(dbPage, @"settings.db.status.db.book.1")).stringValue ?: @"";
                    CHECK([added containsString:@" from "], "the open log's QSOs added: %s", added.UTF8String);
                    NSString *dbOut = [tmp stringByAppendingPathComponent:@"dbout"];
                    [[NSFileManager defaultManager] createDirectoryAtPath:dbOut withIntermediateDirectories:YES attributes:nil error:nil];
                    setenv("ADIFLINT_TEST_SAVE_DIR", dbOut.UTF8String, 1);
                    [(NSButton *)viewWithIdentifier(dbPage, @"settings.db.book.1.export") performClick:nil];
                    NSString *exported = [NSString stringWithContentsOfFile:[dbOut stringByAppendingPathComponent:@"Home.adi"] encoding:NSUTF8StringEncoding error:nil];
                    CHECK([exported containsString:@"<PROGRAMID:9>ADIF Lint"] && [exported containsString:@"<EOH>"], "exported as Home.adi");
                    NSSwitch *recordSw = (NSSwitch *)viewWithIdentifier(dbPage, @"settings.db.spots.switch");
                    recordSw.state = NSControlStateValueOn;
                    [recordSw sendAction:recordSw.action to:recordSw.target];
                    NSPopUpButton *keep = (NSPopUpButton *)viewWithIdentifier(dbPage, @"settings.db.spots.keep");
                    [keep selectItemWithTitle:@"7 days"];
                    [keep sendAction:keep.action to:keep.target];
                    pump(0.1);
                    NSString *dbIni = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil];
                    CHECK([dbIni containsString:@"dbRecordSpots=1\n"] && [dbIni containsString:@"dbKeepSpotDays=7\n"], "spots recorded, kept a week");
                    recordSw.state = NSControlStateValueOff;
                    [recordSw sendAction:recordSw.action to:recordSw.target];
                    [(NSButton *)viewWithIdentifier(dbPage, @"settings.db.backup.now") performClick:nil];
                    NSString *backupFile = nil;
                    for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dbOut error:nil])
                        if ([f hasSuffix:@".sqlite"]) backupFile = [dbOut stringByAppendingPathComponent:f];
                    unsetenv("ADIFLINT_TEST_SAVE_DIR");
                    setenv("ADIFLINT_TEST_CONFIRM", "1", 1);
                    [(NSButton *)viewWithIdentifier(dbPage, @"settings.db.book.1.delete") performClick:nil];
                    pump(0.1);
                    bool deleted = viewWithIdentifier(dbPage, @"settings.db.card.db.book.1") == nil;
                    if (backupFile) setenv("ADIFLINT_TEST_OPEN_FILE", backupFile.UTF8String, 1);
                    [(NSButton *)viewWithIdentifier(dbPage, @"settings.db.backup.restore") performClick:nil];
                    unsetenv("ADIFLINT_TEST_OPEN_FILE");
                    unsetenv("ADIFLINT_TEST_CONFIRM");
                    pump(0.1);
                    NSString *restored = ((NSTextField *)viewWithIdentifier(dbPage, @"settings.db.status.db.backup")).stringValue ?: @"";
                    CHECK(backupFile && deleted && viewWithIdentifier(dbPage, @"settings.db.card.db.book.1") && [restored hasPrefix:@"Restored from"],
                          "backed up, deleted, restored: %s", restored.UTF8String);
                    [(NSButton *)viewWithIdentifier(dbPage, @"settings.db.backup.check") performClick:nil];
                    NSString *checked = ((NSTextField *)viewWithIdentifier(dbPage, @"settings.db.status.db.backup")).stringValue ?: @"";
                    CHECK([checked containsString:@"sound"], "checked and compacted: %s", checked.UTF8String);
                    [setW.contentView layoutSubtreeIfNeeded];
                    CHECK(overlaps(setW.contentView) == 0, "Database does not overlap");
                    snapshot(setW, "settings-database");
                }
                search.stringValue = @"";
                [search sendAction:search.action to:search.target];
            }
        }
        if (!getenv("ADIFLINT_TEST_LANG_REPORT"))
            CHECK(reformatMenu && [reformatMenu.submenu itemWithTitle:@"Reformat: One Record per Line"] &&
                      [reformatMenu.submenu itemWithTitle:@"Reformat: One Field per Line"] &&
                      ![pluginMenu itemWithTitle:@"Reformat: One Record per Line"] &&
                      ![pluginMenu itemWithTitle:@"Reformat: One Field per Line"] && [pluginMenu itemWithTitle:@"Check Log..."] &&
                      [pluginMenu itemWithTitle:@"Check Log..."].enabled &&
                      H.checks[(uintptr_t)byName["Check ADI Files While Typing"]->_cmdID] == 1,
                  "submenu commands and checkable preference retain their native state");

        // Language report (ADIFLINT_TEST_LANG_REPORT, with ADIFLINT_TEST_HOST_LANGUAGE and
        // ADIFLINT_LANG_DIR; tools/lang-report.sh): every window in that language, the texts
        // in them a table didn't change, and any overlaps. No other checks run.
        if (getenv("ADIFLINT_TEST_LANG_REPORT")) {
            H.doc = demoLog();
            H.path = std::string(tmp.UTF8String) + "/sample.adi";
            notify(NPPN_BUFFERACTIVATED);
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.3);
            // Every command runs below. Open Log... and Save Log As... would put up the system's open and save panels,
            // which wait for a click and hold the report for good: given a file, as the checks after give them, they use it.
            setenv("ADIFLINT_TEST_OPEN_LOG", H.path.c_str(), 1);
            setenv("ADIFLINT_TEST_SAVE_LOG", (std::string(tmp.UTF8String) + "/saved-as.adi").c_str(), 1);
            const char *marker = getenv("ADIFLINT_TEST_LANG_MARKER");  // the pseudo-language's: every translated text has it
            std::map<std::string, std::set<std::string>> untranslated;
            std::map<std::string, int> overlapping;
            // Text cut short: a one-line label, button or popup narrower than its text. Table cells
            // truncate by design; wrapping labels grow down.
            std::map<std::string, std::set<std::string>> clipped;
            std::function<void(NSView *, std::set<std::string> &)> clips = [&](NSView *v, std::set<std::string> &out) {
                if (v.hidden || [v isKindOfClass:NSTableView.class]) return;
                NSString *t = nil;
                if ([v isKindOfClass:NSPopUpButton.class]) t = ((NSPopUpButton *)v).titleOfSelectedItem;
                else if ([v isKindOfClass:NSButton.class]) t = ((NSButton *)v).title;
                else if ([v isKindOfClass:NSTextField.class]) {
                    NSTextField *f = (NSTextField *)v;
                    if (!f.editable && !f.cell.wraps && f.maximumNumberOfLines <= 1) t = f.stringValue;
                    if ([f.toolTip isEqualToString:t]) t = nil;  // cut short by design, all of it in its tooltip
                }
                CGFloat need = v.intrinsicContentSize.width;
                // An icon alone shows no title (it is the accessibility label): it only has to fit its button.
                if ([v isKindOfClass:NSButton.class] && ![v isKindOfClass:NSPopUpButton.class] && ((NSButton *)v).imagePosition == NSImageOnly && ((NSButton *)v).image)
                    need = ((NSButton *)v).image.size.width;
                if (t.length && need != NSViewNoIntrinsicMetric && need > NSWidth(v.frame) + 1)
                    out.insert(std::string(t.UTF8String) + " (" + std::to_string((int)need) + " > " + std::to_string((int)NSWidth(v.frame)) + ")");
                for (NSView *sub in v.subviews) clips(sub, out);
            };
            std::function<void(NSView *, std::set<std::string> &)> texts = [&](NSView *v, std::set<std::string> &out) {
                auto add = [&](NSString *t) {
                    if (!t.length || (marker && [t containsString:@(marker)])) return;
                    if (![t rangeOfCharacterFromSet:NSCharacterSet.lowercaseLetterCharacterSet].length) return;  // calls, codes, numbers
                    out.insert(t.UTF8String);
                };
                if (v.hidden) return;
                if ([v isKindOfClass:NSPopUpButton.class]) {
                    for (NSMenuItem *i in ((NSPopUpButton *)v).itemArray) add(i.title);
                } else if ([v isKindOfClass:NSButton.class]) {
                    add(((NSButton *)v).title);
                } else if ([v isKindOfClass:NSTextField.class]) {
                    NSTextField *f = (NSTextField *)v;
                    if (!f.editable) add(f.stringValue);
                    add(f.placeholderString);
                } else if ([v isKindOfClass:NSTableView.class]) {
                    for (NSTableColumn *c in ((NSTableView *)v).tableColumns) add(c.title);
                }
                add(v.toolTip);
                for (NSView *sub in v.subviews) texts(sub, out);
            };
            auto visit = [&]() {
                for (NSWindow *w in NSApp.windows) {
                    if (!w.visible || !w.contentView) continue;
                    std::string name = w.title.length ? w.title.UTF8String : "(untitled)";
                    [w.contentView layoutSubtreeIfNeeded];
                    overlapping[name] = std::max(overlapping[name], overlaps(w.contentView));
                    texts(w.contentView, untranslated[name]);
                    clips(w.contentView, clipped[name]);
                    if (marker && !w.title.length) continue;
                    if (marker && ![w.title containsString:@(marker)]) untranslated[name].insert(std::string("(window title) ") + name);
                }
            };
            auto closeAll = [&]() {
                for (NSWindow *w in NSApp.windows)
                    if (w.visible) [w orderOut:nil];
            };
            for (int i = 0; i < n; ++i) {
                std::string item = items[i]._itemName;
                if (!items[i]._pFunc) continue;  // separators (About shows nothing while the report runs: a modal alert)
                closeAll();
                items[i]._pFunc();
                pump(0.3);
                visit();
                // The windows behind the family popups (Import, Export, Upload), and the Map's panels.
                for (NSWindow *w in [NSApp.windows copy]) {
                    if (!w.visible) continue;
                    NSPopUpButton *fam = (NSPopUpButton *)viewWithIdentifier(w.contentView, @"family.popup");
                    for (NSInteger k = 0; fam && k < fam.numberOfItems; ++k) {
                        [fam selectItemAtIndex:k];
                        [fam sendAction:fam.action to:fam.target];
                        pump(0.2);
                        visit();
                    }
                    for (NSString *ident in @[ @"map.style.open", @"map.filter.more" ])
                        if (NSButton *b = (NSButton *)viewWithIdentifier(w.contentView, ident)) {
                            [b performClick:nil];
                            pump(0.2);
                            visit();
                        }
                }
                if (const char *dir = getenv("ADIFLINT_SNAPSHOT_DIR"))
                    for (NSWindow *w in NSApp.windows)
                        if (w.visible && dir) snapshot(w, ("lang-" + std::to_string(i)).c_str());
            }
            for (const auto &[w, list] : untranslated)
                for (const std::string &t : list) std::printf("UNTRANSLATED [%s] %s\n", w.c_str(), t.c_str());
            for (const auto &[w, k] : overlapping)
                if (k) std::printf("OVERLAP [%s] %d\n", w.c_str(), k);
            for (const auto &[w, list] : clipped)
                for (const std::string &t : list) std::printf("CLIPPED [%s] %s\n", w.c_str(), t.c_str());
            return 0;
        }
        CHECK(H.dwell[kSciMain] == 500 && H.dwell[kSciSecond] == 500, "dwell time armed on both views");
        {   // The welcome: Settings, with Your Station at the top.
            pump(0.2);
            NSWindow *sw = settingsWindow();
            NSButton *stationNav = sw ? (NSButton *)viewWithIdentifier(sw.contentView, @"settings.nav.station") : nil;
            [stationNav performClick:nil];
            NSString *welcome = sw ? labelContaining(sw.contentView, @"Welcome to ADIF Lint") : nil;
            NSView *welcomeView = sw ? viewWithIdentifier(sw.contentView, @"settings.welcome") : nil;
            NSView *stationPage = sw ? viewWithIdentifier(sw.contentView, @"settings.page.station") : nil;
            CHECK(sw.visible && welcome != nil && welcomeView && !welcomeView.hidden && stationPage && !stationPage.hidden,
                  "first run: Settings opens with a welcome (window=%d, page=%d, welcome=%d)",
                  sw.visible, stationPage && !stationPage.hidden, welcomeView && !welcomeView.hidden);
            if (sw) {
                [sw.contentView layoutSubtreeIfNeeded];
                snapshot(sw, "settings-welcome");
                CHECK(overlaps(sw.contentView) == 0, "Settings does not overlap (%d)", overlaps(sw.contentView));
            }
            // Your Station: saved upper case; a bad grid is refused.
            NSMutableArray *fields = [NSMutableArray array];
            collect(sw.contentView, NSTextField.class, fields);
            NSTextField *callField = nil, *gridField = nil;
            for (NSTextField *f in fields) {
                if ([f.placeholderString isEqualToString:@"e.g. KW9D"]) callField = f;
                if ([f.placeholderString isEqualToString:@"e.g. EN52"]) gridField = f;
            }
            NSButton *save = sw ? findButton(sw.contentView, @"Save") : nil;  // the first Save: Your Station's
            callField.stringValue = @"kw9d";
            gridField.stringValue = @"EN5";
            [save performClick:nil];
            NSTextField *stationStatus = (NSTextField *)viewWithIdentifier(sw.contentView, @"settings.station.status");
            CHECK(labelContaining(sw.contentView, @"Maidenhead locator") != nil,
                  "a bad grid is refused (status=%s hidden=%d)", stationStatus.stringValue.UTF8String, stationStatus.hidden);
            gridField.stringValue = @"en52";
            [save performClick:nil];
            NSString *ini = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"]
                                                      encoding:NSUTF8StringEncoding
                                                         error:nil];
            CHECK([ini containsString:@"stationCall=KW9D\n"] && [ini containsString:@"stationGrid=EN52\n"] &&
                      [ini containsString:@"firstRunDone=1\n"],
                  "Your Station saved: %s", ini.UTF8String);
            callField.stringValue = @"";  // later tests log into logs that name their own station
            gridField.stringValue = @"";
            [save performClick:nil];
            closeSettings();
        }
        {   // Toolbar buttons: New QSO, Log Table, Check Log, Spots, each with a light and dark icon.
            notify(NPPN_TBMODIFICATION);
            std::vector<std::string> hints;
            for (const auto &t : H.toolbar) hints.push_back(t.second);
            CHECK(hints == std::vector<std::string>({"toolbar-newqso.png", "toolbar-table.png", "toolbar-check.png", "toolbar-spots.png"}) &&
                      H.toolbar[0].first == (uintptr_t)byName["New QSO..."]->_cmdID &&
                      H.toolbar[2].first == (uintptr_t)byName["Check Log..."]->_cmdID,
                  "four toolbar buttons (%zu)", H.toolbar.size());
            NSString *fixtures = [NSURL fileURLWithPath:@(argv[2])].URLByStandardizingPath.path;  // <repo>/tests/fixtures/lookup
            NSString *root = [fixtures.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent
                stringByAppendingPathComponent:@"data/toolbar"];
            bool files = true;
            for (const std::string &h : hints) {
                NSString *png = [root stringByAppendingPathComponent:@(h.c_str())];
                NSString *dark = [[png stringByDeletingPathExtension] stringByAppendingString:@"_dark.png"];
                files &= [[NSFileManager defaultManager] fileExistsAtPath:png] && [[NSFileManager defaultManager] fileExistsAtPath:dark];
            }
            CHECK(files, "each icon has a light and a dark PNG in data/toolbar");
        }
        const int kError = 9, kName = 12, kPunct = 13, kMarker = 14, kComment = 15;

        // ── Validation and colouring after READY ──
        pump(0.4);
        CHECK(countFills(kError) == 1, "one error marked, got %zu", countFills(kError));
        if (countFills(kError) == 1) CHECK(H.fills[kError][0].first == callTag, "error marks the <CALL:4> tag");
        CHECK(filledAt(kName, callTag + 1) && filledAt(kName, callTag + 4) && !filledAt(kName, callTag + 5), "field name coloured");
        CHECK(filledAt(kPunct, callTag) && filledAt(kPunct, callTag + 6) && !filledAt(kPunct, callTag + 8), "'<' and ':4>' greyed");
        CHECK(filledAt(kMarker, (intptr_t)H.doc.find("<EOH>")) && filledAt(kMarker, (intptr_t)H.doc.find("<EOR>") + 4), "markers coloured");
        CHECK(filledAt(kComment, 0) && filledAt(kComment, 3) && !filledAt(kComment, 4), "header text coloured");
        CHECK(!filledAt(kName, callTag + 9), "data not coloured");

        // ── Hover, Next Problem, Fix Field Lengths ──
        notify(SCN_DWELLSTART, 0, callTag + 2);
        CHECK(H.tip.find("Error: Length 4 does not match the data 'VE3AAA'") == 0, "hover tip: %s", H.tip.c_str());
        notify(SCN_DWELLEND);
        CHECK(H.tip.empty(), "tip cancelled on dwell end");
        H.pos = 0;
        run("Next Problem");
        CHECK(H.pos == callTag, "caret moved to the problem: %ld", (long)H.pos);
        run("Fix Field Lengths");
        CHECK(H.doc.find("<CALL:6>VE3AAA") != std::string::npos, "length fixed");
        CHECK(H.undoDepth == 0 && H.undoActions == 1, "one balanced undo action");
        CHECK(H.tip.find("Fixed 1 data length") == 0, "fix tip: %s", H.tip.c_str());
        CHECK(countFills(kError) == 0, "no errors after fixing");

        // ── Reformat ──
        int undoBefore = H.undoActions;
        H.pos = (intptr_t)H.doc.find("VE3AAA") + 2;  // keep the caret on CALL
        run("Reformat: One Field per Line");
        const std::string fieldLayout = "test\n<ADIF_VER:5>3.1.7\n<EOH>\n\n<QSO_DATE:8>20240115\n<TIME_ON:4>1830\n<CALL:6>VE3AAA\n"
                                        "<BAND:3>20m\n<MODE:2>CW\n<EOR>\n";
        CHECK(H.doc == fieldLayout, "field-per-line layout:\n%s", H.doc.c_str());
        CHECK(H.undoActions == undoBefore + 1 && H.undoDepth == 0, "reformat is one undo step");
        CHECK(H.pos == (intptr_t)H.doc.find("VE3AAA") + 2, "caret stays on the same field");
        run("Reformat: One Record per Line");
        CHECK(H.doc.find("<QSO_DATE:8>20240115 <TIME_ON:4>1830 <CALL:6>VE3AAA <BAND:3>20m <MODE:2>CW <EOR>\n") != std::string::npos,
              "record-per-line layout:\n%s", H.doc.c_str());
        std::string saved = H.doc;
        H.doc.replace(H.doc.find("<CALL:6>"), 8, "<CALL:2>");
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        run("Reformat: One Field per Line");
        CHECK(H.tip.find("Run Fix Lengths first") != std::string::npos, "reformat refuses with a wrong length: %s", H.tip.c_str());
        CHECK(H.doc.find("<CALL:2>VE3AAA <BAND") != std::string::npos, "document untouched when refused");
        H.doc = saved;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.5);

        // ── An ADX file: checked against its schemas and the rules, never colored or changed ──
        {
            std::string adiPath = H.path, adiDoc = H.doc;
            H.path = "/tmp/test.adx";
            H.doc = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<ADX><HEADER><ADIF_VER>3.1.8</ADIF_VER></HEADER><RECORDS>\n"
                    "<RECORD><QSO_DATE>20240115</QSO_DATE><TIME_ON>1830</TIME_ON><CALL>VE3AAA</CALL><BAND>21m</BAND><MODE>CW</MODE></RECORD>\n"
                    "</RECORDS></ADX>\n";
            notify(NPPN_BUFFERACTIVATED);
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.5);
            intptr_t band = (intptr_t)H.doc.find("21m");
            CHECK(countFills(kError) == 2 && filledAt(kError, band) && filledAt(kError, band + 2) && !filledAt(kError, band + 3),
                  "ADX: the schema's error and ADIF Lint's, both on 21m (%zu marks)", countFills(kError));
            CHECK(countFills(kName) == 0 && countFills(kMarker) == 0, "ADX: no ADI colouring");
            notify(SCN_DWELLSTART, 0, band + 1);
            CHECK(H.tip.find("Schema: BAND '21m' is not allowed. (adx318generic.xsd)") != std::string::npos &&
                      H.tip.find("not a valid BAND") != std::string::npos,
                  "ADX hover: both findings: %s", H.tip.c_str());
            notify(SCN_DWELLEND);
            run("Record Panel");
            pump(0.2);
            CHECK(labelContaining(H.panelView, @"Schemas: 1 error, 0 warnings") && labelContaining(H.panelView, @"ADIF Lint: 1 error, 0 warnings") &&
                      labelContaining(H.panelView, @"checked against the ADIF 3.1.8 schemas"),
                  "ADX panel: the two checks apart");
            run("Record Panel");
            std::string before = H.doc;
            int undo = H.undoActions;
            run("Reformat: One Field per Line");
            CHECK(H.doc == before && H.undoActions == undo && H.tip.find("this is an ADX file") != std::string::npos,
                  "ADX: Reformat refuses and leaves it as it was: %s", H.tip.c_str());
            run("Fix Field Lengths");
            CHECK(H.doc == before && H.tip.find("this is an ADX file") != std::string::npos, "ADX: Fix Field Lengths refuses: %s", H.tip.c_str());
            H.pos = 0;
            run("Next Problem");
            CHECK(H.pos == band, "ADX: Next Problem goes to 21m (%ld)", (long)H.pos);
            H.path = adiPath;
            H.doc = adiDoc;
            notify(NPPN_BUFFERACTIVATED);
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.5);
            CHECK(countFills(kName) > 0, "back in the ADI log, colouring returns");
        }

        // ── Autocomplete: names, then values, with the length set ──
        H.pos = (intptr_t)H.doc.find("<EOR>");
        type('<');
        CHECK(!H.acActive, "list opens only after the host has handled the key");
        pump(0.05);
        CHECK(H.acActive && H.acSeparator == ' ' && listHas("BAND_RX") && listHas("EOR") && !listHas("ADIF_VER"),
              "field name list after '<'");
        const intptr_t nameStart = H.pos;
        type('B');
        H.acActive = false;  // the host's word completion replaces or closes the list here
        pump(0.05);
        CHECK(H.acActive && H.acEntered == 1, "list re-shown after the host handled 'B' (entered %ld)", (long)H.acEntered);
        int cancels = H.acCancels;
        notify(SCN_AUTOCSELECTION, 0, nameStart, 0, 0, "BAND_RX");
        CHECK(H.acCancels == cancels + 1, "selection cancelled so Scintilla does not insert it");
        pump(0.05);
        CHECK(H.doc.find("<BAND_RX:0><EOR>") != std::string::npos, "name written as <BAND_RX:0>:\n%s", H.doc.c_str());
        CHECK(H.acActive && H.acSeparator == '\n' && listHas("20m") && listHas("2m"), "value list for BAND_RX");
        const intptr_t valueStart = H.pos;
        notify(SCN_AUTOCSELECTION, 0, valueStart, 0, 0, "40m");
        pump(0.05);
        CHECK(H.doc.find("<BAND_RX:3>40m<EOR>") != std::string::npos, "value written with its length:\n%s", H.doc.c_str());
        CHECK(H.pos == (intptr_t)H.doc.find("40m<EOR>") + 3, "caret after the value");

        // Free text: the length is filled in when the caret leaves the data.
        type(' ');
        type('<');
        pump(0.05);
        intptr_t s2 = H.pos;
        notify(SCN_AUTOCSELECTION, 0, s2, 0, 0, "NAME");
        pump(0.05);
        CHECK(H.doc.find("<NAME:0>") != std::string::npos, "NAME inserted");
        CHECK(H.tip.find("NAME (String)") == 0, "hint for a free-text field: %s", H.tip.c_str());
        typeString("Bob Smith");
        type('\n');
        pump(0.1);
        CHECK(H.doc.find("<NAME:9>Bob Smith\n") != std::string::npos, "length set on Enter:\n%s", H.doc.c_str());

        // Escape ends the session: typing no longer re-shows the list.
        type('<');
        pump(0.05);
        notify(SCN_AUTOCCANCELLED);
        H.acActive = false;
        pump(0.05);
        int shows = H.acShows;
        type('X');
        pump(0.05);
        CHECK(H.acShows == shows, "no list after Escape");
        // Remove the stray "<X" and settle.
        H.doc.erase((size_t)H.pos - 2, 2);
        H.pos -= 2;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
        pump(0.6);

        // ── Record panel ──
        H.pos = (intptr_t)H.doc.find("VE3AAA");
        run("Record Panel");
        CHECK(H.panelView != nil && H.panelView.window != nil, "panel registered and shown");
        CHECK(H.checks[(uintptr_t)byName["Record Panel"]->_cmdID] == 1, "Record Panel checked");
        NSTableView *table = findTable(H.panelView);
        CHECK(table != nil, "panel has a table");
        snapshot(H.panelWindow, "record-panel");
        if (table) {
            NSInteger rows = [table.dataSource numberOfRowsInTableView:table];
            CHECK(rows == 7, "7 fields in the record, got %ld", (long)rows);
            CHECK([cell(table, 2, @"field") isEqualToString:@"CALL"] && [cell(table, 2, @"value") isEqualToString:@"VE3AAA"],
                  "CALL row: %s = %s", cell(table, 2, @"field").UTF8String, cell(table, 2, @"value").UTF8String);
            CHECK(table.selectedRow == 2, "the field under the caret is selected (%ld)", (long)table.selectedRow);
            CHECK([findTitle(H.panelView) hasPrefix:@"Record 1 of 1"], "title: %s", findTitle(H.panelView).UTF8String);

            id panel = table.dataSource;
            void (^edit)(NSInteger, NSString *) = [panel valueForKey:@"onEditValue"];
            edit(2, @"VE3AAA/P");
            pump(0.1);
            CHECK(H.doc.find("<CALL:8>VE3AAA/P") != std::string::npos, "panel edit writes the length:\n%s", H.doc.c_str());
            void (^add)(NSString *, NSString *) = [panel valueForKey:@"onAddField"];
            add(@"RST_SENT", @"599");
            pump(0.1);
            CHECK(H.doc.find("<NAME:9>Bob Smith\n<RST_SENT:3>599 <EOR>") != std::string::npos ||
                      H.doc.find("<RST_SENT:3>599") != std::string::npos,
                  "panel add:\n%s", H.doc.c_str());
            CHECK([table.dataSource numberOfRowsInTableView:table] == 8, "panel shows the new field");
            void (^remove)(NSInteger) = [panel valueForKey:@"onRemoveField"];
            remove(5);  // BAND_RX
            pump(0.1);
            CHECK(H.doc.find("BAND_RX") == std::string::npos, "panel remove:\n%s", H.doc.c_str());
            CHECK([table.dataSource numberOfRowsInTableView:table] == 7, "panel row removed");
            NSInteger callRow = -1;
            for (NSInteger r = 0; r < 7; ++r)
                if ([cell(table, r, @"field") isEqualToString:@"BAND"]) callRow = r;
            CHECK(callRow >= 0, "BAND row present");
            NSTableColumn *valueCol = [table tableColumnWithIdentifier:@"value"];
            NSView *bandCell = callRow >= 0 ? [table.delegate tableView:table viewForTableColumn:valueCol row:callRow] : nil;
            CHECK([bandCell isKindOfClass:NSComboBox.class] && ((NSComboBox *)bandCell).numberOfItems >= 30,
                  "BAND is a combo box of bands");

            // Click a heading: the rows sort; an edit still goes to its field; # brings back the record's order.
            table.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"field" ascending:YES] ];
            std::vector<std::string> names;
            for (NSInteger r = 0; r < [table.dataSource numberOfRowsInTableView:table]; ++r)
                names.push_back(cell(table, r, @"field").UTF8String);
            CHECK(names.size() == 7 && std::is_sorted(names.begin(), names.end()) && names[0] != "QSO_DATE",
                  "rows sorted by field name: %s first", names.empty() ? "" : names[0].c_str());
            NSInteger nameRow = -1;
            for (NSInteger r = 0; r < (NSInteger)names.size(); ++r)
                if (names[(size_t)r] == "NAME") nameRow = r;
            NSTextField *nameCell =
                nameRow >= 0 ? [table viewAtColumn:[table columnWithIdentifier:@"value"] row:nameRow makeIfNecessary:YES] : nil;
            CHECK([nameCell isKindOfClass:NSTextField.class] && [nameCell.stringValue isEqualToString:@"Bob Smith"],
                  "NAME's value in the sorted view: %s", nameCell.stringValue.UTF8String);
            nameCell.stringValue = @"Bob Smyth";
            [(id)panel controlTextDidEndEditing:[NSNotification notificationWithName:NSControlTextDidEndEditingNotification
                                                                              object:nameCell]];
            pump(0.2);
            CHECK(H.doc.find("<NAME:9>Bob Smyth") != std::string::npos && H.doc.find("Bob Smith") == std::string::npos,
                  "an edit in the sorted view goes to NAME:\n%s", H.doc.c_str());
            NSString *panelIni = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"]
                                                           encoding:NSUTF8StringEncoding
                                                              error:nil];
            CHECK([panelIni containsString:@"panelSort=field:a"], "the panel's sort is remembered");
            // Problem: a field with an error comes first (an unknown MODE, put back afterwards).
            NSInteger modeModel = -1;
            NSString *oldMode = nil;
            for (NSInteger r = 0; r < [table.dataSource numberOfRowsInTableView:table]; ++r)
                if ([cell(table, r, @"field") isEqualToString:@"MODE"]) {
                    modeModel = [cell(table, r, @"pos") integerValue] - 1;
                    oldMode = cell(table, r, @"value");
                }
            edit(modeModel, @"XYZ");
            pump(0.3);
            table.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"note" ascending:YES] ];
            CHECK([cell(table, 0, @"field") isEqualToString:@"MODE"] && [cell(table, 0, @"note") length] > 0,
                  "Problem: the field with an error first (%s)", cell(table, 0, @"field").UTF8String);
            edit(modeModel, oldMode);
            pump(0.3);
            table.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"pos" ascending:YES] ];
            CHECK([cell(table, 0, @"pos") isEqualToString:@"1"] && [cell(table, 2, @"field") isEqualToString:@"CALL"],
                  "# restores the record's order");

            // Moving the caret to another record updates the panel.
            H.doc += "<CALL:5>K1ABC <BAND:3>40m <EOR>\n";
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.6);
            H.pos = (intptr_t)H.doc.find("K1ABC");
            notify(SCN_UPDATEUI, 0, 0, 0, SC_UPDATE_SELECTION);
            pump(0.3);
            CHECK([findTitle(H.panelView) hasPrefix:@"Record 2 of 2"], "title after caret move: %s", findTitle(H.panelView).UTF8String);
            CHECK([table.dataSource numberOfRowsInTableView:table] == 2, "record 2 has 2 fields");
        }

        // ── Settings ──
        {
            run("Settings...");
            NSWindow *sw = settingsWindow();
            NSSwitch *countBox = sw ? toggleBeside(sw.contentView, @"Count lengths in characters, not bytes (for UTF-8 logs)") : nil;
            NSSwitch *colourBox = sw ? toggleBeside(sw.contentView, @"Colour ADIF syntax") : nil;
            CHECK(countBox && colourBox && countBox.state == NSControlStateValueOff && colourBox.state == NSControlStateValueOn,
                  "Settings > Editor shows the options");
            for (NSSwitch *s in @[ countBox, colourBox ]) {
                s.state = s.state == NSControlStateValueOn ? NSControlStateValueOff : NSControlStateValueOn;
                [s sendAction:s.action to:s.target];
            }
            CHECK(countFills(kName) == 0, "colours cleared when switched off");
            closeSettings();
        }
        NSString *ini = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"]
                                                  encoding:NSUTF8StringEncoding
                                                     error:nil];
        CHECK(ini && [ini containsString:@"countCharacters=1"] && [ini containsString:@"colour=0"] &&
                  [ini containsString:@"recordPanel=1"],
              "settings saved: %s", ini.UTF8String);

        {
            std::string hl;
            CHECK(noErrors(&hl), "Check Log headline: %s", hl.c_str());
        }

        // ── New QSO ──
        run("New QSO...");
        NSWindow *qw = qsoWindow();
        CHECK(qw != nil, "New QSO window created");
        if (qw) {
            [qw.contentView layoutSubtreeIfNeeded];
            CHECK(overlaps(qw.contentView) == 0, "New QSO controls do not overlap (%d overlaps)", overlaps(qw.contentView));
            snapshot(qw, "new-qso");
            NSTextField *call = qsoControl(qw, @"CALL"), *band = qsoControl(qw, @"BAND"), *freq = qsoControl(qw, @"FREQ");
            NSTextField *date = qsoControl(qw, @"QSO_DATE"), *rst = qsoControl(qw, @"RST_SENT");
            CHECK(call && band && freq && date && rst, "core rows present");
            CHECK(call.stringValue.length == 0, "CALL starts empty");
            CHECK([band.stringValue isEqualToString:@"40m"], "BAND carried from the last record: %s", band.stringValue.UTF8String);
            CHECK([band isKindOfClass:NSComboBox.class], "BAND is a combo box");
            CHECK([date.stringValue isEqualToString:@(utcDate().c_str())] && !date.editable, "QSO_DATE is today's UTC date, filled at logging");
            NSButton *logButton = findButton(qw.contentView, @"Log QSO");
            CHECK(logButton != nil && [logButton.keyEquivalent isEqualToString:@"\r"], "Log QSO is the Return button");

            // Required fields block logging.
            std::string before = H.doc;
            [logButton performClick:nil];
            CHECK(H.doc == before, "nothing logged without CALL and MODE");
            CHECK([summaryLabel(qw.contentView).stringValue containsString:@"marked in red"], "summary asks for the fields");

            call.stringValue = @"n0call";
            freq.stringValue = @"7.074";
            qsoControl(qw, @"MODE").stringValue = @"CW";
            [logButton performClick:nil];
            pump(0.2);
            CHECK([band.stringValue isEqualToString:@"40m"], "BAND follows FREQ");
            size_t rec = H.doc.find("<CALL:6>N0CALL");
            CHECK(rec != std::string::npos, "logged with an upper-case call and its length:\n%s", H.doc.c_str());
            CHECK(H.doc.find("<FREQ:5>7.074") != std::string::npos && H.doc.find("<MODE:2>CW <RST_SENT:3>599 <RST_RCVD:3>599 <EOR>\n", rec) != std::string::npos,
                  "fields and <EOR> appended:\n%s", H.doc.substr(rec == std::string::npos ? 0 : rec).c_str());
            CHECK(H.doc.find("<QSO_DATE:8>" + utcDate(), rec) != std::string::npos, "logged with the UTC date");
            CHECK(H.pos == (intptr_t)rec, "caret on the new record");
            CHECK([summaryLabel(qw.contentView).stringValue hasPrefix:@"Logged N0CALL as record 3"], "summary: %s",
                  summaryLabel(qw.contentView).stringValue.UTF8String);
            CHECK(call.stringValue.length == 0 && [freq.stringValue isEqualToString:@"7.074"], "CALL cleared, FREQ kept");
            CHECK([rst.stringValue isEqualToString:@"599"], "RST reset to the CW default: %s", rst.stringValue.UTF8String);

            // The same contact again is logged, with a warning.
            call.stringValue = @"N0CALL";
            [logButton performClick:nil];
            pump(0.2);
            CHECK([summaryLabel(qw.contentView).stringValue containsString:@"already in this log"], "duplicate warned: %s",
                  summaryLabel(qw.contentView).stringValue.UTF8String);

            // A brand-new empty document gets a header first.
            H.doc.clear();
            H.pos = 0;
            H.path = "/tmp/new.txt";
            notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
            run("New QSO...");
            call = qsoControl(qw, @"CALL");
            call.stringValue = @"W1AW";
            qsoControl(qw, @"BAND").stringValue = @"20m";
            qsoControl(qw, @"MODE").stringValue = @"SSB";
            [findButton(qw.contentView, @"Log QSO") performClick:nil];
            pump(0.2);
            CHECK(H.doc.rfind("ADIF log created with ADIF Lint\n<ADIF_VER:5>3.1.8\n<PROGRAMID:9>ADIF Lint\n", 0) == 0 &&
                      H.doc.find("<EOH>\n\n<CALL:4>W1AW ") != std::string::npos,
                  "new log with a header:\n%s", H.doc.c_str());
            CHECK(H.doc.find("<RST_SENT:2>59 ") != std::string::npos, "SSB report defaults to 59");

            {
                std::string hl;
                CHECK(noWarnings(&hl), "new log lints clean: %s", hl.c_str());
            }
            // ── Check Log when a file opens (Settings, Editor): an ADI file's first activation opens it, when the switch asks;
            // a later activation of the same file, and a text file, don't ──
            {
                NSString *adi = [tmp stringByAppendingPathComponent:@"opened.adi"];
                NSString *txt = [tmp stringByAppendingPathComponent:@"opened.txt"];
                [@"log\n<ADIF_VER:5>3.1.8\n<EOH>\n" writeToFile:adi atomically:YES encoding:NSUTF8StringEncoding error:nil];
                [@"just notes\n" writeToFile:txt atomically:YES encoding:NSUTF8StringEncoding error:nil];
                std::string keepPath = H.path, keepDoc = H.doc;
                auto activate = [&](intptr_t buffer, NSString *file) {
                    H.bufferId = buffer;
                    H.path = file.UTF8String;
                    H.doc = ([NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil] ?: @"").UTF8String;
                    notify(NPPN_BUFFERACTIVATED);
                    pump(0.3);
                };
                auto checkLogShown = []() -> BOOL {
                    NSWindow *cw = windowTitled(@"Check Log");
                    return cw && cw.visible;
                };
                auto setOnOpen = [&](BOOL on) {
                    run("Settings...");
                    NSWindow *ow = settingsWindow();
                    openSettingsGroup(ow, @"settings.editor");
                    NSSwitch *s = ow ? (NSSwitch *)viewWithIdentifier(ow.contentView, @"settings.checkonopen.switch") : nil;
                    if (s) {
                        s.state = on ? NSControlStateValueOn : NSControlStateValueOff;
                        [s sendAction:s.action to:s.target];
                    }
                    closeSettings();
                };
                run("Settings...");
                NSWindow *ow = settingsWindow();
                openSettingsGroup(ow, @"settings.editor");
                NSSwitch *onOpen = ow ? (NSSwitch *)viewWithIdentifier(ow.contentView, @"settings.checkonopen.switch") : nil;
                CHECK(onOpen && onOpen.state == NSControlStateValueOff, "Check Log when a file opens: off at first");
                closeSettings();
                activate(9001, adi);
                CHECK(!checkLogShown(), "off: an ADI file's opening doesn't open Check Log");
                setOnOpen(YES);
                NSString *ini = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil];
                CHECK([ini containsString:@"checkLogOnOpen=1"], "the switch is saved in ADIFLint.ini");
                activate(9002, adi);
                CHECK(checkLogShown(), "on: an ADI file's opening opens Check Log");
                [windowTitled(@"Check Log") orderOut:nil];
                activate(9002, adi);
                CHECK(!checkLogShown(), "a later activation of the same file doesn't open Check Log again");
                activate(9003, txt);
                CHECK(!checkLogShown(), "a text file doesn't open Check Log");
                setOnOpen(NO);
                [windowTitled(@"Check Log") orderOut:nil];
                H.bufferId = 1;
                H.path = keepPath;
                H.doc = keepDoc;
            }
            // ── The ADIF version the checks follow (Settings, Editor) ──
            {
                run("Settings...");
                NSWindow *sw2 = settingsWindow();
                openSettingsGroup(sw2, @"settings.editor");
                NSPopUpButton *ver = (NSPopUpButton *)viewWithIdentifier(sw2.contentView, @"settings.adifversion.popup");
                [sw2.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(sw2.contentView) == 0, "Settings with the Editor card open does not overlap (%d)", overlaps(sw2.contentView));
                snapshot(sw2, "settings-editor");
                CHECK(ver && ver.numberOfItems == 18 && [ver.titleOfSelectedItem hasPrefix:@"ADIF 3.1.8 (the newest"] &&
                          [[ver itemAtIndex:1].title isEqualToString:@"The version each log declares (ADIF_VER)"] &&
                          [[ver itemAtIndex:17].title isEqualToString:@"ADIF 3.0.2 (2012-06-09)"],
                      "the ADIF versions offered: %s", ver.titleOfSelectedItem.UTF8String);
                // Open Log... and Save Log As...: ADIF Lint's own, with the log formats (Nextpad++'s dialogs can't be told).
                {
                    std::string keepDoc = H.doc, keepPath = H.path;
                    NSString *savedAs = [tmp stringByAppendingPathComponent:@"saved-as.adi"];
                    setenv("ADIFLINT_TEST_SAVE_LOG", savedAs.UTF8String, 1);
                    run("Save Log As...");
                    unsetenv("ADIFLINT_TEST_SAVE_LOG");
                    bool saved = H.path == std::string(savedAs.UTF8String) && fileText(H.path) == keepDoc;
                    size_t openedBefore = H.opened.size();
                    setenv("ADIFLINT_TEST_OPEN_LOG", savedAs.UTF8String, 1);
                    run("Open Log...");
                    unsetenv("ADIFLINT_TEST_OPEN_LOG");
                    pump(0.1);
                    CHECK(saved && H.opened.size() == openedBefore + 1 && H.opened.back() == std::string(savedAs.UTF8String),
                          "Save Log As writes the log where chosen (.adi); Open Log opens it in Nextpad++");
                    H.doc = keepDoc, H.path = keepPath;
                    notify(NPPN_BUFFERACTIVATED);
                    pump(0.1);
                }
                // Newer versions: adif.org.uk's latest release number (here the fixture's "318"), looked at now.
                [(NSButton *)viewWithIdentifier(sw2.contentView, @"settings.adifversion.check") performClick:nil];
                NSTextField *adifUpdate = (NSTextField *)viewWithIdentifier(sw2.contentView, @"settings.adifversion.update");
                for (int i = 0; i < 30 && ![adifUpdate.stringValue containsString:@"is the newest"]; ++i) pump(0.1);
                NSButton *weekly = (NSButton *)viewWithIdentifier(sw2.contentView, @"settings.adifversion.weekly");
                CHECK([adifUpdate.stringValue hasPrefix:@"ADIF 3.1.8 is the newest (looked "] && [adifUpdate.stringValue hasSuffix:@"ADIF Lint has it."] &&
                          weekly.state == NSControlStateValueOn,
                      "Check Now: adif.org.uk says 3.1.8 is the newest, which ADIF Lint has (%s)", adifUpdate.stringValue.UTF8String);
                std::string saved = H.doc;
                H.doc = "log\n<ADIF_VER:5>3.1.3\n<EOH>\n<CALL:4>W1AW <QSO_DATE:8>20261006 <TIME_ON:4>2300 <BAND:3>20m <MODE:2>CW "
                        "<POTA_REF:7>US-1234 <EOR>\n";
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.3);
                std::string vh;
                CHECK(noWarnings(&vh), "POTA_REF is an ADIF 3.1.8 field: %s", vh.c_str());
                [ver selectItemAtIndex:[ver indexOfItemWithRepresentedObject:@"3.1.3"]];
                [ver sendAction:ver.action to:ver.target];
                pump(0.3);
                CHECK(!noWarnings(&vh) && vh.rfind("0 errors, 1 warning", 0) == 0,
                      "checked against ADIF 3.1.3, POTA_REF is too new: %s", vh.c_str());
                NSString *ini = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil];
                CHECK([ini containsString:@"adifVersion=3.1.3\n"] &&
                          [labelContaining(sw2.contentView, @"of 5 on") containsString:@"ADIF 3.1.3"],
                      "the version is kept, and the Editor card says it");
                [ver selectItemAtIndex:0];
                [ver sendAction:ver.action to:ver.target];
                pump(0.3);
                CHECK(noWarnings(&vh), "back to the newest: %s", vh.c_str());

                // Check Log offers the same choice, kept in the same setting; "each log's own" reads its ADIF_VER (3.1.3 here).
                run("Check Log...");
                NSWindow *cw = windowTitled(@"Check Log");
                NSPopUpButton *cv = cw ? (NSPopUpButton *)viewWithIdentifier(cw.contentView, @"checklog.version") : nil;
                CHECK(cv && cv.numberOfItems == 18 && cv.indexOfSelectedItem == 0 &&
                          [labelContaining(cw.contentView, @"Checked against") isEqualToString:@"Checked against ADIF 3.1.8; the log declares ADIF 3.1.3."],
                      "Check Log's version menu and note: %s", labelContaining(cw.contentView, @"Checked against").UTF8String);
                [cv selectItemAtIndex:[cv indexOfItemWithRepresentedObject:@"file"]];
                [cv sendAction:cv.action to:cv.target];
                pump(0.3);
                CHECK([labelWithLines(cw.contentView, 2) hasPrefix:@"0 errors, 1 warning"] &&
                          [labelContaining(cw.contentView, @"Checked against") hasPrefix:@"Checked against ADIF 3.1.3;"],
                      "the log's own version: POTA_REF is too new for 3.1.3: %s", labelWithLines(cw.contentView, 2).UTF8String);
                ini = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil];
                CHECK([ini containsString:@"adifVersion=file\n"] && [[ver.selectedItem representedObject] isEqual:@"file"],
                      "Check Log's choice is the setting, and Settings shows it");
                [cv selectItemAtIndex:0];
                [cv sendAction:cv.action to:cv.target];
                pump(0.3);
                CHECK([labelWithLines(cw.contentView, 2) isEqualToString:@"No problems found."] || [labelWithLines(cw.contentView, 2) hasPrefix:@"0 errors, 0 warnings"],
                      "back to the newest from Check Log: %s", labelWithLines(cw.contentView, 2).UTF8String);
                [cw orderOut:nil];
                H.doc = saved;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.2);
                closeSettings();
            }
            // ── Choosing the New QSO fields ──
            H.doc = "log\n<ADIF_VER:5>3.1.7\n<EOH>\n<CALL:5>K1ABC <QSO_DATE:8>20261006 <TIME_ON:4>2300 <BAND:3>20m "
                    "<MODE:3>SSB <STATION_CALLSIGN:4>KW9D <MY_SIG_INFO:7>US-7929 <EOR>\n";
            H.path = "/tmp/pota.adi";
            H.pos = (intptr_t)H.doc.size();
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            run("New QSO...");
            std::vector<std::string> names = qsoRowNames(qw);
            CHECK(contains(names, "MY_SIG_INFO") && contains(names, "RST_RCVD"), "automatic: the log's fields plus the core ones");
            [findButton(qw.contentView, @"Fields...") performClick:nil];
            NSWindow *fw = windowTitled(@"New QSO Fields");
            CHECK(fw != nil, "New QSO Fields window opened");
            if (fw) {
                [fw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(fw.contentView) == 0, "Fields controls do not overlap (%d overlaps)", overlaps(fw.contentView));
                snapshot(fw, "qso-fields-all");
                NSTableView *ft = findTable(fw.contentView);
                CHECK([ft.dataSource numberOfRowsInTableView:ft] == (NSInteger)names.size(), "the list starts as the window's rows");
                auto selectRow = [&](NSString *name) {
                    NSInteger r = tableRowNamed(ft, name);
                    if (r >= 0) [ft selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)r] byExtendingSelection:NO];
                    return r;
                };
                NSButton *remove = findButton(fw.contentView, @"Remove");
                selectRow(@"CALL");
                CHECK(!remove.enabled, "CALL cannot be removed");
                for (NSString *n in @[ @"MY_SIG_INFO", @"STATION_CALLSIGN", @"RST_RCVD" ]) {
                    selectRow(n);
                    CHECK(remove.enabled, "%s can be removed", n.UTF8String);
                    [remove performClick:nil];
                }
                selectRow(@"FREQ");
                [remove performClick:nil];
                selectRow(@"BAND");
                CHECK(!remove.enabled, "BAND stays when FREQ is gone");
                // Search the available fields, which carry brief descriptions.
                NSMutableArray *searches = [NSMutableArray array];
                collect(fw.contentView, NSSearchField.class, searches);
                NSSearchField *search = searches.firstObject;
                NSMutableArray *tables = [NSMutableArray array];
                collect(fw.contentView, NSTableView.class, tables);
                NSTableView *avail = tables.count > 1 ? tables[1] : nil;
                CHECK(search && avail, "search field and available list");
                auto availRows = [&]() {
                    std::vector<std::string> v;
                    NSInteger n = [avail.dataSource numberOfRowsInTableView:avail];
                    for (NSInteger r = 0; r < n; ++r) {
                        NSView *nv = [avail.delegate tableView:avail viewForTableColumn:[avail tableColumnWithIdentifier:@"name"] row:r];
                        NSView *dv = [avail.delegate tableView:avail viewForTableColumn:[avail tableColumnWithIdentifier:@"brief"] row:r];
                        v.push_back(std::string(((NSTextField *)nv).stringValue.UTF8String) + " | " +
                                    ((NSTextField *)dv).stringValue.UTF8String);
                    }
                    return v;
                };
                CHECK(availRows().size() > 100, "every addable field is listed (%zu)", availRows().size());
                auto setSearch = [&](NSString *q) {
                    search.stringValue = q;
                    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:search];
                };
                setSearch(@"park");
                std::vector<std::string> park = availRows();
                bool potaListed = false;
                for (const std::string &r : park) potaListed |= r.rfind("POTA_REF | A comma-delimited list of one or more of the contacted station's POTA (Parks on the Air) reference(s)", 0) == 0;
                CHECK(potaListed, "search by description finds POTA_REF, with its description (%zu rows)", park.size());
                setSearch(@"sig_info");
                std::vector<std::string> sig = availRows();
                CHECK(!sig.empty() && sig[0].rfind("SIG_INFO | Information associated with the contacted station's activity", 0) == 0,
                      "SIG_INFO and its description: %s", sig.empty() ? "" : sig[0].c_str());
                NSView *typeCell = [avail.delegate tableView:avail viewForTableColumn:[avail tableColumnWithIdentifier:@"type"] row:0];
                CHECK([((NSTextField *)typeCell).stringValue isEqualToString:@"String"], "type shown");
                CHECK(((NSTextField *)typeCell).toolTip.length > 0, "full description on hover");
                setSearch(@"zzzz");
                CHECK(availRows().empty(), "no match, no rows");
                setSearch(@"sig_info");
                [avail selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
                selectRow(@"RST_SENT");  // add after this one
                [findButton(fw.contentView, @"Add to New QSO") performClick:nil];
                CHECK(tableRowNamed(ft, @"SIG_INFO") == tableRowNamed(ft, @"RST_SENT") + 1, "added after the selected field");
                bool stillAvailable = false;
                for (const std::string &r : availRows()) stillAvailable |= r.rfind("SIG_INFO |", 0) == 0;
                CHECK(!stillAvailable, "an added field leaves the available list");
                NSInteger sigRow = selectRow(@"SIG_INFO");
                [findButton(fw.contentView, @"Move Up") performClick:nil];
                CHECK(tableRowNamed(ft, @"SIG_INFO") == sigRow - 1, "Move Up");
                snapshot(fw, "qso-fields");
                [findButton(fw.contentView, @"Save") performClick:nil];
                names = qsoRowNames(qw);
                CHECK(contains(names, "SIG_INFO") && !contains(names, "MY_SIG_INFO") && !contains(names, "RST_RCVD") &&
                          !contains(names, "FREQ"),
                      "the window shows the chosen fields");
                CHECK([labelWithLines(qw.contentView, 3) containsString:@"STATION_CALLSIGN KW9D"] &&
                          [labelWithLines(qw.contentView, 3) containsString:@"MY_SIG_INFO US-7929"],
                      "hidden station fields are listed: %s", labelWithLines(qw.contentView, 3).UTF8String);
                NSString *ini2 = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"]
                                                           encoding:NSUTF8StringEncoding
                                                              error:nil];
                CHECK([ini2 containsString:@"SIG_INFO"] && [ini2 containsString:@"qsoFields=CALL,"] && ![ini2 containsString:@"RST_RCVD"],
                      "the list is saved: %s", ini2.UTF8String);
                snapshot(qw, "new-qso-custom");

                qsoControl(qw, @"CALL").stringValue = @"n1abc";
                qsoControl(qw, @"MODE").stringValue = @"SSB";
                qsoControl(qw, @"SIG_INFO").stringValue = @"US-1234";
                [findButton(qw.contentView, @"Log QSO") performClick:nil];
                pump(0.2);
                size_t rec = H.doc.find("<CALL:5>N1ABC");
                CHECK(rec != std::string::npos && H.doc.find("<SIG_INFO:7>US-1234", rec) != std::string::npos &&
                          H.doc.find("<STATION_CALLSIGN:4>KW9D <MY_SIG_INFO:7>US-7929 <EOR>", rec) != std::string::npos,
                      "hidden station fields written:\n%s", H.doc.substr(rec == std::string::npos ? 0 : rec).c_str());

                // Back to the log's own fields.
                [findButton(qw.contentView, @"Fields...") performClick:nil];
                [findButton(fw.contentView, @"Use the Log's Fields") performClick:nil];
                names = qsoRowNames(qw);
                CHECK(contains(names, "MY_SIG_INFO") && contains(names, "SIG_INFO") && contains(names, "RST_RCVD"),
                      "automatic again: the last record's fields");
                ini2 = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"]
                                                 encoding:NSUTF8StringEncoding
                                                    error:nil];
                CHECK([ini2 containsString:@"qsoFields=\n"], "automatic is saved as an empty list");
            }
            [qw orderOut:nil];
        }

        // ── Enrich Log ──
        H.doc = "log\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                "<CALL:5>AA7BQ <QSO_DATE:8>20261006 <TIME_ON:4>2300 <BAND:3>20m <MODE:3>SSB <EOR>\n"
                "<CALL:7>AA7BQ/P <QSO_DATE:8>20261006 <TIME_ON:4>2305 <BAND:3>20m <MODE:3>SSB <EOR>\n"
                "<CALL:5>W1XYZ <QSO_DATE:8>20261006 <TIME_ON:4>2310 <BAND:3>20m <MODE:3>SSB <EOR>\n"
                "<CALL:6>OK2CQR <QSO_DATE:8>20261006 <TIME_ON:4>2315 <BAND:3>20m <MODE:2>CW <EOR>\n";
        H.path = "/tmp/enrich.adi";
        H.pos = 0;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.5);
        run("Enrich from QRZ.com...");
        NSWindow *ew = windowTitled(@"Enrich from QRZ.com");
        CHECK(ew != nil, "Enrich from QRZ.com window created");
        if (ew) {
            NSTableView *review = findTable(ew.contentView);
            NSButton *findData = findButton(ew.contentView, @"Find Data");
            CHECK(review && findData && findButton(ew.contentView, @"Settings..."), "window controls present");
            NSPopUpButton *sourcePopup = findPopupWith(ew.contentView, @"HamQTH");
            CHECK(sourcePopup && sourcePopup.numberOfItems == 3 && [sourcePopup.titleOfSelectedItem isEqualToString:@"QRZ.com"],
                  "Enrich from: QRZ.com, HamQTH, Country Data");
            [ew.contentView layoutSubtreeIfNeeded];
            CHECK(overlaps(ew.contentView) == 0, "Enrich controls do not overlap (%d overlaps)", overlaps(ew.contentView));
            auto choose = [&](NSInteger i) {
                const char *items[] = {"Enrich from QRZ.com...", "Enrich from HamQTH...", "Enrich from Country Data..."};
                run(items[i]);
            };

            // QRZ: missing fields for AA7BQ, the name only for AA7BQ/P, W1XYZ not found.
            choose(0);
            [findData performClick:nil];
            waitForStatus(ew, @"Untick", 3);
            std::vector<std::string> rows = reviewRows(review);
            snapshot(ew, "enrich-review");
            CHECK(hasRow(rows, "1 AA7BQ GRIDSQUARE=DM32af") && hasRow(rows, "1 AA7BQ CNTY=AZ,Maricopa") &&
                      hasRow(rows, "1 AA7BQ COUNTRY=UNITED STATES OF AMERICA") && hasRow(rows, "2 AA7BQ/P NAME=FRED L LLOYD"),
                  "QRZ proposals (%zu rows)", rows.size());
            bool portableLocation = false;
            for (const std::string &r : rows) portableLocation |= r.rfind("2 AA7BQ/P GRIDSQUARE", 0) == 0;
            CHECK(!portableLocation, "no callbook location for the portable call");
            CHECK([labelWithLines(ew.contentView, 3) containsString:@"Found 1 of 3 calls (2 not found)"], "status: %s",
                  labelWithLines(ew.contentView, 3).UTF8String);
            NSButton *apply = findButton(ew.contentView, [NSString stringWithFormat:@"Apply %zu Changes", rows.size()]);
            CHECK(apply != nil, "Apply button names the count");
            int undo = H.undoActions;
            [apply performClick:nil];
            pump(0.1);
            CHECK(H.undoActions == undo + 1, "applied as one undo step");
            CHECK(H.doc.find("<MODE:3>SSB <NAME:12>FRED L LLOYD <QTH:10>SCOTTSDALE ") != std::string::npos &&
                      H.doc.find("<GRIDSQUARE:6>DM32af") != std::string::npos && H.doc.find("<CNTY:11>AZ,Maricopa") != std::string::npos,
                  "QRZ data written with lengths:\n%s", H.doc.c_str());
            CHECK([labelWithLines(ew.contentView, 3) hasPrefix:@"Applied"], "applied status: %s", labelWithLines(ew.contentView, 3).UTF8String);
            {
                std::string hl;
                CHECK(noWarnings(&hl), "enriched log lints clean: %s", hl.c_str());
            }

            // Run again: nothing left to add.
            [findData performClick:nil];
            waitForStatus(ew, @"Nothing to add", 3);
            CHECK([labelWithLines(ew.contentView, 3) containsString:@"Nothing to add"], "second run: nothing to add");

            // HamQTH.
            choose(1);
            CHECK([ew.title isEqualToString:@"Enrich from HamQTH"] && reviewRows(review).empty(), "switched to HamQTH: %s",
                  ew.title.UTF8String);
            [findData performClick:nil];
            waitForStatus(ew, @"Untick", 3);
            rows = reviewRows(review);
            CHECK(hasRow(rows, "4 OK2CQR GRIDSQUARE=jo70gg") && hasRow(rows, "4 OK2CQR CONT=EU") &&
                      hasRow(rows, "4 OK2CQR COUNTRY=CZECH REPUBLIC"),
                  "HamQTH proposals (%zu rows)", rows.size());
            CHECK(findButton(ew.contentView, @"Untick All") != nil, "untick control");
            [findButton(ew.contentView, @"Untick All") performClick:nil];
            CHECK(findButton(ew.contentView, @"Apply Changes") != nil && !findButton(ew.contentView, @"Apply Changes").enabled,
                  "nothing ticked: Apply disabled");
            [findButton(ew.contentView, @"Tick All") performClick:nil];
            [findButton(ew.contentView, [NSString stringWithFormat:@"Apply %zu Changes", rows.size()]) performClick:nil];
            pump(0.1);
            CHECK(H.doc.find("<CONT:2>EU") != std::string::npos && H.doc.find("<GRIDSQUARE:6>jo70gg") != std::string::npos,
                  "HamQTH data written");

            // Country data: CONT is still missing for AA7BQ.
            choose(2);
            [findData performClick:nil];
            waitForStatus(ew, @"known prefix", 3);
            rows = reviewRows(review);
            CHECK(hasRow(rows, "1 AA7BQ CONT=NA"), "country proposals (%zu rows): %s", rows.size(),
                  labelWithLines(ew.contentView, 3).UTF8String);

            // An edit after Find Data: that record's changes are skipped, not misapplied.
            H.doc.replace(H.doc.find("<CALL:5>AA7BQ"), 13, "<CALL:5>AA7BX");
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            [findButton(ew.contentView, [NSString stringWithFormat:@"Apply %zu Change%@", rows.size(), rows.size() == 1 ? @"" : @"s"])
                performClick:nil];
            pump(0.1);
            CHECK([labelWithLines(ew.contentView, 3) containsString:@"Skipped"], "changed record skipped: %s",
                  labelWithLines(ew.contentView, 3).UTF8String);
            size_t bx = H.doc.find("<CALL:5>AA7BX");
            CHECK(bx != std::string::npos && H.doc.substr(bx, H.doc.find("<EOR>", bx) - bx).find("<CONT:") == std::string::npos,
                  "nothing written to the changed record");

            // QRZ.com refuses service ("Connection refused", XML spec 1.34: no sign-in for at least 24 hours): the run
            // stops, and the next one doesn't ask QRZ.com at all until a sign-in works (the account test, under Settings).
            NSString *refused = [tmp stringByAppendingPathComponent:@"qrz-refused"];
            [[NSFileManager defaultManager] createDirectoryAtPath:[refused stringByAppendingPathComponent:@"qrz"]
                                      withIntermediateDirectories:YES
                                                       attributes:nil
                                                            error:nil];
            for (NSString *c in @[ @"AA7BX", @"AA7BQ", @"W1XYZ", @"OK2CQR" ])
                [@"<?xml version=\"1.0\" ?><QRZDatabase version=\"1.34\"><Session><Error>Connection refused</Error>"
                 @"<GMTime>Sun Nov  8 16:00:00 2026</GMTime></Session></QRZDatabase>"
                    writeToFile:[refused stringByAppendingPathComponent:[NSString stringWithFormat:@"qrz/%@.xml", c]]
                     atomically:YES
                       encoding:NSUTF8StringEncoding
                          error:nil];
            choose(0);
            setenv("ADIFLINT_FAKE_LOOKUP_DIR", refused.UTF8String, 1);
            [findData performClick:nil];
            waitForStatus(ew, @"24 hours", 3);
            setenv("ADIFLINT_FAKE_LOOKUP_DIR", argv[2], 1);
            NSString *refusedSaid = labelWithLines(ew.contentView, 3);
            NSString *refusedIni = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"]
                                                             encoding:NSUTF8StringEncoding
                                                                error:nil] ?: @"";
            NSRange held = [refusedIni rangeOfString:@"qrzRefusedUntil="];
            CHECK([refusedSaid containsString:@"Connection refused"] && [refusedSaid containsString:@"at least 24 hours"] &&
                      held.location != NSNotFound && NSMaxRange(held) < refusedIni.length &&
                      isdigit([refusedIni characterAtIndex:NSMaxRange(held)]),
                  "QRZ.com's Connection refused stops the run and is kept: %s", refusedSaid.UTF8String);
            [findData performClick:nil];  // the usual fixtures now, but QRZ.com isn't asked
            waitForStatus(ew, @"lookups wait until", 3);
            CHECK([labelWithLines(ew.contentView, 3) containsString:@"lookups wait until"],
                  "within the 24 hours, Find Data doesn't ask QRZ.com: %s", labelWithLines(ew.contentView, 3).UTF8String);

        // ── Settings: accounts, one card each in the Accounts list ──
        run("Settings...");
        NSWindow *sw = settingsWindow();
        CHECK(sw != nil, "Settings window created");
        if (sw) {
            openSettingsGroup(sw, @"settings.accounts");
            NSString *(^iniText)(void) = ^{
                return [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil] ?: @"";
            };
            NSString *accountsPath = [tmp stringByAppendingPathComponent:@"ADIFLint-integrations.json"];
            // The accounts file, as "id[:LABEL][(off)]" in its order.
            NSString *(^accountsOrder)(void) = ^NSString * {
                NSData *d = [NSData dataWithContentsOfFile:accountsPath];
                id json = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
                NSMutableArray *out = [NSMutableArray array];
                for (NSDictionary *a in [json isKindOfClass:NSDictionary.class] ? json[@"accounts"] : @[])
                    [out addObject:[NSString stringWithFormat:@"%@%@%@", a[@"integration"], a[@"label"] ? [@":" stringByAppendingString:a[@"label"]] : @"",
                                                              [a[@"enabled"] boolValue] ? @"" : @"(off)"]];
                return [out componentsJoinedByString:@" "];
            };
            NSString *accountsFile = [NSString stringWithContentsOfFile:accountsPath encoding:NSUTF8StringEncoding error:nil] ?: @"";
            CHECK([accountsOrder() isEqualToString:@"qrz-xml hamqth lotw qrz-logbook clublog eqsl tqsl wrl hrdlog qrzcq clubsota eqsl-info "
                                                   @"dxqso dxqso-vendor openhamclock wavelog qrzcq-log"] &&
                      [accountsFile containsString:@"\"schemaVersion\": 1"] && [accountsFile containsString:@"accounts.schema.json"] &&
                      ![accountsFile containsString:@"TEST"] && ![iniText() containsString:@"accounts="],
                  "the accounts are kept in ADIFLint-integrations.json, in order, with no credential, not in ADIFLint.ini: %s",
                  accountsOrder().UTF8String);
            SettingsRow qrz = settingsRow(sw, 0), lotw = settingsRow(sw, 2);
            CHECK(qrz.user && qrz.secret && qrz.pill && lotw.secret, "a card per account, with username, password and status pill");
            CHECK([qrz.title.stringValue isEqualToString:@"QRZ.com"] && [settingsRow(sw, 1).title.stringValue isEqualToString:@"HamQTH"] &&
                      [lotw.title.stringValue isEqualToString:@"LoTW"],
                  "cards titled by account, in the list's order");
            NSStackView *list = (NSStackView *)viewWithIdentifier(sw.contentView, @"settings.accounts.list");
            CHECK(list && !viewWithIdentifier(sw.contentView, @"settings.account.tqsl"),
                  "TQSL's old password is not an account: each profile's certificate keeps its passphrase");
            // Each card's pills: what the service does in ADIF Lint, each ready (0), in use (1), needing something (2) or off (3).
            auto capability = [&](NSInteger source, NSString *name) -> NSView * {
                NSView *box = settingsRow(sw, source).box;
                return box ? viewWithIdentifier(box, [@"account.capability." stringByAppendingString:name]) : nil;
            };
            auto stateOf = [&](NSView *pill) { return pill ? [[pill valueForKey:@"state"] integerValue] : -1L; };
            auto titleOf = [&](NSView *pill) { return pill ? (NSString *)[pill valueForKey:@"title"] : @""; };
            auto pillsOf = [&](NSInteger source) {
                NSMutableArray *names = [NSMutableArray array];
                NSView *row = settingsRow(sw, source).box ? viewWithIdentifier(settingsRow(sw, source).box, @"account.capabilities") : nil;
                for (NSView *v in row.subviews) [names addObject:titleOf(v)];
                return [names componentsJoinedByString:@" "];
            };
            // "Used for lookup": the Lookup pill of the first callbook account that is on, in green.
            auto lookupShown = [&](NSInteger source) {
                NSView *pill = capability(source, @"callbook.lookup");
                return pill && stateOf(pill) == 1 && [titleOf(pill) isEqualToString:@"Used for lookup"];
            };
            CHECK(lookupShown(0) && !lookupShown(1) && [titleOf(capability(1, @"callbook.lookup")) isEqualToString:@"Lookup"] &&
                      [capability(1, @"callbook.lookup").toolTip containsString:@"Look up uses QRZ.com, above it"],
                  "Used for lookup: QRZ.com, the first callbook account; HamQTH's Lookup says so (%s)",
                  capability(1, @"callbook.lookup").toolTip.UTF8String);
            CHECK([pillsOf(0) isEqualToString:@"Used for lookup"] && [pillsOf(1) isEqualToString:@"Lookup Upload"] &&
                      [pillsOf(3) isEqualToString:@"Upload Download Confirmations"] && [pillsOf(6) isEqualToString:@"Upload Download Confirmations"] &&
                      [pillsOf(2) isEqualToString:@"Upload Download Confirmations Awards"] && [pillsOf(4) isEqualToString:@"Upload"],
                  "each card's pills say what it does: QRZ.com %s; HamQTH %s; QRZ.com Logbook %s; eQSL %s; LoTW %s; Club Log %s", pillsOf(0).UTF8String,
                  pillsOf(1).UTF8String, pillsOf(3).UTF8String, pillsOf(6).UTF8String, pillsOf(2).UTF8String, pillsOf(4).UTF8String);
            CHECK(stateOf(capability(3, @"logbook.upload")) == 0 && [capability(3, @"logbook.import").toolTip hasPrefix:@"Import from QRZ.com Logbook downloads"] &&
                      [capability(2, @"logbook.upload").toolTip containsString:@"TQSL"],
                  "ready, each saying where ADIF Lint does it (LoTW's upload is TQSL's: %s)", capability(2, @"logbook.upload").toolTip.UTF8String);
            // The services added with the catalog: what each does in this version, or that it signs in only for now.
            auto pillsOfId = [&](NSString *ident) {
                NSMutableArray *names = [NSMutableArray array];
                NSView *box = accountRow(sw, [@"settings.account." stringByAppendingString:ident]).box;
                NSView *row = box ? viewWithIdentifier(box, @"account.capabilities") : nil;
                for (NSView *v in row.subviews)
                    [names addObject:[v respondsToSelector:@selector(title)] && [v valueForKey:@"title"] ? (NSString *)[v valueForKey:@"title"]
                                                                                                         : ((NSTextField *)v).stringValue];
                return [names componentsJoinedByString:@" "];
            };
            CHECK([pillsOfId(@"clubsota") isEqualToString:@"Upload Awards Spots Spotting"] && [pillsOfId(@"hrdlog") isEqualToString:@"Upload Spotting"] &&
                      [pillsOfId(@"openhamclock") isEqualToString:@"Map"] && [pillsOfId(@"wavelog") isEqualToString:@"Upload"] &&
                      [pillsOfId(@"eqsl-info") isEqualToString:@"Upload Download Awards"] && [pillsOfId(@"dxqso") isEqualToString:@"Upload Download"] &&
                      [pillsOfId(@"qrzcq-log") isEqualToString:@"Upload"] &&
                      [pillsOfId(@"qrzcq") isEqualToString:@"Sign-in only in this version of ADIF Lint"],
                  "new services' pills: ClubsOTA %s; HRDLog.net %s; OpenHamClock %s; eQSL.info %s; DxQSO %s; QRZCQ Logbook %s; QRZCQ %s",
                  pillsOfId(@"clubsota").UTF8String, pillsOfId(@"hrdlog").UTF8String, pillsOfId(@"openhamclock").UTF8String,
                  pillsOfId(@"eqsl-info").UTF8String, pillsOfId(@"dxqso").UTF8String, pillsOfId(@"qrzcq-log").UTF8String, pillsOfId(@"qrzcq").UTF8String);
            // Their sign-in tests, from test data: each says what its service answered.
            auto testSignIn = [&](NSString *ident) -> std::string {
                SettingsRow row = accountRow(sw, [@"settings.account." stringByAppendingString:ident]);
                openAccount(row);
                [findButton(row.box, @"Test Sign-In") performClick:nil];
                for (int i = 0; i < 40 && [row.pill.stringValue isEqualToString:@"Signing in..."]; ++i) pump(0.05);
                return std::string(row.pill.stringValue.UTF8String ?: "") + ": " + (row.pill.toolTip.UTF8String ?: "");
            };
            std::string club = testSignIn(@"clubsota"), info = testSignIn(@"eqsl-info"), dx = testSignIn(@"dxqso"), cq = testSignIn(@"qrzcq"),
                        ohc = testSignIn(@"openhamclock"), wl = testSignIn(@"wavelog");
            CHECK(club == "Signed in: ClubsOTA accepted the token (TEST)." && info == "Signed in: eQSL.info accepted the key (TEST)." &&
                      dx == "Signed in: DxQSO accepted the vendor and station tokens." && cq.find("Signed in: Signed in. QRZCQ subscription until") == 0 &&
                      ohc == "Signed in: OpenHamClock answered (test data)." && wl == "Signed in: Wavelog accepted the key; it can add QSOs.",
                  "Test Sign-In: %s | %s | %s | %s | %s | %s", club.c_str(), info.c_str(), dx.c_str(), cq.c_str(), ohc.c_str(), wl.c_str());
            // DxQSO needs its vendor token: switched off, the station token's test says so.
            NSSwitch *vendorOn = (NSSwitch *)viewWithIdentifier(accountRow(sw, @"settings.account.dxqso-vendor").box, @"account.switch");
            [vendorOn performClick:nil];
            std::string noVendor = testSignIn(@"dxqso");
            [vendorOn performClick:nil];
            CHECK(noVendor.find("Sign-in failed: Add the DxQSO vendor token first") == 0, "DxQSO without its vendor token: %s", noVendor.c_str());
            // Club Log: one token, tested with a read (GET /me/usage), and nothing else needed for its Upload.
            std::string clublogSaid = testSignIn(@"clublog");
            CHECK(clublogSaid == "Signed in: Club Log accepted the token (test data)." && stateOf(capability(4, @"logbook.upload")) == 0,
                  "Club Log's token test, and its Upload ready on its own: %s", clublogSaid.c_str());
            // The spot sources say what they do too: Spothole and PSKReporter always there; ClubsOTA and HRDLog.net with their
            // accounts (spotting); Configure only where a source has settings; no DX cluster node until one is added.
            NSView *spotting = viewWithIdentifier(sw.contentView, @"settings.spots.capability.clubsota.spotting");
            CHECK(spotting && [spotting.toolTip containsString:@"Spot when logging"] &&
                      viewWithIdentifier(sw.contentView, @"settings.spots.capability.spothole.spots") &&
                      viewWithIdentifier(sw.contentView, @"settings.spots.capability.psk.reports") &&
                      viewWithIdentifier(sw.contentView, @"settings.spots.capability.clubsota.spots") &&
                      viewWithIdentifier(sw.contentView, @"settings.spots.capability.hrdlog.spotting") &&
                      viewWithIdentifier(sw.contentView, @"settings.spots.chevron.spothole") &&
                      viewWithIdentifier(sw.contentView, @"settings.spots.chevron.psk") &&
                      viewWithIdentifier(sw.contentView, @"settings.spots.account.hrdlog") &&
                      ((NSSwitch *)viewWithIdentifier(sw.contentView, @"settings.spots.spothole")).controlSize == NSControlSizeMini &&
                      !viewWithIdentifier(sw.contentView, @"settings.spots.card.node.c1"),
                  "Spot Sources: Spothole's Spots, PSKReporter's Reports, ClubsOTA's Spots and Spotting, HRDLog.net's Spotting (%s)",
                  spotting.toolTip.UTF8String);
            snapshot(sw, "settings-accounts");
            [sw.contentView layoutSubtreeIfNeeded];
            CHECK(overlaps(sw.contentView) == 0, "Settings controls do not overlap (%d overlaps)", overlaps(sw.contentView));
            // The list scrolls when the screen is short: the last card's Remove can be scrolled into view.
            SettingsRow last = settingsRow(sw, 9);
            openAccount(last);
            NSButton *lastRemove = last.box ? findButton(last.box, @"Remove") : nil;
            [lastRemove scrollRectToVisible:lastRemove.bounds];
            [sw.contentView layoutSubtreeIfNeeded];
            NSRect lastRect = visibleInWindow(lastRemove);
            NSMutableArray *scrolls = [NSMutableArray array];
            collect(sw.contentView, NSScrollView.class, scrolls);
            CHECK(lastRemove && NSHeight(lastRect) > 0 && NSMaxY(lastRect) <= NSHeight(sw.contentView.bounds) && NSMinY(lastRect) >= 0,
                  "the last section's Remove scrolls into the window (rect=%.1f,%.1f %.1fx%.1f, content=%.1f, doc=%.1f)",
                  lastRect.origin.x, lastRect.origin.y, lastRect.size.width, lastRect.size.height,
                  NSHeight(sw.contentView.bounds), NSHeight(((NSScrollView *)scrolls.firstObject).documentView.bounds));
            [((NSScrollView *)scrolls.firstObject).documentView scrollPoint:NSZeroPoint];
            snapshot(sw, "settings");
            CHECK([qrz.user.stringValue isEqualToString:@"TEST"] && qrz.secret.stringValue.length == 0 &&
                      [qrz.secret.placeholderString hasPrefix:@"Saved (type to replace)"],
                  "saved username shown, saved password never shown");
            CHECK([qrz.pill.stringValue isEqualToString:@"Saved"], "a saved account's pill says Saved: %s", qrz.pill.stringValue.UTF8String);
            // Off keeps the credential and says so, and Look up moves on to the next callbook; On brings both back.
            NSSwitch *qrzOn = (NSSwitch *)viewWithIdentifier(qrz.box, @"account.switch");
            [qrzOn performClick:nil];
            CHECK([qrz.pill.stringValue isEqualToString:@"Off"] && [accountsOrder() hasPrefix:@"qrz-xml(off) hamqth"] && lookupShown(1) && !lookupShown(0) &&
                      stateOf(capability(0, @"callbook.lookup")) == 3,
                  "switched off: the pill says Off, its Lookup is off too, the file keeps it, and Look up uses HamQTH: %s", qrz.pill.stringValue.UTF8String);
            [qrzOn performClick:nil];
            CHECK([qrz.pill.stringValue isEqualToString:@"Saved"] && lookupShown(0), "switched on again: %s", qrz.pill.stringValue.UTF8String);
            openAccount(qrz);
            [findButton(qrz.box, @"Remove") performClick:nil];
            CHECK(!accountRow(sw, @"settings.account.qrz-xml").box && ![accountsOrder() containsString:@"qrz-xml"] && lookupShown(1),
                  "removed: its card leaves the list and the file, and Look up moves on to HamQTH");

            // Without an account, Find Data says where to add one.
            choose(0);
            [findData performClick:nil];
            pump(0.05);
            CHECK([labelWithLines(ew.contentView, 3) containsString:@"No QRZ.com account yet. Add one in Settings"],
                  "no account: %s", labelWithLines(ew.contentView, 3).UTF8String);

            sw = settingsWindow();
            [sw makeKeyAndOrderFront:nil];
            // Add: a sheet of the services that can be set up, as cards: those with no account, and those with one for each logbook.
            NSButton *add = (NSButton *)viewWithIdentifier(sw.contentView, @"settings.accounts.add");
            [add performClick:nil];
            pump(0.1);
            NSWindow *sheet = sw.attachedSheet;
            auto addRow = [&](NSString *ident) -> NSButton * {
                return sw.attachedSheet ? (NSButton *)viewWithIdentifier(sw.attachedSheet.contentView, [@"accounts.add." stringByAppendingString:ident]) : nil;
            };
            CHECK(sheet && [sheet.identifier isEqualToString:@"settings.accounts.add.window"] && addRow(@"qrz-xml") && addRow(@"lotw") &&
                      addRow(@"qrz-logbook") && !addRow(@"clublog") && !addRow(@"hrdlog") && !addRow(@"tqsl"),
                  "Add opens a sheet offering the removed QRZ.com, and the logs of QRZ.com Logbook and LoTW, not the set-up ones");
            if (sheet) {
                [sheet.contentView layoutSubtreeIfNeeded];
                snapshot(sheet, "accounts-add");
                CHECK(overlaps(sheet.contentView) == 0, "Add Account does not overlap (%d)", overlaps(sheet.contentView));
            }
            NSSearchField *search = sheet ? (NSSearchField *)viewWithIdentifier(sheet.contentView, @"settings.accounts.add.search") : nil;
            search.stringValue = @"logbook";
            [search sendAction:search.action to:search.target];
            CHECK(addRow(@"qrz-xml").hidden && !addRow(@"qrz-logbook").hidden &&
                      viewWithIdentifier(sheet.contentView, @"settings.accounts.add.group.callbook").hidden,
                  "the search leaves the services that match, and hides a group left empty");
            search.stringValue = @"";
            [search sendAction:search.action to:search.target];
            [addRow(@"qrz-xml") performClick:nil];
            pump(0.1);
            SettingsRow fresh = accountRow(sheet, @"settings.account.qrz-xml.new");
            CHECK(fresh.box && [fresh.pill.stringValue isEqualToString:@"Not signed in"] && [fresh.title.stringValue isEqualToString:@"QRZ.com"],
                  "a service chosen: its credentials, in the sheet: %s", fresh.pill.stringValue.UTF8String);
            if (sheet) snapshot(sheet, "accounts-new");
            NSButton *saveNew = fresh.box ? findButton(fresh.box, @"Add Account") : nil;
            CHECK(saveNew && !saveNew.enabled, "Add Account stays off until a sign-in works");
            fresh.user.stringValue = @"KW9D";
            fresh.secret.stringValue = @"not-a-real-password";
            [findButton(fresh.box, @"Test Sign-In") performClick:nil];
            pump(0.1);
            CHECK([fresh.pill.stringValue isEqualToString:@"Signed in"] && [fresh.pill.toolTip hasPrefix:@"Signed in. QRZ.com XML subscription until"] &&
                      saveNew.enabled,
                  "test sign-in: the pill follows, its detail in the tooltip, and Add Account is on: %s", fresh.pill.stringValue.UTF8String);
            {
                NSString *ini = iniText();
                NSRange held = [ini rangeOfString:@"qrzRefusedUntil="];
                CHECK(held.location == NSNotFound || NSMaxRange(held) >= ini.length || !isdigit([ini characterAtIndex:NSMaxRange(held)]),
                      "a QRZ.com sign-in that works ends the wait after Connection refused");
            }
            [saveNew performClick:nil];
            pump(0.3);
            SettingsRow qrzAgain = settingsRow(sw, 0);
            CHECK(!sw.attachedSheet && qrzAgain.box && [qrzAgain.pill.stringValue isEqualToString:@"Signed in"] && qrzAgain.secret.stringValue.length == 0 &&
                      [accountsOrder() hasSuffix:@"openhamclock wavelog qrzcq-log qrz-xml"] && list.arrangedSubviews.lastObject == qrzAgain.box,
                  "added after the sign-in: the sheet closes, the account at the end of the list, password cleared: %s",
                  qrzAgain.pill.stringValue.UTF8String);
            CHECK(lookupShown(1) && !lookupShown(0), "at the end, QRZ.com is not Look up's: HamQTH, above it, still is");

            // Dragged by its heading to the top: lifted, the cards make room, and dropped there it is Look up's. The events go
            // through the window, as a real drag's do (the window sends them on to the view the press was in).
            if (qrzAgain.box) {
                NSRect was = sw.frame;
                [sw setFrame:NSMakeRect(NSMinX(was), NSMinY(was), NSWidth(was), 1700) display:NO];  // every card in view: no scrolling
                [sw makeKeyAndOrderFront:nil];
                [sw.contentView layoutSubtreeIfNeeded];
                auto mouse = [&](NSEventType type, NSPoint p) {
                    return [NSEvent mouseEventWithType:type location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                                          windowNumber:sw.windowNumber context:nil eventNumber:0 clickCount:1 pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
                };
                // A press on a card's title, then moves toward the top of `target` until `card` is first (or `steps` run out), and a release.
                auto drag = [&](NSView *card, NSView *target, bool *lifted, bool *gap, bool *followed) {
                    NSView *title = viewWithIdentifier(card, @"account.title");
                    NSRect t = [title convertRect:title.bounds toView:nil];
                    NSPoint p = NSMakePoint(NSMidX(t), NSMidY(t));
                    [sw sendEvent:mouse(NSEventTypeLeftMouseDown, p)];
                    for (int i = 0; i < 60 && list.arrangedSubviews.firstObject != card; ++i) {
                        NSRect top = [target convertRect:target.bounds toView:nil];
                        p.y = MIN(p.y + 24, NSMaxY(top) + 8);  // up toward the target's top edge (window coordinates rise upward)
                        [sw sendEvent:mouse(NSEventTypeLeftMouseDragged, p)];
                        if (lifted) *lifted |= viewWithIdentifier(list, @"settings.accounts.dragging") != nil;
                        if (gap) *gap |= [[card valueForKey:@"placeholder"] boolValue];
                        pump(0.02);
                    }
                    if (followed) *followed = lookupShown(0) && !lookupShown(1);
                    [sw sendEvent:mouse(NSEventTypeLeftMouseUp, p)];
                    pump(0.4);
                };
                bool lifted = false, gap = false, pillFollowed = false;
                drag(qrzAgain.box, list.arrangedSubviews.firstObject, &lifted, &gap, &pillFollowed);
                CHECK(lifted && gap && pillFollowed && list.arrangedSubviews.firstObject == qrzAgain.box &&
                          [accountsOrder() hasPrefix:@"qrz-xml hamqth"] && !viewWithIdentifier(list, @"settings.accounts.dragging") &&
                          ![[qrzAgain.box valueForKey:@"placeholder"] boolValue] && lookupShown(0) && !lookupShown(1) &&
                          ![iniText() containsString:@"lookupDefault"],
                      "dragged to the top: key window (%d), lifted (%d), its place a gap (%d), the pill following (%d), dropped first and Look up's: %s",
                      sw.isKeyWindow, lifted, gap, pillFollowed, accountsOrder().UTF8String);
                // After a drop the list works as before: a click on a heading opens its card, and another card can be dragged.
                NSView *hamqthBox = settingsRow(sw, 1).box;
                [qrzAgain.box scrollRectToVisible:qrzAgain.box.bounds];  // the top of the list, should the drop have left it scrolled down
                [hamqthBox scrollRectToVisible:hamqthBox.bounds];
                [sw.contentView layoutSubtreeIfNeeded];
                pump(0.05);
                NSView *hamqthBody = viewWithIdentifier(hamqthBox, @"account.body");
                NSView *hamqthTitle = viewWithIdentifier(hamqthBox, @"account.title");
                NSRect ht = [hamqthTitle convertRect:hamqthTitle.bounds toView:nil];
                bool wasOpen = !hamqthBody.hidden;
                [sw sendEvent:mouse(NSEventTypeLeftMouseDown, NSMakePoint(NSMidX(ht), NSMidY(ht)))];
                [sw sendEvent:mouse(NSEventTypeLeftMouseUp, NSMakePoint(NSMidX(ht), NSMidY(ht)))];
                pump(0.1);
                bool clicked = !hamqthBody.hidden != wasOpen;  // opened (or closed) by the click
                if (!wasOpen && !hamqthBody.hidden) [(NSButton *)viewWithIdentifier(hamqthBox, @"account.chevron") performClick:nil];
                drag(hamqthBox, qrzAgain.box, nullptr, nullptr, nullptr);
                bool second = list.arrangedSubviews.firstObject == hamqthBox && [accountsOrder() hasPrefix:@"hamqth qrz-xml"];
                drag(qrzAgain.box, hamqthBox, nullptr, nullptr, nullptr);  // and back, as the tests after expect
                CHECK(clicked && second && list.arrangedSubviews.firstObject == qrzAgain.box && [accountsOrder() hasPrefix:@"qrz-xml hamqth"] &&
                          !viewWithIdentifier(list, @"settings.accounts.dragging"),
                      "after a drop, a click opens a card (%d) and cards drag again (%d): %s", clicked, second, accountsOrder().UTF8String);
                [sw setFrame:was display:NO];
                [sw.contentView layoutSubtreeIfNeeded];
            }

            SettingsRow lotwNow = settingsRow(sw, 2);
            openAccount(lotwNow);
            [findButton(lotwNow.box, @"Test Sign-In") performClick:nil];
            pump(0.1);
            CHECK([lotwNow.pill.stringValue isEqualToString:@"Signed in"] && [lotwNow.pill.toolTip hasPrefix:@"LoTW accepted the login"],
                  "LoTW test: %s", lotwNow.pill.toolTip.UTF8String);

            // A second QRZ.com Logbook key is for one log: its callsign is asked for, and Add Account waits for it.
            [add performClick:nil];
            pump(0.1);
            [addRow(@"qrz-logbook") performClick:nil];
            pump(0.1);
            sheet = sw.attachedSheet;
            SettingsRow logKey = accountRow(sheet, @"settings.account.qrz-logbook.new");
            NSView *logRow = viewWithIdentifier(logKey.box, @"account.logrow");
            CHECK(logKey.box && logRow && !logRow.hidden, "a second QRZ.com Logbook key asks for its log's callsign");
            logKey.secret.stringValue = @"not-a-real-key";
            [findButton(logKey.box, @"Test Sign-In") performClick:nil];
            pump(0.1);
            [findButton(logKey.box, @"Add Account") performClick:nil];
            pump(0.05);
            SettingsRow logKeyNow = accountRow(sheet, @"settings.account.qrz-logbook.new");
            CHECK([logKeyNow.pill.stringValue isEqualToString:@"Not saved"] && [logKeyNow.pill.toolTip isEqualToString:@"Enter the callsign of the log this key is for."],
                  "no callsign, no save: %s", logKeyNow.pill.toolTip.UTF8String);
            ((NSTextField *)viewWithIdentifier(logKeyNow.box, @"account.log")).stringValue = @"w1aw";
            [findButton(logKeyNow.box, @"Add Account") performClick:nil];
            pump(0.3);
            SettingsRow w1aw = accountRow(sw, @"settings.account.qrz-logbook.W1AW");
            CHECK(!sw.attachedSheet && w1aw.box && [w1aw.pill.stringValue isEqualToString:@"Saved"] && [accountsOrder() hasSuffix:@"qrz-logbook:W1AW"],
                  "listed as the log W1AW's account: %s", w1aw.pill.stringValue.UTF8String);

            // The heading's menu moves a card a step, and the list keeps the order.
            NSString *firstId = ((NSView *)list.arrangedSubviews[0]).identifier;
            NSString *secondId = ((NSView *)list.arrangedSubviews[1]).identifier;
            NSMutableArray *handles = [NSMutableArray array];
            collect(viewWithIdentifier(list, firstId), NSClassFromString(@"ADIFCardGrip"), handles);
            [handles.firstObject performSelector:@selector(moveDown:) withObject:nil];
            pump(0.3);
            CHECK([((NSView *)list.arrangedSubviews[0]).identifier isEqualToString:secondId] &&
                      [((NSView *)list.arrangedSubviews[1]).identifier isEqualToString:firstId] && [accountsOrder() hasPrefix:@"hamqth qrz-xml"],
                  "Move Down: %s steps down below %s", firstId.UTF8String, secondId.UTF8String);
            [handles.firstObject performSelector:@selector(moveUp:) withObject:nil];
            pump(0.3);
            CHECK([((NSView *)list.arrangedSubviews[0]).identifier isEqualToString:firstId] && [accountsOrder() hasPrefix:@"qrz-xml hamqth"],
                  "Move Up: %s is first again", firstId.UTF8String);
            closeSettings();

            // With the account back, lookups work again.
            choose(0);
            [findData performClick:nil];
            waitForStatus(ew, @"Found", 3);
            // AA7BQ's record has its fields since the first run, so only the others are looked up.
            CHECK([labelWithLines(ew.contentView, 3) containsString:@"Found 0 of 3 calls (3 not found)"] &&
                      [labelWithLines(ew.contentView, 3) containsString:@"1 record already had these fields"],
                  "lookups after saving: %s", labelWithLines(ew.contentView, 3).UTF8String);
            [ew orderOut:nil];
        }
        }  // if (ew)

        // ── Log tools ──
        {
            NSString *outDir = [tmp stringByAppendingPathComponent:@"out"];
            [[NSFileManager defaultManager] createDirectoryAtPath:outDir withIntermediateDirectories:YES attributes:nil error:nil];
            setenv("ADIFLINT_TEST_SAVE_DIR", outDir.UTF8String, 1);
            setenv("ADIFLINT_TEST_FOLDER", outDir.UTF8String, 1);
            auto spec = [](const char *name, const std::string &v) { return "<" + std::string(name) + ":" + std::to_string(v.size()) + ">" + v + " "; };
            auto rec = [&](const char *call, const char *time) {
                return spec("CALL", call) + spec("QSO_DATE", "20261006") + spec("TIME_ON", time) + spec("BAND", "20m") +
                       spec("MODE", "SSB") + spec("STATION_CALLSIGN", "KW9D") + spec("MY_SIG", "POTA") +
                       spec("MY_SIG_INFO", "US-7929") + "<EOR>\n";
            };
            // An activation logged out of order, with K1AC twice.
            H.doc = "log\n<ADIF_VER:5>3.1.7\n<EOH>\n" + rec("K1AA", "2210") + rec("K1AB", "2200") + rec("K1AC", "2205") +
                    rec("K1AC", "2206") + rec("K1AD", "2215") + rec("K1AE", "2220") + rec("K1AF", "2225") + rec("K1AG", "2230") +
                    rec("K1AH", "2235") + rec("K1AI", "2238") + rec("K1AJ", "2240");
            H.path = "/tmp/US-7929.adi";
            H.pos = 0;
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.5);
            auto tableRows = [](NSTableView *t) { return t ? [t.dataSource numberOfRowsInTableView:t] : -1; };
            auto status = [](NSWindow *w) { return std::string(labelWithLines(w.contentView, 4).UTF8String); };

            // Log Table: every record, filter, sort, click to show it in the editor.
            run("Log Table...");
            NSWindow *tw = windowTitled(@"Log Table");
            NSTableView *t = tw ? findTable(tw.contentView) : nil;
            CHECK(t && tableRows(t) == 11, "Log Table lists 11 records (%ld)", (long)tableRows(t));
            if (t) {
                CHECK([t.tableColumns[0].title isEqualToString:@"#"] && [t.tableColumns[1].title isEqualToString:@"QSO_DATE"] &&
                          [t.tableColumns[3].title isEqualToString:@"CALL"],
                      "columns: #, QSO_DATE, TIME_ON, CALL...");
                NSMutableArray *searches = [NSMutableArray array];
                collect(tw.contentView, NSSearchField.class, searches);
                NSSearchField *sf = searches.firstObject;
                sf.stringValue = @"k1ac";
                [sf sendAction:sf.action to:sf.target];
                CHECK(tableRows(t) == 2, "filter K1AC: 2 rows (%ld)", (long)tableRows(t));
                sf.stringValue = @"";
                [sf sendAction:sf.action to:sf.target];
                t.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"2" ascending:YES] ];
                CHECK([cell(t, 0, @"2") isEqualToString:@"22:00"] && [cell(t, 0, @"3") isEqualToString:@"K1AB"],
                      "sorted by TIME_ON: %s", cell(t, 0, @"3").UTF8String);
                [t selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
                CHECK(H.pos == (intptr_t)H.doc.find("<CALL:4>K1AB"), "selecting a row moves the caret to its record");
                [tw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(tw.contentView) == 0, "Log Table controls do not overlap (%d)", overlaps(tw.contentView));
                snapshot(tw, "log-table");
                // Typing elsewhere must not pull the caret to the selected row, and the selection
                // stays on its record when another record is added above it.
                std::string savedDoc = H.doc;
                H.pos = 3;
                H.doc += "\n";
                notify(SCN_MODIFIED, 0, (intptr_t)H.doc.size() - 1, SC_MOD_INSERTTEXT);
                pump(1.2);
                CHECK(H.pos == 3, "a re-check leaves the caret where you typed (%ld)", (long)H.pos);
                size_t firstRec = H.doc.find("<EOH>\n") + 6;
                H.doc.insert(firstRec, "<CALL:4>W0NE <QSO_DATE:8>20261005 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <EOR>\n");
                notify(SCN_MODIFIED, 0, (intptr_t)firstRec, SC_MOD_INSERTTEXT);
                pump(1.2);
                CHECK([cell(t, t.selectedRow, @"3") isEqualToString:@"K1AB"] && H.pos == 3,
                      "the selection stays on K1AB (%s), caret unmoved", cell(t, t.selectedRow, @"3").UTF8String);
                H.doc = savedDoc;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
                pump(1.0);
            }

            // Summary.
            run("Log Summary...");
            NSWindow *sw2 = windowTitled(@"Log Summary");
            NSMutableArray *tvs = [NSMutableArray array];
            if (sw2) collect(sw2.contentView, NSTextView.class, tvs);
            NSString *report = ((NSTextView *)tvs.firstObject).string;
            CHECK([report containsString:@"Records               11"] && [report containsString:@"Parks on the Air"] &&
                      [report containsString:@"US-7929"],
                  "summary report:\n%s", report.UTF8String);
            if (sw2) {
                CHECK(overlaps(sw2.contentView) == 0, "Summary controls do not overlap");
                snapshot(sw2, "summary");
                // Charts: the same numbers drawn; Export PNG saves them; Text again.
                NSSegmentedControl *viewSwitch = (NSSegmentedControl *)viewWithIdentifier(sw2.contentView, @"summary.view");
                viewSwitch.selectedSegment = 1;
                [viewSwitch sendAction:viewSwitch.action to:viewSwitch.target];
                pump(0.2);
                [sw2.contentView layoutSubtreeIfNeeded];
                NSView *charts = viewWithIdentifier(sw2.contentView, @"summary.charts");
                NSString *spoken = charts.accessibilityLabel;
                NSButton *exportPng = findButton(sw2.contentView, @"Export PNG...");
                CHECK(charts && charts.window == sw2 && NSHeight(charts.frame) > 600 && [spoken hasPrefix:@"Charts of 11 QSOs"] &&
                          [spoken containsString:@"Most on "] && exportPng && !exportPng.hidden,
                      "Log Summary's charts: %.0f points tall; \"%s\"", NSHeight(charts.frame), spoken.UTF8String);
                snapshot(sw2, "summary-charts");
                [exportPng performClick:nil];
                NSString *png = @"";
                for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:outDir error:nil])
                    if ([f hasSuffix:@" summary.png"]) png = [outDir stringByAppendingPathComponent:f];
                NSImage *saved = [[NSImage alloc] initWithContentsOfFile:png];
                CHECK(saved && saved.size.height > 600, "Export PNG saves the charts (%s, %.0f high)", png.lastPathComponent.UTF8String, saved.size.height);
                viewSwitch.selectedSegment = 0;
                [viewSwitch sendAction:viewSwitch.action to:viewSwitch.target];
                CHECK(exportPng.hidden && [tvs.firstObject window] == sw2, "Text again: the report, no Export PNG");
            }

            // Activation Tracker: 10 unique QSOs (the repeat doesn't count).
            run("Activation Tracker...");
            NSWindow *aw = windowTitled(@"Activation Tracker");
            NSTableView *at = aw ? findTable(aw.contentView) : nil;
            CHECK(at && tableRows(at) == 1, "one park-day");
            if (at) {
                CHECK([cell(at, 0, @"3") isEqualToString:@"10"] && [cell(at, 0, @"4") isEqualToString:@"done"] &&
                          [cell(at, 0, @"6") isEqualToString:@"1"],
                      "10 QSOs, activated, 1 duplicate: %s %s %s", cell(at, 0, @"3").UTF8String, cell(at, 0, @"4").UTF8String,
                      cell(at, 0, @"6").UTF8String);
                CHECK([labelWithLines(aw.contentView, 2) containsString:@"US-7929 on 2026-10-06: 10 QSOs, activated"],
                      "headline: %s", labelWithLines(aw.contentView, 2).UTF8String);
                [aw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(aw.contentView) == 0, "Tracker controls do not overlap (%d)", overlaps(aw.contentView));
                snapshot(aw, "activation-tracker");
            }

            // Sort by date and time: one undo step.
            int undo = H.undoActions;
            run("Sort & Organize...");
            NSWindow *sow = windowTitled(@"Sort and Organize");
            NSButton *fieldsBox = sow ? findButton(sow.contentView, @"Put the fields of every record in this order:") : nil;
            if (fieldsBox.state == NSControlStateValueOn) [fieldsBox performClick:nil];
            [findButton(sow.contentView, @"Date and Time") performClick:nil];
            [findButton(sow.contentView, @"Apply") performClick:nil];
            pump(0.3);
            CHECK(sow && H.doc.find("K1AB") < H.doc.find("K1AC") && H.doc.find("K1AC") < H.doc.find("K1AA") && H.undoActions == undo + 1,
                  "sorted by the Date and Time preset:\n%s", H.doc.c_str());
            [sow orderOut:nil];
            pump(0.4);
            CHECK(tableRows(t) == 11 && [cell(t, 0, @"0") isEqualToString:@"1"], "Log Table followed the edit");

            // Remove Duplicates.
            run("Remove Duplicates...");
            NSWindow *dw = windowTitled(@"Remove Duplicates");
            NSTableView *dt = dw ? findTable(dw.contentView) : nil;
            CHECK(dt && tableRows(dt) == 1, "one duplicate set");
            NSButton *removeButton = dw ? findButton(dw.contentView, @"Remove 1 Record") : nil;
            CHECK(removeButton != nil, "Remove 1 Record button");
            if (dw) {
                [dw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(dw.contentView) == 0, "Duplicates controls do not overlap (%d)", overlaps(dw.contentView));
                snapshot(dw, "duplicates");
            }
            [removeButton performClick:nil];
            size_t first = H.doc.find("<CALL:4>K1AC");
            CHECK(first != std::string::npos && H.doc.find("<CALL:4>K1AC", first + 1) == std::string::npos &&
                      H.doc.find("<TIME_ON:4>2206") == std::string::npos,
                  "the later K1AC is gone");
            CHECK(status(dw).find("Removed 1 duplicate record") == 0, "status: %s", status(dw).c_str());

            // Bulk Edit: add MY_STATE to every record.
            run("Bulk Edit...");
            NSWindow *bw = windowTitled(@"Bulk Edit");
            CHECK(bw != nil, "Bulk Edit window");
            if (bw) {
                NSMutableArray *combos = [NSMutableArray array], *fields = [NSMutableArray array];
                collect(bw.contentView, NSComboBox.class, combos);
                collect(bw.contentView, NSTextField.class, fields);
                NSTextField *value = nil;
                NSMutableArray<NSTextField *> *shiftFields = [NSMutableArray array];
                for (NSTextField *f in fields) {
                    if ([f.placeholderString isEqualToString:@"new value"]) value = f;
                    if ([f.placeholderString isEqualToString:@"0"]) [shiftFields addObject:f];
                }
                ((NSComboBox *)combos[0]).stringValue = @"my_state";
                value.stringValue = @"KS";
                [findButton(bw.contentView, @"Preview") performClick:nil];
                NSTableView *bt = findTable(bw.contentView);
                CHECK(tableRows(bt) == 10, "10 changes previewed (%ld): %s", (long)tableRows(bt), status(bw).c_str());
                CHECK(status(bw).find("10 changes in 10 records. No new problems") == 0, "preview status: %s", status(bw).c_str());
                [bw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(bw.contentView) == 0, "Bulk Edit controls do not overlap (%d)", overlaps(bw.contentView));
                snapshot(bw, "bulk-edit");
                undo = H.undoActions;
                [findButton(bw.contentView, @"Apply 10 Changes") performClick:nil];
                size_t n = 0;
                for (size_t p = H.doc.find("<MY_STATE:2>KS <EOR>"); p != std::string::npos; p = H.doc.find("<MY_STATE:2>KS <EOR>", p + 1)) ++n;
                CHECK(n == 10 && H.undoActions == undo + 1, "MY_STATE added to 10 records in one undo step (%zu)", n);
                CHECK(status(bw).find("Applied 10 changes to 10 records") == 0, "applied: %s", status(bw).c_str());

                // Time Shift: the same window, 30 minutes later.
                run("Shift QSO Times...");
                CHECK([bw.title isEqualToString:@"Time Shift"], "titled Time Shift");
                NSPopUpButton *convert = nil;
                NSMutableArray *pops = [NSMutableArray array];
                collect(bw.contentView, NSPopUpButton.class, pops);
                for (NSPopUpButton *pb in pops)
                    if ([pb indexOfItemWithTitle:@"By a fixed amount"] >= 0) convert = pb;
                NSComboBox *zone = nil;
                for (NSComboBox *c in combos)
                    if ([c.placeholderString isEqualToString:@"e.g. America/Chicago"]) zone = c;
                CHECK(convert && zone && [convert.titleOfSelectedItem isEqualToString:@"From local time to UTC"] &&
                          zone.stringValue.length > 0,
                      "Time Shift opens on local time to UTC, with a zone filled in");
                auto choose = [&](NSString *title) {
                    [convert selectItemWithTitle:title];
                    [convert sendAction:convert.action to:convert.target];
                };
                auto shiftOnce = [&](NSString *mode) {
                    choose(mode);
                    [findButton(bw.contentView, @"Preview") performClick:nil];
                    NSButton *ap = findButton(bw.contentView, @"Apply 10 Changes");
                    if (!ap) ap = findButton(bw.contentView, @"Apply 20 Changes");
                    [ap performClick:nil];
                };
                // Local (Central) time to UTC and back: CDT is UTC-5 in October.
                zone.stringValue = @"America/Chicago";
                [zone sendAction:zone.action to:zone.target];
                choose(@"From local time to UTC");
                [bw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(bw.contentView) == 0, "Time Shift (zone) controls do not overlap (%d)", overlaps(bw.contentView));
                snapshot(bw, "time-shift-zone");
                shiftOnce(@"From local time to UTC");
                CHECK(H.doc.find("<CALL:4>K1AB <QSO_DATE:8>20261007 <TIME_ON:4>0300") != std::string::npos,
                      "22:00 CDT on 6 Oct is 03:00 UTC on 7 Oct:\n%s", H.doc.c_str());
                shiftOnce(@"From UTC to local time");
                CHECK(H.doc.find("<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>2200") != std::string::npos, "and back to local time");
                // A time the clocks skipped and one they repeated are listed and left alone.
                std::string saved = H.doc;
                H.doc += "<CALL:4>GAPP <QSO_DATE:8>20260308 <TIME_ON:4>0230 <BAND:3>20m <MODE:3>SSB <EOR>\n"
                         "<CALL:4>REPT <QSO_DATE:8>20261101 <TIME_ON:4>0130 <BAND:3>20m <MODE:3>SSB <EOR>\n";
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.5);
                choose(@"From local time to UTC");
                [findButton(bw.contentView, @"Preview") performClick:nil];
                CHECK(status(bw).find("(GAPP): 2026-03-08 02:30 didn't happen in America/Chicago (the clocks went forward)") !=
                              std::string::npos &&
                          status(bw).find("(REPT): 2026-11-01 01:30 happened twice in America/Chicago") != std::string::npos &&
                          status(bw).find("2 records skipped") != std::string::npos,
                      "DST gaps and repeats: %s", status(bw).c_str());
                H.doc = saved;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
                pump(0.5);
                choose(@"By a fixed amount");
                if (shiftFields.count == 3) shiftFields[2].stringValue = @"30";
                [findButton(bw.contentView, @"Preview") performClick:nil];
                CHECK(tableRows(bt) == 10, "10 TIME_ON changes (%ld): %s", (long)tableRows(bt), status(bw).c_str());
                snapshot(bw, "time-shift");
                [findButton(bw.contentView, @"Apply 10 Changes") performClick:nil];
                CHECK(H.doc.find("<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>2230") != std::string::npos &&
                          H.doc.find("<TIME_ON:4>2310") != std::string::npos,
                      "times moved 30 minutes:\n%s", H.doc.c_str());

                // Change case over a list of fields, the action chosen by its title.
                run("Bulk Edit...");
                NSPopUpButton *act = nil, *caseMenu = nil;
                for (NSPopUpButton *pb in pops) {
                    if ([pb indexOfItemWithTitle:@"Change case"] >= 0) act = pb;
                    if ([pb indexOfItemWithTitle:@"lower case"] >= 0) caseMenu = pb;
                }
                CHECK(act && caseMenu, "Change case and its Case popup exist");
                [act selectItemWithTitle:@"Change case"];
                [act sendAction:act.action to:act.target];
                [caseMenu selectItemWithTitle:@"lower case"];
                [caseMenu sendAction:caseMenu.action to:caseMenu.target];
                ((NSComboBox *)combos[0]).stringValue = @"my_state, CALL";
                [findButton(bw.contentView, @"Preview") performClick:nil];
                CHECK(tableRows(bt) == 20 && status(bw).find("20 changes in 10 records") == 0, "lower case for MY_STATE and CALL: %s",
                      status(bw).c_str());
                // Only where CALL is not one of K1AB, K1AC: 8 records.
                NSButton *useFilter = findButton(bw.contentView, @"Only where"), *notBox = findButton(bw.contentView, @"not");
                NSComboBox *filterField = nil;
                for (NSComboBox *c in combos)
                    if ([c.placeholderString isEqualToString:@"field"]) filterField = c;
                NSPopUpButton *op = nil;
                for (NSPopUpButton *pb in pops)
                    if ([pb indexOfItemWithTitle:@"is one of"] >= 0) op = pb;
                CHECK(useFilter && notBox && filterField && op && op.numberOfItems == 12, "Only where: not, and 12 operators");
                useFilter.state = NSControlStateValueOn;
                [useFilter sendAction:useFilter.action to:useFilter.target];
                notBox.state = NSControlStateValueOn;
                [notBox sendAction:notBox.action to:notBox.target];
                [op selectItemWithTitle:@"is one of"];
                [op sendAction:op.action to:op.target];
                filterField.stringValue = @"CALL";
                NSTextField *filterValue = nil;
                for (NSTextField *f in fields)
                    if ([f.placeholderString isEqualToString:@"A, B, C"]) filterValue = f;
                filterValue.stringValue = @"k1ab, K1AC";
                [findButton(bw.contentView, @"Preview") performClick:nil];
                CHECK(filterValue && tableRows(bt) == 16 && status(bw).find("16 changes in 8 records") == 0,
                      "not is one of: %s", status(bw).c_str());
                [bw.contentView layoutSubtreeIfNeeded];
                CHECK(!caseMenu.superview.hidden && overlaps(bw.contentView) == 0, "Change case controls show and do not overlap (%d)",
                      overlaps(bw.contentView));
                snapshot(bw, "bulk-case");
                [bw orderOut:nil];
            }

            // CSV export (the save dialog is replaced by ADIFLINT_TEST_SAVE_DIR).
            run("Export CSV...");
            NSString *csv = [NSString stringWithContentsOfFile:[outDir stringByAppendingPathComponent:@"US-7929.csv"]
                                                      encoding:NSUTF8StringEncoding
                                                         error:nil];
            CHECK([csv hasPrefix:@"QSO_DATE,TIME_ON,CALL,BAND,MODE"] && [csv containsString:@"\r\n20261006,2230,K1AB,20m,SSB"],
                  "CSV saved: %s", csv.UTF8String);

            // POTA export: one file named callsign@park-date.
            run("Export Activation Logs...");
            NSWindow *pw = windowTitled(@"Export Activation Logs");
            NSTableView *pt = pw ? findTable(pw.contentView) : nil;
            CHECK(pt && tableRows(pt) == 1 && [cell(pt, 0, @"0") isEqualToString:@"KW9D@US-7929-20261006.adi"], "POTA file: %s",
                  pt ? cell(pt, 0, @"0").UTF8String : "");
            if (pw) {
                [pw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(pw.contentView) == 0, "POTA export controls do not overlap (%d)", overlaps(pw.contentView));
                snapshot(pw, "pota-export");
                NSButton *save = findButton(pw.contentView, @"Save 1 File");
                [save performClick:nil];
                NSString *potaPath = [outDir stringByAppendingPathComponent:@"KW9D@US-7929-20261006.adi"];
                NSString *pf = [NSString stringWithContentsOfFile:potaPath encoding:NSUTF8StringEncoding error:nil];
                CHECK([pf containsString:@"<CALL:4>K1AB"] && [pf containsString:@"<MY_SIG_INFO:7>US-7929"], "POTA file written");
                CHECK(status(pw).find("Saved 1 file") == 0, "saved: %s", status(pw).c_str());
                [save performClick:nil];
                CHECK(status(pw).find("Already in the folder: KW9D@US-7929-20261006.adi") == 0, "asks before replacing: %s",
                      status(pw).c_str());
                [save performClick:nil];
                CHECK(status(pw).find("Saved 1 file") == 0, "replaced on the second press: %s", status(pw).c_str());
                [pw orderOut:nil];
            }

            // Compare and Merge Logs: one QSO in both (the other has a field this one lacks), one new.
            NSString *other = [tmp stringByAppendingPathComponent:@"other.adi"];
            std::string otherText = "other\n<ADIF_VER:5>3.1.7\n<EOH>\n" + spec("CALL", "K1AB") + spec("QSO_DATE", "20261006") +
                                    spec("TIME_ON", "223030") + spec("BAND", "20m") + spec("MODE", "SSB") +
                                    spec("APP_HARNESS_NOTE", "from the other log") + "<EOR>\n" + spec("CALL", "W2XY") +
                                    spec("QSO_DATE", "20261006") + spec("TIME_ON", "2233") + spec("BAND", "20m") + spec("MODE", "SSB") +
                                    "<EOR>\n";
            [@(otherText.c_str()) writeToFile:other atomically:YES encoding:NSUTF8StringEncoding error:nil];
            setenv("ADIFLINT_TEST_OPEN_FILE", other.UTF8String, 1);
            run("Compare and Merge Logs...");
            NSWindow *mw = windowTitled(@"Compare and Merge Logs");
            CHECK(mw != nil, "Compare and Merge Logs opens");
            if (mw) {
                [findButton(mw.contentView, @"Choose...") performClick:nil];
                NSTableView *mt = findTable(mw.contentView);
                NSInteger k1ab = -1, w2xy = -1;
                for (NSInteger row = 0; row < tableRows(mt); ++row) {
                    if ([cell(mt, row, @"2") isEqualToString:@"K1AB"]) k1ab = row;
                    if ([cell(mt, row, @"2") isEqualToString:@"W2XY"]) w2xy = row;
                }
                CHECK(k1ab >= 0 && w2xy >= 0 && [cell(mt, w2xy, @"7") isEqualToString:@"only in that log"] &&
                          [cell(mt, k1ab, @"7") containsString:@"APP_HARNESS_NOTE — | from the other log"],
                      "compare: K1AB differs (%s), W2XY only there", k1ab >= 0 ? cell(mt, k1ab, @"7").UTF8String : "");
                CHECK(status(mw).find("1 QSO only there") != std::string::npos && findButton(mw.contentView, @"Apply 2") != nil,
                      "compare status: %s", status(mw).c_str());
                [mw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(mw.contentView) == 0, "Compare controls do not overlap (%d)", overlaps(mw.contentView));
                snapshot(mw, "compare");
                int undoBefore = H.undoActions;
                [findButton(mw.contentView, @"Apply 2") performClick:nil];
                size_t w2 = H.doc.find("<CALL:4>W2XY");
                CHECK(w2 != std::string::npos && w2 > H.doc.find("<TIME_ON:4>2230") && w2 < H.doc.find("<TIME_ON:4>2235") &&
                          H.doc.find("<APP_HARNESS_NOTE:18>from the other log") != std::string::npos && H.undoActions == undoBefore + 1,
                      "W2XY added and sorted into place, K1AB's field copied, one undo step:\n%s", H.doc.c_str());
                CHECK(status(mw).find("From other.adi: added 1 QSO, updated 1 record, sorted by date and time") == 0, "compare status: %s",
                      status(mw).c_str());
                [mw orderOut:nil];
            }

            // Worked Before: index the output folder (it holds the POTA file).
            run("Worked Before...");
            NSWindow *ww = windowTitled(@"Worked Before");
            if (ww) {
                [findButton(ww.contentView, @"Choose...") performClick:nil];
                for (int i = 0; i < 60 && status(ww).find("Searched") == std::string::npos; ++i) pump(0.05);
                NSMutableArray *searches = [NSMutableArray array];
                collect(ww.contentView, NSSearchField.class, searches);
                NSSearchField *callField = searches.firstObject;
                callField.stringValue = @"VE3/K1AD/P";
                [callField sendAction:callField.action to:callField.target];
                NSTableView *wt = findTable(ww.contentView);
                CHECK(tableRows(wt) == 1 && [cell(wt, 0, @"0") isEqualToString:@"KW9D@US-7929-20261006.adi"],
                      "K1AD found in the exported log (%ld): %s", (long)tableRows(wt), status(ww).c_str());
                CHECK(status(ww).find("K1AD: 1 QSO in 1 other log; last 2026-10-06 22:45 on 20m SSB") == 0, "worked status: %s",
                      status(ww).c_str());
                [ww.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(ww.contentView) == 0, "Worked Before controls do not overlap (%d)", overlaps(ww.contentView));
                snapshot(ww, "worked-before");
                [ww orderOut:nil];
            }
            // ...and New QSO mentions it.
            run("New QSO...");
            NSWindow *qw2 = qsoWindow();
            if (qw2) {
                NSTextField *callField = qsoControl(qw2, @"CALL");
                callField.stringValue = @"K1AE";
                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:callField];
                pump(0.4);
                std::string facts = detailsFacts();
                CHECK(facts.find("Worked before: ") != std::string::npos && facts.find("1 QSO in 1 other log") != std::string::npos &&
                          ![summaryLabel(qw2.contentView).stringValue containsString:@"other log"],
                      "worked before among the lookup's facts (QSO Details), not in New QSO's summary: %s", facts.c_str());
                [qw2 orderOut:nil];
            }
            for (NSWindow *w in @[ tw ?: NSNull.null, sw2 ?: NSNull.null, aw ?: NSNull.null, dw ?: NSNull.null ])
                if ([w isKindOfClass:NSWindow.class]) [w orderOut:nil];
            unsetenv("ADIFLINT_TEST_SAVE_DIR");
            unsetenv("ADIFLINT_TEST_FOLDER");
            unsetenv("ADIFLINT_TEST_OPEN_FILE");
        }

        // ── POTA and WWFF spots ──
        {
            // New QSO with an SSB entry, so a CW spot must clear its SUBMODE.
            run("New QSO...");
            NSWindow *qw3 = qsoWindow();
            if (qw3) {
                qsoControl(qw3, @"MODE").stringValue = @"SSB";
                qsoControl(qw3, @"SUBMODE").stringValue = @"USB";
                [qw3.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(qw3.contentView) == 0, "New QSO does not overlap (%d)", overlaps(qw3.contentView));
            }

            // POTA spots (fixture): the malformed spot is dropped; one fills New QSO.
            run("Spots & Hunting...");
            NSWindow *spw = windowTitled(@"Activations & Spots");
            NSTableView *spt = spw ? findTable(spw.contentView) : nil;
            for (int i = 0; i < 40 && spt && [spt.dataSource numberOfRowsInTableView:spt] == 0; ++i) pump(0.05);
            CHECK(spt && [spt.dataSource numberOfRowsInTableView:spt] == 3, "3 usable spots (%ld)",
                  spt ? (long)[spt.dataSource numberOfRowsInTableView:spt] : -1L);
            if (spt) {
                NSInteger wg = -1;
                for (NSInteger r = 0; r < [spt.dataSource numberOfRowsInTableView:spt]; ++r)
                    if ([cell(spt, r, @"1") isEqualToString:@"WG0Y"]) wg = r;
                CHECK(wg >= 0 && [cell(spt, wg, @"4") isEqualToString:@"US-12593"] && [cell(spt, wg, @"2") isEqualToString:@"14059.1"],
                      "WG0Y spot row");
                [spw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(spw.contentView) == 0, "Spots controls do not overlap (%d)", overlaps(spw.contentView));
                snapshot(spw, "pota-spots");
                [spt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)wg] byExtendingSelection:NO];
                // A refresh that brings a newer spot keeps WG0Y selected (the rows move down one).
                NSString *more = [tmp stringByAppendingPathComponent:@"spots2"];
                [[NSFileManager defaultManager] createDirectoryAtPath:[more stringByAppendingPathComponent:@"pota"]
                                          withIntermediateDirectories:YES
                                                           attributes:nil
                                                                error:nil];
                NSMutableArray *list = [[NSJSONSerialization
                    JSONObjectWithData:[NSData dataWithContentsOfFile:[@(argv[2]) stringByAppendingPathComponent:@"pota/spots.json"]]
                               options:NSJSONReadingMutableContainers
                                 error:nil] mutableCopy];
                NSMutableDictionary *newer = [list[0] mutableCopy];
                newer[@"spotId"] = @99;
                newer[@"activator"] = @"N9NEW";
                newer[@"spotTime"] = @"2026-10-07T21:15:00";
                [list insertObject:newer atIndex:0];
                [[NSJSONSerialization dataWithJSONObject:list options:0 error:nil]
                    writeToFile:[more stringByAppendingPathComponent:@"pota/spots.json"]
                     atomically:YES];
                setenv("ADIFLINT_FAKE_LOOKUP_DIR", more.UTF8String, 1);
                [findButton(spw.contentView, @"Refresh") performClick:nil];
                pump(0.3);
                setenv("ADIFLINT_FAKE_LOOKUP_DIR", argv[2], 1);
                CHECK([spt.dataSource numberOfRowsInTableView:spt] == 4 && spt.selectedRow == wg + 1 &&
                          [cell(spt, spt.selectedRow, @"1") isEqualToString:@"WG0Y"],
                      "refresh keeps WG0Y selected (%ld)", (long)spt.selectedRow);
                [findButton(spw.contentView, @"Use in New QSO") performClick:nil];
                pump(0.3);
                NSWindow *qw4 = qsoWindow();
                CHECK(qw4 && [qsoControl(qw4, @"CALL").stringValue isEqualToString:@"WG0Y"] &&
                          [qsoControl(qw4, @"FREQ").stringValue isEqualToString:@"14.0591"] &&
                          [qsoControl(qw4, @"MODE").stringValue isEqualToString:@"CW"] &&
                          [qsoControl(qw4, @"SIG").stringValue isEqualToString:@"POTA"] &&
                          [qsoControl(qw4, @"SIG_INFO").stringValue isEqualToString:@"US-12593"],
                      "spot copied to New QSO, with SIG and SIG_INFO rows added");
                if (qw4) {
                    pump(0.8);  // the lookup line (country, the park's history) fills in after a pause
                    std::string spotInfo = detailsFacts();
                    CHECK(spotInfo.find("Country: UNITED STATES OF AMERICA") == 0 && spotInfo.find("Reference: US-12593: a new park!") != std::string::npos,
                          "a spot runs the lookup: %s", spotInfo.c_str());
                    snapshot(qw4, "new-qso-spot");
                }
                CHECK(qw4 && qsoControl(qw4, @"SUBMODE").stringValue.length == 0, "the spot's CW clears an earlier USB");
                if (qw4) {
                    // Park-to-park: the same activator at another park is a new contact, not a repeat.
                    [findButton(qw4.contentView, @"Log QSO") performClick:nil];
                    pump(0.2);
                    if (getenv("ADIFLINT_DEBUG")) {
                        std::printf("after Log QSO: %s\n", summaryLabel(qw4.contentView).stringValue.UTF8String);
                        NSGridView *grid = findGrid(qw4.contentView);
                        for (NSInteger gr = 0; gr < grid.numberOfRows; ++gr)
                            std::printf("  %s = [%s] %s\n", ((NSTextField *)[grid cellAtColumnIndex:0 rowIndex:gr].contentView).stringValue.UTF8String,
                                        ((NSTextField *)[grid cellAtColumnIndex:1 rowIndex:gr].contentView).stringValue.UTF8String,
                                        ((NSTextField *)[grid cellAtColumnIndex:2 rowIndex:gr].contentView).stringValue.UTF8String);
                    }
                    auto summaryFor = [&](NSString *park) {
                        qsoControl(qw4, @"CALL").stringValue = @"WG0Y";
                        qsoControl(qw4, @"SIG_INFO").stringValue = park;
                        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification
                                                                            object:qsoControl(qw4, @"CALL")];
                        pump(0.4);
                        return std::string(summaryLabel(qw4.contentView).stringValue.UTF8String);
                    };
                    std::string other = summaryFor(@"US-99999"), same = summaryFor(@"US-12593");
                    CHECK(other.find("already in this log") == std::string::npos, "another park is not a repeat: %s", other.c_str());
                    CHECK(same.find("already in this log") != std::string::npos, "the same park is: %s", same.c_str());
                    qsoControl(qw4, @"CALL").stringValue = @"";
                    qsoControl(qw4, @"SIG_INFO").stringValue = @"";
                }
                // Band filter.
                NSMutableArray *pops = [NSMutableArray array];
                collect(spw.contentView, NSPopUpButton.class, pops);
                NSPopUpButton *programPop = nil, *bandPop = nil;
                for (NSPopUpButton *pb in pops) {
                    if ([pb indexOfItemWithTitle:@"WWFF"] >= 0) programPop = pb;
                    if ([pb indexOfItemWithTitle:@"40m"] >= 0) bandPop = pb;
                }
                [bandPop selectItemWithTitle:@"40m"];
                [bandPop sendAction:bandPop.action to:bandPop.target];
                CHECK([spt.dataSource numberOfRowsInTableView:spt] == 1 && [cell(spt, 0, @"1") isEqualToString:@"K1AE"],
                      "40m filter: K1AE only");
                [bandPop selectItemAtIndex:0];
                [bandPop sendAction:bandPop.action to:bandPop.target];
                // The station just logged shows as worked today; a park not in any log is NEW.
                [findButton(spw.contentView, @"Refresh") performClick:nil];
                for (int i = 0; i < 40 && [spt.dataSource numberOfRowsInTableView:spt] < 3; ++i) pump(0.05);
                std::map<std::string, std::string> workedCol;
                for (NSInteger r = 0; r < [spt.dataSource numberOfRowsInTableView:spt]; ++r)
                    workedCol[cell(spt, r, @"1").UTF8String] = cell(spt, r, @"7").UTF8String;
                CHECK(workedCol["WG0Y"] == "today" && workedCol["K1AE"] == "NEW", "Worked column: WG0Y %s, K1AE %s",
                      workedCol["WG0Y"].c_str(), workedCol["K1AE"].c_str());
                // WWFF spots from spots.wwff.co (fixture).
                [programPop selectItemWithTitle:@"WWFF"];
                [programPop sendAction:programPop.action to:programPop.target];
                for (int i = 0; i < 40 && ![cell(spt, 0, @"4") hasSuffix:@"FF-5255"] && ![cell(spt, 0, @"4") hasSuffix:@"FF-0100"]; ++i)
                    pump(0.05);
                NSInteger k3 = -1;
                for (NSInteger r = 0; r < [spt.dataSource numberOfRowsInTableView:spt]; ++r)
                    if ([cell(spt, r, @"1") isEqualToString:@"K3MTO"]) k3 = r;
                CHECK([spt.dataSource numberOfRowsInTableView:spt] == 2 && k3 >= 0 && [cell(spt, k3, @"4") isEqualToString:@"KFF-5255"] &&
                          [cell(spt, k3, @"2") isEqualToString:@"14025"] && [cell(spt, k3, @"7") isEqualToString:@"NEW"],
                      "WWFF spots: %ld rows", (long)[spt.dataSource numberOfRowsInTableView:spt]);
                if (k3 >= 0) {
                    [spt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)k3] byExtendingSelection:NO];
                    [findButton(spw.contentView, @"Use in New QSO") performClick:nil];
                    pump(0.3);
                    NSWindow *qw5 = qsoWindow();
                    CHECK(qw5 && [qsoControl(qw5, @"CALL").stringValue isEqualToString:@"K3MTO"] &&
                              [qsoControl(qw5, @"FREQ").stringValue isEqualToString:@"14.025"] &&
                              [qsoControl(qw5, @"SIG").stringValue isEqualToString:@"WWFF"] &&
                              [qsoControl(qw5, @"SIG_INFO").stringValue isEqualToString:@"KFF-5255"],
                          "WWFF spot copied to New QSO");
                    pump(0.8);
                    std::string info = qw5 ? detailsFacts() : "";
                    CHECK(info.find("KFF-5255: a new reference!") != std::string::npos, "the reference's history: %s", info.c_str());
                    if (qw5) {
                        qsoControl(qw5, @"CALL").stringValue = @"";
                        qsoControl(qw5, @"SIG").stringValue = @"";
                        qsoControl(qw5, @"SIG_INFO").stringValue = @"";
                        [qw5 orderOut:nil];
                    }
                }
                // More programs, from Spothole (fixtures): its programs without SOTA, POTA or WWFF, and a program filter.
                [programPop selectItemWithTitle:@"More programs (Spothole)"];
                [programPop sendAction:programPop.action to:programPop.target];
                for (int i = 0; i < 40 && ![cell(spt, 0, @"6") isEqualToString:@"GMA"]; ++i) pump(0.05);
                NSInteger gma = -1;
                for (NSInteger r = 0; r < [spt.dataSource numberOfRowsInTableView:spt]; ++r)
                    if ([cell(spt, r, @"1") isEqualToString:@"DL1ABC/P"]) gma = r;
                CHECK([spt.dataSource numberOfRowsInTableView:spt] == 3 && gma >= 0 && [cell(spt, gma, @"2") isEqualToString:@"7032.5"] &&
                          [cell(spt, gma, @"4") isEqualToString:@"DA/NI-001"] && [cell(spt, gma, @"6") isEqualToString:@"GMA"] &&
                          [cell(spt, gma, @"7") isEqualToString:@"NEW"],
                      "Spothole spots: %ld rows", (long)[spt.dataSource numberOfRowsInTableView:spt]);
                NSMutableArray *pops2 = [NSMutableArray array];
                collect(spw.contentView, NSPopUpButton.class, pops2);
                NSPopUpButton *programs = nil;
                for (NSPopUpButton *pb in pops2)
                    if ([pb indexOfItemWithTitle:@"All programs"] >= 0) programs = pb;
                CHECK(programs && !programs.hidden && [programs indexOfItemWithTitle:@"WWBOTA"] >= 0 && [programs indexOfItemWithTitle:@"ZLOTA"] >= 0 &&
                          [programs indexOfItemWithTitle:@"SOTA"] < 0 && [programs indexOfItemWithTitle:@"POTA"] < 0 &&
                          [programs indexOfItemWithTitle:@"WWFF"] < 0 && [programs indexOfItemWithTitle:@"JOTA"] < 0,
                      "Spothole's programs: outdoor ones with references, never SOTA (%ld)", (long)programs.numberOfItems);
                [programs selectItemWithTitle:@"WWBOTA"];
                [programs sendAction:programs.action to:programs.target];
                CHECK([spt.dataSource numberOfRowsInTableView:spt] == 1 && [cell(spt, 0, @"1") isEqualToString:@"M1DDD/P"], "the program filter");
                [programs selectItemAtIndex:0];
                [programs sendAction:programs.action to:programs.target];
                CHECK([labelWithLines(spw.contentView, 4) containsString:@"from Spothole (spothole.app; refreshed every 2 minutes; SOTA left out)"],
                      "the status names Spothole: %s", labelWithLines(spw.contentView, 4).UTF8String);
                if (spw) {
                    [spw.contentView layoutSubtreeIfNeeded];
                    CHECK(overlaps(spw.contentView) == 0, "Spots with Spothole does not overlap");
                    snapshot(spw, "spots-spothole");
                }
                for (NSInteger r = 0; r < [spt.dataSource numberOfRowsInTableView:spt]; ++r)
                    if ([cell(spt, r, @"1") isEqualToString:@"DL1ABC/P"]) gma = r;
                if (gma >= 0) {
                    [spt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)gma] byExtendingSelection:NO];
                    [findButton(spw.contentView, @"Use in New QSO") performClick:nil];
                    pump(0.3);
                    NSWindow *qw6 = qsoWindow();
                    CHECK(qw6 && [qsoControl(qw6, @"CALL").stringValue isEqualToString:@"DL1ABC/P"] &&
                              [qsoControl(qw6, @"FREQ").stringValue isEqualToString:@"7.0325"] &&
                              [qsoControl(qw6, @"SIG").stringValue isEqualToString:@"GMA"] &&
                              [qsoControl(qw6, @"SIG_INFO").stringValue isEqualToString:@"DA/NI-001"],
                          "a GMA spot from Spothole copied to New QSO");
                    if (qw6) {
                        qsoControl(qw6, @"CALL").stringValue = @"";
                        qsoControl(qw6, @"SIG").stringValue = @"";
                        qsoControl(qw6, @"SIG_INFO").stringValue = @"";
                        [qw6 orderOut:nil];
                    }
                }
                // ClubsOTA's board (fixture): its own spots and POTA's, a QRT one left out; MHz shown as kHz, the club in the comments.
                [programPop selectItemWithTitle:@"ClubsOTA"];
                [programPop sendAction:programPop.action to:programPop.target];
                for (int i = 0; i < 40 && [spt.dataSource numberOfRowsInTableView:spt] != 2; ++i) pump(0.05);
                NSInteger club = -1, pota = -1;
                for (NSInteger r = 0; r < [spt.dataSource numberOfRowsInTableView:spt]; ++r) {
                    if ([cell(spt, r, @"1") isEqualToString:@"K9COT"]) club = r;
                    if ([cell(spt, r, @"1") isEqualToString:@"AA4SS"]) pota = r;
                }
                CHECK([spt.dataSource numberOfRowsInTableView:spt] == 2 && club >= 0 && pota >= 0 && [cell(spt, club, @"2") isEqualToString:@"7038.5"] &&
                          [cell(spt, club, @"4") isEqualToString:@"US-1234"] && [cell(spt, club, @"6") isEqualToString:@"US-WI · ClubsOTA"] &&
                          [cell(spt, club, @"9") isEqualToString:@"QRV for the club · club: Badger Parks Club"] &&
                          [cell(spt, pota, @"2") isEqualToString:@"14074"] && [cell(spt, pota, @"0") isEqualToString:@"16:48"] &&
                          [labelWithLines(spw.contentView, 4) containsString:@"from ClubsOTA's board"] &&
                          [labelWithLines(spw.contentView, 4) containsString:@"Parks on the Air®"] && [[NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil] containsString:@"spotsProgram=CLUBSOTA"],
                      "ClubsOTA spots: %ld rows; %s", (long)[spt.dataSource numberOfRowsInTableView:spt], labelWithLines(spw.contentView, 4).UTF8String);
                if (club >= 0) {
                    [spt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)club] byExtendingSelection:NO];
                    [findButton(spw.contentView, @"Use in New QSO") performClick:nil];
                    pump(0.3);
                    NSWindow *qw7 = qsoWindow();
                    CHECK(qw7 && [qsoControl(qw7, @"CALL").stringValue isEqualToString:@"K9COT"] && [qsoControl(qw7, @"FREQ").stringValue isEqualToString:@"7.0385"],
                          "a ClubsOTA spot copied to New QSO");
                    if (qw7) {
                        qsoControl(qw7, @"CALL").stringValue = @"";
                        qsoControl(qw7, @"SIG").stringValue = @"";
                        qsoControl(qw7, @"SIG_INFO").stringValue = @"";
                        qsoControl(qw7, @"POTA_REF").stringValue = @"";
                        [qw7 orderOut:nil];
                    }
                }
                if (spw) {
                    [spw.contentView layoutSubtreeIfNeeded];
                    snapshot(spw, "spots-clubsota");
                }
                [programPop selectItemWithTitle:@"POTA"];
                [programPop sendAction:programPop.action to:programPop.target];
                pump(0.2);
                [spw orderOut:nil];
                if (qw4) [qw4 orderOut:nil];
            }
        }

        // ── Uploads (test mode: no network; fake TQSL) ──
        {
            NSString *fake = @(argv[2]);
            NSString *logPath = [fake stringByAppendingPathComponent:@"uploads.log"];
            [[NSFileManager defaultManager] removeItemAtPath:logPath error:nil];
            [[NSFileManager defaultManager] removeItemAtPath:[fake stringByAppendingPathComponent:@"wrl"] error:nil];  // a failed run's answers
            auto uploadsLog = [&]() {
                return std::string(([NSString stringWithContentsOfFile:logPath encoding:NSUTF8StringEncoding error:nil] ?: @"").UTF8String);
            };
            auto count = [](const std::string &hay, const std::string &needle) {
                size_t n = 0;
                for (size_t p = hay.find(needle); p != std::string::npos; p = hay.find(needle, p + 1)) ++n;
                return n;
            };
            // One QSO the logbook already has, and one that can't be sent (no MODE).
            H.doc += "<CALL:4>DUPE <QSO_DATE:8>20261006 <TIME_ON:4>2315 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D <EOR>\n"
                     "<CALL:4>NOMO <QSO_DATE:8>20261006 <TIME_ON:4>2320 <BAND:3>20m <STATION_CALLSIGN:4>KW9D <EOR>\n";
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.5);
            size_t records = count(H.doc, "<EOR>");
            auto status = [](NSWindow *w) { return std::string(labelWithLines(w.contentView, 4).UTF8String); };
            auto waitDone = [&](NSWindow *w) {
                for (int i = 0; i < 200; ++i) {
                    std::string s = status(w);
                    if (s.find("Sending") == std::string::npos && s.find("is signing") == std::string::npos) break;
                    pump(0.05);
                }
            };

            // Settings lists the upload accounts.
            run("Settings...");
            NSWindow *setw = settingsWindow();
            if (setw) {
                openSettingsGroup(setw, @"settings.accounts");
                SettingsRow club = settingsRow(setw, 4);
                CHECK(club.title && [club.title.stringValue isEqualToString:@"Club Log"] &&
                          [labelContaining(club.box, @"Token") length] > 0 && !findButton(club.box, @"Test Sign-In").hidden,
                      "Club Log's card asks for a token, and can test it: %s", club.secret.placeholderString.UTF8String);
                NSView *eq = viewWithIdentifier(setw.contentView, @"settings.account.eqsl");
                NSButton *test = eq ? findButton(eq, @"Test Sign-In") : nil;
                CHECK(eq && test && test.hidden, "eQSL has no sign-in test button");
                NSView *ql = viewWithIdentifier(setw.contentView, @"settings.account.qrz-logbook");
                CHECK(ql && !findButton(ql, @"Test Sign-In").hidden, "QRZ Logbook key can be tested");
                SettingsRow hrd = settingsRow(setw, 9);
                CHECK(hrd.title && [hrd.title.stringValue isEqualToString:@"HRDLog.net"] && [hrd.user.placeholderString isEqualToString:@"Callsign"],
                      "HRDLog asks for a callsign and upload code");
                SettingsRow wrlRow = settingsRow(setw, 8);
                openAccount(wrlRow);
                NSButton *wtest = wrlRow.box ? findButton(wrlRow.box, @"Test Sign-In") : nil;
                [wtest performClick:nil];
                for (int i = 0; i < 40 && ![wrlRow.pill.toolTip containsString:@"accepted the key"]; ++i) pump(0.05);
                NSString *said = wrlRow.pill.toolTip ?: @"";
                CHECK(wtest && !wtest.hidden && [wrlRow.pill.stringValue isEqualToString:@"Signed in"] &&
                          [said containsString:@"World Radio League accepted the key (membership: premium). Uploads of up to 50000 QSOs a day. Uploads go to your default logbook."],
                      "the WRL key test: the pill says Signed in, its detail in the tooltip: %s", said.UTF8String);
                closeSettings();
            }

            // QRZ.com Logbook: lists what it would send; nothing goes until Upload.
            run("Upload to QRZ.com Logbook...");
            NSWindow *qz = windowTitled(@"Upload to QRZ.com Logbook");
            NSTableView *qt = qz ? findTable(qz.contentView) : nil;
            CHECK(qt && (size_t)[qt.dataSource numberOfRowsInTableView:qt] == records, "every record listed (%ld of %zu)",
                  qt ? (long)[qt.dataSource numberOfRowsInTableView:qt] : -1L, records);
            NSButton *send = qz ? findButton(qz.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) : nil;
            CHECK(send != nil && status(qz).find("Nothing is sent until you press Upload") != std::string::npos,
                  "Upload button counts the sendable QSOs: %s", status(qz).c_str());
            CHECK(uploadsLog().empty(), "nothing sent before Upload");
            if (qt) {
                [qz.contentView layoutSubtreeIfNeeded];
                NSButton *box = [qt viewAtColumn:0 row:0 makeIfNecessary:YES];
                [box performClick:nil];
                NSString *less = [NSString stringWithFormat:@"Upload %zu QSOs", records - 2];
                CHECK(findButton(qz.contentView, less) != nil, "the count follows the ticks");
                H.doc += "\n";
                notify(SCN_MODIFIED, 0, (intptr_t)H.doc.size() - 1, SC_MOD_INSERTTEXT);
                pump(1.2);
                CHECK(![qz.contentView isHidden] && findButton(qz.contentView, less) != nil && ![(NSButton *)[qt viewAtColumn:0 row:0 makeIfNecessary:YES] state],
                      "an unticked QSO stays unticked after an edit to the log");
                [findButton(qz.contentView, @"Tick All") performClick:nil];
                send = findButton(qz.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]);
            }
            if (qz) {
                [qz.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(qz.contentView) == 0, "Upload controls do not overlap (%d)", overlaps(qz.contentView));
                snapshot(qz, "upload-qrz");
            }
            [send performClick:nil];
            waitDone(qz);
            std::string log = uploadsLog();
            CHECK(count(log, "QRZ <CALL:") == records - 1 && log.find("QRZCOM_QSO_UPLOAD") == std::string::npos &&
                      log.find("<CALL:4>NOMO") == std::string::npos,
                  "one INSERT per QSO, no status fields, nothing for the record without MODE");
            CHECK(count(H.doc, "<QRZCOM_QSO_UPLOAD_STATUS:1>Y") == records - 1 && count(H.doc, "<QRZCOM_QSO_UPLOAD_DATE:8>" + utcDate()) == records - 1,
                  "status Y and today's date on the %zu sent (DUPE counts: already in the logbook)", records - 1);
            CHECK(status(qz).find("Sent " + std::to_string(records - 1) + " of " + std::to_string(records - 1)) == 0 &&
                      status(qz).find("one undo step") != std::string::npos,
                  "QRZ summary: %s", status(qz).c_str());
            if (qt) {
                bool dupeShown = false;
                for (NSInteger r = 0; r < [qt.dataSource numberOfRowsInTableView:qt]; ++r)
                    if ([cell(qt, r, @"1") isEqualToString:@"DUPE"]) dupeShown = [cell(qt, r, @"7") isEqualToString:@"already in the logbook"];
                CHECK(dupeShown, "the duplicate is reported as already in the logbook");
                snapshot(qz, "upload-qrz-done");
            }
            CHECK(!findButton(qz.contentView, @"Upload").enabled, "Upload is off after a run until Refresh");
            [findButton(qz.contentView, @"Refresh") performClick:nil];
            CHECK(status(qz).find("Nothing to send") == 0, "afterwards nothing is left to send: %s", status(qz).c_str());
            // Sending uploaded QSOs again replaces QRZ's copies.
            NSButton *listSent = nil;
            NSMutableArray *qboxes = [NSMutableArray array];
            collect(qz.contentView, NSButton.class, qboxes);
            for (NSButton *b in qboxes)
                if ([b.title isEqualToString:@"Also list QSOs already sent"]) listSent = b;
            [listSent performClick:nil];
            [findButton(qz.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
            waitDone(qz);
            CHECK(count(uploadsLog(), "QRZ REPLACE <CALL:") == records - 1, "re-sent with OPTION=REPLACE (%zu)",
                  count(uploadsLog(), "QRZ REPLACE <CALL:"));
            [listSent performClick:nil];
            // Editing an uploaded QSO by hand makes it M: modified since upload.
            size_t k1 = H.doc.find("<CALL:4>K1AB");
            size_t st = H.doc.find("<MY_STATE:2>KS", k1);
            H.doc.replace(st + 12, 2, "MO");
            notify(SCN_MODIFIED, 0, (intptr_t)st + 12, SC_MOD_INSERTTEXT | SC_PERFORMED_USER);
            pump(1.0);
            std::string k1rec = H.doc.substr(k1, H.doc.find("<EOR>", k1) - k1);
            CHECK(k1rec.find("<QRZCOM_QSO_UPLOAD_STATUS:1>M") != std::string::npos, "hand edit marks M:\n%s", k1rec.c_str());
            [qz orderOut:nil];

            // eQSL, with a QTH nickname.
            run("Upload to eQSL...");
            NSWindow *eq = windowTitled(@"Upload to eQSL");
            if (eq) {
                NSMutableArray *fields = [NSMutableArray array];
                collect(eq.contentView, NSTextField.class, fields);
                for (NSTextField *f in fields)
                    if ([f.placeholderString isEqualToString:@"optional"]) f.stringValue = @"PARK";
                [findButton(eq.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                waitDone(eq);
                log = uploadsLog();
                CHECK(count(log, "EQSL ") == records - 1 && count(log, "<APP_EQSL_QTH_NICKNAME:4>PARK <EOR>") == records - 1 &&
                          count(log, "<EOH>") >= records - 1,
                      "eQSL: one file per QSO with the nickname");
                CHECK(count(H.doc, "<EQSL_QSL_SENT:1>Y") == records - 1, "EQSL_QSL_SENT set: %s", status(eq).c_str());
                [eq orderOut:nil];
            }

            // Club Log: its REST API, one POST /qso/batch for these few, each QSO under the callsign chosen, each marked from
            // its own result.
            run("Upload to Club Log...");
            NSWindow *cl = windowTitled(@"Upload to Club Log");
            if (cl) {
                CHECK([labelContaining(cl.contentView, @"Club Log token saved") length] > 0, "the Club Log account line names the token");
                [findButton(cl.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                waitDone(cl);
                log = uploadsLog();
                CHECK(count(log, "CLUBLOG {\"qsos\":[") == 1 && count(log, "{\"call\":\"KW9D\",\"adif\":") == records - 1,
                      "Club Log: one batch, every QSO under KW9D");
                CHECK(count(H.doc, "<CLUBLOG_QSO_UPLOAD_STATUS:1>Y") == records - 1 &&
                          status(cl).find("Club Log took " + std::to_string(records - 2) + " and already had 1.") == 0,  // DUPE: had it
                      "Club Log status: %s", status(cl).c_str());
                snapshot(cl, "upload-clublog");
                [cl orderOut:nil];
            }

            // World Radio League: start an import, send the file to its address, ask until it is done.
            run("Upload to World Radio League...");
            NSWindow *wl = windowTitled(@"Upload to World Radio League");
            auto waitWrl = [&](NSWindow *w) {  // its steps say "..." until the run is over
                for (int i = 0; i < 200 && (status(w).empty() || status(w).rfind("...") == status(w).size() - 3); ++i) pump(0.05);
            };
            if (wl) {
                CHECK([labelContaining(wl.contentView, @"World Radio League API key saved") containsString:@"default logbook"],
                      "the WRL account line");
                [findButton(wl.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                waitWrl(wl);
                log = uploadsLog();
                CHECK(count(log, "WRL START {\"programId\":\"ADIF Lint\"}") == 1 && count(log, "WRL PUT https://storage.example.test/upload") == 1 &&
                          count(log, "<CALL:") >= records - 1,
                      "WRL: one import started and its file sent");
                std::string want = "World Radio League imported " + std::to_string(records - 2) + " of " + std::to_string(records - 1) +
                                   " QSOs; 1 was already there.";
                CHECK(count(H.doc, "<APP_ADIFLINT_WRL_QSO_UPLOAD_STATUS:1>Y") == records - 1 &&
                          count(H.doc, "<APP_ADIFLINT_WRL_QSO_UPLOAD_DATE:8>" + utcDate()) == records - 1 && status(wl).find(want) == 0,
                      "WRL status: %s", status(wl).c_str());
                [wl.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(wl.contentView) == 0, "WRL controls do not overlap");
                snapshot(wl, "upload-wrl");
                // One import at a time: a second gets 409 CONFLICT, and nothing is marked.
                NSString *wrlDir = [fake stringByAppendingPathComponent:@"wrl"];
                [[NSFileManager defaultManager] createDirectoryAtPath:wrlDir withIntermediateDirectories:YES attributes:nil error:nil];
                [@"HTTP 409\n\n{\"data\":null,\"meta\":null,\"error\":{\"code\":\"CONFLICT\",\"message\":\"An ADIF import is already running for this account.\"}}"
                    writeToFile:[wrlDir stringByAppendingPathComponent:@"start.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
                NSButton *listSentW = nil;
                NSMutableArray *wboxes = [NSMutableArray array];
                collect(wl.contentView, NSButton.class, wboxes);
                for (NSButton *b in wboxes)
                    if ([b.title isEqualToString:@"Also list QSOs already sent"]) listSentW = b;
                [listSentW performClick:nil];
                std::string beforeW = H.doc;
                [findButton(wl.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                waitWrl(wl);
                CHECK(H.doc == beforeW && status(wl).find("Another import is running") == 0 && status(wl).find("It says: An ADIF import is already running") != std::string::npos,
                      "WRL conflict: %s", status(wl).c_str());
                // A rejected file: its reason, nothing marked.
                [[NSFileManager defaultManager] removeItemAtPath:[wrlDir stringByAppendingPathComponent:@"start.txt"] error:nil];
                [@"{\"data\":{\"id\":\"8d2f4b1a-3c5e-4f60-9a7b-1c2d3e4f5a6b\",\"status\":\"rejected\",\"errorCode\":\"IMPORT_QUOTA_EXHAUSTED\"},\"meta\":null,\"error\":null}"
                    writeToFile:[wrlDir stringByAppendingPathComponent:@"import.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
                [findButton(wl.contentView, @"Refresh") performClick:nil];
                [findButton(wl.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                waitWrl(wl);
                CHECK(H.doc == beforeW && status(wl).find("World Radio League refused the file (today's import allowance is used up") == 0,
                      "WRL rejected: %s", status(wl).c_str());
                [[NSFileManager defaultManager] removeItemAtPath:wrlDir error:nil];
                [listSentW performClick:nil];
                [wl orderOut:nil];
            }

            // HRDLog.net and HamQTH: one QSO per request; the duplicate counts as already in the log.
            run("Upload to HRDLog.net...");
            NSWindow *hr = windowTitled(@"Upload to HRDLog.net");
            if (hr) {
                [findButton(hr.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                waitDone(hr);
                log = uploadsLog();
                CHECK(count(log, "HRDLOG <CALL:") == records - 1 && count(H.doc, "<HRDLOG_QSO_UPLOAD_STATUS:1>Y") == records - 1 &&
                          status(hr).find("Sent " + std::to_string(records - 1) + " of " + std::to_string(records - 1) + " to HRDLog.net") == 0,
                      "HRDLog: %s", status(hr).c_str());
                [hr orderOut:nil];
            }
            run("Upload to HamQTH...");
            NSWindow *hq = windowTitled(@"Upload to HamQTH");
            if (hq) {
                [findButton(hq.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                waitDone(hq);
                log = uploadsLog();
                CHECK(count(log, "HAMQTH POST {") == records - 1 && count(log, "HAMQTH POST {\"callsign\":\"KW9D\",\"qso\":{\"call\":\"K1AB\"") == 1 &&
                          log.find("\"original\"") == std::string::npos &&
                          count(H.doc, "<HAMQTH_QSO_UPLOAD_STATUS:1>Y") == records - 1,
                      "HamQTH: %s", status(hq).c_str());
                [hq.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(hq.contentView) == 0, "HamQTH controls do not overlap");
                snapshot(hq, "upload-hamqth");
                // An edit makes both M; the next upload replaces their copies.
                size_t k2 = H.doc.find("<CALL:4>K1AB");
                size_t v = H.doc.find("<MY_STATE:2>", k2) + 12;
                H.doc.replace(v, 2, H.doc.substr(v, 2) == "KS" ? "MO" : "KS");
                notify(SCN_MODIFIED, 0, (intptr_t)v, SC_MOD_INSERTTEXT | SC_PERFORMED_USER);
                pump(1.0);
                std::string w2 = H.doc.substr(k2, H.doc.find("<EOR>", k2) - k2);
                CHECK(w2.find("<HRDLOG_QSO_UPLOAD_STATUS:1>M") != std::string::npos && w2.find("<HAMQTH_QSO_UPLOAD_STATUS:1>M") != std::string::npos,
                      "an edit marks HRDLog and HamQTH M:\n%s", w2.c_str());
                [findButton(hq.contentView, @"Refresh") performClick:nil];
                [findButton(hq.contentView, @"Upload 1 QSO") performClick:nil];
                waitDone(hq);
                CHECK(count(uploadsLog(), "HAMQTH PUT {") == 1 && uploadsLog().find(",\"original\":{\"call\":\"K1AB\"") != std::string::npos &&
                          status(hq).find("Sent 1 of 1") == 0,
                      "HamQTH replaces the changed QSO: %s", status(hq).c_str());
                [hq orderOut:nil];
                run("Upload to HRDLog.net...");
                if (NSWindow *hr2 = windowTitled(@"Upload to HRDLog.net")) {
                    [findButton(hr2.contentView, @"Refresh") performClick:nil];
                    [findButton(hr2.contentView, @"Upload 1 QSO") performClick:nil];
                    waitDone(hr2);
                    CHECK(count(uploadsLog(), "HRDLOG UPDATE <CALL:4>K1AB <QSO_DATE:8>") == 1, "HRDLog updates the changed QSO: %s", status(hr2).c_str());
                    [hr2 orderOut:nil];
                }
            }

            // eQSL.info: one import, duplicates skipped (it counts them, so all are marked).
            run("Upload to eQSL.info...");
            if (NSWindow *ew = windowTitled(@"Upload to eQSL.info")) {
                [findButton(ew.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                waitDone(ew);
                CHECK(count(uploadsLog(), "EQSLINFO IMPORT ") == 1 && count(H.doc, "<APP_ADIFLINT_EQSLINFO_QSO_UPLOAD_STATUS:1>Y") == records - 1 &&
                          status(ew).find("eQSL.info imported ") == 0 && uploadsLog().find("APP_ADIFLINT_EQSLINFO") == std::string::npos,
                      "eQSL.info: %s", status(ew).c_str());
                [ew.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(ew.contentView) == 0, "eQSL.info upload controls do not overlap");
                [ew orderOut:nil];
            }
            // Wavelog: its station locations offered (the active one chosen), then one QSO at a time; the duplicate counts as there.
            run("Upload to Wavelog...");
            if (NSWindow *ww = windowTitled(@"Upload to Wavelog")) {
                NSPopUpButton *station = (NSPopUpButton *)viewWithIdentifier(ww.contentView, @"wavelog.station");
                for (int i = 0; i < 40 && station.numberOfItems < 2; ++i) pump(0.05);
                CHECK(station.numberOfItems == 2 && [station.titleOfSelectedItem isEqualToString:@"Home (TEST)"] && station.enabled,
                      "Wavelog's station locations: %ld, %s", (long)station.numberOfItems, station.titleOfSelectedItem.UTF8String);
                [findButton(ww.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                waitDone(ww);
                CHECK(count(uploadsLog(), "WAVELOG QSO station=1 <CALL:") == records - 1 && count(H.doc, "<APP_ADIFLINT_WAVELOG_QSO_UPLOAD_STATUS:1>Y") == records - 1 &&
                          status(ww).find("Sent " + std::to_string(records - 1) + " of " + std::to_string(records - 1) + " to Wavelog") == 0 &&
                          uploadsLog().find("wl") == std::string::npos,
                      "Wavelog: %s", status(ww).c_str());
                [ww.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(ww.contentView) == 0, "Wavelog upload controls do not overlap");
                snapshot(ww, "upload-wavelog");
                [ww orderOut:nil];
            }
            // DxQSO: the QSOs as one ADIF file, each marked by the result DxQSO gives for it (inserted, or updated: it had it).
            {
                std::string kept = H.doc;
                run("Upload to DxQSO...");
                if (NSWindow *dw = windowTitled(@"Upload to DxQSO")) {
                    [findButton(dw.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                    waitDone(dw);
                    std::string dl = uploadsLog();
                    CHECK(count(dl, "DXQSO UPLOAD ") == 1 && count(H.doc, "<APP_ADIFLINT_DXQSO_QSO_UPLOAD_STATUS:1>Y") == records - 1 &&
                              status(dw).find("DxQSO added " + std::to_string(records - 2) + " and updated 1 it already had.") == 0 &&
                              dl.find("APP_ADIFLINT_DXQSO") == std::string::npos,
                          "DxQSO: %s", status(dw).c_str());
                    [dw.contentView layoutSubtreeIfNeeded];
                    CHECK(overlaps(dw.contentView) == 0, "DxQSO upload controls do not overlap");
                    [dw orderOut:nil];
                }
                // QRZCQ (alpha): one file, queued; a second upload within the minute waits, as QRZCQ asks.
                H.doc = kept;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.3);
                run("Upload to QRZCQ...");
                if (NSWindow *qw = windowTitled(@"Upload to QRZCQ")) {
                    [findButton(qw.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                    waitDone(qw);
                    std::string ql = uploadsLog();
                    CHECK(count(ql, "QRZCQ LOGUPLOAD call=TEST ") == 1 && ql.find("\"key\"") == std::string::npos &&
                              count(H.doc, "<APP_ADIFLINT_QRZCQ_QSO_UPLOAD_STATUS:1>Y") == records - 1 &&
                              status(qw).find("QRZCQ queued the " + std::to_string(records - 1) + " QSOs (DATA_QUEUED)") == 0 &&
                              labelContaining(qw.contentView, @"alpha"),
                          "QRZCQ: %s", status(qw).c_str());
                    H.doc = kept;
                    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                    pump(1.0);  // the window's own re-listing after the edit, done before Refresh
                    [findButton(qw.contentView, @"Refresh") performClick:nil];
                    [findButton(qw.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                    pump(0.2);
                    CHECK(count(uploadsLog(), "QRZCQ LOGUPLOAD") == 1 && status(qw).find("QRZCQ asks for no more than one upload a minute") == 0,
                          "QRZCQ: once a minute (%s)", status(qw).c_str());
                    [qw.contentView layoutSubtreeIfNeeded];
                    CHECK(overlaps(qw.contentView) == 0, "QRZCQ upload controls do not overlap");
                    snapshot(qw, "upload-qrzcq");
                    [qw orderOut:nil];
                }
                H.doc = kept;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.3);
            }
            // ClubsOTA: only the QSOs from parks activated, as one log per park (a two-fer in both).
            {
                std::string kept = H.doc;
                H.doc = "parks\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                        "<CALL:4>K1AB <QSO_DATE:8>20261107 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <MY_POTA_REF:7>US-1234 <EOR>\n"
                        "<CALL:4>K1AC <QSO_DATE:8>20261107 <TIME_ON:4>1201 <BAND:3>20m <MODE:2>CW <MY_POTA_REF:15>US-1234,US-5678 <EOR>\n"
                        "<CALL:4>K1AD <QSO_DATE:8>20261107 <TIME_ON:4>1202 <BAND:3>20m <MODE:2>CW <EOR>\n";
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.4);
                run("Upload to ClubsOTA...");
                if (NSWindow *cw = windowTitled(@"Upload to ClubsOTA")) {
                    [findButton(cw.contentView, @"Refresh") performClick:nil];
                    NSTableView *ct = findTable(cw.contentView);
                    CHECK(ct && [ct.dataSource numberOfRowsInTableView:ct] == 2, "ClubsOTA lists the 2 park QSOs");
                    [findButton(cw.contentView, @"Upload 2 QSOs") performClick:nil];
                    for (int i = 0; i < 60 && status(cw).find("Sent 2 park logs") != 0; ++i) pump(0.05);
                    std::string cl = uploadsLog();
                    CHECK(count(cl, "CLUBSOTA LOG {\"adif\":") == 2 && cl.find("\"park_reference\":\"US-1234\"}") != std::string::npos &&
                              cl.find("\"park_reference\":\"US-5678\"}") != std::string::npos &&
                              count(H.doc, "<APP_ADIFLINT_CLUBSOTA_QSO_UPLOAD_STATUS:1>Y") == 2 && status(cw).find("Sent 2 park logs to ClubsOTA (2 QSOs taken).") == 0 &&
                              status(cw).find("2026-12-07") != std::string::npos,
                          "ClubsOTA: %s", status(cw).c_str());
                    [cw.contentView layoutSubtreeIfNeeded];
                    CHECK(overlaps(cw.contentView) == 0, "ClubsOTA upload controls do not overlap");
                    [cw orderOut:nil];
                }
                H.doc = kept;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.3);
            }

            // LoTW through a stand-in TQSL that records its arguments.
            NSString *script = [tmp stringByAppendingPathComponent:@"tqsl"];
            NSString *argsFile = [tmp stringByAppendingPathComponent:@"tqsl-args.txt"];
            NSString *body = [NSString stringWithFormat:@"#!/bin/sh\nfor a in \"$@\"; do echo \"$a\"; done > '%@'\n"
                                                        @"echo 'Signed and uploaded' >&2\nexit ${FAKE_TQSL_EXIT:-0}\n", argsFile];
            [body writeToFile:script atomically:YES encoding:NSUTF8StringEncoding error:nil];
            chmod(script.fileSystemRepresentation, 0755);
            setenv("ADIFLINT_TEST_OPEN_FILE", script.UTF8String, 1);
            run("Upload to LoTW (TQSL)...");
            NSWindow *lw = windowTitled(@"Upload to LoTW (TQSL)");
            if (lw) {
                [findButton(lw.contentView, @"Choose...") performClick:nil];
                NSMutableArray *combos = [NSMutableArray array];
                collect(lw.contentView, NSComboBox.class, combos);
                ((NSComboBox *)combos.firstObject).stringValue = @"Home QTH";
                [lw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(lw.contentView) == 0, "LoTW controls do not overlap (%d)", overlaps(lw.contentView));
                snapshot(lw, "upload-lotw");
                [findButton(lw.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                waitDone(lw);
                NSString *args = [NSString stringWithContentsOfFile:argsFile encoding:NSUTF8StringEncoding error:nil];
                CHECK([args hasPrefix:@"-x\n-d\n-u\n-a\ncompliant\n-l\nHome QTH\n"] && [args containsString:@"adiflint-lotw-"],
                      "TQSL arguments:\n%s", args.UTF8String);
                CHECK([args containsString:@"\n-p\ntest\n"], "the saved certificate password goes to TQSL with -p");
                CHECK(count(H.doc, "<LOTW_QSL_SENT:1>Y") == records - 1 && status(lw).find("TQSL: all QSOs were signed and uploaded") == 0,
                      "LoTW: %s", status(lw).c_str());
                // Exit 9 (some ignored): nothing is marked, and TQSL's report is shown.
                setenv("FAKE_TQSL_EXIT", "9", 1);
                NSButton *again = nil;
                NSMutableArray *boxes = [NSMutableArray array];
                collect(lw.contentView, NSButton.class, boxes);
                for (NSButton *b in boxes)
                    if ([b.title isEqualToString:@"Also list QSOs already sent"]) again = b;
                [again performClick:nil];
                std::string before = H.doc;
                [findButton(lw.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                waitDone(lw);
                CHECK(H.doc == before && status(lw).find("some QSOs were uploaded") != std::string::npos &&
                          status(lw).find("Signed and uploaded") != std::string::npos,
                      "exit 9 marks nothing: %s", status(lw).c_str());
                unsetenv("FAKE_TQSL_EXIT");
                // A TQSL that never finishes is stopped after the time limit.
                NSString *slow = [tmp stringByAppendingPathComponent:@"tqsl-slow"];
                [@"#!/bin/sh\nexec sleep 30\n" writeToFile:slow atomically:YES encoding:NSUTF8StringEncoding error:nil];
                chmod(slow.fileSystemRepresentation, 0755);
                setenv("ADIFLINT_TEST_OPEN_FILE", slow.UTF8String, 1);
                [findButton(lw.contentView, @"Choose...") performClick:nil];
                setenv("ADIFLINT_TEST_TQSL_SECONDS", "1", 1);
                [findButton(lw.contentView, [NSString stringWithFormat:@"Upload %zu QSOs", records - 1]) performClick:nil];
                for (int i = 0; i < 80 && status(lw).find("did not finish") == std::string::npos; ++i) pump(0.1);
                CHECK(status(lw).find("did not finish within 1 seconds, so it was stopped") != std::string::npos,
                      "TQSL time limit: %s", status(lw).c_str());
                unsetenv("ADIFLINT_TEST_TQSL_SECONDS");

                // Pre-flight: QSOs whose station fields disagree with the Station Location, as TQSL compares them.
                [[NSFileManager defaultManager] createDirectoryAtPath:tqslDir withIntermediateDirectories:YES attributes:nil error:nil];
                [@"<StationDataFile>\n  <StationData name=\"Home QTH\">\n    <CALL>KW9D</CALL>\n    <DXCC>291</DXCC>\n"
                 @"    <GRIDSQUARE>EN52wa</GRIDSQUARE>\n    <US_STATE>IL</US_STATE>\n  </StationData>\n"
                 @"  <StationData name=\"Portable\">\n    <CALL>KW9D</CALL>\n    <DXCC>291</DXCC>\n    <GRIDSQUARE>EN61</GRIDSQUARE>\n"
                 @"    <US_STATE>IL</US_STATE>\n  </StationData>\n</StationDataFile>\n"
                    writeToFile:[tqslDir stringByAppendingPathComponent:@"station_data"]
                     atomically:YES
                       encoding:NSUTF8StringEncoding
                          error:nil];
                std::string savedDoc = H.doc;
                auto spec = [](const char *name, const std::string &v) {
                    return "<" + std::string(name) + ":" + std::to_string(v.size()) + ">" + v + " ";
                };
                H.doc = "pre\n<ADIF_VER:5>3.1.7\n<EOH>\n" + spec("CALL", "K1AA") + spec("QSO_DATE", "20261009") + spec("TIME_ON", "1200") +
                        spec("BAND", "20m") + spec("MODE", "CW") + spec("STATION_CALLSIGN", "KW9D") + spec("MY_GRIDSQUARE", "EN52") +
                        spec("MY_STATE", "IL") + "<EOR>\n" + spec("CALL", "K2BB") + spec("QSO_DATE", "20261009") + spec("TIME_ON", "1210") +
                        spec("BAND", "20m") + spec("MODE", "CW") + spec("STATION_CALLSIGN", "KW9D") + spec("MY_GRIDSQUARE", "EN61") +
                        "<EOR>\n" + spec("CALL", "K3CC") + spec("QSO_DATE", "20261009") + spec("TIME_ON", "1220") + spec("BAND", "20m") +
                        spec("MODE", "CW") + spec("STATION_CALLSIGN", "KW9D") + spec("MY_STATE", "WI") + "<EOR>\n";
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.3);
                NSMutableArray *combos2 = [NSMutableArray array];
                collect(lw.contentView, NSComboBox.class, combos2);
                NSComboBox *loc = combos2.firstObject;
                loc.stringValue = @"Home QTH";
                [loc sendAction:loc.action to:loc.target];
                CHECK([loc.objectValues containsObject:@"Portable"], "the Station Locations come from station_data");
                NSTableView *lt2 = findTable(lw.contentView);
                std::string rowsText;
                for (NSInteger row = 0; row < [lt2.dataSource numberOfRowsInTableView:lt2]; ++row)
                    rowsText += std::string(cell(lt2, row, @"1").UTF8String) + ": " + cell(lt2, row, @"6").UTF8String + "\n";
                CHECK(rowsText == "K1AA: \nK2BB: can't send: TQSL would refuse it: MY_GRIDSQUARE EN61 (the location: EN52wa); it "
                                  "matches Portable\nK3CC: can't send: TQSL would refuse it: MY_STATE WI (the location: IL)\n" &&
                          findButton(lw.contentView, @"Upload 1 QSO") != nil &&
                          status(lw).find("2 QSOs disagree with the Station Location Home QTH") != std::string::npos,
                      "LoTW pre-flight:\n%s%s", rowsText.c_str(), status(lw).c_str());
                loc.stringValue = @"Nowhere";
                [loc sendAction:loc.action to:loc.target];
                CHECK(status(lw).find("TQSL has no Station Location named Nowhere (2 locations in") != std::string::npos,
                      "an unknown location: %s", status(lw).c_str());
                // A certificate callsign (TQSL's -c): offered from certs/user and the locations' calls, checked in place
                // of the location's CALL, and passed to TQSL.
                [[NSFileManager defaultManager] createDirectoryAtPath:[tqslDir stringByAppendingPathComponent:@"certs"]
                                          withIntermediateDirectories:YES
                                                           attributes:nil
                                                                error:nil];
                [@"-----BEGIN CERTIFICATE-----\nMAMCAQEwEgYJKwYBBAHgPAEBEwVXOUNMQg==\n-----END CERTIFICATE-----\n"
                    writeToFile:[tqslDir stringByAppendingPathComponent:@"certs/user"]
                     atomically:YES
                       encoding:NSUTF8StringEncoding
                          error:nil];
                NSComboBox *cert = (NSComboBox *)viewWithIdentifier(lw.contentView, @"lotw.certificate");
                loc.stringValue = @"Home QTH";
                cert.stringValue = @"w9clb";
                [cert sendAction:cert.action to:cert.target];
                CHECK(([cert.objectValues isEqualToArray:@[ @"KW9D", @"W9CLB" ]]), "the certificates offered: %s",
                      [cert.objectValues componentsJoinedByString:@" "].UTF8String);
                std::string certRows;
                NSTableView *lt3 = findTable(lw.contentView);
                for (NSInteger row = 0; row < [lt3.dataSource numberOfRowsInTableView:lt3]; ++row)
                    certRows += std::string(cell(lt3, row, @"6").UTF8String) + "\n";
                CHECK(certRows.find("can't send: TQSL would refuse it: STATION_CALLSIGN KW9D (the certificate: W9CLB)") == 0 &&
                          status(lw).find("3 QSOs disagree with the certificate W9CLB or the Station Location Home QTH") != std::string::npos &&
                          status(lw).find("TQSL has no certificate") == std::string::npos,
                      "checked against the certificate:\n%s%s", certRows.c_str(), status(lw).c_str());
                cert.stringValue = @"N0CALL";
                [cert sendAction:cert.action to:cert.target];
                CHECK(status(lw).find("TQSL has no certificate for N0CALL (1 certificate in") != std::string::npos,
                      "an unknown certificate: %s", status(lw).c_str());
                cert.stringValue = @"KW9D";
                [cert sendAction:cert.action to:cert.target];
                setenv("ADIFLINT_TEST_OPEN_FILE", script.UTF8String, 1);
                [findButton(lw.contentView, @"Choose...") performClick:nil];
                [findButton(lw.contentView, @"Upload 1 QSO") performClick:nil];
                waitDone(lw);
                NSString *certArgs = [NSString stringWithContentsOfFile:argsFile encoding:NSUTF8StringEncoding error:nil];
                CHECK([certArgs hasPrefix:@"-x\n-d\n-u\n-a\ncompliant\n-l\nHome QTH\n-c\nKW9D\n"], "TQSL signs with -c:\n%s",
                      certArgs.UTF8String);
                [lw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(lw.contentView) == 0, "LoTW controls with a certificate do not overlap (%d)", overlaps(lw.contentView));
                cert.stringValue = @"";
                H.doc = savedDoc;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.3);
                [lw orderOut:nil];
            }
            unsetenv("ADIFLINT_TEST_OPEN_FILE");

            // QSL Sync sums the log up per service.
            runItem("Uploads & Confirmations...");
            NSWindow *sync = windowTitled(@"Uploads & Confirmations");
            NSTableView *syncTable = sync ? findTable(sync.contentView) : nil;
            CHECK(syncTable && [syncTable.dataSource numberOfRowsInTableView:syncTable] == 12 && [cell(syncTable, 3, @"0") isEqualToString:@"eQSL"] &&
                      [cell(syncTable, 3, @"4") isEqualToString:@(std::to_string(records - 1).c_str())] && [cell(syncTable, 2, @"6") isEqualToString:@"—"] &&
                      [cell(syncTable, 1, @"8") isEqualToString:@"never"],
                  "QSL Sync: eQSL uploaded %s, Club Log confirmations %s, LoTW last download %s", cell(syncTable, 3, @"4").UTF8String,
                  cell(syncTable, 2, @"6").UTF8String, cell(syncTable, 1, @"8").UTF8String);
            [syncTable selectRowIndexes:[NSIndexSet indexSetWithIndex:2] byExtendingSelection:NO];
            CHECK(findButton(sync.contentView, @"Upload...").enabled && !findButton(sync.contentView, @"Download...").enabled,
                  "Club Log: Upload, but no confirmations to download");
            if (sync) {
                [sync.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(sync.contentView) == 0, "QSL Sync does not overlap");
                snapshot(sync, "qsl-sync");
            }
            [sync orderOut:nil];

            // Awards: each site's badges, drawn (no site serves images): ClubsOTA's definitions and the ones earned,
            // eQSL.info's catalogue, progress and certificates, LoTW's DXCC credits, POTA's profile and QRZ.com's awards
            // counted from the log; filtered by site and by earned.
            auto setStationCall = [&](NSString *call) {  // Your Station's callsign, saved (POTA's profile and QRZ.com's page use it)
                runItem("Settings...");
                NSWindow *sw = settingsWindow();
                openSettingsGroup(sw, @"settings.station");
                NSTextField *field = sw ? (NSTextField *)viewWithIdentifier(sw.contentView, @"settings.station.call") : nil;
                NSView *station = sw ? viewWithIdentifier(sw.contentView, @"settings.station") : nil;
                field.stringValue = call;
                [findButton(station ?: sw.contentView, @"Save") performClick:nil];
                closeSettings();
            };
            setStationCall(@"KW9D");
            runItem("Awards...");
            NSWindow *aw = windowTitled(@"Awards");
            NSView *awardsView = aw ? viewWithIdentifier(aw.contentView, @"awards.view") : nil;
            for (int i = 0; i < 80 && !([awardsView.accessibilityLabel containsString:@"ClubsOTA: 2 of 5 awards earned"] &&
                                        [awardsView.accessibilityLabel containsString:@"eQSL.info: 1 of 3 awards earned"] &&
                                        [awardsView.accessibilityLabel containsString:@"LoTW: 0 of 18 awards earned"] &&
                                        [awardsView.accessibilityLabel containsString:@"POTA: 3 of 5 awards earned"]);
                 ++i)
                pump(0.05);
            NSString *spokenAwards = awardsView.accessibilityLabel ?: @"";
            CHECK(awardsView && [spokenAwards containsString:@"ClubsOTA: 2 of 5 awards earned"] && [spokenAwards containsString:@"not affiliated with Parks on the Air"] &&
                      [spokenAwards containsString:@"eQSL.info: 1 of 3 awards earned"] && NSHeight(awardsView.frame) > 300,
                  "Awards: %s (%.0f points tall)", spokenAwards.UTF8String, NSHeight(awardsView.frame));
            CHECK([spokenAwards containsString:@"LoTW: 0 of 18 awards earned"] && [spokenAwards containsString:@"DXCC record W1AW, 4 credits, updated 2026-10-15"],
                  "LoTW's DXCC credits (qslcards.php): %s", spokenAwards.UTF8String);
            CHECK([spokenAwards containsString:@"POTA: 3 of 5 awards earned"] && [spokenAwards containsString:@"W1AW: 12 parks activated, 36 parks hunted"] &&
                      [spokenAwards containsString:@"POTA documents no interface for programs"],
                  "POTA's profile, said to be undocumented: %s", spokenAwards.UTF8String);
            CHECK([spokenAwards containsString:@"QRZ.com: QRZ.com's own awards"] && [spokenAwards containsString:@"are confirmed on QRZ.com (APP_QRZLOG_STATUS C)"],
                  "QRZ.com: nothing confirmed there in this log, said so: %s", spokenAwards.UTF8String);
            CHECK(awardsView.accessibilityChildren.count == 31, "8 badges of ClubsOTA's and eQSL.info's, 18 of LoTW's, 5 of POTA's: %lu",
                  (unsigned long)awardsView.accessibilityChildren.count);
            {  // The badges' tooltips: the view owns them and gives each one's text (a string as owner was gone when the tip showed: a crash)
                NSString *tip = [awardsView conformsToProtocol:@protocol(NSViewToolTipOwner)]
                                    ? [(id<NSViewToolTipOwner>)awardsView view:awardsView stringForToolTip:0 point:NSZeroPoint userData:(void *)0]
                                    : nil;
                CHECK([tip containsString:@"What it takes"], "an award's tooltip, from the view itself: %s", tip.UTF8String);
            }
            NSString *badges = [[awardsView.accessibilityChildren valueForKey:@"accessibilityLabel"] componentsJoinedByString:@" | "];
            CHECK([badges containsString:@"Activator Bronze. Activator · 10 unique parks. Earned 2026-10-01"] &&
                      [badges containsString:@"Worked All States. Zones & states · 50. Earned 2026-10-30 · certificate EQI-2026-000123"] &&
                      [badges containsString:@"DXCC 100. DXCC & geography · 100. 42 of 100 · 42%"] && [badges containsString:@"Activator Silver. Activator · 25 unique parks. Not yet"],
                  "each badge says what it takes and where you stand: %s", badges.UTF8String);
            CHECK([badges containsString:@"DXCC Mixed. DXCC · 100 entities. 4 of 100"] && [badges containsString:@"DXCC 20 m. Band · 100 entities. 2 of 100"] &&
                      [badges containsString:@"DXCC Challenge. Challenge · 1000 band-entities. 4 of 1,000"] &&
                      [badges containsString:@"Hunter Gold. Earned 2026-09-20"] && [badges containsString:@"Activator Silver. Next · 20 parks activated. 12 of 20"] &&
                      [badges containsString:@"Hunter Platinum. Next · 40 parks hunted. 36 of 40"],
                  "LoTW's and POTA's badges: %s", badges.UTF8String);
            NSPopUpButton *awardsShow = (NSPopUpButton *)viewWithIdentifier(aw.contentView, @"awards.show"),
                          *awardsSite = (NSPopUpButton *)viewWithIdentifier(aw.contentView, @"awards.site");
            [awardsShow selectItemWithTitle:@"Earned"];
            [awardsShow sendAction:awardsShow.action to:awardsShow.target];
            size_t earnedShown = awardsView.accessibilityChildren.count;
            [awardsSite selectItemWithTitle:@"ClubsOTA"];
            [awardsSite sendAction:awardsSite.action to:awardsSite.target];
            CHECK(earnedShown == 6 && awardsView.accessibilityChildren.count == 2 && findButton(aw.contentView, @"Open Awards Page").enabled &&
                      ![awardsView.accessibilityLabel containsString:@"eQSL.info"],
                  "Awards filtered: %zu earned, %lu of ClubsOTA's", earnedShown, (unsigned long)awardsView.accessibilityChildren.count);
            if (aw) {
                [awardsShow selectItemAtIndex:0];
                [awardsShow sendAction:awardsShow.action to:awardsShow.target];
                [aw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(aw.contentView) == 0, "Awards does not overlap");
                snapshot(aw, "awards");
                [awardsSite selectItemAtIndex:0];
                [awardsSite sendAction:awardsSite.action to:awardsSite.target];
                CHECK(!findButton(aw.contentView, @"Open Awards Page").enabled, "all sites: no one awards page to open");
                // QRZ.com's count follows the log: QSOs QRZ.com confirmed (APP_QRZLOG_STATUS C) count, others don't; DC is Maryland.
                auto qspec = [](const char *name, const std::string &v) { return "<" + std::string(name) + ":" + std::to_string(v.size()) + ">" + v + " "; };
                std::string keptDoc = H.doc;
                H.doc = "<ADIF_VER:5>3.1.7\n<EOH>\n" + qspec("CALL", "DL1ABC") + qspec("APP_QRZLOG_STATUS", "C") + qspec("GRIDSQUARE", "JO62") +
                        "<EOR>\n" + qspec("CALL", "K1AB") + qspec("APP_QRZLOG_STATUS", "C") + qspec("STATE", "DC") + qspec("GRIDSQUARE", "FM18") +
                        "<EOR>\n" + qspec("CALL", "N1EF") + qspec("APP_QRZLOG_STATUS", "N") + qspec("STATE", "CA") + "<EOR>\n";
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                [awardsSite selectItemWithTitle:@"QRZ.com"];
                [awardsSite sendAction:awardsSite.action to:awardsSite.target];
                for (int i = 0; i < 40 && ![awardsView.accessibilityLabel containsString:@"Counted from the 2 QSOs"]; ++i) pump(0.05);
                NSString *qrzSpoken = awardsView.accessibilityLabel ?: @"";
                NSString *qrzBadges = [[awardsView.accessibilityChildren valueForKey:@"accessibilityLabel"] componentsJoinedByString:@" | "];
                CHECK([qrzSpoken containsString:@"QRZ.com: 0 of 4 awards earned"] && [qrzSpoken containsString:@"Counted from the 2 QSOs"] &&
                          [qrzSpoken containsString:@"QRZ.com has no interface for programs to read your awards"] &&
                          [qrzBadges containsString:@"World Continents Award. 6 continents. 2 of 6"] &&
                          [qrzBadges containsString:@"United States Award. 50 states. 1 of 50"] &&
                          [qrzBadges containsString:@"Grid Squared Award. 100 grid squares. 2 of 100"] && [qrzBadges containsString:@"DX World Award. 100 DXCC entities. 2 of 100"],
                      "QRZ.com, counted from the log: %s | %s", qrzSpoken.UTF8String, qrzBadges.UTF8String);
                NSString *qrzPage = findButton(aw.contentView, @"Open Awards Page").toolTip;
                CHECK([qrzPage isEqualToString:@"https://www.qrz.com/db/KW9D"], "QRZ.com's page is your callsign's: %s", qrzPage.UTF8String);
                H.doc = keptDoc;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.3);
                [awardsSite selectItemAtIndex:0];
                [awardsSite sendAction:awardsSite.action to:awardsSite.target];
                [aw orderOut:nil];
            }
            setStationCall(@"");  // later tests log into logs that name their own station
            [[NSFileManager defaultManager] removeItemAtPath:logPath error:nil];
        }

        // ── 0.8: confirmations, country data, lookup, table edits, distance, Cabrillo, CSV, WWFF and SOTA ──
        {
            NSString *outDir = [tmp stringByAppendingPathComponent:@"out8"];
            [[NSFileManager defaultManager] createDirectoryAtPath:outDir withIntermediateDirectories:YES attributes:nil error:nil];
            setenv("ADIFLINT_TEST_SAVE_DIR", outDir.UTF8String, 1);
            setenv("ADIFLINT_TEST_FOLDER", outDir.UTF8String, 1);
            auto tableRows = [](NSTableView *t) { return t ? (long)[t.dataSource numberOfRowsInTableView:t] : -1L; };
            auto status = [](NSWindow *w) { return std::string(labelWithLines(w.contentView, 4).UTF8String); };
            auto has = [](const std::string &s) { return H.doc.find(s) != std::string::npos; };
            auto ini = [&]() {
                NSString *f = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"]
                                                        encoding:NSUTF8StringEncoding
                                                           error:nil];
                return std::string((f ?: @"").UTF8String);
            };
            H.doc = "features\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                    "<CALL:4>K1AD <QSO_DATE:8>20261006 <TIME_ON:4>2250 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D "
                    "<MY_GRIDSQUARE:4>EN52 <GRIDSQUARE:6>FN42aa <QRZCOM_QSO_UPLOAD_STATUS:1>Y <EOR>\n"
                    "<CALL:4>K1AE <QSO_DATE:8>20261006 <TIME_ON:4>2255 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D "
                    "<MY_GRIDSQUARE:4>EN52 <GRIDSQUARE:4>FN31 <CLUBLOG_QSO_UPLOAD_STATUS:1>Y <EOR>\n"
                    "<CALL:5>DL1AB <QSO_DATE:8>20261006 <TIME_ON:4>2300 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D "
                    "<MY_GRIDSQUARE:4>EN52 <GRIDSQUARE:4>JO62 <EOR>\n";
            H.path = "/tmp/features.adi";
            H.pos = 0;
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.5);

            // Import from a site (fixtures): QSOs the log lacks are added, the ones it has gain confirmations.
            auto findData = [&](const char *item, NSString *title, NSString *wait) {
                run(item);
                NSWindow *ew = windowTitled(title);
                CHECK(ew != nil, "%s window", title.UTF8String);
                if (!ew) return std::make_pair((NSWindow *)nil, std::vector<std::string>());
                [findButton(ew.contentView, @"Find Data") performClick:nil];
                waitForStatus(ew, wait, 3);
                return std::make_pair(ew, reviewRows(findTable(ew.contentView)));
            };
            auto applyAll = [&](NSWindow *ew, size_t n) {
                NSButton *b = findButton(ew.contentView, [NSString stringWithFormat:@"Apply %zu Change%@", n, n == 1 ? @"" : @"s"]);
                CHECK(b != nil, "Apply %zu", n);
                [b performClick:nil];
                pump(0.1);
            };
            // One row per downloaded QSO: action, call, ..., changes; ticks as shown.
            auto importRows = [&](NSWindow *iw) {
                std::vector<std::string> out;
                NSTableView *it = findTable(iw.contentView);
                NSInteger n = it ? [it.dataSource numberOfRowsInTableView:it] : 0;
                for (NSInteger r = 0; r < n; ++r) {
                    NSView *tick = [it.delegate tableView:it viewForTableColumn:[it tableColumnWithIdentifier:@"__use"] row:r];
                    bool on = [tick isKindOfClass:NSButton.class] && ((NSButton *)tick).state == NSControlStateValueOn;
                    out.push_back(std::string(on ? "[x] " : "[ ] ") + cell(it, r, @"0").UTF8String + " " + cell(it, r, @"1").UTF8String +
                                  " " + cell(it, r, @"8").UTF8String);
                }
                return out;
            };
            auto download = [&](const char *item, NSString *title) {
                run(item);
                NSWindow *iw = windowTitled(title);
                CHECK(iw != nil, "%s window", title.UTF8String);
                if (!iw) return (NSWindow *)nil;
                [findButton(iw.contentView, @"Download") performClick:nil];
                for (int i = 0; i < 60 && ![labelWithLines(iw.contentView, 4) containsString:@"downloaded from"]; ++i) pump(0.05);
                return iw;
            };
            auto dumpRows = [](const std::vector<std::string> &rows) {
                std::string d;
                for (const std::string &r : rows) d += "\n  " + r;
                return d;
            };
            NSWindow *qi = download("Import from QRZ.com Logbook...", @"Import from QRZ.com Logbook");
            if (qi) {
                std::vector<std::string> rows = importRows(qi);
                CHECK(rows.size() == 2 &&
                          hasRow(rows, "[x] update K1AE QRZCOM_QSO_UPLOAD_STATUS=Y, QRZCOM_QSO_DOWNLOAD_STATUS=Y, QRZCOM_QSO_DOWNLOAD_DATE=" +
                                           utcDate() + ", APP_QRZLOG_STATUS=C, APP_QRZLOG_QSLDATE=20261007") &&
                          hasRow(rows, "[x] add W8NEW new record"),
                      "QRZ.com Logbook rows (K1AD has nothing to add):%s", dumpRows(rows).c_str());
                CHECK([labelWithLines(qi.contentView, 4) containsString:@"3 QSOs downloaded from QRZ.com Logbook from 2026-10-06 to 2026-10-06: "
                                                                        @"1 QSO to add, 1 record to update, 1 already in the log"],
                      "QRZ status: %s", labelWithLines(qi.contentView, 4).UTF8String);
                NSButton *also = findButton(qi.contentView, @"Also list QSOs already in the log");
                [also performClick:nil];
                CHECK(importRows(qi).size() == 3 && hasRow(importRows(qi), "[ ] in log K1AD nothing to add"), "in-log rows listed:%s",
                      dumpRows(importRows(qi)).c_str());
                [also performClick:nil];
                [qi.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(qi.contentView) == 0, "Import controls do not overlap (%d)", overlaps(qi.contentView));
                snapshot(qi, "import-qrz");
                int undo = H.undoActions;
                applyAll(qi, 2);
                CHECK(H.undoActions == undo + 1 && has("<APP_QRZLOG_STATUS:1>C") && has("<CLUBLOG_QSO_UPLOAD_STATUS:1>Y") &&
                          has("<CALL:5>W8NEW <QSO_DATE:8>20261006 <TIME_ON:4>2310 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D "
                              "<MY_GRIDSQUARE:4>EN52 <GRIDSQUARE:4>EN61 <RST_SENT:2>59 <RST_RCVD:2>57 <QRZCOM_QSO_UPLOAD_STATUS:1>Y <EOR>") &&
                          !has("APP_QRZLOG_LOGID"),
                      "QRZ import in one undo step; confirmation fields don't make K1AE modified:\n%s", H.doc.c_str());
                CHECK([labelWithLines(qi.contentView, 4) hasPrefix:@"Added 1 QSO and updated 1 record from QRZ.com Logbook"],
                      "QRZ applied: %s", labelWithLines(qi.contentView, 4).UTF8String);
                [qi orderOut:nil];
            }
            NSWindow *ei = download("Import from eQSL...", @"Import from eQSL");
            if (ei) {
                std::vector<std::string> rows = importRows(ei);
                CHECK(rows.size() == 2 && hasRow(rows, "[x] update K1AD EQSL_QSL_RCVD=Y, EQSL_QSLRDATE=20261007") &&
                          hasRow(rows, "[ ] add W9NO new record"),
                      "eQSL rows (W9NO offered, not ticked):%s", dumpRows(rows).c_str());
                applyAll(ei, 1);
                CHECK(has("<EQSL_QSL_RCVD:1>Y") && has("<QRZCOM_QSO_UPLOAD_STATUS:1>Y") && !has("W9NO"),
                      "eQSL confirmation written, W9NO not added, upload status kept");
                [ei orderOut:nil];
            }
            NSWindow *li = download("Import from LoTW...", @"Import from LoTW");
            if (li) {
                std::vector<std::string> rows = importRows(li);
                CHECK(rows.size() == 3 && hasRow(rows, "[x] add AA7BQ new record") &&
                          hasRow(rows, "[x] update K1AD STATE=MA, LOTW_QSL_SENT=Y, LOTW_QSLSDATE=20261007, LOTW_QSL_RCVD=Y, LOTW_QSLRDATE=20261008") &&
                          hasRow(rows, "[x] update DL1AB LOTW_QSL_SENT=Y, LOTW_QSLSDATE=20261007"),
                      "LoTW rows:%s", dumpRows(rows).c_str());
                // Untick AA7BQ: it is not added.
                NSTableView *lt = findTable(li.contentView);
                NSInteger aa = -1;
                for (NSInteger r = 0; r < (NSInteger)rows.size(); ++r)
                    if ([cell(lt, r, @"1") isEqualToString:@"AA7BQ"]) aa = r;
                NSButton *tick = aa >= 0 ? [lt viewAtColumn:[lt columnWithIdentifier:@"__use"] row:aa makeIfNecessary:YES] : nil;
                [tick performClick:nil];
                applyAll(li, 2);
                CHECK(!has("AA7BQ") && has("<STATE:2>MA") && has("<LOTW_QSL_RCVD:1>Y") && has("<QRZCOM_QSO_UPLOAD_STATUS:1>M"),
                      "LoTW applied without AA7BQ; K1AD's new STATE makes its QRZ upload out of date (M):\n%s", H.doc.c_str());
                [li orderOut:nil];
            }
            // eQSL.info: your QSOs there; the one the log has is marked as on eQSL.info, the other added. The log is put
            // back afterwards, for the checks below.
            std::string beforeEqslInfo = H.doc;
            NSWindow *eiw = download("Import from eQSL.info...", @"Import from eQSL.info");
            if (eiw) {
                std::vector<std::string> rows = importRows(eiw);
                CHECK(rows.size() == 2 && hasRow(rows, "[x] update K1AE APP_ADIFLINT_EQSLINFO_QSO_UPLOAD_STATUS=Y") && hasRow(rows, "[x] add W0NEW new record") &&
                          fileText(std::string(argv[2]) + "/uploads.log").find("EQSLINFO EXPORT since=2026-10-06 until=2026-10-06") != std::string::npos,
                      "eQSL.info rows:%s", dumpRows(rows).c_str());
                applyAll(eiw, 2);
                CHECK(has("<CALL:5>W0NEW") && has("<APP_ADIFLINT_EQSLINFO_QSO_UPLOAD_STATUS:1>Y"), "eQSL.info applied");
                [eiw orderOut:nil];
                H.doc = beforeEqslInfo;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.3);
            }
            // DxQSO: every page of the log (each page's token sent back), only the log's dates kept; marked as in DxQSO.
            NSWindow *dxw = download("Import from DxQSO...", @"Import from DxQSO");
            if (dxw) {
                std::vector<std::string> rows = importRows(dxw);
                std::string dl = fileText(std::string(argv[2]) + "/uploads.log");
                CHECK(rows.size() == 2 && hasRow(rows, "[x] update K1AE APP_ADIFLINT_DXQSO_QSO_UPLOAD_STATUS=Y") && hasRow(rows, "[x] add K1DXQ new record") &&
                          dl.find("DXQSO DOWNLOAD page 1") != std::string::npos && dl.find("DXQSO DOWNLOAD page 2 token page2") != std::string::npos &&
                          !hasRow(rows, "JA1OLD"),
                      "DxQSO rows:%s", dumpRows(rows).c_str());
                applyAll(dxw, 2);
                CHECK(has("<CALL:5>K1DXQ") && has("<APP_ADIFLINT_DXQSO_QSO_UPLOAD_STATUS:1>Y") && !has("APP_DXQSO_ID"), "DxQSO applied, without its own fields");
                [dxw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(dxw.contentView) == 0, "DxQSO import controls do not overlap");
                [dxw orderOut:nil];
                H.doc = beforeEqslInfo;
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.3);
            }

            // Log Table: readable dates and times, edits written back, columns chosen, sort remembered.
            CHECK(ini().find("tableSort=TIME_ON:a") != std::string::npos, "the Log Table sort is saved:\n%s", ini().c_str());
            run("Log Table...");
            NSWindow *tw = windowTitled(@"Log Table");
            NSTableView *t = tw ? findTable(tw.contentView) : nil;
            if (t) {
                NSSortDescriptor *sd = t.sortDescriptors.firstObject;
                CHECK(sd && [sd.key isEqualToString:@"2"] && sd.ascending, "the saved sort is applied (%s)", sd.key.UTF8String);
                CHECK([cell(t, 0, @"1") isEqualToString:@"2026-10-06"] && [cell(t, 0, @"2") isEqualToString:@"22:50"],
                      "dates and times readable: %s %s", cell(t, 0, @"1").UTF8String, cell(t, 0, @"2").UTF8String);
                NSTextField *f = [t viewAtColumn:[t columnWithIdentifier:@"2"] row:0 makeIfNecessary:YES];
                CHECK(f.editable, "value cells are editable");
                int undo = H.undoActions;
                f.stringValue = @"22:51";
                [f sendAction:f.action to:f.target];
                pump(0.5);
                CHECK(has("<CALL:4>K1AD <QSO_DATE:8>20261006 <TIME_ON:4>2251 ") && H.undoActions == undo + 1,
                      "TIME_ON edited as 2251 in one undo step");
                CHECK(has("<QRZCOM_QSO_UPLOAD_STATUS:1>M"), "the edited, uploaded QSO stays marked modified (M)");
                NSMenu *menu = t.headerView.menu;
                NSInteger gi = [menu indexOfItemWithTitle:@"GRIDSQUARE"];
                CHECK(menu && gi >= 0 && menu.itemArray[(NSUInteger)gi].state == NSControlStateValueOn, "heading menu lists GRIDSQUARE, ticked");
                if (gi >= 0) {
                    [menu performActionForItemAtIndex:gi];
                    pump(0.1);
                    bool shown = false;
                    for (NSTableColumn *c in t.tableColumns) shown |= [c.title isEqualToString:@"GRIDSQUARE"];
                    CHECK(!shown && ini().find("tableHidden=GRIDSQUARE") != std::string::npos, "GRIDSQUARE hidden and remembered");
                    gi = [menu indexOfItemWithTitle:@"GRIDSQUARE"];
                    if (gi >= 0) [menu performActionForItemAtIndex:gi];
                    pump(0.1);
                    shown = false;
                    for (NSTableColumn *c in t.tableColumns) shown |= [c.title isEqualToString:@"GRIDSQUARE"];
                    CHECK(shown, "and shown again");
                }
                [tw.contentView layoutSubtreeIfNeeded];
                snapshot(tw, "log-table-edit");
                [tw orderOut:nil];
            }

            // Country data (the AD1C file installed beside the plugin).
            auto [ce, crows] = findData("Enrich from Country Data...", @"Enrich from Country Data", @"known prefix");
            if (ce) {
                CHECK(hasRow(crows, "3 DL1AB DXCC=230") && hasRow(crows, "3 DL1AB CQZ=14") && hasRow(crows, "3 DL1AB CONT=EU") &&
                          hasRow(crows, "1 K1AD DXCC=291") && hasRow(crows, "2 K1AE ITUZ=8"),
                      "country proposals (%zu rows): %s", crows.size(), labelWithLines(ce.contentView, 3).UTF8String);
                CHECK([labelWithLines(ce.contentView, 3) containsString:@"4 of 4 calls have a known prefix"], "country status: %s",
                      labelWithLines(ce.contentView, 3).UTF8String);
                applyAll(ce, crows.size());
                CHECK(has("<DXCC:3>230") && has("<CLUBLOG_QSO_UPLOAD_STATUS:1>M"), "country data written; the uploaded QSO is now M");
                snapshot(ce, "enrich-country");
                [ce orderOut:nil];
            }

            // New QSO looks the call up as you type: country, zones, distance and bearing.
            run("New QSO...");
            NSWindow *qw = qsoWindow();
            if (qw) {
                NSStackView *row = lookupRow(qw);
                NSPopUpButton *pop = row ? (NSPopUpButton *)row.arrangedSubviews[1] : nil;
                CHECK(pop && [pop.titleOfSelectedItem isEqualToString:@"QRZ.com (default)"], "Look up starts with the default account");
                CHECK(pop.itemArray.count == 6 && pop.itemArray[4].isSeparatorItem &&
                          [[pop itemTitleAtIndex:5] isEqualToString:@"Edit Settings"],
                      "Look up menu has a divider and Edit Settings");
                if (pop && pop.itemArray.count == 6) {
                    [pop selectItemAtIndex:5];
                    [pop sendAction:pop.action to:pop.target];
                    pump(0.2);
                    NSWindow *settings = windowTitled(@"ADIF Lint Settings");
                    CHECK(settings.visible && pop.selectedItem.tag == 2, "Edit Settings opens settings and keeps the lookup source");
                    [settings orderOut:nil];
                }
                qsoControl(qw, @"GRIDSQUARE").stringValue = @"JO62";
                qsoControl(qw, @"CALL").stringValue = @"DL2XYZ";
                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qw, @"CALL")];
                // The lookup's facts are QSO Details': New QSO links to it while it is closed (closed here: earlier checks opened it).
                for (NSWindow *w in [NSApp.windows copy])
                    if ([w.title isEqualToString:@"QSO Details"] && w.visible) [w performClose:nil];
                pump(0.2);
                NSButton *detailsLink = (NSButton *)viewWithIdentifier(qw.contentView, @"qso.lookup.details");
                for (int i = 0; i < 40 && detailsLink.hidden; ++i) pump(0.05);
                bool linked = detailsLink && !detailsLink.hidden && [detailsLink.title isEqualToString:@"View Contact Details"] &&
                              detailsLink.bezelStyle != NSBezelStyleInline;
                [detailsLink performClick:nil];
                pump(0.3);
                NSWindow *dw = windowTitled(@"QSO Details");
                for (int i = 0; i < 40 && lookupInfo(dw, @"qsodetails.facts").find("km") == std::string::npos; ++i) pump(0.05);
                std::string info = lookupInfo(dw, @"qsodetails.facts");
                CHECK(linked && dw.visible && detailsLink.hidden && lookupInfo(qw).find("Country") == std::string::npos &&
                          info.find("Country: FEDERAL REPUBLIC OF GERMANY \u00B7 EU \u00B7 CQ 14 \u00B7 ITU 28 \u00B7 DXCC 230") != std::string::npos &&
                          info.find("Distance: ") != std::string::npos && info.find(" km at ") != std::string::npos &&
                          info.find("(long path ") != std::string::npos && info.find("Local time: ") != std::string::npos && info.find("(UTC+1)") != std::string::npos,
                      "the lookup's facts in QSO Details, not New QSO (View Contact Details %d, then hidden): %s", linked, info.c_str());
                if (dw) {
                    [dw setContentSize:NSMakeSize(420, 420)];
                    snapshot(dw, "qso-details");
                }
                [dw performClose:nil];
                pump(0.2);
                {  // The Contact Map: the contact at its grid, the way from your station (Your Station's grid) in its caption; Spot Info
                   // (its card when the station is spotted) on at first, a click turns it off
                    NSMenuItem *show = nil;
                    std::function<void(NSMenu *)> seekPanel = [&](NSMenu *m) {
                        for (NSMenuItem *mi in m.itemArray) {
                            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.contactmap"]) show = mi;
                            if (mi.submenu) seekPanel(mi.submenu);
                        }
                    };
                    seekPanel(NSApp.mainMenu);
                    if (show) [show.menu performActionForItemAtIndex:[show.menu indexOfItem:show]];
                    pump(0.3);
                    NSWindow *cm = windowTitled(@"Static Map");
                    [cm setContentSize:NSMakeSize(520, 340)];
                    [cm.contentView display];  // drawn: its caption is its tooltip
                    snapshot(cm, "contact-map");
                    NSString *caption = cm.contentView.toolTip ?: @"";
                    NSButton *spotInfo = cm ? (NSButton *)viewWithIdentifier(cm.contentView, @"contactmap.spotinfo") : nil;
                    bool infoOn = spotInfo.state == NSControlStateValueOn;
                    [spotInfo performClick:nil];
                    bool infoOff = spotInfo.state == NSControlStateValueOff;
                    [spotInfo performClick:nil];
                    CHECK(cm.visible && [caption hasPrefix:@"DL2XYZ  \u00B7  JO62  \u00B7  "] && [caption containsString:@" at "] && infoOn && infoOff,
                          "the Contact Map: %s; Spot Info on, then off (%d %d)", caption.UTF8String, infoOn, infoOff);
                    [cm performClose:nil];
                    pump(0.2);
                }
                CHECK([qsoControl(qw, @"DXCC").stringValue isEqualToString:@"230"] && [qsoControl(qw, @"CONT").stringValue isEqualToString:@"EU"],
                      "empty fields filled from the prefix");
                [qw.contentView layoutSubtreeIfNeeded];
                [qw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(qw.contentView) == 0, "New QSO with the lookup row does not overlap (%d)", overlaps(qw.contentView));
                snapshot(qw, "new-qso-lookup");
                // Another call takes back what the lookup filled.
                qsoControl(qw, @"CALL").stringValue = @"";
                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qw, @"CALL")];
                pump(0.8);
                CHECK(qsoControl(qw, @"DXCC").stringValue.length == 0, "cleared with the call");
                qsoControl(qw, @"GRIDSQUARE").stringValue = @"";
                [qw orderOut:nil];
            }

            // Bulk Edit: DISTANCE from both grid squares.
            run("Bulk Edit...");
            NSWindow *bw = windowTitled(@"Bulk Edit");
            if (bw) {
                NSMutableArray *pops = [NSMutableArray array], *buttons = [NSMutableArray array];
                collect(bw.contentView, NSPopUpButton.class, pops);
                collect(bw.contentView, NSButton.class, buttons);
                for (NSPopUpButton *p in pops) {
                    if ([p indexOfItemWithTitle:@"Fill DISTANCE from grid squares"] >= 0) {
                        [p selectItemWithTitle:@"Fill DISTANCE from grid squares"];
                        [p sendAction:p.action to:p.target];
                    }
                    if ([p indexOfItemWithTitle:@"All records"] >= 0) {
                        [p selectItemWithTitle:@"All records"];
                        [p sendAction:p.action to:p.target];
                    }
                }
                for (NSButton *b in buttons)
                    if ([b.title isEqualToString:@"Only where"] && b.state == NSControlStateValueOn) [b performClick:nil];
                [findButton(bw.contentView, @"Preview") performClick:nil];
                CHECK(status(bw).find("4 changes in 4 records") == 0, "distance preview: %s", status(bw).c_str());
                [bw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(bw.contentView) == 0, "Bulk Edit distance does not overlap (%d)", overlaps(bw.contentView));
                [findButton(bw.contentView, @"Apply 4 Changes") performClick:nil];
                size_t n = 0;
                for (size_t p = H.doc.find("<DISTANCE:"); p != std::string::npos; p = H.doc.find("<DISTANCE:", p + 1)) ++n;
                CHECK(n == 4, "DISTANCE on 4 records (%zu)", n);
                [bw orderOut:nil];
            }

            // Cabrillo.
            run("Export Cabrillo...");
            NSWindow *cw = windowTitled(@"Export Cabrillo");
            if (cw) {
                NSMutableArray *tvs = [NSMutableArray array];
                collect(cw.contentView, NSTextView.class, tvs);
                NSString *cab = @"";  // the longest: a field editor may be in the window too
                for (NSTextView *tv in tvs)
                    if (tv.string.length > cab.length) cab = tv.string;
                CHECK([cab hasPrefix:@"START-OF-LOG: 3.0\nCALLSIGN: KW9D\n"] &&
                          [cab containsString:@"\nQSO: 14000 CW 2026-10-06 2300 KW9D "] && [cab hasSuffix:@"END-OF-LOG:\n"],
                      "Cabrillo:\n%s", cab.UTF8String);
                [cw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(cw.contentView) == 0, "Cabrillo controls do not overlap (%d)", overlaps(cw.contentView));
                snapshot(cw, "export-cabrillo");
                [findButton(cw.contentView, @"Save...") performClick:nil];
                NSString *saved = [NSString stringWithContentsOfFile:[outDir stringByAppendingPathComponent:@"features.log"]
                                                            encoding:NSUTF8StringEncoding
                                                               error:nil];
                CHECK([saved isEqualToString:cab] && status(cw).find("Saved 4 QSOs to features.log") == 0, "Cabrillo saved: %s",
                      status(cw).c_str());
                [cw orderOut:nil];
            }

            // Import CSV: a spreadsheet's names and formats become ADIF.
            NSString *csvPath = [tmp stringByAppendingPathComponent:@"park.csv"];
            [@"\xEF\xBB\xBF" @"Callsign,Date,UTC,Freq (kHz),Mode,Notes\r\nW1AW,2026-10-06,23:10,14250,SSB,\"hello, world\"\r\n"
                writeToFile:csvPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
            setenv("ADIFLINT_TEST_OPEN_FILE", csvPath.UTF8String, 1);
            run("Import CSV...");
            NSWindow *iw = windowTitled(@"Import CSV");
            if (iw) {
                [findButton(iw.contentView, @"Choose...") performClick:nil];
                NSTableView *it = findTable(iw.contentView);
                CHECK(tableRows(it) == 1 && [cell(it, 0, @"0") isEqualToString:@"W1AW"] && [cell(it, 0, @"3") isEqualToString:@"20m"],
                      "CSV preview: %s", status(iw).c_str());
                [iw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(iw.contentView) == 0, "Import CSV controls do not overlap (%d)", overlaps(iw.contentView));
                snapshot(iw, "import-csv");
                int undo = H.undoActions;
                [findButton(iw.contentView, @"Add 1 QSO") performClick:nil];
                pump(0.2);
                CHECK(has("<CALL:4>W1AW") && has("<TIME_ON:4>2310") && has("<FREQ:6>14.250") && has("<COMMENT:12>hello, world") &&
                          H.undoActions == undo + 1,
                      "CSV row added in one undo step:\n%s", H.doc.c_str());
                CHECK(status(iw).find("Added 1 QSO from park.csv") == 0, "import status: %s", status(iw).c_str());
                [iw orderOut:nil];
            }
            unsetenv("ADIFLINT_TEST_OPEN_FILE");
            {
                std::string hl;
                CHECK(noErrors(&hl), "the log lints clean after all of that: %s", hl.c_str());
            }

            // Sort and Organize: records by CALL (descending), CALL first in every record.
            run("Sort & Organize...");
            NSWindow *ow = windowTitled(@"Sort and Organize");
            NSTableView *ot = ow ? findTable(ow.contentView) : nil;
            if (ow && ot) {
                NSMutableArray *combos = [NSMutableArray array], *pops = [NSMutableArray array], *boxes = [NSMutableArray array];
                collect(ow.contentView, NSComboBox.class, combos);
                collect(ow.contentView, NSPopUpButton.class, pops);
                collect(ow.contentView, NSButton.class, boxes);
                CHECK(combos.count == 3 && pops.count == 3 && [((NSComboBox *)combos[0]).stringValue isEqualToString:@"QSO_DATE"] &&
                          [((NSComboBox *)combos[1]).stringValue isEqualToString:@"TIME_ON"],
                      "three sort keys, date and time by default");
                ((NSComboBox *)combos[0]).stringValue = @"call";
                ((NSComboBox *)combos[1]).stringValue = @"";
                [(NSPopUpButton *)pops[0] selectItemWithTitle:@"Descending"];
                for (NSButton *b in boxes)
                    if ([b.title hasPrefix:@"Put the fields"] && b.state != NSControlStateValueOn) [b performClick:nil];
                NSInteger callRow = -1;
                for (NSInteger r = 0; r < [ot.dataSource numberOfRowsInTableView:ot]; ++r)
                    if ([cell(ot, r, @"1") isEqualToString:@"CALL"]) callRow = r;
                CHECK(callRow == 2, "the fields in the Log Table's order: CALL third (%ld)", (long)callRow);
                [ot selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)callRow] byExtendingSelection:NO];
                [findButton(ow.contentView, @"Move Up") performClick:nil];
                [findButton(ow.contentView, @"Move Up") performClick:nil];
                CHECK([cell(ot, 0, @"1") isEqualToString:@"CALL"] && ot.selectedRow == 0, "CALL moved to the top, still selected");
                [ow.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(ow.contentView) == 0, "Sort and Organize controls do not overlap (%d)", overlaps(ow.contentView));
                snapshot(ow, "sort-organize");
                int undo = H.undoActions;
                [findButton(ow.contentView, @"Apply") performClick:nil];
                pump(0.2);
                std::vector<std::string> order;
                bool callFirst = true;
                for (size_t p = H.doc.find("<EOH>"); (p = H.doc.find('\n', p)) != std::string::npos;) {
                    ++p;
                    if (H.doc.compare(p, 1, "<") != 0) continue;
                    callFirst &= H.doc.compare(p, 6, "<CALL:") == 0;
                    size_t v = H.doc.find('>', p) + 1;
                    order.push_back(H.doc.substr(v, H.doc.find(' ', v) - v));
                }
                CHECK(order == std::vector<std::string>({"W8NEW", "W1AW", "K1AE", "K1AD", "DL1AB"}) && callFirst && H.undoActions == undo + 1,
                      "sorted by CALL descending, CALL first, one undo step:\n%s", H.doc.c_str());
                CHECK(status(ow).find("Sorted 5 records by CALL (descending). Put the fields of 4 records in order.") == 0,
                      "organize status: %s", status(ow).c_str());
                CHECK(ini().find("organizeSort=CALL:d\n") != std::string::npos && ini().find("organizeFields=CALL,QSO_DATE,TIME_ON,") != std::string::npos,
                      "the choices are remembered");
                {
                    std::string hl;
                    CHECK(noErrors(&hl), "still clean after organizing: %s", hl.c_str());
                }
                [ow orderOut:nil];
            }
            // From the Log Table: its sort fills in the window.
            run("Log Table...");
            NSWindow *tw2 = windowTitled(@"Log Table");
            NSTableView *tt = tw2 ? findTable(tw2.contentView) : nil;
            if (tt) {
                NSInteger timeCol = -1;
                for (NSTableColumn *c in tt.tableColumns)
                    if ([c.title isEqualToString:@"TIME_ON"]) timeCol = c.identifier.integerValue;
                tt.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:[NSString stringWithFormat:@"%ld", (long)timeCol] ascending:NO] ];
                [findButton(tw2.contentView, @"Organize Log...") performClick:nil];
                NSWindow *ow2 = windowTitled(@"Sort and Organize");
                NSMutableArray *combos = [NSMutableArray array], *pops = [NSMutableArray array];
                if (ow2) {
                    collect(ow2.contentView, NSComboBox.class, combos);
                    collect(ow2.contentView, NSPopUpButton.class, pops);
                }
                CHECK(combos.count == 3 && [((NSComboBox *)combos[0]).stringValue isEqualToString:@"TIME_ON"] &&
                          ((NSPopUpButton *)pops[0]).indexOfSelectedItem == 1 && ((NSComboBox *)combos[1]).stringValue.length == 0,
                      "Organize Log... takes the table's sort (TIME_ON descending)");
                [ow2 orderOut:nil];
                tt.sortDescriptors = @[];
                [tw2 orderOut:nil];
            }

            // WWFF and SOTA: the tracker and the export follow the program.
            auto spec = [](const char *name, const std::string &v) { return "<" + std::string(name) + ":" + std::to_string(v.size()) + ">" + v + " "; };
            auto prec = [&](const char *call, const char *date, const char *time, const char *refField, const char *ref) {
                return spec("CALL", call) + spec("QSO_DATE", date) + spec("TIME_ON", time) + spec("BAND", "40m") + spec("MODE", "CW") +
                       spec("STATION_CALLSIGN", "KW9D") + spec(refField, ref) + "<EOR>\n";
            };
            H.doc = "programs\n<ADIF_VER:5>3.1.7\n<EOH>\n" + prec("K1AA", "20261006", "1500", "MY_WWFF_REF", "KFF-1234") +
                    prec("K1AB", "20261006", "1501", "MY_WWFF_REF", "KFF-1234") + prec("K1AC", "20261006", "1502", "MY_WWFF_REF", "KFF-1234") +
                    prec("N7AA", "20261007", "1800", "MY_SOTA_REF", "W7A/AE-001") + prec("N7AB", "20261007", "1801", "MY_SOTA_REF", "W7A/AE-001") +
                    prec("N7AC", "20261007", "1802", "MY_SOTA_REF", "W7A/AE-001") + prec("N7AD", "20261007", "1803", "MY_SOTA_REF", "W7A/AE-001");
            H.path = "/tmp/programs.adi";
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.5);
            run("Activation Tracker...");
            NSWindow *aw = windowTitled(@"Activation Tracker");
            NSTableView *at = aw ? findTable(aw.contentView) : nil;
            NSPopUpButton *prog = aw ? findPopup(aw.contentView) : nil;
            if (at && prog) {
                CHECK(tableRows(at) == 0 && [labelWithLines(aw.contentView, 2) containsString:@"No POTA activations"], "no POTA here");
                [prog selectItemWithTitle:@"WWFF"];
                [prog sendAction:prog.action to:prog.target];
                CHECK(tableRows(at) == 1 && [cell(at, 0, @"0") isEqualToString:@"KFF-1234"] && [cell(at, 0, @"3") isEqualToString:@"3"] &&
                          [cell(at, 0, @"4") isEqualToString:@"41 more"],
                      "WWFF: %s %s %s", cell(at, 0, @"0").UTF8String, cell(at, 0, @"3").UTF8String, cell(at, 0, @"4").UTF8String);
                CHECK([labelWithLines(aw.contentView, 2) containsString:@"KFF-1234 (all days): 3 QSOs, 41 more to activate"],
                      "WWFF headline: %s", labelWithLines(aw.contentView, 2).UTF8String);
                [prog selectItemWithTitle:@"SOTA"];
                [prog sendAction:prog.action to:prog.target];
                CHECK(tableRows(at) == 1 && [cell(at, 0, @"0") isEqualToString:@"W7A/AE-001"] && [cell(at, 0, @"4") isEqualToString:@"done"],
                      "SOTA: %s %s", cell(at, 0, @"0").UTF8String, cell(at, 0, @"4").UTF8String);
                CHECK([labelWithLines(aw.contentView, 2) containsString:@"W7A/AE-001 on 2026-10-07: 4 stations, points scored"],
                      "SOTA headline: %s", labelWithLines(aw.contentView, 2).UTF8String);
                CHECK(ini().find("trackerProgram=SOTA") != std::string::npos, "the program is remembered");
                [aw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(aw.contentView) == 0, "Tracker with the program row does not overlap (%d)", overlaps(aw.contentView));
                snapshot(aw, "activation-tracker-sota");
                [findButton(aw.contentView, @"Export Logs...") performClick:nil];
                NSWindow *pw = windowTitled(@"Export Activation Logs");
                NSTableView *pt = pw ? findTable(pw.contentView) : nil;
                CHECK(pt && tableRows(pt) == 1 && [cell(pt, 0, @"0") isEqualToString:@"KW9D_W7A-AE-001_20261007.adi"], "SOTA file: %s",
                      pt ? cell(pt, 0, @"0").UTF8String : "");
                if (pw && pt) {
                    [findButton(pw.contentView, @"Save 1 File") performClick:nil];
                    // The folder chosen in the POTA export earlier is remembered.
                    NSString *sf = [NSString stringWithContentsOfFile:[[tmp stringByAppendingPathComponent:@"out"]
                                                                          stringByAppendingPathComponent:@"KW9D_W7A-AE-001_20261007.adi"]
                                                             encoding:NSUTF8StringEncoding
                                                                error:nil];
                    CHECK([sf containsString:@"<MY_SOTA_REF:10>W7A/AE-001"] && [sf containsString:@"<CALL:4>N7AD"], "SOTA file written:\n%s",
                          sf.UTF8String);
                    NSPopUpButton *ep = findPopupWith(pw.contentView, @"WWFF");
                    [ep selectItemWithTitle:@"WWFF"];
                    [ep sendAction:ep.action to:ep.target];
                    CHECK(tableRows(pt) == 1 && [cell(pt, 0, @"0") isEqualToString:@"KW9D @ KFF-1234 20261006.adi"], "WWFF file: %s",
                          cell(pt, 0, @"0").UTF8String);
                    [pw.contentView layoutSubtreeIfNeeded];
                    CHECK(overlaps(pw.contentView) == 0, "Export with the program row does not overlap (%d)", overlaps(pw.contentView));
                    snapshot(pw, "export-wwff");
                    [pw orderOut:nil];
                }
                [prog selectItemWithTitle:@"POTA"];
                [prog sendAction:prog.action to:prog.target];
                [aw orderOut:nil];
            }

            // Settings: Update the country file (fixture), saved beside ADIFLint.ini.
            run("Settings...");
            NSWindow *setw = settingsWindow();
            NSView *country = setw ? viewWithIdentifier(setw.contentView, @"settings.country") : nil;
            CHECK(country && findButton(country, @"Update"), "Country Data section with Update");
            if (country) {
                auto countryStatus = [&]() {
                    NSMutableArray *labels = [NSMutableArray array];
                    collect(country, NSTextField.class, labels);
                    return std::string(((NSTextField *)labels.lastObject).stringValue.UTF8String);
                };
                CHECK(countryStatus().find("(installed with ADIF Lint)") != std::string::npos, "country status: %s", countryStatus().c_str());
                [findButton(country, @"Update") performClick:nil];
                for (int i = 0; i < 40 && countryStatus().find("Updated") == std::string::npos; ++i) pump(0.05);
                CHECK(countryStatus().find("Updated to bigcty-test") == 0 &&
                          [[NSFileManager defaultManager] fileExistsAtPath:[tmp stringByAppendingPathComponent:@"ADIFLint-cty.csv"]],
                      "country file updated: %s", countryStatus().c_str());
                closeSettings();
            }
        }

        // ── Check Log: every problem, and the known repairs applied together ──
        {
            H.doc = "check\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                    "<CALL:4>k1aa <QSO_DATE:10>2026-10-06 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>USB <STATION_CALLSIGN:4>KW9D <EOR>\n"
                    "<CALL:4>K1BB <QSO_DATE:8>20261006 <TIME_ON:5>22:05 <FREQ:5>14074 <BAND:3>20m <MODE:3>FT8 <SAT_NAME:4>AO-7 "
                    "<STATION_CALLSIGN:4>KW9D <EOR>\n";
            H.path = "/tmp/check.adi";
            H.pos = 0;
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.5);
            run("Check Log...");
            NSWindow *cw = windowTitled(@"Check Log");
            NSTableView *ct = cw ? findTable(cw.contentView) : nil;
            long rows = ct ? (long)[ct.dataSource numberOfRowsInTableView:ct] : -1L;
            NSInteger modeRow = -1;
            for (NSInteger r = 0; r < rows; ++r)
                if ([cell(ct, r, @"5") isEqualToString:@"MODE SSB, SUBMODE USB"]) modeRow = r;
            CHECK(cw && rows == 6 && modeRow >= 0 && [cell(ct, modeRow, @"0") isEqualToString:@"1"],
                  "Check Log lists 6 problems, MODE USB with its repair (%ld rows)", rows);
            if (cw) {
                [cw.contentView layoutSubtreeIfNeeded];
                snapshot(cw, "check-log");
                CHECK(overlaps(cw.contentView) == 0, "Check Log does not overlap (%d)", overlaps(cw.contentView));
            }
            NSButton *repair = cw ? findButton(cw.contentView, @"Repair 6 Ticked") : nil;
            CHECK(repair != nil, "the button counts the 6 ticked repairs");
            [repair performClick:nil];
            pump(0.5);
            auto has = [](const std::string &x) { return H.doc.find(x) != std::string::npos; };
            CHECK(has("<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>SSB") && has("<SUBMODE:3>USB") &&
                      has("<TIME_ON:4>2205 <FREQ:6>14.074") && has("<PROP_MODE:3>SAT"),
                  "the repairs, as one change:\n%s", H.doc.c_str());
            NSString *head = cw ? labelWithLines(cw.contentView, 2) : nil;
            CHECK([head isEqualToString:@"No problems found."], "nothing left: %s", head.UTF8String);

            // The Record Panel's right-click repair.
            H.doc = "panel\n<ADIF_VER:5>3.1.7\n<EOH>\n<CALL:4>K1CC <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>FT4 <EOR>\n";
            H.pos = (intptr_t)H.doc.find("<MODE");
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.5);
            CHECK(labelContaining(H.panelView, @"1 error, 0 warnings") != nil, "the panel's log line counts the error");
            NSTableView *pt = findTable(H.panelView);
            id panel = pt.menu.delegate;
            NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:nil keyEquivalent:@""];
            item.tag = 4;  // MODE, the record's fifth field
            if ([panel respondsToSelector:@selector(repairRow:)]) [panel performSelector:@selector(repairRow:) withObject:item];
            pump(0.3);
            CHECK(has("<MODE:4>MFSK <SUBMODE:3>FT4 <EOR>"), "the panel repaired MODE FT4:\n%s", H.doc.c_str());
            CHECK(labelContaining(H.panelView, @"No problems") != nil, "the log line after the repair");

            // The log line: QSOs waiting for a service the log uses, and today's activation.
            std::string today = utcDate();
            H.doc = "health\n<ADIF_VER:5>3.1.7\n<EOH>\n<CALL:4>K1AA <QSO_DATE:8>" + today +
                    " <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <MY_POTA_REF:7>US-7929 "
                    "<QRZCOM_QSO_UPLOAD_STATUS:1>Y <EOR>\n<CALL:4>K1AB <QSO_DATE:8>" + today +
                    " <TIME_ON:4>1201 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <MY_POTA_REF:7>US-7929 <EOR>\n";
            H.pos = 0;
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.5);
            NSString *line = labelContaining(H.panelView, @"to upload");
            CHECK([line containsString:@"to upload: QRZ 1"] && [line containsString:@"US-7929 today: 2 of 10"] &&
                      ![line containsString:@"LoTW"],
                  "the log line: %s", line.UTF8String);

            // Problems with no repair: their field is named, and they have no tick box. A service
            // that only says N (QRZ.com writes EQSL_QSL_SENT N) isn't "to upload".
            H.doc = "norepair\n<ADIF_VER:5>3.1.7\n<EOH>\n<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m "
                    "<MODE:4>DATA <USER_DEFINED_9:8>20230721 <QRZCOM_QSO_UPLOAD_STATUS:1>Y <EQSL_QSL_SENT:1>N <EOR>\n";
            H.pos = 0;
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.5);
            run("Check Log...");
            long nr = ct ? (long)[ct.dataSource numberOfRowsInTableView:ct] : -1L;
            bool named = nr == 2, hidden = nr == 2;
            for (NSInteger r = 0; r < nr; ++r) {
                NSString *field = cell(ct, r, @"3");
                named &= [field isEqualToString:@"MODE"] || [field isEqualToString:@"USER_DEFINED_9"];
                NSView *tick = [ct.delegate tableView:ct viewForTableColumn:[ct tableColumnWithIdentifier:@"__use"] row:r];
                hidden &= tick.hidden;
            }
            CHECK(named && hidden, "no-repair rows: field named, no tick box (%ld rows)", nr);
            NSString *noEqsl = labelContaining(H.panelView, @"error");
            CHECK(noEqsl && ![noEqsl containsString:@"eQSL"] && ![noEqsl containsString:@"to upload"], "N alone isn't a service in use: %s",
                  noEqsl.UTF8String);

            // A problem repeated in many records is one row; repairing it repairs them all.
            H.doc = "grouped\n<ADIF_VER:5>3.1.7\n<EOH>\n";
            for (int i = 0; i < 3; ++i)
                H.doc += "<CALL:4>K1A" + std::to_string(i) + " <QSO_DATE:10>2026-10-06 <TIME_ON:4>120" + std::to_string(i) +
                         " <BAND:3>20m <MODE:2>CW <IOTA:4>none <USER_DEFINED_9:8>20230721 <EOR>\n";
            H.pos = 0;
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.5);
            run("Check Log...");
            long gr = ct ? (long)[ct.dataSource numberOfRowsInTableView:ct] : -1L;
            NSString *firstWhere = gr > 0 ? cell(ct, 0, @"0") : @"";
            CHECK(gr == 3 && [firstWhere isEqualToString:@"1 +2"] && [cell(ct, 0, @"4") hasPrefix:@"(3 records) "],
                  "three problems in three records: three rows (%ld), the first '%s'", gr, firstWhere.UTF8String);
            if (cw) {
                [cw.contentView layoutSubtreeIfNeeded];
                snapshot(cw, "check-log-grouped");
                CHECK(overlaps(cw.contentView) == 0, "Check Log with grouping does not overlap");
            }
            NSButton *repairAll = cw ? findButton(cw.contentView, @"Repair 6 Ticked") : nil;
            CHECK(repairAll != nil, "two ticked rows repair six problems");
            [repairAll performClick:nil];
            pump(0.4);
            CHECK(!has("2026-10-06") && !has("<IOTA") && has("<USER_DEFINED_9"), "dates and IOTA none repaired in every record:\n%s",
                  H.doc.c_str());
            [cw close];
        }

        // ── Log Table as a spreadsheet ──
        {
            NSString *savedClipboard = [NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString];
            H.doc = "grid\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                    "<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <EOR>\n"
                    "<CALL:4>K1BB <QSO_DATE:8>20261006 <TIME_ON:4>2205 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <EOR>\n"
                    "<CALL:4>K1CC <QSO_DATE:8>20261006 <TIME_ON:4>2210 <BAND:3>40m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D <EOR>\n";
            H.path = "/tmp/grid.adi";
            H.pos = 0;
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.5);
            run("Log Table...");
            NSWindow *gw = windowTitled(@"Log Table");
            NSTableView *gt = gw ? findTable(gw.contentView) : nil;
            id tw = gt.delegate;
            auto has = [](const std::string &x) { return H.doc.find(x) != std::string::npos; };
            auto colOf = [&](NSString *title) -> NSInteger {
                for (NSTableColumn *c in gt.tableColumns)
                    if ([c.title isEqualToString:title]) return c.identifier.integerValue;
                return -1;
            };
            auto shownCol = [&](NSString *title) { return [gt columnWithIdentifier:[NSString stringWithFormat:@"%ld", (long)colOf(title)]]; };
            auto key = [&](unsigned short code, NSString *chars, NSEventModifierFlags mods) {
                NSEvent *e = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:mods timestamp:0
                                          windowNumber:gw.windowNumber context:nil characters:chars charactersIgnoringModifiers:chars
                                             isARepeat:NO keyCode:code];
                [gt keyDown:e];
            };
            // The cell being edited: the field editor's delegate (a view-based table has no editedRow).
            auto editing = [&]() -> NSTextField * {
                id fr = gw.firstResponder;
                if (![fr isKindOfClass:NSTextView.class]) return nil;
                id f = ((NSTextView *)fr).delegate;
                return [f isKindOfClass:NSTextField.class] && [(NSView *)f isDescendantOf:gt] ? (NSTextField *)f : nil;
            };
            auto editedRow = [&]() { return editing() ? [gt rowForView:editing()] : (NSInteger)-1; };
            auto editedCol = [&]() { return editing() ? [gt columnForView:editing()] : (NSInteger)-1; };
            auto editor = [&]() { return editing() ? (NSTextView *)gw.firstResponder : (NSTextView *)nil; };
            auto command = [&](SEL sel) {  // a key pressed while a cell is edited
                NSTextField *field = editing();
                return field ? (BOOL)[tw control:field textView:editor() doCommandBySelector:sel] : NO;
            };
            auto menuItem = [&](NSMenu *menu, NSString *title) {
                NSInteger i = [menu indexOfItemWithTitle:title];
                CHECK(i >= 0, "menu item %s", title.UTF8String);
                if (i >= 0) [menu performActionForItemAtIndex:i];
                pump(0.1);
            };
            auto select = [&](std::vector<NSInteger> rows) {
                NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
                for (NSInteger r : rows) [set addIndex:(NSUInteger)r];
                [gt selectRowIndexes:set byExtendingSelection:NO];
            };
            CHECK(gt && [tw valueForKey:@"spreadsheet"] && [[tw valueForKey:@"spreadsheet"] boolValue], "the Log Table is a spreadsheet");
            if (gt) {
                // Return edits the active cell; Tab saves and edits the next cell; Return saves and moves down.
                select({0});
                [tw setValue:@(colOf(@"CALL")) forKey:@"activeColumn"];
                int undo = H.undoActions;
                key(36, @"\r", 0);
                CHECK(editedRow() == 0 && editedCol() == shownCol(@"CALL"), "Return edits CALL (%ld, %ld)", (long)editedRow(),
                      (long)editedCol());
                editor().string = @"k1ax";
                CHECK(command(@selector(insertTab:)) && has("<CALL:4>k1ax <QSO_DATE") && editedCol() == shownCol(@"BAND"),
                      "Tab saved CALL and edits BAND:\n%s", H.doc.c_str());
                editor().string = @"17m";
                CHECK(command(@selector(insertNewline:)) && has("<BAND:3>17m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <EOR>\n<CALL:4>K1BB") &&
                          editedRow() == -1 && gt.selectedRow == 1 && H.undoActions == undo + 2,
                      "Return saved BAND and moved down; one undo step per cell");
                // Typing starts editing the active cell with the character; Esc puts the value back.
                key(18, @"1", 0);
                CHECK(editedRow() == 1 && [editor().string isEqualToString:@"1"], "typing starts editing");
                CHECK(command(@selector(cancelOperation:)) && editedRow() == -1 &&
                          has("<CALL:4>K1BB <QSO_DATE:8>20261006 <TIME_ON:4>2205 <BAND:3>20m"),
                      "Esc leaves BAND as it was");
                snapshot(gw, "log-table-grid");

                // Fill Down: the first selected row's MODE to the others.
                select({0, 1, 2});
                [tw setValue:@(colOf(@"MODE")) forKey:@"activeColumn"];
                menuItem(gt.menu, @"Fill Down");
                CHECK(has("<CALL:4>K1CC <QSO_DATE:8>20261006 <TIME_ON:4>2210 <BAND:3>40m <MODE:2>CW"), "MODE filled down:\n%s", H.doc.c_str());

                // Copy: the selected rows with a heading row, tab-separated, dates and times readable.
                select({0, 1});
                menuItem(gt.menu, @"Copy");
                NSString *copied = [NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString];
                CHECK([copied hasPrefix:@"QSO_DATE\tTIME_ON\tCALL\tBAND\tMODE\tSTATION_CALLSIGN\r\n2026-10-06\t22:00\tk1ax\t17m\tCW\tKW9D\r\n"],
                      "copied:\n%s", copied.UTF8String);

                // Paste with a heading row and nothing selected: new QSOs at the end.
                [NSPasteboard.generalPasteboard clearContents];
                [NSPasteboard.generalPasteboard setString:@"CALL\tQSO_DATE\tTIME_ON\tBAND\tMODE\r\nN0NEW\t2026-10-07\t01:15\t40m\tSSB\r\n"
                                                  forType:NSPasteboardTypeString];
                [gt deselectAll:nil];
                undo = H.undoActions;
                menuItem(gt.menu, @"Paste");
                CHECK(has("<CALL:5>N0NEW <QSO_DATE:8>20261007 <TIME_ON:4>0115 <BAND:3>40m <MODE:3>SSB <EOR>") && H.undoActions == undo + 1,
                      "pasted rows become new QSOs:\n%s", H.doc.c_str());
                // Paste a block of cells from the active cell down.
                [NSPasteboard.generalPasteboard clearContents];
                [NSPasteboard.generalPasteboard setString:@"15m\tFT8\r\n10m\tSSB\r\n" forType:NSPasteboardTypeString];
                select({1});
                [tw setValue:@(colOf(@"BAND")) forKey:@"activeColumn"];
                menuItem(gt.menu, @"Paste");
                CHECK(has("<CALL:4>K1BB <QSO_DATE:8>20261006 <TIME_ON:4>2205 <BAND:3>15m <MODE:3>FT8") &&
                          has("<CALL:4>K1CC <QSO_DATE:8>20261006 <TIME_ON:4>2210 <BAND:3>10m <MODE:3>SSB"),
                      "a block pasted into BAND and MODE of two rows:\n%s", H.doc.c_str());

                // Delete clears the active cell; Command-Delete deletes the rows.
                select({2});
                [tw setValue:@(colOf(@"STATION_CALLSIGN")) forKey:@"activeColumn"];
                key(51, @"\x7f", 0);
                CHECK(has("<BAND:3>10m <MODE:3>SSB <EOR>"), "Delete removed STATION_CALLSIGN from K1CC:\n%s", H.doc.c_str());
                NSInteger newRow = -1;
                for (NSInteger r = 0; r < [gt.dataSource numberOfRowsInTableView:gt]; ++r)
                    if ([cell(gt, r, [NSString stringWithFormat:@"%ld", (long)colOf(@"CALL")]) isEqualToString:@"N0NEW"]) newRow = r;
                select({newRow});
                key(51, @"\x7f", NSEventModifierFlagCommand);
                CHECK(!has("N0NEW") && has("K1CC"), "Command-Delete deleted N0NEW only");

                // Add Row: today's date and time, the station's fields, and CALL being edited.
                [findButton(gw.contentView, @"Add Row") performClick:nil];
                pump(0.1);
                CHECK(editedCol() == shownCol(@"CALL") && has("<QSO_DATE:8>" + utcDate()), "Add Row: a new QSO, CALL edited (%ld)",
                      (long)editedCol());
                if (editedRow() >= 0) {
                    editor().string = @"W9NEW";
                    command(@selector(insertNewline:));
                }
                // The last record had STATION_CALLSIGN cleared above, so BAND and MODE are what carry over.
                size_t w9 = H.doc.find("<CALL:5>W9NEW");
                size_t w9b = w9 == std::string::npos ? 0 : H.doc.rfind("\n", w9) + 1;
                CHECK(w9 != std::string::npos &&
                          H.doc.compare(w9b, std::string("<QSO_DATE:8>" + utcDate()).size(), "<QSO_DATE:8>" + utcDate()) == 0 &&
                          H.doc.find("<BAND:3>10m <MODE:3>SSB", w9b) < w9,
                      "the new QSO: today's date, BAND and MODE carried from the last record, CALL typed:\n%s", H.doc.c_str());

                // Add a field as a column, fill one cell, then remove the field from every record.
                menuItem(gt.headerView.menu, @"Add Field...");
                NSMutableArray *combos = [NSMutableArray array];
                collect(gw.contentView, NSComboBox.class, combos);
                NSComboBox *addName = nil;
                for (NSComboBox *c in combos)
                    if ([c.placeholderString isEqualToString:@"e.g. RST_SENT"]) addName = c;
                CHECK(addName && !addName.superview.hidden, "Add field row shown");
                addName.stringValue = @"rst_sent";
                [findButton(gw.contentView, @"Add Column") performClick:nil];
                pump(0.1);
                CHECK(colOf(@"RST_SENT") > 0 && [[tw valueForKey:@"activeColumn"] integerValue] == colOf(@"RST_SENT"),
                      "RST_SENT column added and active");
                select({0});
                key(36, @"\r", 0);
                editor().string = @"599";
                command(@selector(insertNewline:));
                CHECK(has("<CALL:4>k1ax") && has("<RST_SENT:3>599 <EOR>"), "RST_SENT typed into the new column:\n%s", H.doc.c_str());
                void (^menuOpen)(NSInteger) = [tw valueForKey:@"onHeaderMenuOpen"];
                menuOpen(colOf(@"RST_SENT"));
                menuItem(gt.headerView.menu, @"Remove RST_SENT from Every Record");
                CHECK(!has("RST_SENT") && colOf(@"RST_SENT") < 0, "RST_SENT removed from every record");
                [gw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(gw.contentView) == 0, "Log Table controls do not overlap (%d)", overlaps(gw.contentView));
                {
                    std::string hl;
                    CHECK(noErrors(&hl), "the log is clean after all that: %s", hl.c_str());
                }
                [gw orderOut:nil];
            }
            [NSPasteboard.generalPasteboard clearContents];
            if (savedClipboard) [NSPasteboard.generalPasteboard setString:savedClipboard forType:NSPasteboardTypeString];
        }

        // ── Log Table: an edit goes into the record edited, or into none ──
        {
            run("Log Table...");
            pump(0.3);
            auto pane = []() -> NSView * {
                NSWindow *lw = windowTitled(@"Log Table");
                return lw ? panelView(lw) : nil;
            };
            CHECK(pane() && findTable(pane()) && panelShown(windowTitled(@"Log Table")), "the Log Table on its own, for its edits");
            editChecks("on its own", pane, nullptr);
            [findButton(pane(), @"Close") performClick:nil];
            pump(0.2);
        }

        // ── Station profiles and activations ──
        {
            NSString *work = [tmp stringByAppendingPathComponent:@"activations"];
            [[NSFileManager defaultManager] createDirectoryAtPath:work withIntermediateDirectories:YES attributes:nil error:nil];
            run("Settings...");
            NSWindow *sw = settingsWindow();
            [(NSButton *)viewWithIdentifier(sw.contentView, @"settings.nav.profiles") performClick:nil];
            pump(0.1);
            NSView *profilesPage = viewWithIdentifier(sw.contentView, @"settings.page.profiles");
            CHECK(profilesPage && !profilesPage.hidden, "Settings opens at its Profiles");
            [(NSButton *)viewWithIdentifier(sw.contentView, @"settings.profiles.add") performClick:nil];
            pump(0.1);
            NSStackView *plist = (NSStackView *)viewWithIdentifier(sw.contentView, @"settings.profiles.list");
            NSView *card = plist.arrangedSubviews.firstObject;
            auto box = [&](NSString *ident) { return card ? (NSTextField *)viewWithIdentifier(card, ident) : nil; };
            NSTextField *nameBox = box(@"profile.name");
            bool nameFocused = [sw.firstResponder isKindOfClass:NSTextView.class] && ((NSTextView *)sw.firstResponder).delegate == (id)nameBox;
            CHECK(plist.arrangedSubviews.count == 1 && card && !viewWithIdentifier(card, @"profile.body").hidden &&
                      [nameBox.stringValue isEqualToString:@"Profile 1"] && nameFocused,
                  "Station Profiles: a profile added, open, its name ready to type (%lu cards)", (unsigned long)plist.arrangedSubviews.count);
            auto saveProfile = [&] {
                [findButton(card, @"Save") performClick:nil];
                pump(0.1);
            };
            nameBox.stringValue = @"Portable";
            box(@"profile.field.STATION_CALLSIGN").stringValue = @"kw9d";
            box(@"profile.field.MY_GRIDSQUARE").stringValue = @"en52WA";
            box(@"profile.field.TX_PWR").stringValue = @"5W";
            saveProfile();
            CHECK([box(@"profile.status").stringValue containsString:@"number of watts"] && [findButton(card, @"Revert") isEnabled],
                  "a power with its unit is refused, and the edits kept to fix: %s", box(@"profile.status").stringValue.UTF8String);
            box(@"profile.field.TX_PWR").stringValue = @"5";
            box(@"profile.field.MY_RIG").stringValue = @"Elecraft T1";
            ((NSComboBox *)viewWithIdentifier(card, @"profile.tqslLocation")).stringValue = @"Portable";  // its TQSL Station Location
            // Its QSOs go to the W1AW logbook (Accounts set that account up above).
            NSPopUpButton *qrzLink = (NSPopUpButton *)viewWithIdentifier(card, @"profile.link.qrz-logbook");
            NSPopUpButton *lotwLink = (NSPopUpButton *)viewWithIdentifier(card, @"profile.link.lotw");
            CHECK(qrzLink && lotwLink && [qrzLink indexOfItemWithTitle:@"W1AW"] >= 0 && [qrzLink.titleOfSelectedItem isEqualToString:@"By the log's callsign"],
                  "the profile chooses among the logbook accounts (%ld items)", (long)qrzLink.numberOfItems);
            [qrzLink selectItemWithTitle:@"W1AW"];
            saveProfile();
            NSString *saved = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint-profiles.adi"]
                                                        encoding:NSUTF8StringEncoding
                                                           error:nil];
            CHECK([saved containsString:@"<APP_ADIFLINT_PROFILE:8>Portable <STATION_CALLSIGN:4>KW9D <MY_GRIDSQUARE:6>EN52wa"] &&
                      [saved containsString:@"<TX_PWR:1>5"] && [saved containsString:@"<MY_RIG:11>Elecraft T1"] &&
                      [saved containsString:@"<APP_ADIFLINT_TQSL:8>Portable"] && [saved containsString:@"<APP_ADIFLINT_LINK_QRZ_LOGBOOK:4>W1AW"] &&
                      ![saved containsString:@"APP_ADIFLINT_LINK_LOTW"],
                  "the profile saved, with its TQSL Station Location and QRZ.com Logbook: %s", saved.UTF8String);
            NSTextField *title = box(@"profile.title");
            CHECK([card.identifier isEqualToString:@"settings.profile.Portable"] && [title.stringValue isEqualToString:@"Portable"] &&
                      !viewWithIdentifier(card, @"profile.lotw").hidden && ![findButton(card, @"Revert") isEnabled] &&
                      [box(@"profile.status").stringValue isEqualToString:@"Saved Portable."],
                  "its card renamed, the LoTW pill shown, nothing left to revert: %s", box(@"profile.status").stringValue.UTF8String);
            // Activate: the profile in use now; Default: the one in use when Nextpad++ starts. Your Station's control follows.
            [(NSButton *)viewWithIdentifier(card, @"profile.activate") performClick:nil];
            pump(0.1);
            NSSegmentedControl *inUse = (NSSegmentedControl *)viewWithIdentifier(sw.contentView, @"settings.station.profile");
            CHECK(!viewWithIdentifier(card, @"profile.newqso").hidden && viewWithIdentifier(card, @"profile.activate").hidden &&
                      [inUse isKindOfClass:NSSegmentedControl.class] && inUse.segmentCount == 2 && inUse.selectedSegment == 1 &&
                      [[inUse labelForSegment:0] isEqualToString:@"Log's Own"] && [[inUse labelForSegment:1] isEqualToString:@"Portable"],
                  "Activate: its Active pill, and Your Station's control on Portable (%ld)", (long)inUse.selectedSegment);
            [(NSButton *)viewWithIdentifier(card, @"profile.makedefault") performClick:nil];
            pump(0.1);
            NSString *profileIni = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil] ?: @"";
            CHECK(!viewWithIdentifier(card, @"profile.default").hidden && viewWithIdentifier(card, @"profile.makedefault").hidden &&
                      [profileIni containsString:@"profileDefault=Portable\n"] && [profileIni containsString:@"qsoProfile=Portable\n"],
                  "Default: its Default pill, kept as the default");
            inUse = (NSSegmentedControl *)viewWithIdentifier(sw.contentView, @"settings.station.profile");
            inUse.selectedSegment = 0;
            [inUse sendAction:inUse.action to:inUse.target];
            pump(0.1);
            CHECK(viewWithIdentifier(card, @"profile.newqso").hidden && !viewWithIdentifier(card, @"profile.activate").hidden,
                  "Your Station's control back on Log's Own: the profile is no longer active");
            [sw.contentView layoutSubtreeIfNeeded];
            snapshot(sw, "settings-profiles");
            CHECK(overlaps(sw.contentView) == 0, "Settings' Profiles does not overlap (%d)", overlaps(sw.contentView));

            // The TQSL certificate, in the profile's popup: TQSL's certificates listed; one whose key has a passphrase asks for it,
            // tests it against the key and keeps it in the Keychain; one whose key this Mac lacks, or one the old TQSL password
            // unlocks, is kept without asking.
            {
                using namespace tqslfixture;
                Key club = makeKey(), mine = makeKey(), old = makeKey();
                NSFileManager *fm = NSFileManager.defaultManager;
                for (NSString *d in @[ @"certs", @"keys" ])
                    [fm createDirectoryAtPath:[tqslDir stringByAppendingPathComponent:d] withIntermediateDirectories:YES attributes:nil error:nil];
                std::string user = pem("CERTIFICATE", certificate(club, "W9CLB", 4242, "2015-01-01", "", 291)) +
                                   pem("CERTIFICATE", certificate(mine, "KW9D", 77, "2010-01-01", "", 291)) +
                                   pem("CERTIFICATE", certificate(old, "K9OLD", 55, "2010-01-01", "", 291));
                [[NSData dataWithBytes:user.data() length:user.size()] writeToFile:[tqslDir stringByAppendingPathComponent:@"certs/user"] atomically:YES];
                // KW9D's key is not on this Mac; K9OLD's passphrase is the TQSL password Settings kept before ("test" in the tests).
                for (auto [key, call, pass] : {std::tuple{&club, "W9CLB", @"club pass"}, std::tuple{&old, "K9OLD", @"test"}}) {
                    std::string file = keyRecord(*key, call, privateKeyPem(*key, "pkcs8", pass));
                    [[NSData dataWithBytes:file.data() length:file.size()] writeToFile:[tqslDir stringByAppendingPathComponent:[@"keys/" stringByAppendingString:@(call)]]
                                                                         atomically:YES];
                }
                NSPopUpButton *certs = (NSPopUpButton *)viewWithIdentifier(card, @"profile.certificate");
                auto note = [&] { return std::string(box(@"profile.certificateNote").stringValue.UTF8String ?: ""); };
                auto choose = [&](NSString *prefix) {
                    for (NSMenuItem *item in certs.itemArray)
                        if ([item.title hasPrefix:prefix]) {
                            [certs selectItem:item];
                            [certs sendAction:certs.action to:certs.target];
                            pump(0.1);
                            return;
                        }
                };
                auto profilesFile = [&] {
                    return [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint-profiles.adi"] encoding:NSUTF8StringEncoding
                                                        error:nil] ?: @"";
                };
                CHECK([certs.titleOfSelectedItem isEqualToString:@"The Station Location's own"], "no certificate chosen yet: %s",
                      certs.titleOfSelectedItem.UTF8String);
                choose(@"Refresh List");
                NSString *titles = [certs.itemTitles componentsJoinedByString:@" | "];
                CHECK([titles containsString:@"K9OLD (serial 55)"] && [titles containsString:@"KW9D (serial 77)"] && [titles containsString:@"W9CLB (serial 4242)"] &&
                          [certs itemWithTitle:@"W9CLB (serial 4242)"].toolTip.length > 0,
                      "Refresh List: TQSL's certificates listed (%s)", titles.UTF8String);
                choose(@"W9CLB");
                NSWindow *prompt = sw.attachedSheet;
                NSSecureTextField *pf = prompt ? (NSSecureTextField *)viewWithIdentifier(prompt.contentView, @"tqslcert.passphrase") : nil;
                auto said = [&] { return std::string(prompt ? ((NSTextField *)viewWithIdentifier(prompt.contentView, @"tqslcert.problem")).stringValue.UTF8String : ""); };
                CHECK(prompt && [prompt.identifier isEqualToString:@"tqslcert.prompt"] && pf, "W9CLB has a passphrase: choosing it asks for it");
                if (prompt) {
                    [prompt.contentView layoutSubtreeIfNeeded];
                    snapshot(prompt, "tqsl-passphrase");
                    CHECK(overlaps(prompt.contentView) == 0, "the passphrase sheet does not overlap (%d)", overlaps(prompt.contentView));
                }
                pf.stringValue = @"wrong";
                [(NSButton *)viewWithIdentifier(prompt.contentView, @"tqslcert.save") performClick:nil];
                pump(0.1);
                CHECK(sw.attachedSheet == prompt && said().find("does not unlock") != std::string::npos && ![profilesFile() containsString:@"W9CLB"],
                      "a wrong passphrase is refused, and nothing kept: %s", said().c_str());
                pf.stringValue = @"club pass";
                [(NSButton *)viewWithIdentifier(prompt.contentView, @"tqslcert.save") performClick:nil];
                pump(0.2);
                CHECK(!sw.attachedSheet && [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:5>W9CLB"] &&
                          [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_SERIAL:4>4242"] && ![profilesFile() containsString:@"club pass"] &&
                          [certs.titleOfSelectedItem hasPrefix:@"W9CLB"] && note().find("The passphrase unlocks the W9CLB certificate (serial 4242).") != std::string::npos &&
                          [findButton(card, @"Forget Passphrase") isHidden] == NO,
                      "the right one: the certificate kept in the profile, never its passphrase (%s)", note().c_str());
                CHECK([box(@"profile.status").stringValue containsString:@"its passphrase in your Keychain"], "the profile says where the passphrase is: %s",
                      box(@"profile.status").stringValue.UTF8String);
                // KW9D, whose key this Mac lacks: kept without asking, and said so.
                choose(@"KW9D");
                CHECK(!sw.attachedSheet && [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:4>KW9D"] &&
                          note().find("This Mac has no key for the KW9D certificate (serial 77)") != std::string::npos,
                      "no key on this Mac: kept without asking (%s)", note().c_str());
                // K9OLD: the old TQSL password unlocks it, so it becomes its passphrase without asking.
                choose(@"K9OLD");
                CHECK(!sw.attachedSheet && [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:5>K9OLD"] &&
                          note().find("The passphrase unlocks the K9OLD certificate (serial 55).") != std::string::npos,
                      "the old TQSL password moves to the certificate it unlocks (%s)", note().c_str());
                // Forget Passphrase, then W9CLB again: asked again; Cancel leaves the profile's certificate as it was.
                choose(@"W9CLB");
                pump(0.1);
                CHECK(!sw.attachedSheet && [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:5>W9CLB"], "W9CLB again: its saved passphrase unlocks it");
                [findButton(card, @"Forget Passphrase") performClick:nil];
                pump(0.1);
                CHECK(note().find("The W9CLB certificate has a passphrase: enter it.") != std::string::npos && ![findButton(card, @"Enter Passphrase...") isHidden],
                      "forgotten: %s", note().c_str());
                choose(@"KW9D");
                choose(@"W9CLB");
                prompt = sw.attachedSheet;
                [(NSButton *)viewWithIdentifier(prompt.contentView, @"tqslcert.cancel") performClick:nil];
                pump(0.2);
                CHECK(prompt && !sw.attachedSheet && [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:4>KW9D"] && [certs.titleOfSelectedItem hasPrefix:@"KW9D"],
                      "Cancel: the profile keeps KW9D (%s)", certs.titleOfSelectedItem.UTF8String);
                // Enter Passphrase... asks for the chosen one's; W9CLB is the profile's again, as the tests after expect.
                choose(@"W9CLB");
                prompt = sw.attachedSheet;
                ((NSSecureTextField *)viewWithIdentifier(prompt.contentView, @"tqslcert.passphrase")).stringValue = @"club pass";
                [(NSButton *)viewWithIdentifier(prompt.contentView, @"tqslcert.save") performClick:nil];
                pump(0.2);
                CHECK(!sw.attachedSheet && [profilesFile() containsString:@"<APP_ADIFLINT_TQSL_CALL:5>W9CLB"], "W9CLB kept again");
                [sw.contentView layoutSubtreeIfNeeded];
                NSView *footer = findButton(card, @"Remove");
                [footer scrollRectToVisible:footer.bounds];
                snapshot(sw, "settings-profiles-lower");
                CHECK(overlaps(sw.contentView) == 0, "the profile's LoTW and logbook choices do not overlap (%d)", overlaps(sw.contentView));
                CFRelease(club.secKey);
                CFRelease(mine.secKey);
                CFRelease(old.secKey);
            }
            CHECK(!viewWithIdentifier(sw.contentView, @"settings.tqsl") && !viewWithIdentifier(sw.contentView, @"settings.account.tqsl"),
                  "no TQSL password of its own in Settings: each certificate keeps its passphrase");
            closeSettings();

            // Start Activation: a two-fer into a new log, New QSO opening on it.
            H.doc = "old\n<ADIF_VER:5>3.1.7\n<EOH>\n";
            H.path = "/tmp/old.adi";
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.3);
            run("Start Activation...");
            NSWindow *aw = windowTitled(@"Start Activation");
            NSMutableArray *fields = [NSMutableArray array];
            collect(aw.contentView, NSTextField.class, fields);
            NSTextField *refs = nil;
            for (NSTextField *f in fields)
                if ([f.placeholderString hasPrefix:@"e.g. US-7929"]) refs = f;
            refs.stringValue = @"us-7929, US-1234";
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:refs];
            NSPopUpButton *profile = findPopupWith(aw.contentView, @"Portable");
            [profile selectItemWithTitle:@"Portable"];
            [profile sendAction:profile.action to:profile.target];
            setenv("ADIFLINT_TEST_FOLDER", work.UTF8String, 1);
            [findButton(aw.contentView, @"Choose...") performClick:nil];
            unsetenv("ADIFLINT_TEST_FOLDER");
            std::string name = "KW9D@US-7929+US-1234-" + utcDate() + ".adi";
            CHECK(labelContaining(aw.contentView, @(name.c_str())) != nil, "the new log's name: %s", name.c_str());
            if (aw) {
                [aw.contentView layoutSubtreeIfNeeded];
                snapshot(aw, "start-activation");
                CHECK(overlaps(aw.contentView) == 0, "Start Activation does not overlap");
                if (NSWindow *console = windowTitled(@"Operating Console")) {  // the activation layout around it, as it opens and at its least
                    NSRect was = console.frame;  // its own size again after: the tests after expect it
                    [console setFrame:NSMakeRect(0, 0, 1440, 900) display:YES];
                    pump(0.3);
                    snapshot(console, "activation-console");
                    [console setContentSize:console.contentMinSize];
                    pump(0.3);
                    snapshot(console, "activation-console-least");
                    [console setFrame:was display:YES];
                }
            }
            [findButton(aw.contentView, @"Start") performClick:nil];
            pump(0.5);
            std::string file = std::string(work.UTF8String) + "/" + name;
            CHECK(!H.opened.empty() && H.opened.back() == file && H.path == file && H.doc.find("<EOH>") != std::string::npos,
                  "the new log created and opened: %s", H.path.c_str());
            NSWindow *qw5 = windowTitled(@"QSO");
            CHECK(panelShown(qw5), "New QSO opened on the new log");
            NSString *note = qw5 ? labelContaining(panelView(qw5), @"activating") : nil;
            CHECK([note containsString:@"profile Portable, activating US-7929, US-1234"] &&
                      [note containsString:@"MY_POTA_REF US-7929,US-1234"],
                  "New QSO names what it will write: %s", note.UTF8String);
            qsoControl(qw5, @"CALL").stringValue = @"K1PRK";
            qsoControl(qw5, @"BAND").stringValue = @"20m";
            qsoControl(qw5, @"MODE").stringValue = @"CW";
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qw5, @"CALL")];
            pump(0.4);
            if (NSWindow *console = windowTitled(@"Operating Console")) {  // QSO Details: who it is, and why it's worth having
                NSView *details = nil;
                for (NSWindow *w in NSApp.windows)
                    if ([w.title isEqualToString:@"QSO Details"]) details = panelView(w);
                NSTextField *call = details ? (NSTextField *)viewWithIdentifier(details, @"qsodetails.call") : nil;
                NSView *fresh = details ? viewWithIdentifier(details, @"qsodetails.why.2") : nil;  // adif::InterestKind::NewForActivation
                CHECK([call.stringValue isEqualToString:@"K1PRK"] && fresh, "QSO Details: the call, and new for this activation (%s)", call.stringValue.UTF8String);
                NSRect was = console.frame;  // its own size again after: the tests after expect it
                [console setFrame:NSMakeRect(0, 0, 1440, 900) display:YES];
                if (getenv("ADIFLINT_SNAPSHOT_DIR")) {  // the layout as it starts at this size (Reset Panel Sizes)
                    std::function<NSMenuItem *(NSMenu *)> seek = [&](NSMenu *m) -> NSMenuItem * {
                        for (NSMenuItem *mi in m.itemArray) {
                            if ([mi.title isEqualToString:@"Reset Panel Sizes"]) return mi;
                            if (mi.submenu)
                                if (NSMenuItem *f = seek(mi.submenu)) return f;
                        }
                        return nil;
                    };
                    if (NSMenuItem *reset = seek(NSApp.mainMenu)) [reset.menu performActionForItemAtIndex:[reset.menu indexOfItem:reset]];
                }
                pump(0.3);
                snapshot(console, "activation-console-qso");
                [console setContentSize:console.contentMinSize];
                pump(0.3);
                snapshot(console, "activation-console-qso-least");
                // At its least, New QSO's Log QSO is in sight: the frame is the whole height.
                NSButton *logBtn = findButton(panelView(qw5), @"Log QSO");
                NSRect vis = logBtn.visibleRect;
                CHECK(logBtn && vis.size.height >= logBtn.bounds.size.height - 0.5, "the activation layout at its least: Log QSO in sight");
                [console setFrame:was display:YES];
            }
            // ClubsOTA: yourself at the first park, the other in the comment.
            NSButton *spotClub = (NSButton *)viewWithIdentifier(panelView(qw5), @"qso.spot.clubsota");
            if (spotClub && spotClub.state != NSControlStateValueOn) [spotClub performClick:nil];
            qsoControl(qw5, @"FREQ").stringValue = @"14.062";
            [findButton(panelView(qw5), @"Log QSO") performClick:nil];
            pump(0.3);
            {
                NSString *fakeLog = [@(getenv("ADIFLINT_FAKE_LOOKUP_DIR")) stringByAppendingPathComponent:@"uploads.log"];
                std::string sent = ([NSString stringWithContentsOfFile:fakeLog encoding:NSUTF8StringEncoding error:nil] ?: @"").UTF8String;
                NSTextField *line = (NSTextField *)viewWithIdentifier(panelView(qw5), @"qso.spot.status");
                CHECK(spotClub && !spotClub.hiddenOrHasHiddenAncestor &&
                          sent.find(R"(CLUBSOTA SPOT {"activator_callsign":)") != std::string::npos &&
                          sent.find(R"("park_reference":"US-7929","frequency":"14.062","mode":"CW","comments":"also US-1234"})") != std::string::npos &&
                          [line.stringValue containsString:@"ClubsOTA: spotted at US-7929."],
                      "ClubsOTA: spotted at the activation's first park, the other in the comment (%s)", line.stringValue.UTF8String);
                if (spotClub.state == NSControlStateValueOn) [spotClub performClick:nil];
            }
            CHECK(H.doc.find("<CALL:5>K1PRK") != std::string::npos && H.doc.find("<MY_POTA_REF:15>US-7929,US-1234") != std::string::npos &&
                      H.doc.find("<MY_SIG:4>POTA") != std::string::npos && H.doc.find("<STATION_CALLSIGN:4>KW9D") != std::string::npos &&
                      H.doc.find("<MY_GRIDSQUARE:6>EN52wa") != std::string::npos && H.doc.find("<TX_PWR:1>5") != std::string::npos,
                  "the QSO carries the profile and the activation:\n%s", H.doc.c_str());
            CHECK(labelContaining(panelView(qw5), @"US-7929 today: 1 of 10") != nil, "New QSO shows the activation's progress");

            // Finish: Check Log and the export open; New QSO stops writing the activation.
            [findButton(aw.contentView, @"Finish...") performClick:nil];
            pump(0.3);
            CHECK(windowTitled(@"Check Log").visible && windowTitled(@"Export Activation Logs").visible, "Finish opens Check Log and Export");
            NSString *settingsText = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"]
                                                               encoding:NSUTF8StringEncoding
                                                                  error:nil];
            CHECK([settingsText containsString:@"activationActive=0\n"], "the activation is over");
            // LoTW signs with the profile's own Station Location, not the one last used without it (Home QTH).
            run("Upload to LoTW (TQSL)...");
            if (NSWindow *lw2 = windowTitled(@"Upload to LoTW (TQSL)")) {
                NSMutableArray *combos = [NSMutableArray array];
                collect(lw2.contentView, NSComboBox.class, combos);
                CHECK([((NSComboBox *)combos.firstObject).stringValue isEqualToString:@"Portable"],
                      "LoTW offers the profile's Station Location: %s", ((NSComboBox *)combos.firstObject).stringValue.UTF8String);
                NSComboBox *cert2 = (NSComboBox *)viewWithIdentifier(lw2.contentView, @"lotw.certificate");
                CHECK([cert2.stringValue isEqualToString:@"W9CLB"], "and its certificate: %s", cert2.stringValue.UTF8String);
                [lw2 orderOut:nil];
            } else {
                CHECK(false, "Upload to LoTW opens");
            }
            for (NSString *t in @[ @"Check Log", @"Export Activation Logs", @"Start Activation" ]) [windowTitled(t) orderOut:nil];
            [findButton(panelView(windowTitled(@"QSO")), @"Close") performClick:nil];  // docked in the activation layout: its frame closed
        }


        // ── Monitor: QSOs other programs announce, into the chosen log ──
        {
            NSString *work = [tmp stringByAppendingPathComponent:@"monitor"];
            [[NSFileManager defaultManager] createDirectoryAtPath:work withIntermediateDirectories:YES attributes:nil error:nil];
            const int base = 47000 + (int)(getpid() % 500) * 5;  // WSJT-X, ADIF, N1MM, TCP, MacLoggerDX: away from the real ports
            setenv("ADIFLINT_TEST_PORTS", std::to_string(base).c_str(), 1);
            const std::string logPath = std::string(work.UTF8String) + "/station.adi";
            const std::string otherPath = std::string(work.UTF8String) + "/other.adi";
            const std::string otherDoc = "other\n<ADIF_VER:5>3.1.7\n<EOH>\n";
            auto count = [](const std::string &hay, const std::string &needle) {
                size_t n = 0;
                for (size_t at = hay.find(needle); at != std::string::npos; at = hay.find(needle, at + 1)) ++n;
                return n;
            };
            auto activate = [&](const std::string &path, const std::string &doc, std::vector<std::string> others) {
                H.doc = doc;
                H.path = path;
                H.openFiles = std::move(others);
                notify(NPPN_BUFFERACTIVATED);
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.3);
            };
            activate(logPath, "station\n<ADIF_VER:5>3.1.7\n<EOH>\n", {});
            run("Sync Activity...");
            NSWindow *mw = windowTitled(@"Sync Activity");
            NSTableView *mt = mw ? findTable(mw.contentView) : nil;
            CHECK(mw.visible && mt && ![mw isKindOfClass:NSPanel.class], "Sync Activity opens: a normal window, as the operating panels are");
            {  // An operating panel: the Panels menu has it, and says Hide while it shows.
                NSMenuItem *activityItem = nil;
                std::function<void(NSMenu *)> seek = [&](NSMenu *menu) {
                    for (NSMenuItem *mi in menu.itemArray) {
                        if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.activity"]) activityItem = mi;
                        if (mi.submenu) seek(mi.submenu);
                    }
                };
                seek(NSApp.mainMenu);
                if (activityItem) [activityItem.menu.delegate menuNeedsUpdate:activityItem.menu];
                CHECK([activityItem.title isEqualToString:@"Hide Sync Activity"], "the Panels menu has Sync Activity (%s)", activityItem.title.UTF8String);
            }
            [findButton(mw.contentView, @"Use the Open Log") performClick:nil];
            // What it listens to is Settings → Applications: nothing at first; each program added from Add Application's list.
            NSString *listensTo = ((NSTextField *)viewWithIdentifier(mw.contentView, @"monitor.applications")).stringValue ?: @"";
            CHECK([listensTo hasPrefix:@"nothing yet"], "Monitor names no application yet: %s", listensTo.UTF8String);
            [(NSButton *)viewWithIdentifier(mw.contentView, @"monitor.applications.open") performClick:nil];
            pump(0.2);
            NSWindow *aset = settingsWindow();
            NSView *appsPage = aset ? viewWithIdentifier(aset.contentView, @"settings.page.applications") : nil;
            CHECK(appsPage && !appsPage.hidden && viewWithIdentifier(appsPage, @"settings.applications.none") != nil,
                  "Applications... opens Settings at Applications, none added yet");
            auto addApp = [&](NSString *appId) {
                [(NSButton *)viewWithIdentifier(aset.contentView, @"settings.applications.add") performClick:nil];
                pump(0.2);
                NSWindow *sheet = aset.attachedSheet;
                NSButton *choice = sheet ? (NSButton *)viewWithIdentifier(sheet.contentView, [@"apps.add." stringByAppendingString:appId]) : nil;
                [choice performClick:nil];
                pump(0.2);
                return choice != nil && !aset.attachedSheet;
            };
            bool addedAll = true;
            for (NSString *appId in @[ @"wsjtx", @"adif-udp", @"n1mm", @"logger-tcp", @"maclogger" ]) addedAll &= addApp(appId);
            auto appState = [&](NSString *id_) {
                return std::string(((NSTextField *)viewWithIdentifier(aset.contentView, [@"settings.apps.state.app." stringByAppendingString:id_])).stringValue.UTF8String ?: "");
            };
            CHECK(addedAll && viewWithIdentifier(aset.contentView, @"settings.apps.card.app.a5") && appState(@"a1") == "Ready" &&
                      [((NSTextField *)viewWithIdentifier(aset.contentView, @"settings.apps.status.app.a1")).stringValue containsString:@"press Start in Sync Activity"],
                  "five applications added from Add Application; WSJT-X's card Ready while Monitor is stopped (%s)", appState(@"a1").c_str());
            if (aset) {
                [aset.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(aset.contentView) == 0, "Applications does not overlap");
                snapshot(aset, "settings-applications");
            }
            [findButton(mw.contentView, @"Start") performClick:nil];
            pump(0.2);
            NSString *head = labelWithLines(mw.contentView, 2);
            std::string ports = std::to_string(base);
            CHECK([head containsString:@(("Listening: WSJT-X " + ports).c_str())] && [head containsString:@"N1MM"] && [head containsString:@"TCP"] &&
                      findButton(mw.contentView, @"Stop") != nil,
                  "Monitor listens: %s", head.UTF8String);
            auto lastResult = [&]() { return std::string(cell(mt, 0, @"7").UTF8String ?: ""); };  // the Result column

            // WSJT-X sends QSO Logged, then Logged ADIF, for one QSO: one record, from the ADIF.
            std::string adif = "\n<adif_ver:5>3.1.0\n<programid:6>WSJT-X\n<EOH>\n<call:4>W1AW <gridsquare:4>FN31 <mode:3>FT8 "
                               "<rst_sent:3>-10 <rst_rcvd:3>-12 <qso_date:8>20261009 <time_on:6>120015 <qso_date_off:8>20261009 "
                               "<time_off:6>120130 <band:3>20m <freq:9>14.075123 <station_callsign:4>KW9D <my_gridsquare:4>EN52 <eor>";
            sendUdp(base, wsjtxQsoLogged("W1AW", "FT8", 14075123, (12 * 3600 + 15) * 1000));
            sendUdp(base, wsjtxMessage(12) + qString(adif));
            pump(0.4);
            CHECK(count(H.doc, "<CALL:4>W1AW") == 1 && H.doc.find("<FREQ:9>14.075123") != std::string::npos &&
                      lastResult() == "Added as record 1",
                  "WSJT-X: one record from QSO Logged + Logged ADIF (%s):\n%s", lastResult().c_str(), H.doc.c_str());
            pump(0.1);
            CHECK(appState(@"a1") == "Hearing" && appState(@"a3") == "Listening" &&
                      [((NSTextField *)viewWithIdentifier(aset.contentView, @"settings.apps.status.app.a1")).stringValue containsString:@"Last heard"],
                  "WSJT-X's card: Hearing, last heard; N1MM's Listening (%s, %s)", appState(@"a1").c_str(), appState(@"a3").c_str());
            // QSO Logged alone (an older program) is used after a moment.
            sendUdp(base, wsjtxQsoLogged("K2XYZ", "FT4", 14080000, (12 * 3600 + 30 * 60) * 1000));
            pump(0.3);
            CHECK(H.doc.find("K2XYZ") == std::string::npos, "QSO Logged waits for a Logged ADIF");
            pump(1.8);
            CHECK(H.doc.find("<CALL:5>K2XYZ") != std::string::npos && H.doc.find("<MODE:4>MFSK") != std::string::npos &&
                      H.doc.find("<SUBMODE:3>FT4") != std::string::npos && H.doc.find("<TIME_ON:6>123000") != std::string::npos &&
                      H.doc.find("<BAND:3>20m") != std::string::npos,
                  "QSO Logged on its own becomes a record:\n%s", H.doc.c_str());
            // A burst of decodes (WSJT-X sends a datagram for each) doesn't crowd out a QSO; JS8Call's
            // JSON LOG.QSO arrives on the same port.
            for (int i = 0; i < 40; ++i) sendUdp(base, wsjtxMessage(2) + qString("decode"));
            sendUdp(base, "{\"type\":\"LOG.QSO\",\"value\":\"<call:5>K8JSC <qso_date:8>20261009 <time_on:6>121000 <band:3>40m "
                          "<mode:4>MFSK <submode:3>JS8\",\"params\":{\"CALL\":\"K8JSC\"}}");
            pump(0.4);
            CHECK(H.doc.find("<CALL:5>K8JSC") != std::string::npos && H.doc.find("<SUBMODE:3>JS8") != std::string::npos,
                  "JS8Call's LOG.QSO after a burst of decodes");

            // Plain ADIF over UDP (Log4OM's "ADD"), N1MM's add, replace and delete, HRD's command over TCP.
            sendUdp(base + 1, "ADD <CALL:5>K3ADD <QSO_DATE:8>20261009 <TIME_ON:4>1215 <FREQ:5>7.074 <MODE:3>FT8 <EOR>");
            pump(0.3);
            CHECK(H.doc.find("<CALL:5>K3ADD") != std::string::npos && H.doc.find("<BAND:3>40m") != std::string::npos, "ADIF over UDP");
            std::string n1mm = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<contactinfo><app>N1MM</app><contestname>CQ-WW-CW</contestname>"
                               "<timestamp>2026-10-09 16:43:38</timestamp><mycall>KW9D</mycall><band>3.5</band><rxfreq>352519</rxfreq>"
                               "<txfreq>352519</txfreq><mode>CW</mode><call>W1N1M</call><snt>599</snt><rcv>599</rcv>"
                               "<ID>abc123</ID></contactinfo>";
            sendUdp(base + 2, n1mm);
            pump(0.3);
            size_t before = count(H.doc, "<EOR>");
            CHECK(H.doc.find("<CALL:5>W1N1M") != std::string::npos && H.doc.find("<APP_N1MM_ID:6>abc123") != std::string::npos &&
                      H.doc.find("<CONTEST_ID:8>CQ-WW-CW") != std::string::npos,
                  "N1MM contact added");
            std::string fixed = n1mm;
            fixed.replace(fixed.find("<contactinfo>"), 13, "<contactreplace>");
            fixed.replace(fixed.find("</contactinfo>"), 14, "</contactreplace>");
            fixed.replace(fixed.find("W1N1M"), 5, "W1N1X");
            sendUdp(base + 2, fixed);
            pump(0.3);
            CHECK(H.doc.find("W1N1M") == std::string::npos && H.doc.find("<CALL:5>W1N1X") != std::string::npos &&
                      count(H.doc, "<EOR>") == before && lastResult().rfind("Replaced record", 0) == 0,
                  "N1MM's correction replaces the record (%s)", lastResult().c_str());
            sendUdp(base + 2, "<?xml version=\"1.0\"?><contactdelete><call>W1N1X</call><ID>abc123</ID></contactdelete>");
            pump(0.3);
            CHECK(H.doc.find("W1N1X") == std::string::npos && count(H.doc, "<EOR>") == before - 1, "N1MM's delete removes it");
            {  // The sources above the list: each application's rows counted; one chosen shows only its rows.
                NSButton *n1mmSource = (NSButton *)viewWithIdentifier(mw.contentView, @"activity.source.a3");
                NSString *n1mmTitle = n1mmSource.title ?: @"";
                [n1mmSource performClick:nil];
                pump(0.1);
                long shownRows = (long)[mt.dataSource numberOfRowsInTableView:mt];
                bool onlyN1mm = shownRows == 3;
                for (long r = 0; r < shownRows; ++r) onlyN1mm &= [cell(mt, (NSInteger)r, @"1") isEqualToString:@"N1MM Logger+"];
                [(NSButton *)viewWithIdentifier(mw.contentView, @"activity.source.all") performClick:nil];
                pump(0.1);
                CHECK(onlyN1mm && [n1mmTitle isEqualToString:@"N1MM Logger+ 3"] && (long)[mt.dataSource numberOfRowsInTableView:mt] > 3,
                      "N1MM Logger+'s source shows its 3 rows (%s, %ld); All shows them all", n1mmTitle.UTF8String, shownRows);
            }
            CHECK(sendTcp(base + 3, "ver\rdb add {CALL=\"K4HRD\" QSO_DATE=\"20261009\" TIME_ON=\"121700\" FREQ=\"14074000\" MODE=\"FT8\" }\rexit\r"),
                  "connected to the TCP port");
            pump(0.4);
            CHECK(H.doc.find("<CALL:5>K4HRD") != std::string::npos && H.doc.find("<FREQ:6>14.074") != std::string::npos,
                  "HRD's db add over TCP");
            sendUdp(base + 1, "<CALL:5>K3ADD <QSO_DATE:8>20261009 <TIME_ON:4>1216 <FREQ:5>7.074 <MODE:3>FT8 <EOR>");
            pump(0.3);
            CHECK(count(H.doc, "K3ADD") == 1 && lastResult().rfind("Already in the log", 0) == 0, "a repeat isn't added (%s)",
                  lastResult().c_str());
            std::string hl;
            CHECK(noErrors(&hl), "the captured log is clean: %s", hl.c_str());

            // The log open in another tab: queued, then added when it's active again.
            std::string stationDoc = H.doc;
            activate(otherPath, otherDoc, {logPath});
            sendUdp(base + 1, "<CALL:5>K5QUE <QSO_DATE:8>20261009 <TIME_ON:4>1220 <BAND:3>20m <MODE:2>CW <EOR>");
            pump(0.3);
            std::string queuePath = std::string(tmp.UTF8String) + "/ADIFLint-queue.adi";
            CHECK(H.doc == otherDoc && fileText(queuePath).find("<CALL:5>K5QUE") != std::string::npos &&
                      lastResult().find("station.adi is open in another tab") != std::string::npos &&
                      findButton(mw.contentView, @"Add 1 Queued QSO") != nil,
                  "queued while the log is in another tab (%s)", lastResult().c_str());
            activate(logPath, stationDoc, {otherPath});
            CHECK(H.doc.find("<CALL:5>K5QUE") != std::string::npos && fileText(queuePath).empty() &&
                      lastResult().find("from the queue") != std::string::npos,
                  "the queue goes in when the log is active (%s)", lastResult().c_str());

            // The log not open at all: written to its file.
            [[NSData dataWithBytes:H.doc.data() length:H.doc.size()] writeToFile:@(logPath.c_str()) atomically:YES];
            activate(otherPath, otherDoc, {});
            sendUdp(base + 1, "<CALL:5>K6DSK <QSO_DATE:8>20261009 <TIME_ON:4>1225 <BAND:3>20m <MODE:2>CW <EOR>");
            pump(0.3);
            CHECK(H.doc == otherDoc && fileText(logPath).find("<CALL:5>K6DSK") != std::string::npos &&
                      lastResult().find("(in the file)") != std::string::npos,
                  "written to the log's file when it isn't open (%s)", lastResult().c_str());

            // A watched file: QSOs added to it from now on.
            const std::string watchPath = std::string(work.UTF8String) + "/wsjtx_log.adi";
            std::string watched = "WSJT-X ADIF Export<eoh>\n<call:4>OLD1 <qso_date:8>20261008 <time_on:6>100000 <band:3>20m <mode:3>FT8 <eor>\n";
            [[NSData dataWithBytes:watched.data() length:watched.size()] writeToFile:@(watchPath.c_str()) atomically:NO];
            setenv("ADIFLINT_TEST_WATCH", watchPath.c_str(), 1);
            CHECK(addApp(@"adif-file"), "a file another program writes, added as an application");
            unsetenv("ADIFLINT_TEST_WATCH");
            pump(0.3);
            NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:@(watchPath.c_str())];
            [fh seekToEndOfFile];
            [fh writeData:[@"<call:5>K7FIL <qso_date:8>20261009 <time_on:6>122900 <band:3>20m <mode:3>FT8 <eor>\n"
                              dataUsingEncoding:NSUTF8StringEncoding]];
            [fh closeFile];
            for (int i = 0; i < 30 && fileText(logPath).find("K7FIL") == std::string::npos; ++i) pump(0.1);
            CHECK(fileText(logPath).find("<CALL:5>K7FIL") != std::string::npos && fileText(logPath).find("OLD1") == std::string::npos,
                  "a QSO appended to a watched file is captured, the old ones aren't");
            head = labelWithLines(mw.contentView, 2);
            CHECK([head containsString:@(("Listening: WSJT-X " + ports).c_str())] && [head containsString:@"file wsjtx_log.adi"] &&
                      ![labelWithLines(mw.contentView, 4) containsString:@"in use"],
                  "after a restart the ports are listened to again: %s", head.UTF8String);

            // MacLoggerDX: a Log Report is a QSO; a Radio Report is the radio New QSO follows, once it is the chosen source.
            sendUdp(base + 4, "[Log Report:Call:N2BJ, RxMHz:21.08580, TxMHz:21.08580, Band:15M, Mode:FSK, Power:5, dxcc_num:291, "
                              "logged_time:2026-10-09 12:40:00 +0000, dxcc_string:United States, city:NEW LENOX, state:IL, first_name:Barry, last_name:COHEN]");
            pump(0.4);
            for (int i = 0; i < 20 && (H.doc + fileText(logPath)).find("N2BJ") == std::string::npos; ++i) pump(0.1);
            std::string mldx = H.doc + fileText(logPath);
            CHECK(count(mldx, "<CALL:4>N2BJ") == 1 && mldx.find("<MODE:4>RTTY") != std::string::npos && mldx.find("<FREQ:9>21.085800") != std::string::npos,
                  "MacLoggerDX Log Report logged:\n%s", mldx.c_str());
            // MacLoggerDX's card: New QSO follows its radio.
            NSButton *followMldx = (NSButton *)viewWithIdentifier(aset.contentView, @"settings.apps.a5.followRadio");
            followMldx.state = NSControlStateValueOn;
            [(NSButton *)viewWithIdentifier(aset.contentView, @"settings.apps.a5.save") performClick:nil];
            for (int i = 0; i < 20 && ![labelWithLines(mw.contentView, 2) containsString:@"MacLoggerDX"]; ++i) pump(0.1);  // listening again
            sendUdp(base + 4, "[Radio Report:RxMHz:14.07400, TxMHz:14.07400, Band:20M, Mode:USB, Power:5]");
            pump(0.3);
            NSView *mldxRadio = viewWithIdentifier(aset.contentView, @"settings.apps.a5.radio");
            NSString *mldxRadioTitle = [mldxRadio respondsToSelector:@selector(title)] ? [mldxRadio valueForKey:@"title"] : @"";
            CHECK([mldxRadioTitle isEqualToString:@"Used for the radio"] && followMldx.state == NSControlStateValueOn,
                  "the radio from MacLoggerDX: its card says Used for the radio (%s)", mldxRadioTitle.UTF8String);
            if (NSWindow *rq = qsoWindow()) {
                sendUdp(base + 4, "[Radio Report:RxMHz:7.03000, TxMHz:7.03000, Band:40M, Mode:CW, Power:5]");
                pump(0.3);
                CHECK([qsoControl(rq, @"FREQ").stringValue isEqualToString:@"7.030000"] && [qsoControl(rq, @"BAND").stringValue isEqualToString:@"40m"] &&
                          [qsoControl(rq, @"MODE").stringValue isEqualToString:@"CW"],
                      "New QSO follows the radio: %s %s", qsoControl(rq, @"FREQ").stringValue.UTF8String, qsoControl(rq, @"MODE").stringValue.UTF8String);
            }
            NSButton *followAgain = (NSButton *)viewWithIdentifier(aset.contentView, @"settings.apps.a5.followRadio");
            followAgain.state = NSControlStateValueOff;
            [(NSButton *)viewWithIdentifier(aset.contentView, @"settings.apps.a5.save") performClick:nil];
            pump(0.3);
            if (mw) {
                [mw.contentView layoutSubtreeIfNeeded];
                snapshot(mw, "monitor");
                CHECK(overlaps(mw.contentView) == 0, "Monitor does not overlap");
            }

            // ── Sync: a Logs pipeline taking WSJT-X's QSOs into a log of its own, through its steps, sent to QRZ.com Logbook and
            // Club Log as logged, and marked sent in that log; then a local log file as a source too ──
            if (aset) {
                NSString *syncLog = [tmp stringByAppendingPathComponent:@"sync-ft8.adi"];
                auto uploadsLog = [&]() {  // what the fake services were sent (Lookup.mm's test mode)
                    NSString *f = [@(getenv("ADIFLINT_FAKE_LOOKUP_DIR") ?: "") stringByAppendingPathComponent:@"uploads.log"];
                    return std::string(([NSString stringWithContentsOfFile:f encoding:NSUTF8StringEncoding error:nil] ?: @"").UTF8String);
                };
                auto baseName = [](const std::string &p) { return p.substr(p.find_last_of('/') + 1); };
                auto syncIni = [&]() {
                    return [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil] ?: @"";
                };
                [(NSButton *)viewWithIdentifier(aset.contentView, @"settings.nav.sync") performClick:nil];
                pump(0.1);
                NSView *syncPage = viewWithIdentifier(aset.contentView, @"settings.page.sync");
                CHECK(syncPage && !syncPage.hidden && viewWithIdentifier(syncPage, @"settings.sync.none") &&
                          [((NSButton *)viewWithIdentifier(syncPage, @"settings.sync.startstop")).title isEqualToString:@"Stop Sync"],
                      "the Sync page: no pipeline yet, and Stop Sync while Sync Activity listens");
                [(NSButton *)viewWithIdentifier(aset.contentView, @"settings.sync.add") performClick:nil];
                pump(0.1);
                // Each change is kept at once and the cards are made again: a control is looked up afresh each time.
                auto syncControl = [&](NSString *rest) { return (NSControl *)viewWithIdentifier(aset.contentView, [@"settings.sync.p1." stringByAppendingString:rest]); };
                auto subCard = [&](NSString *rest) { return viewWithIdentifier(aset.contentView, [@"settings.sync.card.sync.p1." stringByAppendingString:rest]); };
                auto act = [&](NSControl *c) {
                    [c sendAction:c.action to:c.target];
                    pump(0.05);
                };
                NSView *pipe = viewWithIdentifier(aset.contentView, @"settings.sync.card.sync.p1");
                CHECK(pipe && subCard(@"from") && subCard(@"step.0") && subCard(@"step.1") && !subCard(@"step.2") && subCard(@"to.log") &&
                          subCard(@"to.logbook") && subCard(@"to.qrz-logbook") && subCard(@"to.clublog") &&
                          ((NSButton *)syncControl(@"from.a1")).state == NSControlStateValueOn &&
                          [syncControl(@"log.path").stringValue containsString:@(baseName(logPath).c_str())] &&
                          [syncControl(@"to.qrz-logbook") isKindOfClass:NSSwitch.class] && ((NSSwitch *)syncControl(@"to.qrz-logbook")).state == NSControlStateValueOff,
                      "Add: a card of sub-cards (sources, two steps, the log, a logbook, each online logbook), every application, Sync Activity's log, "
                      "no online logbook on (%s)", syncControl(@"log.path").stringValue.UTF8String);
                for (NSString *other in @[ @"a2", @"a3", @"a4", @"a5", @"a6" ])
                    if (NSButton *box = (NSButton *)syncControl([@"from." stringByAppendingString:other]); box && box.state == NSControlStateValueOn) {
                        box.state = NSControlStateValueOff;
                        act(box);
                    }
                // A step added (a field), filled in, moved up: steps run in order, a kind may come more than once.
                NSPopUpButton *addStep = (NSPopUpButton *)syncControl(@"steps.add");
                for (NSMenuItem *mi in addStep.itemArray)
                    if ([mi.representedObject isEqual:@"add"]) [addStep selectItem:mi];
                act(addStep);
                NSTextField *stepName = (NSTextField *)syncControl(@"step.2.name");
                stepName.stringValue = @"comment";
                act(stepName);
                NSTextField *stepValue = (NSTextField *)syncControl(@"step.2.value");
                stepValue.stringValue = @"via Sync, FT8";
                act(stepValue);
                act(syncControl(@"step.2.up"));
                CHECK([syncIni() containsString:@"sync.p1.stepCount=3\n"] && [syncIni() containsString:@"sync.p1.step.1=add:COMMENT=via Sync, FT8\n"] &&
                          [syncIni() containsString:@"sync.p1.step.2=country\n"] && subCard(@"step.1") && !syncControl(@"step.0.up").enabled,
                      "a field step added, filled in and moved up: kept in order, one key each");
                setenv("ADIFLINT_TEST_SYNC_LOG", syncLog.UTF8String, 1);
                act(syncControl(@"log.choose"));
                unsetenv("ADIFLINT_TEST_SYNC_LOG");
                for (NSString *acct in @[ @"qrz-logbook", @"clublog" ]) {
                    NSSwitch *on = (NSSwitch *)syncControl([@"to." stringByAppendingString:acct]);
                    on.state = NSControlStateValueOn;
                    act(on);
                }
                bool logKept = [syncIni() containsString:[@"sync.p1.to.0.target=" stringByAppendingFormat:@"%@\n", syncLog]];
                CHECK([syncIni() containsString:@"syncPipelines=p1\n"] && [syncIni() containsString:@"sync.p1.sourceCount=1\n"] &&
                          [syncIni() containsString:@"sync.p1.source.0=a1\n"] && logKept && [syncIni() containsString:@"sync.p1.to.1.target=qrz-logbook\n"] &&
                          [syncIni() containsString:@"sync.p1.to.2.target=clublog\n"] && [syncIni() containsString:@"sync.p1.to.2.timing=as-logged\n"],
                      "the pipeline is kept in ADIFLint.ini as each change is made");
                std::string uploadsBefore = uploadsLog();
                sendUdp(base, wsjtxQsoLogged("9A5SYN", "FT8", 14074000, (13 * 3600) * 1000));
                sendUdp(base, wsjtxMessage(12) + qString("<call:6>9A5SYN <mode:3>FT8 <qso_date:8>20261009 <time_on:6>130000 <band:3>20m "
                                                         "<freq:9>14.074000 <station_callsign:4>KW9D <eor>"));
                for (int i = 0; i < 60 && fileText(std::string(syncLog.UTF8String)).find("<CLUBLOG_QSO_UPLOAD_STATUS:1>Y") == std::string::npos; ++i) pump(0.1);
                std::string inPipe = fileText(std::string(syncLog.UTF8String)), sentNow = uploadsLog().substr(std::min(uploadsBefore.size(), uploadsLog().size()));
                CHECK(count(inPipe, "<CALL:6>9A5SYN") == 1 && inPipe.find("<DXCC:3>497") != std::string::npos &&
                          inPipe.find("<COMMENT:13>via Sync, FT8") != std::string::npos && H.doc.find("9A5SYN") == std::string::npos &&
                          lastResult().find("in sync-ft8.adi") != std::string::npos,
                      "WSJT-X's QSO went into the pipeline's own log, through its steps (%s):\n%s", lastResult().c_str(), inPipe.c_str());
                CHECK(sentNow.find("QRZ <") != std::string::npos && sentNow.find("<CALL:6>9A5SYN") != std::string::npos &&
                          sentNow.find("CLUBLOG {\"qsos\":[{\"call\":\"KW9D\"") != std::string::npos &&
                          inPipe.find("<QRZCOM_QSO_UPLOAD_STATUS:1>Y") != std::string::npos && inPipe.find("<CLUBLOG_QSO_UPLOAD_STATUS:1>Y") != std::string::npos,
                      "sent to QRZ.com Logbook and Club Log as logged, and marked sent in the log:\n%s\n%s", sentNow.c_str(), inPipe.c_str());
                pump(0.1);
                NSString *qrzLine = syncControl(@"status.qrz-logbook").stringValue ?: @"";
                NSTextField *qrzPill = (NSTextField *)viewWithIdentifier(aset.contentView, @"settings.sync.state.sync.p1.to.qrz-logbook");
                CHECK([qrzLine isEqualToString:@"Sent 1."] && [qrzPill.stringValue isEqualToString:@"1 sent"],
                      "QRZ.com Logbook's sub-card says so: %s, %s", qrzLine.UTF8String, qrzPill.stringValue.UTF8String);
                // A local log file as a source: what it holds when added stays as it is; a QSO added to it later goes through.
                NSString *home = [tmp stringByAppendingPathComponent:@"home-log.adi"];
                [@"Home log\n<EOH>\n<CALL:5>9A1OLD <QSO_DATE:8>20261009 <TIME_ON:4>1100 <BAND:3>40m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <EOR>\n"
                    writeToFile:home atomically:YES encoding:NSUTF8StringEncoding error:nil];
                setenv("ADIFLINT_TEST_SYNC_SOURCE", home.UTF8String, 1);
                act(syncControl(@"files.add"));
                unsetenv("ADIFLINT_TEST_SYNC_SOURCE");
                bool fileListed = [syncIni() containsString:[@"sync.p1.source.1=file:" stringByAppendingFormat:@"%@\n", home]] &&
                                  syncControl(@"file.0.remove") != nil;
                pump(5.5);  // Sync looks at the file: its first look only notes what is there
                NSFileHandle *append = [NSFileHandle fileHandleForWritingAtPath:home];
                [append seekToEndOfFile];
                [append writeData:[@"<CALL:6>9A2NEW <QSO_DATE:8>20261009 <TIME_ON:4>1400 <BAND:3>40m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <EOR>\n"
                                      dataUsingEncoding:NSUTF8StringEncoding]];
                [append closeFile];
                for (int i = 0; i < 80 && fileText(std::string(syncLog.UTF8String)).find("9A2NEW") == std::string::npos; ++i) pump(0.1);
                std::string fromFile = fileText(std::string(syncLog.UTF8String));
                CHECK(fileListed && fromFile.find("<CALL:6>9A2NEW") != std::string::npos && fromFile.find("9A1OLD") == std::string::npos &&
                          fromFile.find("<COMMENT:13>via Sync, FT8") != std::string::npos,
                      "a local log file as a source: the QSO added to it went through the pipeline, the one there before didn't:\n%s", fromFile.c_str());
                [aset.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(aset.contentView) == 0, "Sync does not overlap");
                snapshot(aset, "settings-sync");
                // Removed: WSJT-X's QSOs go into Sync Activity's log again.
                setenv("ADIFLINT_TEST_CONFIRM", "1", 1);
                act(syncControl(@"remove"));
                unsetenv("ADIFLINT_TEST_CONFIRM");
                pump(0.1);
                CHECK(viewWithIdentifier(aset.contentView, @"settings.sync.none") != nil, "the pipeline removed");
            }

            // Another program on the WSJT-X port: said plainly.
            [findButton(mw.contentView, @"Stop") performClick:nil];
            pump(0.1);
            CHECK([labelWithLines(mw.contentView, 2) isEqualToString:@"Stopped"], "Monitor stops");
            int blocker = socket(AF_INET, SOCK_DGRAM, 0);
            sockaddr_in a{};
            a.sin_len = sizeof a;
            a.sin_family = AF_INET;
            a.sin_port = htons((uint16_t)base);
            a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
            bind(blocker, (sockaddr *)&a, sizeof a);
            [findButton(mw.contentView, @"Start") performClick:nil];
            pump(0.2);
            NSString *status = labelWithLines(mw.contentView, 4);
            CHECK([status containsString:@"is in use by another program"] && [status containsString:@"multicast"],
                  "a port in use is explained: %s", status.UTF8String);
            [findButton(mw.contentView, @"Stop") performClick:nil];
            close(blocker);
            NSString *ini = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"]
                                                      encoding:NSUTF8StringEncoding
                                                         error:nil];
            CHECK([ini containsString:@(("monitorTarget=" + logPath + "\n").c_str())] && [ini containsString:@"application.a3.kind=n1mm\n"] &&
                      [ini containsString:@"applications=a1,a2,a3,a4,a5,a6\n"],
                  "the Monitor's log and the applications are kept");
            closeSettings();
            [mw orderOut:nil];
            unsetenv("ADIFLINT_TEST_PORTS");

            // Import... offers WSJT-X's own log (Merge, from that file).
            setenv("ADIFLINT_TEST_WSJTX_LOG", watchPath.c_str(), 1);
            run("Import WSJT-X Log...");
            unsetenv("ADIFLINT_TEST_WSJTX_LOG");
            NSWindow *gw2 = windowTitled(@"Compare and Merge Logs");
            CHECK(gw2.visible && labelContaining(gw2.contentView, @"wsjtx_log.adi") != nil, "Import: the WSJT-X log, in Compare");
            [gw2 orderOut:nil];
        }


        // ── Contests in New QSO: Field Day, then serial numbers ──
        {
            H.doc = "fd\n<ADIF_VER:5>3.1.7\n<EOH>\n";
            H.path = std::string(tmp.UTF8String) + "/fieldday.adi";
            H.openFiles.clear();
            notify(NPPN_BUFFERACTIVATED);
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.3);
            run("New QSO...");
            NSWindow *qwc = qsoWindow();
            CHECK(qwc && findButton(panelView(qwc), @"Contest...") != nil, "New QSO has a Contest button");
            [findButton(panelView(qwc), @"Contest...") performClick:nil];
            NSWindow *cwin = windowTitled(@"Contest");
            CHECK(cwin.visible, "the Contest window opens");
            NSMutableArray *cfields = [NSMutableArray array];
            collect(cwin.contentView, NSTextField.class, cfields);
            NSTextField *sent = nil, *cid = nil;
            for (NSTextField *f in cfields) {
                if ([f.placeholderString hasPrefix:@"e.g. 1D"]) sent = f;
                if ([f.placeholderString hasPrefix:@"e.g. CQ-WPX"]) cid = f;
            }
            NSPopUpButton *preset = findPopupWith(cwin.contentView, @"Winter Field Day");
            [preset selectItemAtIndex:0];
            [preset sendAction:preset.action to:preset.target];
            sent.stringValue = @"1d";
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:sent];
            CHECK(!findButton(cwin.contentView, @"Start").enabled && [labelWithLines(cwin.contentView, 4) containsString:@"class and section"],
                  "Start waits for a whole exchange: %s", labelWithLines(cwin.contentView, 4).UTF8String);
            sent.stringValue = @"1D IL";
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:sent];
            [findButton(cwin.contentView, @"Start") performClick:nil];
            pump(0.3);
            qwc = qsoWindow();
            CHECK(qsoControl(qwc, @"CLASS") && qsoControl(qwc, @"ARRL_SECT"), "New QSO asks for CLASS and ARRL_SECT");
            auto logOne = [&](NSString *call, NSString *band, NSString *mode, NSString *cls, NSString *sect) {
                qsoControl(qwc, @"CALL").stringValue = call;
                qsoControl(qwc, @"BAND").stringValue = band;
                qsoControl(qwc, @"MODE").stringValue = mode;
                if (cls) qsoControl(qwc, @"CLASS").stringValue = cls;
                if (sect) qsoControl(qwc, @"ARRL_SECT").stringValue = sect;
                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qwc, @"CALL")];
                pump(0.3);
                std::string summary = summaryLabel(panelView(qwc)).stringValue.UTF8String;
                [findButton(panelView(qwc), @"Log QSO") performClick:nil];
                pump(0.3);
                return summary;
            };
            logOne(@"K1ABC", @"20m", @"SSB", @"3a", @"ema");
            CHECK(H.doc.find("<CONTEST_ID:14>ARRL-FIELD-DAY") != std::string::npos && H.doc.find("<STX_STRING:5>1D IL") != std::string::npos &&
                      H.doc.find("<SRX_STRING:6>3A EMA") != std::string::npos && H.doc.find("<MY_ARRL_SECT:2>IL") != std::string::npos &&
                      H.doc.find("<CLASS:2>3A") != std::string::npos,
                  "a Field Day QSO:\n%s", H.doc.c_str());
            logOne(@"G4XYZ", @"20m", @"CW", @"1A", @"DX");
            CHECK(H.doc.find("<SRX_STRING:5>1A DX") != std::string::npos && H.doc.find("<ARRL_SECT:2>DX") == std::string::npos,
                  "DX goes into SRX_STRING, not ARRL_SECT");
            std::string dupSummary = logOne(@"K1ABC", @"20m", @"FM", @"3A", @"EMA");
            CHECK(dupSummary.find("already in the contest on 20m Phone") != std::string::npos, "FM after SSB is a Field Day dupe: %s",
                  dupSummary.c_str());
            qsoControl(qwc, @"CALL").stringValue = @"W9XY";
            qsoControl(qwc, @"BAND").stringValue = @"30m";
            qsoControl(qwc, @"MODE").stringValue = @"FT8";
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qwc, @"CALL")];
            pump(0.3);
            std::string bandRule = summaryLabel(panelView(qwc)).stringValue.UTF8String;
            CHECK(bandRule.find("not 30m") != std::string::npos, "New QSO warns of a band Field Day doesn't count: %s", bandRule.c_str());
            std::string hl;
            CHECK(noErrors(&hl), "the Field Day log is clean: %s", hl.c_str());
            if (cwin) {
                [cwin.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(cwin.contentView) == 0, "Contest does not overlap");
                snapshot(cwin, "contest");
            }
            if (qwc) {
                [panelView(qwc) layoutSubtreeIfNeeded];
                CHECK(overlaps(panelView(qwc)) == 0, "New QSO with contest rows does not overlap (%d)", overlaps(panelView(qwc)));
            }
            // Serial numbers count up.
            [findButton(cwin.contentView, @"Stop") performClick:nil];
            [preset selectItemAtIndex:2];
            [preset sendAction:preset.action to:preset.target];
            cid.stringValue = @"CQ-WPX-SSB";
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:cid];
            [findButton(cwin.contentView, @"Start") performClick:nil];
            pump(0.3);
            qwc = qsoWindow();
            CHECK(qsoControl(qwc, @"SRX") != nil, "serials: New QSO asks for SRX");
            qsoControl(qwc, @"SRX").stringValue = @"15";
            logOne(@"W2AA", @"40m", @"SSB", nil, nil);
            qsoControl(qwc, @"SRX").stringValue = @"22";
            logOne(@"W3BB", @"40m", @"SSB", nil, nil);
            size_t w2 = H.doc.find("<CALL:4>W2AA"), w3 = H.doc.find("<CALL:4>W3BB");
            auto recordAt = [&](size_t at) { return at == std::string::npos ? std::string() : H.doc.substr(at, H.doc.find("<EOR>", at) - at); };
            CHECK(recordAt(w2).find("<CONTEST_ID:10>CQ-WPX-SSB") != std::string::npos && recordAt(w2).find("<SRX:2>15") != std::string::npos &&
                      recordAt(w2).find("<STX:1>1") != std::string::npos && recordAt(w3).find("<STX:1>2") != std::string::npos,
                  "serials 1 and 2:\n%s", H.doc.c_str());
            [findButton(cwin.contentView, @"Stop") performClick:nil];
            pump(0.2);
            logOne(@"W4CC", @"40m", @"SSB", nil, nil);
            size_t w4 = H.doc.find("<CALL:4>W4CC");
            CHECK(w4 != std::string::npos && H.doc.find("CONTEST_ID", w4) == std::string::npos && H.doc.find("<STX:", w4) == std::string::npos,
                  "after Stop, QSOs carry no contest fields:\n%s", w4 == std::string::npos ? "" : H.doc.substr(w4).c_str());
            {  // A contest known by its rules: CQ WW SSB. Your zone sent; theirs asked for; once per band; its bands.
                NSInteger ww = [preset indexOfItemWithRepresentedObject:@"CQ-WW-SSB"];
                [preset selectItemAtIndex:ww];
                [preset sendAction:preset.action to:preset.target];
                NSTextField *sentF = (NSTextField *)viewWithIdentifier(cwin.contentView, @"contest.sent");
                NSTextField *rulesF = (NSTextField *)viewWithIdentifier(cwin.contentView, @"contest.rules");
                sentF.stringValue = @"41";
                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:sentF];
                bool refused = !findButton(cwin.contentView, @"Start").enabled;
                sentF.stringValue = @"4";
                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:sentF];
                CHECK(ww > 3 && refused && [sentF.placeholderString isEqualToString:@"e.g. 4"] && [rulesF.stringValue containsString:@"Rules: cqww.com/rules"] &&
                          [labelWithLines(cwin.contentView, 4) containsString:@"New QSO asks for CQZ and writes CONTEST_ID CQ-WW-SSB"],
                      "CQ WW SSB in the Contest window: a zone of 41 refused; %s | %s", labelWithLines(cwin.contentView, 4).UTF8String,
                      rulesF.stringValue.UTF8String);
                [cwin.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(cwin.contentView) == 0, "Contest with a defined contest does not overlap");
                snapshot(cwin, "contest-cqww");
                [findButton(cwin.contentView, @"Start") performClick:nil];
                pump(0.3);
                qwc = qsoWindow();
                CHECK(qsoControl(qwc, @"CQZ") != nil, "CQ WW: New QSO asks for CQZ");
                qsoControl(qwc, @"CQZ").stringValue = @"14";
                logOne(@"DL1ABC", @"20m", @"SSB", nil, nil);
                size_t dl = H.doc.find("<CALL:6>DL1ABC");
                std::string rec = dl == std::string::npos ? "" : H.doc.substr(dl, H.doc.find("<EOR>", dl) - dl);
                CHECK(rec.find("<CONTEST_ID:9>CQ-WW-SSB") != std::string::npos && rec.find("<MY_CQ_ZONE:1>4") != std::string::npos &&
                          rec.find("<STX_STRING:1>4") != std::string::npos && rec.find("<CQZ:2>14") != std::string::npos &&
                          rec.find("<SRX_STRING:2>14") != std::string::npos,
                      "a CQ WW QSO: %s", rec.c_str());
                qsoControl(qwc, @"CQZ").stringValue = @"14";
                std::string again = logOne(@"DL1ABC", @"20m", @"SSB", nil, nil);
                CHECK(again.find("already in the contest on 20m Phone") != std::string::npos && again.find("once per band") != std::string::npos,
                      "the same station on the same band: %s", again.c_str());
                qsoControl(qwc, @"CALL").stringValue = @"G4XYZ";
                qsoControl(qwc, @"BAND").stringValue = @"30m";
                qsoControl(qwc, @"CQZ").stringValue = @"14";
                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qwc, @"CALL")];
                pump(0.3);
                std::string thirty = summaryLabel(panelView(qwc)).stringValue.UTF8String;
                CHECK(thirty.find("doesn't count 30m") != std::string::npos, "CQ WW: 30 m isn't one of its bands: %s", thirty.c_str());
                [findButton(cwin.contentView, @"Stop") performClick:nil];
                pump(0.2);
            }
            [cwin orderOut:nil];
            [findButton(panelView(qsoWindow()), @"Close") performClick:nil];  // docked in the activation layout left open: its frame closed
        }


        // ── QSL labels ──
        {
            NSString *labelDir = [tmp stringByAppendingPathComponent:@"labels"];
            [[NSFileManager defaultManager] createDirectoryAtPath:labelDir withIntermediateDirectories:YES attributes:nil error:nil];
            setenv("ADIFLINT_TEST_SAVE_DIR", labelDir.UTF8String, 1);
            H.doc = "cards\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                    "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1230 <BAND:3>20m <MODE:3>SSB <RST_SENT:2>59 <QSL_SENT:1>R <EOR>\n"
                    "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1330 <BAND:3>40m <MODE:2>CW <RST_SENT:3>599 <QSL_SENT:1>Q <EOR>\n"
                    "<CALL:4>W2CD <QSO_DATE:8>20261009 <TIME_ON:4>1240 <BAND:3>20m <MODE:2>CW <QSL_SENT:1>R <QSL_VIA:4>W2XX <EOR>\n"
                    "<CALL:4>W3EF <QSO_DATE:8>20261009 <TIME_ON:4>1250 <BAND:3>20m <MODE:2>CW <QSL_SENT:1>Y <EOR>\n";
            H.path = std::string(tmp.UTF8String) + "/cards.adi";
            notify(NPPN_BUFFERACTIVATED);
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.3);
            run("Print QSL Labels...");
            NSWindow *lwin = windowTitled(@"Print QSL Labels");
            NSTableView *lt = lwin ? findTable(lwin.contentView) : nil;
            CHECK(lt && [lt.dataSource numberOfRowsInTableView:lt] == 2 && [cell(lt, 1, @"2") isEqualToString:@"W2XX"] &&
                      [cell(lt, 0, @"3") containsString:@"1330Z 40m CW 599"],
                  "two labels, K1AB's two QSOs on one: %s", lt ? cell(lt, 0, @"3").UTF8String : "");
            [findButton(lwin.contentView, @"Save PDF...") performClick:nil];
            NSString *pdfPath = [labelDir stringByAppendingPathComponent:@"cards QSL labels.pdf"];
            CGPDFDocumentRef pdf = CGPDFDocumentCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:pdfPath]);
            CHECK(pdf && CGPDFDocumentGetNumberOfPages(pdf) == 1, "the PDF has one page");
            if (pdf) CGPDFDocumentRelease(pdf);
            if (const char *snap = getenv("ADIFLINT_SNAPSHOT_DIR")) {
                NSString *copy = [@(snap) stringByAppendingPathComponent:@"qsl-labels.pdf"];
                [[NSFileManager defaultManager] removeItemAtPath:copy error:nil];
                [[NSFileManager defaultManager] copyItemAtPath:pdfPath toPath:copy error:nil];
            }
            NSMutableArray *lfields = [NSMutableArray array];
            collect(lwin.contentView, NSTextField.class, lfields);
            for (NSTextField *f in lfields)
                if ([f.placeholderString isEqualToString:@"1"]) {
                    f.stringValue = @"30";  // the last label of a 5160 sheet: the second label goes on a new page
                    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:f];
                }
            [[NSFileManager defaultManager] removeItemAtPath:pdfPath error:nil];
            [findButton(lwin.contentView, @"Save PDF...") performClick:nil];
            pdf = CGPDFDocumentCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:pdfPath]);
            CHECK(pdf && CGPDFDocumentGetNumberOfPages(pdf) == 2, "starting at label 30 takes two pages");
            if (pdf) CGPDFDocumentRelease(pdf);
            if (lwin) {
                [lwin.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(lwin.contentView) == 0, "Print QSL Labels does not overlap");
                snapshot(lwin, "qsl-labels");
            }
            [findButton(lwin.contentView, @"Mark 3 QSOs as Sent") performClick:nil];
            CHECK(std::count(H.doc.begin(), H.doc.end(), 'Y') >= 4 && H.doc.find("<QSL_SENT:1>R") == std::string::npos &&
                      H.doc.find("<QSL_SENT:1>Q") == std::string::npos && H.doc.find("<QSLSDATE:8>" + utcDate()) != std::string::npos,
                  "marked sent:\n%s", H.doc.c_str());
            unsetenv("ADIFLINT_TEST_SAVE_DIR");
            [lwin orderOut:nil];
        }


        // ── LoTW users: downloaded with Download, then in New QSO's lookup line ──
        {
            run("Settings...");
            NSWindow *sw = settingsWindow();
            openSettingsGroup(sw, @"settings.lotwusers");
            NSView *section = sw ? viewWithIdentifier(sw.contentView, @"settings.lotwusers") : nil;
            NSButton *update = section ? (NSButton *)viewWithIdentifier(section, @"settings.lotwusers.update") : nil;
            CHECK(update && [update.title isEqualToString:@"Download"], "LoTW users: not downloaded at first, with Download");
            [update performClick:nil];
            for (int i = 0; i < 30 && ![labelContaining(section, @"calls") length]; ++i) pump(0.05);
            CHECK([labelContaining(section, @"5 calls, downloaded") length] > 0, "the list downloaded: %s",
                  labelContaining(section, @"calls").UTF8String);
            closeSettings();
            H.doc = "lotw\n<ADIF_VER:5>3.1.7\n<EOH>\n";
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.2);
            run("New QSO...");
            NSWindow *qwl = qsoWindow();
            std::string previous;
            auto lookupLine = [&](NSString *call) {
                qsoControl(qwl, @"CALL").stringValue = call;
                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qwl, @"CALL")];
                pump(0.9);  // the lookup runs 0.6 s after typing; under load, a little later
                for (int k = 0; k < 20 && detailsFacts() == previous; ++k) pump(0.1);
                return previous = detailsFacts();
            };
            std::string recent = lookupLine(@"K1AB"), old = lookupLine(@"K1PRK"), none = lookupLine(@"W9ZZZ");
            CHECK(recent.find("QSL: LoTW user (last upload 2026-09-30)") != std::string::npos &&
                      old.find("LoTW: last upload 2019-01-02") != std::string::npos && none.find("LoTW") == std::string::npos,
                  "LoTW in the lookup line: %s | %s | %s", recent.c_str(), old.c_str(), none.c_str());
            [findButton(panelView(qwl), @"Close") performClick:nil];  // docked in the activation layout left open: its frame closed

            // The Log Table's LoTW column, from the headings' menu.
            H.doc = "lotw\n<ADIF_VER:5>3.1.7\n<EOH>\n<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<CALL:5>W9ZZZ <QSO_DATE:8>20261009 <TIME_ON:4>1210 <BAND:3>20m <MODE:2>CW <EOR>\n";
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.3);
            run("Log Table...");
            NSWindow *ltw = windowTitled(@"Log Table");
            NSTableView *ltt = ltw ? findTable(panelView(ltw)) : nil;  // docked: in the activation layout above
            NSMenu *headings = ltt.headerView.menu;
            NSInteger lotwItem = [headings indexOfItemWithTitle:@"LoTW (last upload)"];
            CHECK(lotwItem >= 0, "the headings' menu offers the LoTW column");
            if (lotwItem >= 0) [headings performActionForItemAtIndex:lotwItem];
            NSString *callId = nil, *lotwId = nil;
            for (NSTableColumn *c in ltt.tableColumns) {
                if ([c.title isEqualToString:@"CALL"]) callId = c.identifier;
                if ([c.title isEqualToString:@"LoTW"]) lotwId = c.identifier;
            }
            std::map<std::string, std::string> lotwOf;
            for (NSInteger row = 0; lotwId && row < [ltt.dataSource numberOfRowsInTableView:ltt]; ++row)
                lotwOf[cell(ltt, row, callId).UTF8String] = cell(ltt, row, lotwId).UTF8String;
            CHECK(lotwId && lotwOf["K1AB"] == "2026-09-30" && lotwOf["W9ZZZ"].empty(), "the LoTW column: K1AB %s",
                  lotwOf["K1AB"].c_str());
            lotwItem = [headings indexOfItemWithTitle:@"LoTW (last upload)"];
            if (lotwItem >= 0) [headings performActionForItemAtIndex:lotwItem];  // off again
            [findButton(panelView(ltw), @"Close") performClick:nil];  // its frame closed
        }


        // ── Map ──
        {
            H.doc = "map\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                    "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <GRIDSQUARE:6>FN31pr <MY_GRIDSQUARE:6>EN52wa "
                    "<LOTW_QSL_RCVD:1>Y <NAME:3>Ann <EOR>\n"
                    "<CALL:5>G4ABC <QSO_DATE:8>20261009 <TIME_ON:4>1210 <BAND:3>20m <MODE:3>SSB <GRIDSQUARE:4>IO91 <IOTA:6>EU-005 <EOR>\n"
                    "<CALL:5>JA1XY <QSO_DATE:8>20261009 <TIME_ON:4>1220 <BAND:3>15m <MODE:3>FT8 <GRIDSQUARE:4>PM95 <EOR>\n"
                    "<CALL:4>W2CD <QSO_DATE:8>20261009 <TIME_ON:4>1230 <BAND:3>20m <MODE:3>SSB <GRIDSQUARE:4>FN20 <POTA_REF:7>US-1234 <EOR>\n"
                    "<CALL:4>1A0C <QSO_DATE:8>20261009 <TIME_ON:4>1240 <BAND:3>20m <MODE:2>CW <QSL_RCVD:1>Y <EOR>\n";  // in the test country file
            H.path = std::string(tmp.UTF8String) + "/map.adi";
            notify(NPPN_BUFFERACTIVATED);
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.3);
            // The Map in its own window, as these tests measure it: not in a frame the activation layout
            // above left free (its size is the layout's, not the Map's).
            if (NSWindow *console = windowTitled(@"Operating Console")) {
                [console performClose:nil];
                pump(0.2);
            }
            run("Map & Explorer...");
            NSWindow *mapw = windowIdentified(@"map.window");
            auto mapSummary = [&]() -> NSString * {  // the log at a glance, as the selected panel's rows have it
                return ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.situation")).stringValue;
            };
            auto shown = [&](NSString *ident) {
                NSView *c = viewWithIdentifier(mapw.contentView, ident);
                return c && !c.hidden;
            };
            auto inWindow = [&](NSString *ident) {
                NSView *c = viewWithIdentifier(mapw.contentView, ident);
                return c ? [c convertRect:c.bounds toView:nil] : NSZeroRect;
            };
            // The layers' boxes: map.<show|overlay|labels>.<grid|countries|states|counties|cq|itu|pota|iota|cities>.
            auto mapBox = [&](NSString *kind, NSString *layer) {
                return (NSButton *)viewWithIdentifier(mapw.contentView, [NSString stringWithFormat:@"map.%@.%@", kind, layer]);
            };
            auto setBox = [&](NSButton *bx, bool on) {
                bx.state = on ? NSControlStateValueOn : NSControlStateValueOff;
                [bx sendAction:bx.action to:bx.target];
            };
            NSString *mapStatus = mapw ? mapSummary() : nil;
            NSButton *othersPullDown = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.programs");  // the Others pull-down, in the Programs card
            CHECK(mapw.visible && [mapStatus hasPrefix:@"4 grid squares (1 confirmed"] && [mapStatus containsString:@"1 POTA park"] &&
                      [mapStatus containsString:@"1 other reference (WWFF, IOTA"] && othersPullDown && othersPullDown.state == NSControlStateValueOff &&
                      [mapStatus containsString:@"1 DXCC (1 confirmed"] && [mapStatus containsString:@"1 QSO without GRIDSQUARE"] &&
                      [mapStatus containsString:@"1 QSO with an exact place (Contacts)"],
                  "the map's summary: %s", mapStatus.UTF8String);
            NSString *mapDir = [tmp stringByAppendingPathComponent:@"mapout"];
            [[NSFileManager defaultManager] createDirectoryAtPath:mapDir withIntermediateDirectories:YES attributes:nil error:nil];
            setenv("ADIFLINT_TEST_SAVE_DIR", mapDir.UTF8String, 1);
            [findButton(mapw.contentView, @"Export PNG...") performClick:nil];
            unsetenv("ADIFLINT_TEST_SAVE_DIR");
            NSData *png = [NSData dataWithContentsOfFile:[mapDir stringByAppendingPathComponent:@"map map.png"]];
            CHECK(png.length > 1000 && ((const unsigned char *)png.bytes)[1] == 'P', "the map exported as PNG (%lu bytes)", (unsigned long)png.length);
            if (const char *snap = getenv("ADIFLINT_SNAPSHOT_DIR"))
                [png writeToFile:[@(snap) stringByAppendingPathComponent:@"map-export.png"] atomically:YES];
            NSPopUpButton *bandPopup = findPopupWith(mapw.contentView, @"All bands");
            [bandPopup selectItemWithTitle:@"15m"];
            [bandPopup sendAction:bandPopup.action to:bandPopup.target];
            CHECK([mapSummary() hasPrefix:@"1 grid square"], "the band filter");
            [bandPopup selectItemAtIndex:0];
            [bandPopup sendAction:bandPopup.action to:bandPopup.target];
            if (mapw) {
                [mapw.contentView layoutSubtreeIfNeeded];
                NSSegmentedControl *workflowSwitch = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.workflow");
                CHECK(!shown(@"map.filter.age") && !shown(@"map.filter.dxccNeed"), "History at first: no Live menus in the toolbar");
                CHECK(workflowSwitch.selectedSegment == 0 && shown(@"map.sidebar") && shown(@"map.list") && shown(@"map.selected") &&
                          !shown(@"map.group.spots") && overlaps(mapw.contentView) == 0,
                      "Map does not overlap (%d); History at first (%ld), with the sidebar (%d; no Spots section: %d), the list (%d) and the selected panel (%d)",
                      overlaps(mapw.contentView), (long)workflowSwitch.selectedSegment, shown(@"map.sidebar"), !shown(@"map.group.spots"),
                      shown(@"map.list"), shown(@"map.selected"));
                snapshot(mapw, "map");
            }

            // Cards that move: the sidebar's and the selected panel's, by a card's menu, the Option-arrow keys and VoiceOver's
            // actions, and by a drag (as its destination is told of one: the window server isn't here to run a real one). The
            // order is kept in the settings; Reset Card Order is the way back to the first.
            if (mapw) {
                NSStackView *side = (NSStackView *)viewWithIdentifier(mapw.contentView, @"map.group.views").superview;
                NSStackView *panel = (NSStackView *)viewWithIdentifier(mapw.contentView, @"map.group.selected").superview;
                auto card = [&](NSString *name) { return viewWithIdentifier(mapw.contentView, [@"map.group." stringByAppendingString:name]); };
                auto header = [&](NSString *name) { return (NSControl *)[card(name) valueForKey:@"header"]; };
                auto order = [&](NSStackView *column) -> NSString * {  // the cards' names, top to bottom; (those not showing)
                    NSMutableArray<NSString *> *names = [NSMutableArray array];
                    for (NSView *v in column.arrangedSubviews) {
                        NSString *name = [v.identifier substringFromIndex:@"map.group.".length];
                        [names addObject:v.hidden ? [NSString stringWithFormat:@"(%@)", name] : name];
                    }
                    return [names componentsJoinedByString:@","];
                };
                auto saved = [&](NSString *key) -> NSString * {  // as ADIFLint.ini has it
                    NSString *ini = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil];
                    for (NSString *l in [ini componentsSeparatedByString:@"\n"])
                        if ([l hasPrefix:[key stringByAppendingString:@"="]]) return [l substringFromIndex:key.length + 1];
                    return @"";
                };
                auto working = [&](NSString *name) -> NSString * {  // which of a card's menu items work (up, down, top, bottom, reset), as 1s and 0s
                    NSMenu *menu = header(name).menu;
                    [menu update];
                    NSMutableString *s = [NSMutableString string];
                    for (NSMenuItem *i in menu.itemArray)
                        if (!i.isSeparatorItem) [s appendString:i.enabled ? @"1" : @"0"];
                    return s;
                };
                auto choose = [&](NSString *name, NSString *title) -> bool {  // an item of a card's menu, as a click on it; the cards slide
                    NSMenu *menu = header(name).menu;
                    [menu update];
                    for (NSMenuItem *i in menu.itemArray)
                        if ([i.title isEqualToString:title] && i.enabled && [NSApp sendAction:i.action to:i.target from:i]) {
                            pump(0.4);
                            return true;
                        }
                    return false;
                };
                auto press = [&](NSString *name, unichar arrow, NSEventModifierFlags flags) {  // an arrow key, at a card's header
                    NSString *chars = [NSString stringWithCharacters:&arrow length:1];
                    NSEvent *e = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0 windowNumber:mapw.windowNumber
                                                   context:nil characters:chars charactersIgnoringModifiers:chars isARepeat:NO
                                                   keyCode:arrow == NSUpArrowFunctionKey ? 126 : 125];
                    [header(name) keyDown:e];
                    pump(0.4);
                };
                auto click = [&](NSControl *h, CGFloat moved) {  // a press and release on a header, the pointer moving that far between
                    NSRect r = [h convertRect:h.bounds toView:nil];
                    NSPoint down = NSMakePoint(NSMinX(r) + 40, NSMidY(r)), up = NSMakePoint(down.x + moved, down.y);
                    auto event = [&](NSEventType type, NSPoint at) {
                        return [NSEvent mouseEventWithType:type location:at modifierFlags:0 timestamp:0 windowNumber:mapw.windowNumber context:nil eventNumber:0
                                                clickCount:1 pressure:1];
                    };
                    [h mouseDown:event(NSEventTypeLeftMouseDown, down)];
                    if (moved) [h mouseDragged:event(NSEventTypeLeftMouseDragged, up)];
                    [h mouseUp:event(NSEventTypeLeftMouseUp, up)];
                };
                auto stacked = [&](NSStackView *column) -> bool {  // the cards showing are laid out one under another, in that order
                    [mapw.contentView layoutSubtreeIfNeeded];
                    bool ok = true;
                    NSRect above = NSZeroRect;
                    for (NSView *v in column.arrangedSubviews) {
                        if (v.hidden) continue;
                        NSRect r = [v convertRect:v.bounds toView:nil];
                        if (NSHeight(r) < 20 || (!NSIsEmptyRect(above) && NSMaxY(r) > NSMinY(above) + 0.5)) ok = false;
                        above = r;
                    }
                    return ok;
                };
                auto actionNames = [&](NSString *name) -> NSString * {  // what VoiceOver can do with a card, besides open it
                    NSMutableArray<NSString *> *names = [NSMutableArray array];
                    for (NSAccessibilityCustomAction *a in header(name).accessibilityCustomActions) [names addObject:a.name];
                    return [names componentsJoinedByString:@","];
                };
                std::function<NSView *(NSView *)> gripIn = [&](NSView *v) -> NSView * {
                    if ([v.toolTip isEqualToString:@"Drag to move this card"]) return v;
                    for (NSView *sub in v.subviews)
                        if (NSView *found = gripIn(sub)) return found;
                    return nil;
                };
                NSString *awards = card(@"awards").hidden ? @"(awards)" : @"awards";  // not showing without a log, or in Live
                NSString *sideFirst = @"views,(spots),layers,map", *panelFirst = [NSString stringWithFormat:@"selected,situation,%@", awards];

                CHECK(side && panel && [NSStringFromClass(side.class) isEqualToString:@"ADIFCardColumn"] && [NSStringFromClass(panel.class) isEqualToString:@"ADIFCardColumn"] &&
                          [order(side) isEqualToString:sideFirst] && [order(panel) isEqualToString:panelFirst] && saved(@"mapSidebarOrder").length == 0 &&
                          saved(@"mapPanelOrder").length == 0 && stacked(side) && stacked(panel),
                      "Cards at first: the sidebar's (%s) and the selected panel's (%s) in the order they were made, laid out, nothing saved",
                      order(side).UTF8String, order(panel).UTF8String);
                NSMutableArray<NSString *> *titles = [NSMutableArray array];
                NSMenu *cardMenu = header(@"map").menu;
                for (NSMenuItem *i in cardMenu.itemArray) [titles addObject:i.title];
                NSMenuItem *upItem = cardMenu.itemArray.firstObject;
                NSArray<NSString *> *menuTitles = @[ @"Move Up", @"Move Down", @"Move to Top", @"Move to Bottom", @"", @"Reset Card Order" ];
                CHECK([titles isEqualToArray:menuTitles] &&
                          upItem.keyEquivalentModifierMask == NSEventModifierFlagOption && upItem.keyEquivalent.length == 1 &&
                          [upItem.keyEquivalent characterAtIndex:0] == NSUpArrowFunctionKey &&
                          [working(@"views") isEqualToString:@"01010"] && [working(@"layers") isEqualToString:@"11110"] && [working(@"map") isEqualToString:@"10100"],
                      "A card's menu: %s; what works for the first card (%s), one between (%s) and the last (%s)", [titles componentsJoinedByString:@" | "].UTF8String,
                      working(@"views").UTF8String, working(@"layers").UTF8String, working(@"map").UTF8String);

                {  // The Map card above the Layers card, from the Map card's menu; Reset puts everything back (and nothing is saved).
                    bool moved = choose(@"map", @"Move Up");
                    NSString *now = order(side), *keep = saved(@"mapSidebarOrder");
                    snapshot(mapw, "map-reordered");
                    CHECK(moved && [now isEqualToString:@"views,(spots),map,layers"] && [keep isEqualToString:@"views,spots,map,layers"] &&
                              saved(@"mapPanelOrder").length == 0 && stacked(side) && [working(@"map") isEqualToString:@"11111"],
                          "Move Up: the Map card is above Layers (%s), kept (%s), laid out in that order", now.UTF8String, keep.UTF8String);
                    bool reset = choose(@"map", @"Reset Card Order");
                    CHECK(reset && [order(side) isEqualToString:sideFirst] && saved(@"mapSidebarOrder").length == 0 && stacked(side) &&
                              [working(@"map") isEqualToString:@"10100"],
                          "Reset Card Order: the cards as they were (%s), nothing kept (%s)", order(side).UTF8String, saved(@"mapSidebarOrder").UTF8String);
                }
                {  // A card that isn't showing (Spots, in History) goes with the one above it, and is in its place when it shows.
                    bool down = choose(@"views", @"Move Down");
                    NSString *now = order(side), *keep = saved(@"mapSidebarOrder");
                    card(@"spots").hidden = NO;  // as Live shows it
                    bool under = stacked(side) && fabs(NSMinY(inWindow(@"map.group.views")) - NSMaxY(inWindow(@"map.group.spots")) - 8) < 1.5;
                    NSString *showing = order(side);
                    card(@"spots").hidden = YES;
                    bool back = choose(@"views", @"Move Up");
                    CHECK(down && [now isEqualToString:@"layers,views,(spots),map"] && [keep isEqualToString:@"layers,views,spots,map"] &&
                              [showing isEqualToString:@"layers,views,spots,map"] && under && back && [order(side) isEqualToString:sideFirst] &&
                              saved(@"mapSidebarOrder").length == 0,
                          "A card not showing goes with the one above it: %s (kept %s); showing: %s, under Quick Views (%d); and back: %s", now.UTF8String,
                          keep.UTF8String, showing.UTF8String, under, order(side).UTF8String);
                }
                {  // The keyboard: Option-Down Arrow moves the card down, Option-Up Arrow up; at the end of the column nothing moves.
                    NSEventModifierFlags option = NSEventModifierFlagOption | NSEventModifierFlagNumericPad | NSEventModifierFlagFunction;  // as an arrow key reports
                    press(@"views", NSUpArrowFunctionKey, option);
                    bool first = [order(side) isEqualToString:sideFirst];
                    press(@"views", NSDownArrowFunctionKey, option);
                    NSString *now = order(side), *keep = saved(@"mapSidebarOrder");
                    press(@"views", NSUpArrowFunctionKey, option);
                    CHECK(first && [now isEqualToString:@"layers,views,(spots),map"] && [keep isEqualToString:@"layers,views,spots,map"] &&
                              [order(side) isEqualToString:sideFirst] && saved(@"mapSidebarOrder").length == 0 && stacked(side),
                          "Option-Up Arrow at the top does nothing; Option-Down Arrow: %s (kept %s); Option-Up Arrow: back to %s", now.UTF8String, keep.UTF8String,
                          order(side).UTF8String);
                }
                {  // VoiceOver's actions: those that work for the card, and they move it.
                    NSAccessibilityCustomAction *toTop = nil;
                    for (NSAccessibilityCustomAction *a in header(@"layers").accessibilityCustomActions)
                        if ([a.name isEqualToString:@"Move to Top"]) toTop = a;
                    CHECK([actionNames(@"layers") isEqualToString:@"Move Up,Move Down,Move to Top,Move to Bottom"] &&
                              [actionNames(@"views") isEqualToString:@"Move Down,Move to Bottom"] && [actionNames(@"map") isEqualToString:@"Move Up,Move to Top"] &&
                              [header(@"layers").accessibilityHelp isEqualToString:@"Option-Up Arrow and Option-Down Arrow move this card"] && toTop && toTop.handler,
                          "VoiceOver: the card's moves that work (layers: %s; first card: %s; last: %s)", actionNames(@"layers").UTF8String,
                          actionNames(@"views").UTF8String, actionNames(@"map").UTF8String);
                    bool did = toTop && toTop.handler && toTop.handler();
                    pump(0.4);
                    CHECK(did && [order(side) isEqualToString:@"layers,views,(spots),map"] && stacked(side), "VoiceOver: Move to Top (%s)", order(side).UTF8String);
                    choose(@"layers", @"Reset Card Order");
                    NSControl *sub = (NSControl *)viewWithIdentifier(mapw.contentView, @"map.layergroup.areas.header");
                    CHECK(sub && !sub.menu && sub.accessibilityCustomActions.count == 0 && !gripIn(sub) && [order(side) isEqualToString:sideFirst],
                          "A card in a card (a Layers group) has no moves of its own, and the order is back as it was (%s)", order(side).UTF8String);
                }
                {  // The grip is there for a pointer over the header to see; a click or a few points' movement still opens and closes a card.
                    NSControl *h = header(@"layers");
                    NSView *grip = gripIn(h);
                    bool hidden = grip && grip.alphaValue == 0;
                    auto pointer = [&](NSEventType type) {  // the pointer entering or leaving the header
                        return [NSEvent enterExitEventWithType:type location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:mapw.windowNumber context:nil
                                                   eventNumber:0 trackingNumber:0 userData:NULL];
                    };
                    [h mouseEntered:pointer(NSEventTypeMouseEntered)];
                    bool seen = grip.alphaValue == 1;
                    [h mouseExited:pointer(NSEventTypeMouseExited)];
                    bool gone = grip.alphaValue == 0;
                    bool open0 = [[h valueForKey:@"open"] boolValue];
                    click(h, 0);
                    bool open1 = [[h valueForKey:@"open"] boolValue];
                    click(h, 2);
                    bool open2 = [[h valueForKey:@"open"] boolValue];
                    CHECK(hidden && seen && gone && open1 != open0 && open2 == open0 && [order(side) isEqualToString:sideFirst],
                          "A card's header: the grip shows for the pointer (%d, %d, %d); a click opens or closes it (%d, then %d), as before", hidden, seen, gone,
                          open1 != open0, open2 == open0);
                }

                // A drag, as its destination is told of it: the pointer's place in the window and the card on the pasteboard.
                FakeDrag *fake = [[FakeDrag alloc] init];
                fake.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
                id<NSDraggingInfo> info = (id<NSDraggingInfo>)(id)fake;
                NSPasteboardType cardType = side.registeredDraggedTypes.firstObject;
                NSScrollView *sideScroll = side.enclosingScrollView, *panelScroll = panel.enclosingScrollView;
                auto pickUp = [&](NSString *name) {
                    [fake.draggingPasteboard clearContents];
                    [fake.draggingPasteboard setString:[@"map.group." stringByAppendingString:name] forType:cardType];
                };
                auto where = [&](NSString *name, CGFloat fromTop) {  // that far down a card (0 to 1), in the window
                    NSRect r = inWindow([@"map.group." stringByAppendingString:name]);
                    return NSMakePoint(NSMidX(r), NSMaxY(r) - NSHeight(r) * fromTop);
                };
                auto over = [&](id target, NSPoint at) -> NSDragOperation {
                    fake.draggingLocation = at;
                    return [(id<NSDraggingDestination>)target draggingUpdated:info];
                };
                auto leave = [&](id target) { [(id<NSDraggingDestination>)target draggingExited:info]; };
                auto drop = [&](id target) -> bool { return [(id<NSDraggingDestination>)target performDragOperation:info]; };
                auto lineOf = [&](NSView *column) -> NSView * {  // the line that shows where the card would go, if it is showing
                    for (NSView *v in column.subviews)
                        if ([NSStringFromClass(v.class) isEqualToString:@"ADIFDropLine"] && !v.hidden) return v;
                    return nil;
                };
                auto inGap = [&](NSView *line, NSString *above, NSString *below) {  // the line between those cards (top to bottom), not touching them
                    if (!line) return false;
                    NSRect l = [line convertRect:line.bounds toView:nil];
                    NSRect a = inWindow([@"map.group." stringByAppendingString:above]), b = inWindow([@"map.group." stringByAppendingString:below]);
                    return NSMinY(l) >= NSMaxY(b) - 0.5 && NSMaxY(l) <= NSMinY(a) + 0.5 && NSWidth(l) > 100;
                };
                CHECK(cardType && [side.registeredDraggedTypes isEqualToArray:panel.registeredDraggedTypes] &&
                          [sideScroll.registeredDraggedTypes containsObject:cardType] && [panelScroll.registeredDraggedTypes containsObject:cardType],
                      "The columns, and the scroll views round them, take a dragged card");
                {  // Over a place that changes the order a line shows between the cards; over the card's own place, none; leaving takes it away.
                    pickUp(@"map");
                    NSDragOperation toLayers = over(side, where(@"layers", 0.25));
                    bool line = inGap(lineOf(side), @"views", @"layers");
                    snapshot(mapw, "map-dragging");
                    leave(side);
                    bool lineGone = !lineOf(side);
                    pickUp(@"views");
                    NSDragOperation own = over(side, where(@"layers", 0.25));
                    bool none = !lineOf(side);
                    bool noOp = !drop(side);
                    CHECK(toLayers == NSDragOperationMove && line && lineGone && own == NSDragOperationMove && none && noOp &&
                              [order(side) isEqualToString:sideFirst] && saved(@"mapSidebarOrder").length == 0,
                          "Dragging the Map card over Layers' upper half: a line between Quick Views and Layers (%d), gone when it leaves (%d); a card over its own "
                          "place: no line (%d), a drop there changes nothing (%d)",
                          line, lineGone, none, noOp);
                }
                {  // A drop moves the card (a hidden card with it), and is kept.
                    pickUp(@"views");
                    NSDragOperation op = over(side, where(@"layers", 0.75));
                    bool line = inGap(lineOf(side), @"layers", @"map");
                    bool ok = drop(side);
                    pump(0.4);
                    NSString *now = order(side), *keep = saved(@"mapSidebarOrder");
                    CHECK(op == NSDragOperationMove && line && ok && [now isEqualToString:@"layers,views,(spots),map"] && [keep isEqualToString:@"layers,views,spots,map"] &&
                              !lineOf(side) && stacked(side),
                          "Quick Views dragged to Layers' lower half: a line between Layers and Map (%d), dropped (%d): %s (kept %s), no line left, laid out", line, ok,
                          now.UTF8String, keep.UTF8String);
                    choose(@"views", @"Move Up");
                    CHECK([order(side) isEqualToString:sideFirst] && saved(@"mapSidebarOrder").length == 0, "Quick Views moved up again: back to the first order (%s)",
                          order(side).UTF8String);
                }
                {  // Below the last card is the end of the column; the scroll view round the column hands a drop on to it.
                    pickUp(@"views");
                    NSRect last = inWindow(@"map.group.map");
                    NSDragOperation op = over(side, NSMakePoint(NSMidX(last), NSMinY(last) - 300));
                    NSRect l = lineOf(side) ? [lineOf(side) convertRect:lineOf(side).bounds toView:nil] : NSZeroRect;
                    bool below = !NSIsEmptyRect(l) && NSMaxY(l) <= NSMinY(last) + 0.5;
                    bool ok = drop(side);
                    pump(0.4);
                    NSString *now = order(side);
                    pickUp(@"views");  // the last card now, and the first place is above Layers
                    NSDragOperation scrollOp = over(sideScroll, where(@"layers", 0.25));
                    bool scrollLine = lineOf(side) != nil;
                    bool viaScroll = [(id<NSDraggingDestination>)sideScroll prepareForDragOperation:info] && drop(sideScroll);
                    pump(0.4);
                    CHECK(op == NSDragOperationMove && below && ok && [now isEqualToString:@"layers,map,views,(spots)"] && scrollOp == NSDragOperationMove && scrollLine &&
                              viaScroll && [order(side) isEqualToString:sideFirst] && saved(@"mapSidebarOrder").length == 0 && stacked(side),
                          "Below the cards: the end (%d, %d: %s); the scroll view hands a drop on (%d, %d), which brings back the first order (%s, kept %s)", below, ok,
                          now.UTF8String, scrollLine, viaScroll, order(side).UTF8String, saved(@"mapSidebarOrder").UTF8String);
                }
                {  // A card of the other column, or anything else, is not taken: no drop, no line; the panel takes its own.
                    pickUp(@"situation");
                    NSDragOperation other = over(side, where(@"layers", 0.75));
                    bool noLine = !lineOf(side);
                    bool refused = ![(id<NSDraggingDestination>)side prepareForDragOperation:info] && !drop(side);
                    [fake.draggingPasteboard clearContents];
                    [fake.draggingPasteboard setString:@"map.group.nothing" forType:cardType];
                    NSDragOperation nothing = over(side, where(@"layers", 0.75));
                    [fake.draggingPasteboard clearContents];
                    NSDragOperation empty = over(side, where(@"layers", 0.75));
                    pickUp(@"situation");
                    NSDragOperation own = over(panel, where(@"selected", 0.25));
                    bool line = lineOf(panel) != nil;
                    bool ok = drop(panel);
                    pump(0.4);
                    NSString *now = order(panel), *keep = saved(@"mapPanelOrder");
                    NSString *expected = [NSString stringWithFormat:@"situation,selected,%@", awards];
                    CHECK(other == NSDragOperationNone && noLine && refused && nothing == NSDragOperationNone && empty == NSDragOperationNone && own == NSDragOperationMove &&
                              line && ok && [now isEqualToString:expected] && [keep isEqualToString:@"situation,selected,awards"] &&
                              [order(side) isEqualToString:sideFirst] && saved(@"mapSidebarOrder").length == 0 && stacked(panel),
                          "The sidebar takes only its own cards (%ld, %d, %d, %ld, %ld); Situation dragged above Selected: line (%d), dropped (%d): %s (kept %s)",
                          (long)other, noLine, refused, (long)nothing, (long)empty, line, ok, now.UTF8String, keep.UTF8String);
                    choose(@"situation", @"Reset Card Order");
                    bool top = choose(@"situation", @"Move to Top");
                    NSString *topNow = order(panel), *topKeep = saved(@"mapPanelOrder");
                    NSString *topFirst = [NSString stringWithFormat:@"situation,selected,%@", awards];
                    bool reset = choose(@"situation", @"Reset Card Order");
                    CHECK(top && [topNow isEqualToString:topFirst] &&
                              [topKeep isEqualToString:@"situation,selected,awards"] && reset && [order(panel) isEqualToString:panelFirst] &&
                              saved(@"mapPanelOrder").length == 0 && stacked(panel),
                          "The panel: Situation moved to the top (%s, kept %s), and Reset Card Order (%s)", topNow.UTF8String, topKeep.UTF8String, order(panel).UTF8String);
                    [fake.draggingPasteboard releaseGlobally];
                }
                {  // A drag held near the bottom of what shows scrolls the panel down, near the top up; neither once it has moved away or ended.
                    NSClipView *clip = panelScroll.contentView;
                    NSRect wasFrame = mapw.frame;
                    [mapw setContentSize:mapw.contentMinSize];  // short enough for the panel's cards to scroll
                    pump(0.3);
                    [clip scrollToPoint:NSZeroPoint];
                    [panelScroll reflectScrolledClipView:clip];
                    [mapw.contentView layoutSubtreeIfNeeded];
                    NSRect visible = clip.bounds;
                    CGFloat room = NSHeight(panelScroll.documentView.frame) - NSHeight(visible);
                    fake.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
                    pickUp(@"situation");
                    over(panelScroll, [clip convertPoint:NSMakePoint(NSMidX(visible), clip.isFlipped ? NSMaxY(visible) - 4 : NSMinY(visible) + 4) toView:nil]);
                    pump(0.3);
                    CGFloat down = fabs(clip.bounds.origin.y);
                    leave(panelScroll);
                    CGFloat parked = clip.bounds.origin.y;
                    pump(0.2);
                    bool stopped = clip.bounds.origin.y == parked && !lineOf(panel);
                    visible = clip.bounds;
                    over(panelScroll, [clip convertPoint:NSMakePoint(NSMidX(visible), clip.isFlipped ? NSMinY(visible) + 4 : NSMaxY(visible) - 4) toView:nil]);
                    pump(0.3);
                    CGFloat up = fabs(clip.bounds.origin.y);
                    leave(panelScroll);
                    CHECK(room > 40 && down > 20 && stopped && up < down - 20,
                          "A drag near the bottom of the panel scrolls it down (%.0f of %.0f points), stops when it leaves (%d), near the top scrolls it up (to %.0f)",
                          down, room, stopped, up);
                    [clip scrollToPoint:NSZeroPoint];
                    [panelScroll reflectScrolledClipView:clip];
                    [mapw setFrame:wasFrame display:YES];
                    pump(0.2);
                    [fake.draggingPasteboard releaseGlobally];
                }
                pump(0.2);  // what opened scrolled itself into sight; the panes are back at their tops, as they began
                for (NSScrollView *s in @[ sideScroll, panelScroll ]) {
                    [s.contentView scrollToPoint:NSZeroPoint];
                    [s reflectScrolledClipView:s.contentView];
                }
                CHECK([order(side) isEqualToString:sideFirst] && [order(panel) isEqualToString:panelFirst] && saved(@"mapSidebarOrder").length == 0 &&
                          saved(@"mapPanelOrder").length == 0 && overlaps(mapw.contentView) == 0,
                      "After moving cards about: the cards in their first order, nothing kept, nothing overlapping (%d)", overlaps(mapw.contentView));
            }

            // Interacting: zoom, a click on a square lists its QSOs, a hover names a DXCC, the list goes to the record.
            NSView *mapView = nil;  // inside the split views
            std::function<void(NSView *)> findMap = [&](NSView *v) {
                if ([NSStringFromClass(v.class) isEqualToString:@"ADIFMapView"]) mapView = v;
                for (NSView *sub in v.subviews)
                    if (!mapView) findMap(sub);
            };
            findMap(mapw.contentView);
            auto zoomShown = [&]() {
                NSMutableArray *labels = [NSMutableArray array];
                collect(mapw.contentView, NSTextField.class, labels);
                for (NSTextField *f in labels)
                    if ([f.stringValue hasSuffix:@"×"]) return std::string(f.stringValue.UTF8String);
                return std::string();
            };
            [findButton(mapw.contentView, @"+") performClick:nil];
            [findButton(mapw.contentView, @"+") performClick:nil];
            CHECK(zoomShown() == "2.2×", "zoomed in twice: %s", zoomShown().c_str());
            [findButton(mapw.contentView, @"World") performClick:nil];
            CHECK(zoomShown() == "1.0×", "back to the world: %s", zoomShown().c_str());
            auto pointFor = [&](double lon, double lat) {
                SEL sel = NSSelectorFromString(@"viewPointForLon:lat:");
                NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[mapView methodSignatureForSelector:sel]];
                inv.target = mapView;
                inv.selector = sel;
                [inv setArgument:&lon atIndex:2];
                [inv setArgument:&lat atIndex:3];
                [inv invoke];
                NSPoint p;
                [inv getReturnValue:&p];
                return [mapView convertPoint:p toView:nil];
            };
            auto mouse = [&](NSEventType type, NSPoint at, NSInteger clicks) {
                return [NSEvent mouseEventWithType:type location:at modifierFlags:0 timestamp:0 windowNumber:mapw.windowNumber context:nil
                                       eventNumber:0 clickCount:clicks pressure:1];
            };
            [findButton(mapw.contentView, @"Fit Log") performClick:nil];
            CHECK(std::atof(zoomShown().c_str()) > 1.2, "Fit Log zooms to the QSOs: %s", zoomShown().c_str());
            for (int i = 0; i < 2; ++i) {  // closer, clear of US-1234's badge in FN20 next door
                NSPoint at = pointFor(-73, 41.5);
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 2)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 2)];
            }
            NSPoint fn31 = pointFor(-73, 41.5);  // inside FN31, K1AB's square
            [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, fn31, 1)];
            [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, fn31, 1)];
            NSTableView *qsoList = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
            CHECK(qsoList && [qsoList.dataSource numberOfRowsInTableView:qsoList] == 1 && [cell(qsoList, 0, @"call") isEqualToString:@"K1AB"] &&
                      [labelContaining(mapw.contentView, @"FN31:") hasPrefix:@"FN31: 1 QSO, confirmed (K1AB)"],
                  "a click on FN31 lists its QSO: %s [%s] zoom %s", labelContaining(mapw.contentView, @"FN31").UTF8String,
                  ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.status")).stringValue.UTF8String, zoomShown().c_str());
            H.pos = 0;
            [qsoList selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
            [NSApp sendAction:qsoList.doubleAction to:qsoList.target from:qsoList];
            CHECK(H.pos == (intptr_t)H.doc.find("<CALL:4>K1AB"), "double-clicking the QSO goes to its record (%ld)", (long)H.pos);
            {  // one QSO chosen: View QSO in the selected panel goes to it too
                NSButton *viewQso = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.viewqso");
                H.pos = 0;
                [viewQso performClick:nil];
                CHECK(viewQso && !viewQso.hidden && H.pos == (intptr_t)H.doc.find("<CALL:4>K1AB"), "View QSO goes to the record (%ld)", (long)H.pos);
            }
            {  // clicking off, on the open sea, or Escape, chooses nothing; a click on what is chosen keeps it
                NSView *badge = viewWithIdentifier(mapw.contentView, @"map.chosen.kind");
                auto click = [&](NSPoint at) {
                    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 1)];
                    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 1)];
                };
                bool chosen = badge && !badge.hidden;
                click(pointFor(-70, 40));  // the Atlantic south of Cape Cod, in FN50
                bool sea = badge.hidden;
                click(fn31);
                bool back = !badge.hidden;
                click(fn31);
                bool again = !badge.hidden;
                NSEvent *esc = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:mapw.windowNumber
                                                 context:nil characters:@"\x1b" charactersIgnoringModifiers:@"\x1b" isARepeat:NO keyCode:53];
                [mapView keyDown:esc];
                CHECK(chosen && sea && back && again && badge.hidden, "clicking off chooses nothing: the sea %d, FN31 again %d %d, Escape %d", sea, back, again,
                      badge.hidden);
                click(fn31);
            }
            [findButton(mapw.contentView, @"World") performClick:nil];
            [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(12.43, 41.90), 0)];  // 1A's centre in the test country file
            CHECK([labelContaining(mapw.contentView, @"DXCC 246") containsString:@"(DXCC 246): 1 QSO, confirmed (1A0C)"],
                  "hovering a DXCC dot names it: %s", labelContaining(mapw.contentView, @"DXCC").UTF8String);
            [findButton(mapw.contentView, @"World") performClick:nil];
            for (int i = 0; i < 4; ++i) {  // double-clicks zoom in where they land
                NSPoint at = pointFor(-73, 41.5);
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 2)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 2)];
            }
            CHECK(zoomShown() == "16×", "four double-clicks: %s", zoomShown().c_str());
            if (mapw) snapshot(mapw, "map-zoomed");
            [findButton(mapw.contentView, @"World") performClick:nil];
            for (int i = 0; i < 3; ++i) {  // the Great Lakes at 8x: lakes, rivers, state lines
                NSPoint at = pointFor(-84, 44);
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 2)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 2)];
            }
            if (mapw) snapshot(mapw, "map-great-lakes");

            // Contacts: a pin at K1AB's own place (its 6-character grid, FN31pr); a click on the
            // pin's head lists the QSO and says where the place came from.
            NSButton *contactsBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.contacts");
            CHECK(contactsBox && contactsBox.state == NSControlStateValueOff, "Contacts starts off");
            contactsBox.state = NSControlStateValueOn;
            [contactsBox sendAction:contactsBox.action to:contactsBox.target];
            [findButton(mapw.contentView, @"Fit Log") performClick:nil];
            for (int i = 0; i < 2; ++i) {
                NSPoint at = pointFor(-72.7083, 41.7292);
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 2)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 2)];
            }
            NSPoint pinHead = pointFor(-72.7083, 41.7292);
            pinHead.y += 8.8;  // the head sits above the point
            [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, pinHead, 1)];
            [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, pinHead, 1)];
            NSTableView *contactList = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
            CHECK([contactList.dataSource numberOfRowsInTableView:contactList] == 1 && [cell(contactList, 0, @"call") isEqualToString:@"K1AB"] &&
                      [labelContaining(mapw.contentView, @"K1AB:") hasPrefix:@"K1AB: 1 QSO at 41.7292 N, 72.7083 W (from FN31pr)."] &&
                      [labelContaining(mapw.contentView, @"K1AB:") containsString:@"from EN52WA."],
                  "a click on the contact's pin: %s", labelContaining(mapw.contentView, @"K1AB:").UTF8String);
            {
                NSMutableArray *labels = [NSMutableArray array];
                collect(viewWithIdentifier(mapw.contentView, @"map.chosen.facts"), NSTextField.class, labels);
                NSMutableArray *texts = [NSMutableArray array];
                for (NSTextField *f in labels) [texts addObject:f.stringValue];
                NSString *facts = [texts componentsJoinedByString:@"|"];
                CHECK([facts containsString:@"Name|Ann|"], "the contact's operator, from the QSO's NAME: %s", facts.UTF8String);
            }
            snapshot(mapw, "map-contacts");
            contactsBox.state = NSControlStateValueOff;
            [contactsBox sendAction:contactsBox.action to:contactsBox.target];

            // Projections, colours and styles: each draws, and a click still finds its square.
            NSPopUpButton *proj = findPopupWith(mapw.contentView, @"Equal Earth");
            NSPopUpButton *colour = findPopupWith(mapw.contentView, @"Colour by band");
            NSButton *styleOpen = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.style.open");
            NSPopUpButton *programsMenu = findPopupWith(mapw.contentView, @"Show All");
            NSPopUpButton *regionMenu = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.region");
            CHECK(proj && colour && [styleOpen.title isEqualToString:@"Map Appearance..."] && !findPopupWith(mapw.contentView, @"Legend") &&
                      programsMenu && regionMenu && (NSButton *)viewWithIdentifier(mapw.contentView, @"map.lines") &&
                      [proj itemAtIndex:3].enabled &&
                      [[proj itemAtIndex:3].title isEqualToString:@"Globe from EN52WA"],
                  "projection, colour, Style and Other programs controls; the globe from the log's grid: %s",
                  proj ? [proj itemAtIndex:3].title.UTF8String : "");
            auto pick = [&](NSPopUpButton *p, NSString *title) {
                [p selectItemWithTitle:title];
                [p sendAction:p.action to:p.target];
            };
            auto menuAction = [&](NSPopUpButton *p, NSString *prefix) {
                for (NSMenuItem *i in p.menu.itemArray)
                    if ([i.title hasPrefix:prefix] && i.action) return (bool)[NSApp sendAction:i.action to:i.target from:i];
                return false;
            };
            auto menuState = [&](NSPopUpButton *p, NSString *prefix) {
                for (NSMenuItem *i in p.menu.itemArray)
                    if ([i.title hasPrefix:prefix]) return i.state == NSControlStateValueOn;
                return false;
            };
            // Map Style: a panel of its own (it was the Style Options card), opened by its button; its controls by identifier (map.style.<name>).
            auto styleWindow = [&]() { return windowIdentified(@"map.style.window"); };
            auto stylePanel = [&]() -> NSView * {
                [styleOpen performClick:nil];
                NSWindow *w = styleWindow();
                return w.visible ? viewWithIdentifier(w.contentView, @"map.style") : nil;
            };
            auto closeStyle = [&]() { [styleWindow() orderOut:nil]; };  // the panel closed again
            auto style = [&](NSString *name) {
                NSView *v = stylePanel();
                return v ? (NSControl *)viewWithIdentifier(v, [@"map.style." stringByAppendingString:name]) : nil;
            };
            auto stylePick = [&](NSString *name, NSString *title) {
                NSPopUpButton *p = (NSPopUpButton *)style(name);
                if (![p isKindOfClass:NSPopUpButton.class] || ![p itemWithTitle:title] || !p.enabled) return false;
                [p selectItemWithTitle:title];
                [p sendAction:p.action to:p.target];
                return (bool)[((NSPopUpButton *)style(name)).titleOfSelectedItem isEqualToString:title];
            };
            auto styleSet = [&](NSString *name, bool on) {
                NSButton *b = (NSButton *)style(name);
                if (![b isKindOfClass:NSButton.class] || !b.enabled) return false;
                setBox(b, on);
                return (((NSButton *)style(name)).state == NSControlStateValueOn) == on;
            };
            // The map as drawn now, and the colour at a window point in it (sRGB).
            auto mapImage = [&]() {
                NSBitmapImageRep *rep = [mapView bitmapImageRepForCachingDisplayInRect:mapView.bounds];
                [mapView cacheDisplayInRect:mapView.bounds toBitmapImageRep:rep];
                return rep;
            };
            auto colourAt = [&](NSBitmapImageRep *rep, NSPoint at) {
                NSPoint v = [mapView convertPoint:at fromView:nil];
                double sx = rep.pixelsWide / mapView.bounds.size.width, sy = rep.pixelsHigh / mapView.bounds.size.height;
                NSInteger x = std::lround(v.x * sx), y = std::lround((mapView.bounds.size.height - v.y) * sy);
                if (x < 0 || y < 0 || x >= rep.pixelsWide || y >= rep.pixelsHigh) return (NSColor *)nil;
                return [[rep colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
            };
            auto colourGap = [](NSColor *a, NSColor *b) {
                if (!a || !b) return 9.0;
                return (double)std::max({std::fabs(a.redComponent - b.redComponent), std::fabs(a.greenComponent - b.greenComponent),
                                         std::fabs(a.blueComponent - b.blueComponent)});
            };
            auto brightness = [&](NSBitmapImageRep *rep, NSPoint at) {  // the mean over 5 by 5 points
                double sum = 0;
                int n = 0;
                for (int dx = -2; dx <= 2; ++dx)
                    for (int dy = -2; dy <= 2; ++dy)
                        if (NSColor *c = colourAt(rep, NSMakePoint(at.x + dx, at.y + dy)))
                            sum += (c.redComponent + c.greenComponent + c.blueComponent) / 3, ++n;
                return n ? sum / n : -1;
            };
            auto clickFn31 = [&]() {
                [findButton(mapw.contentView, @"Fit Log") performClick:nil];
                NSPoint at = pointFor(-72.4, 41.8);  // FN31's north-east, clear of W2CD's park badge (US-1234, New Jersey)
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 1)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 1)];
                return [qsoList.dataSource numberOfRowsInTableView:qsoList] == 1 && [cell(qsoList, 0, @"call") isEqualToString:@"K1AB"];
            };
            pick(proj, @"Equal Earth");
            CHECK(clickFn31(), "Equal Earth: a click on FN31 lists K1AB");
            [findButton(mapw.contentView, @"World") performClick:nil];
            snapshot(mapw, "map-equal-earth");
            {  // the zones on a flat world map: those across the 180th meridian end at the map's edges
                NSButton *cq = findButton(mapw.contentView, @"CQ zones");
                cq.state = NSControlStateValueOn;
                [cq sendAction:cq.action to:cq.target];
                snapshot(mapw, "map-equal-earth-zones");
                cq.state = NSControlStateValueOff;
                [cq sendAction:cq.action to:cq.target];
            }
            pick(proj, @"Mercator");
            CHECK(clickFn31(), "Mercator: a click on FN31 lists K1AB");
            [findButton(mapw.contentView, @"World") performClick:nil];
            snapshot(mapw, "map-mercator");
            pick(proj, [proj itemAtIndex:3].title);
            NSButton *linesBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.lines");
            CHECK(!style(@"line").enabled && linesBox.state == NSControlStateValueOff && (setBox(linesBox, true), true) && style(@"line").enabled &&
                      stylePick(@"line", @"Dashed") && stylePick(@"width", @"Thick") && style(@"arcs").enabled &&
                      ((NSButton *)style(@"arcs")).state == NSControlStateValueOn,
                  "Lines to contacts (Markers), then their style and width (Style Options); arching over the globe starts on");
            CHECK(styleSet(@"rings", true), "distance rings on");
            if (NSView *sp = stylePanel()) {
                [mapw.contentView layoutSubtreeIfNeeded];
                NSView *panel = viewWithIdentifier(mapw.contentView, @"map.selected");
                CHECK(overlaps(sp) == 0 && style(@"palette") && style(@"dayNight") && style(@"reset") &&
                          NSMaxX([sp convertRect:sp.bounds toView:nil]) <= NSMaxX([panel convertRect:panel.bounds toView:nil]),
                      "Style Options: a card in the selected panel, its groups within it, with no overlaps (%d)", overlaps(sp));
                snapshotView(viewWithIdentifier(windowIdentified(@"map.style.window").contentView, @"map.style.pane"), "map-style-options");
            } else {
                CHECK(false, "Style Options opens");
            }
            {  // each line is its contact's marker colour: K1AB's pin, and the middle of the line to it from EN52wa
                setBox(contactsBox, true);
                pick(proj, @"Equirectangular");
                stylePick(@"line", @"Solid"), stylePick(@"strength", @"Solid");
                [findButton(mapw.contentView, @"Fit Log") performClick:nil];
                NSPoint head = pointFor(-72.7083, 41.7292);
                head.y += 8.8;
                NSColor *pin = colourAt(mapImage(), head);
                // The great circle's midpoint: the two places as unit vectors, averaged.
                double la1 = 42.0208 * M_PI / 180, lo1 = -88.125 * M_PI / 180, la2 = 41.7292 * M_PI / 180, lo2 = -72.7083 * M_PI / 180;
                double x = std::cos(la1) * std::cos(lo1) + std::cos(la2) * std::cos(lo2), y = std::cos(la1) * std::sin(lo1) + std::cos(la2) * std::sin(lo2),
                       z = std::sin(la1) + std::sin(la2);
                double midLat = std::atan2(z, std::hypot(x, y)) * 180 / M_PI, midLon = std::atan2(y, x) * 180 / M_PI;
                for (int i = 0; i < 3; ++i) {
                    NSPoint at = pointFor(midLon, midLat);
                    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 2)];
                    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 2)];
                }
                NSBitmapImageRep *img = mapImage();
                NSPoint mid = pointFor(midLon, midLat);
                double best = 9;
                for (int dx = -3; dx <= 3; ++dx)
                    for (int dy = -3; dy <= 3; ++dy) best = std::min(best, colourGap(colourAt(img, NSMakePoint(mid.x + dx, mid.y + dy)), pin));
                CHECK(pin && best < 0.08, "the line to K1AB is its pin's colour (%.3f apart; pin %.2f %.2f %.2f)", best, pin.redComponent,
                      pin.greenComponent, pin.blueComponent);
                snapshot(mapw, "map-line-colour");
                stylePick(@"line", @"Dashed"), stylePick(@"strength", @"Medium");
                setBox(contactsBox, false);
                pick(proj, [proj itemAtIndex:3].title);
            }
            // Fit Log fits the farthest QSO around home, where FN20's park sits beside FN31: zoom in on
            // FN31 first (double-clicks turn the globe toward the pointer, keeping FN31 under it).
            [findButton(mapw.contentView, @"Fit Log") performClick:nil];
            for (int i = 0; i < 2; ++i) {
                NSPoint at = pointFor(-73, 41.5);
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 2)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 2)];
            }
            NSPoint fn31Now = pointFor(-73, 41.5);
            [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, fn31Now, 1)];
            [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, fn31Now, 1)];
            CHECK([qsoList.dataSource numberOfRowsInTableView:qsoList] == 1 && [cell(qsoList, 0, @"call") isEqualToString:@"K1AB"],
                  "globe: zoomed in on FN31, a click lists K1AB");
            CHECK([labelContaining(mapw.contentView, @"FN31:") containsString:@"from EN52WA"], "the status gives distance and bearing from home: %s",
                  labelContaining(mapw.contentView, @"FN31:").UTF8String);
            [findButton(mapw.contentView, @"World") performClick:nil];
            snapshot(mapw, "map-globe");
            // The globe turns: the arrow keys (as a drag) move the centre off home; World brings it back.
            NSPoint middle = [mapView convertPoint:NSMakePoint(NSMidX(mapView.bounds), NSMidY(mapView.bounds)) toView:nil];
            auto homeAtMiddle = [&]() {
                NSPoint h = pointFor(-88.125, 42.0208);  // EN52WA's centre, the log's MY_GRIDSQUARE
                return std::hypot(h.x - middle.x, h.y - middle.y) < 3;
            };
            NSString *right = [NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey];
            NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:mapw.windowNumber
                                             context:nil characters:right charactersIgnoringModifiers:right isARepeat:NO keyCode:124];
            CHECK(homeAtMiddle(), "the globe starts on home");
            for (int i = 0; i < 6; ++i) [mapView keyDown:key];
            CHECK(!homeAtMiddle() && zoomShown() == "1.0×", "turned: home is no longer the centre");
            [findButton(mapw.contentView, @"+") performClick:nil];
            [findButton(mapw.contentView, @"+") performClick:nil];
            [mapw.contentView layoutSubtreeIfNeeded];
            snapshot(mapw, "map-globe-turned");
            [findButton(mapw.contentView, @"World") performClick:nil];
            CHECK(homeAtMiddle(), "World turns the globe back to home");
            // To the far side, over New Zealand: Eurasia wraps round behind, so only its south-east
            // shows (filled on the right side of its coast), and home is hidden.
            auto press = [&](unichar k, int times) {
                NSString *ch = [NSString stringWithFormat:@"%C", k];
                NSEvent *e = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:mapw.windowNumber
                                               context:nil characters:ch charactersIgnoringModifiers:ch isARepeat:NO keyCode:0];
                for (int i = 0; i < times; ++i) [mapView keyDown:e];
            };
            [findButton(mapw.contentView, @"+") performClick:nil];
            [findButton(mapw.contentView, @"+") performClick:nil];
            press(NSDownArrowFunctionKey, 20);
            press(NSLeftArrowFunctionKey, 17);
            [findButton(mapw.contentView, @"−") performClick:nil];
            [findButton(mapw.contentView, @"−") performClick:nil];
            NSPoint homeNow = pointFor(-88.125, 42.0208);
            CHECK(!homeAtMiddle() && homeNow.x < -1e5 && zoomShown() == "1.0×", "the far side: home is behind the globe");
            snapshot(mapw, "map-globe-far-side");
            [findButton(mapw.contentView, @"World") performClick:nil];
            CHECK(homeAtMiddle(), "World comes home from the far side");
            // Region: the globe turns to face Africa and zooms to it; on a flat map, Europe fills the view.
            auto regionMiddle = [&](double lon, double lat) {  // from the middle of what the floating controls leave clear (on the globe,
                                                                  // the map's middle), now (the status line can change its height)
                [mapw.contentView layoutSubtreeIfNeeded];
                NSRect clear = ((NSValue *)[mapView valueForKey:@"clearRect"]).rectValue;
                NSPoint p = pointFor(lon, lat), m = [mapView convertPoint:NSMakePoint(NSMidX(clear), NSMidY(clear)) toView:nil];
                return std::hypot(p.x - m.x, p.y - m.y);
            };
            CHECK(menuAction(regionMenu, @"Africa") && regionMiddle(16.5, 1) < 3 && std::atof(zoomShown().c_str()) > 1.2,
                  "Region → Africa turns the globe to face it (%.1f px off, %s)", regionMiddle(16.5, 1), zoomShown().c_str());
            snapshot(mapw, "map-globe-africa");
            // Overlays: CQ and ITU zones on the globe, then US states on a flat map.
            NSButton *cqBox = mapBox(@"overlay", @"cq"), *ituBox = mapBox(@"overlay", @"itu"), *statesBox = mapBox(@"overlay", @"states");
            CHECK(cqBox && ituBox && statesBox && cqBox.state == NSControlStateValueOff, "the overlay boxes, off at first");
            // A row per layer: its Show, Overlay and Labels boxes side by side, under their titles; a
            // Labels box works while its layer shows. Cities has no Show.
            NSButton *gridShow = mapBox(@"show", @"grid"), *gridBox = mapBox(@"overlay", @"grid");
            NSButton *gridLabels = mapBox(@"labels", @"grid"), *cqLabels = mapBox(@"labels", @"cq"), *cqShow = mapBox(@"show", @"cq");
            CHECK(gridShow && gridBox && gridLabels && cqLabels && cqShow && gridBox != gridLabels && gridLabels.enabled && !cqLabels.enabled &&
                      cqLabels.state == NSControlStateValueOn && !mapBox(@"show", @"cities") && mapBox(@"overlay", @"cities") &&
                      !findButton(mapw.contentView, @"Maidenhead grid") && !findButton(mapw.contentView, @"Worked squares") &&
                      std::fabs(NSMidY(gridBox.frame) - NSMidY(gridLabels.frame)) < 1 && std::fabs(NSMidY(gridShow.frame) - NSMidY(gridBox.frame)) < 1 &&
                      NSMaxX(gridShow.frame) < NSMinX(gridBox.frame) && NSMaxX(gridBox.frame) < NSMinX(gridLabels.frame) &&
                      std::fabs(NSMidX(cqBox.frame) - NSMidX(gridBox.frame)) < 1 && std::fabs(NSMidX(cqLabels.frame) - NSMidX(gridLabels.frame)) < 1 &&
                      std::fabs(NSMidY(cqShow.frame) - NSMidY(gridShow.frame)) > 10,
                  "the layers: a row each with Show, Overlay and Labels side by side; Labels off while its layer is");
            for (NSButton *bx in @[ cqBox, ituBox ]) {
                bx.state = NSControlStateValueOn;
                [bx sendAction:bx.action to:bx.target];
            }
            CHECK(cqLabels.enabled, "CQ zones on: its Labels box works");
            [findButton(mapw.contentView, @"World") performClick:nil];
            snapshot(mapw, "map-globe-zones");
            [findButton(mapw.contentView, @"World") performClick:nil];
            pick(colour, @"Colour by band");
            {  // the colour-blind safe palette by band, with contacts
                NSButton *cb = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.contacts");
                cb.state = NSControlStateValueOn;
                [cb sendAction:cb.action to:cb.target];
                CHECK(stylePick(@"palette", @"Colour-blind safe"), "the colour-blind safe palette");
                snapshot(mapw, "map-colour-blind-bands");
                cb.state = NSControlStateValueOff;
                [cb sendAction:cb.action to:cb.target];
            }
            CHECK(stylePick(@"palette", @"Light (for printing)"), "the light palette");
            {  // Day and night at K1AB's QSO, 2026-10-09 12:00 UTC: the sun over about 6.3 S, 3 W, so night is deepest near 6.3 N, 177 E.
                pick(proj, @"Equirectangular");
                setBox(contactsBox, true);
                [findButton(mapw.contentView, @"Fit Log") performClick:nil];
                NSPoint head = pointFor(-72.7083, 41.7292);
                head.y += 8.8;
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, head, 1)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, head, 1)];
                [findButton(mapw.contentView, @"World") performClick:nil];
                NSPoint night = pointFor(177, 6.3), day = pointFor(-20, 30);
                NSBitmapImageRep *before = mapImage();
                bool timeOff = !style(@"sunTime").enabled;
                CHECK(timeOff && styleSet(@"dayNight", true) && styleSet(@"greyLine", true) && stylePick(@"sunTime", @"The selected QSO's time"),
                      "Style Options: day and night, the grey line, at the selected QSO's time (Sun at: off until one is on)");
                NSBitmapImageRep *after = mapImage();
                CHECK(brightness(after, night) < 0.75 * brightness(before, night) && std::fabs(brightness(after, day) - brightness(before, day)) < 0.02,
                      "night shaded where the sun is down, day left alone (night %.3f to %.3f, day %.3f to %.3f)", brightness(before, night),
                      brightness(after, night), brightness(before, day), brightness(after, day));
                snapshot(mapw, "map-day-night");
                CHECK(stylePick(@"palette", @"Night (red)"), "the Night (red) palette");
                NSBitmapImageRep *red = mapImage();
                int notRed = 0, lit = 0;
                for (NSInteger x = 0; x < red.pixelsWide; x += 5)  // in the screen's colours, as it shows
                    for (NSInteger y = 0; y < red.pixelsHigh; y += 5) {
                        NSColor *c = [red colorAtX:x y:y];
                        if (c.greenComponent > 0.12 * c.redComponent + 0.02 || c.blueComponent > 0.12 * c.redComponent + 0.02) ++notRed;
                        if (c.redComponent > 0.3) ++lit;
                    }
                CHECK(notRed == 0 && lit > 100, "Night (red): every point of the map red or black (%d not, %d bright)", notRed, lit);
                snapshot(mapw, "map-night");
                stylePick(@"palette", @"Light (for printing)");
                styleSet(@"dayNight", false), styleSet(@"greyLine", false);
                setBox(contactsBox, false);
            }
            {  // Terrain: the Himalaya shaded, the open sea as it was, on every projection
                auto change = [&](NSBitmapImageRep *a, NSBitmapImageRep *b, NSPoint at) {  // the mean change over 21 by 21 points
                    double sum = 0;
                    int n = 0;
                    for (int dx = -10; dx <= 10; ++dx)
                        for (int dy = -10; dy <= 10; ++dy) {
                            NSColor *p = colourAt(a, NSMakePoint(at.x + dx, at.y + dy)), *q = colourAt(b, NSMakePoint(at.x + dx, at.y + dy));
                            if (p && q) sum += colourGap(p, q), ++n;
                        }
                    return n ? sum / n : -1;
                };
                NSButton *terrainBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.terrain");
                NSPopUpButton *terrainStrength = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.terrain.strength");
                CHECK(terrainBox && terrainStrength && terrainBox.state == NSControlStateValueOff && !terrainStrength.enabled && !style(@"terrain") &&
                          [terrainBox isDescendantOf:viewWithIdentifier(mapw.contentView, @"map.group.layers")],
                      "Terrain: a layer (Layers, Base map), off at first, its strength dimmed; no longer in Style Options");
                stylePick(@"legend", @"Off");  // on a flat world map the legend (top right) covers part of the Himalaya
                for (NSString *projection in @[ @"Equirectangular", @"Mercator", @"Equal Earth", @"Globe" ]) {
                    if ([projection isEqualToString:@"Globe"]) {
                        pick(proj, [proj itemAtIndex:3].title);
                        menuAction(regionMenu, @"Asia");
                    } else {
                        pick(proj, projection);
                        [findButton(mapw.contentView, @"World") performClick:nil];
                    }
                    NSBitmapImageRep *flat = mapImage();
                    [terrainStrength selectItemWithTitle:@"Strong"];
                    [terrainStrength sendAction:terrainStrength.action to:terrainStrength.target];
                    setBox(terrainBox, true);
                    NSBitmapImageRep *shaded = mapImage();
                    double hills = change(flat, shaded, pointFor(84, 30)), sea = change(flat, shaded, pointFor(70, -30));
                    CHECK(hills > 0.03 && sea >= 0 && sea < 0.002, "Terrain on %s: the Himalaya shaded (%.3f), the sea unchanged (%.4f)", projection.UTF8String,
                          hills, sea);
                    if ([projection isEqualToString:@"Equirectangular"]) snapshot(mapw, "map-terrain");
                    if ([projection isEqualToString:@"Globe"]) snapshot(mapw, "map-terrain-globe");
                    setBox(terrainBox, false);
                }
                CHECK(!terrainStrength.enabled && [terrainStrength.titleOfSelectedItem isEqualToString:@"Strong"],
                      "Terrain off: its strength dimmed, and kept for next time");
                stylePick(@"legend", @"Top right");
                pick(proj, @"Equirectangular");
            }
            {  // Propagation: space weather from NOAA SWPC (the fixtures), the aurora, the NCDXF beacons
                closeStyle();
                NSButton *tile = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.solar");
                auto inPopover = [&](NSString *ident) -> NSView * {
                    for (NSWindow *w in NSApp.windows)
                        if (NSView *v = viewWithIdentifier(w.contentView, ident)) return v;
                    return nil;
                };
                bool offer = [tile.title isEqualToString:@"Space weather"];
                [tile performClick:nil];
                pump(0.2);
                setBox((NSButton *)inPopover(@"map.solar.on"), true);
                pump(0.6);
                NSString *summary = tile.title;
                NSView *facts = inPopover(@"map.solar.facts");
                bool shown = facts && labelContaining(facts, @"B3.7") && labelContaining(facts, @"G1 minor") && labelContaining(facts, @"101 sfu") &&
                             labelContaining(facts, @"11  (2026 10 23)");
                CHECK(offer && [summary containsString:@"SFI 101"] && [summary containsString:@"K 2-"] && [summary containsString:@"A 11"] && shown &&
                          [tile.contentTintColor isEqual:NSColor.systemOrangeColor],
                      "space weather: offered (%d), then SFI, K and A in the header (%s), orange for G1; the popover's facts (%d)", offer,
                      summary.UTF8String, shown);
                snapshot(mapw, "map-solar");
                setBox((NSButton *)inPopover(@"map.solar.on"), false);
                for (NSWindow *w in [NSApp.windows copy])
                    if (viewWithIdentifier(w.contentView, @"map.solar.on")) [w orderOut:nil];
                CHECK([tile.title isEqualToString:@"Space weather"], "space weather off again: %s", tile.title.UTF8String);

                [findButton(mapw.contentView, @"World") performClick:nil];
                NSButton *auroraBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.aurora");
                NSBitmapImageRep *before = mapImage();
                setBox(auroraBox, true);
                pump(0.6);
                NSBitmapImageRep *after = mapImage();
                double ring = colourGap(colourAt(before, pointFor(20, 66)), colourAt(after, pointFor(20, 66)));
                double south = colourGap(colourAt(before, pointFor(20, 20)), colourAt(after, pointFor(20, 20)));
                CHECK(ring > 0.05 && south < 0.002, "Aurora: the fixture's ring at 66 N shaded (%.3f), the Sahara not (%.4f)", ring, south);

                NSButton *beaconsBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.beacons");
                setBox(beaconsBox, true);
                NSPoint un = pointFor(-73.958, 40.771);  // 4U1UN, FN30as
                [mapView mouseMoved:mouse(NSEventTypeMouseMoved, un, 0)];
                NSString *hover = labelContaining(mapw.contentView, @"NCDXF beacon");
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, un, 1)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, un, 1)];
                NSString *badge = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.chosen.kind")).stringValue;
                NSString *named = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue;
                CHECK([hover hasPrefix:@"NCDXF beacon 4U1UN, United Nations, New York (FN30as): "] && [badge containsString:@"NCDXF BEACON"] &&
                          [named hasSuffix:@"4U1UN"],
                      "a click on a beacon: %s; %s, %s", hover.UTF8String, badge.UTF8String, named.UTF8String);
                snapshot(mapw, "map-propagation");
                NSEvent *esc = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:mapw.windowNumber
                                                 context:nil characters:@"\x1b" charactersIgnoringModifiers:@"\x1b" isARepeat:NO keyCode:53];
                [mapView keyDown:esc];
                setBox(auroraBox, false), setBox(beaconsBox, false);
            }
            pick(proj, @"Equirectangular");
            CHECK(menuAction(regionMenu, @"Europe") && regionMiddle(10, 53) < 3 && std::atof(zoomShown().c_str()) > 2,
                  "Region → Europe on a flat map (%.1f px off, %s)", regionMiddle(10, 53), zoomShown().c_str());
            snapshot(mapw, "map-europe");
            for (NSButton *bx in @[ cqBox, ituBox ]) {
                bx.state = NSControlStateValueOff;
                [bx sendAction:bx.action to:bx.target];
            }
            statesBox.state = NSControlStateValueOn;
            [statesBox sendAction:statesBox.action to:statesBox.target];
            CHECK(menuAction(regionMenu, @"North America"), "Region → North America");
            snapshot(mapw, "map-us-states");
            statesBox.state = NSControlStateValueOff;
            [statesBox sendAction:statesBox.action to:statesBox.target];
            NSButton *countriesBox = mapBox(@"overlay", @"countries");
            CHECK(countriesBox && countriesBox.state == NSControlStateValueOff, "the Countries box, off at first");
            countriesBox.state = NSControlStateValueOn;
            [countriesBox sendAction:countriesBox.action to:countriesBox.target];
            CHECK(menuAction(regionMenu, @"Europe"), "Region → Europe with countries");
            snapshot(mapw, "map-countries");
            countriesBox.state = NSControlStateValueOff;
            [countriesBox sendAction:countriesBox.action to:countriesBox.target];
            // Show: the worked US states shaded. Ticking Show turns that layer's Overlay and Labels on.
            NSButton *statesShow = mapBox(@"show", @"states"), *statesLabels = mapBox(@"labels", @"states");
            CHECK(statesShow && statesShow.state == NSControlStateValueOff && statesBox.state == NSControlStateValueOff, "Show US states starts off");
            setBox(statesShow, true);
            CHECK(statesBox.state == NSControlStateValueOn && statesLabels.state == NSControlStateValueOn && statesLabels.enabled,
                  "Show US states turns its Overlay and Labels on");
            CHECK(menuAction(regionMenu, @"North America"), "Region → North America for states");
            [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-71.9, 41.6), 0)];  // eastern Connecticut, outside K1AB's FN31
            CHECK([labelContaining(mapw.contentView, @"CT:") hasPrefix:@"CT: 1 QSO, confirmed (K1AB); 1 by where the QSO was."],
                  "a worked state, from where its QSO was (FN31pr): %s", labelWithLines(mapw.contentView, 3).UTF8String);
            snapshot(mapw, "map-worked-states");
            setBox(statesShow, false), setBox(statesBox, false);
            // More Filters: places. A continent keeps only its QSOs; a state, only that state's.
            NSButton *moreFilters = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.more");
            [moreFilters performClick:nil];
            pump(0.2);
            NSView *filtersView = nil;
            for (NSWindow *w in NSApp.windows)
                if ((filtersView = viewWithIdentifier(w.contentView, @"map.filters"))) break;
            NSButton *eu = filtersView ? (NSButton *)viewWithIdentifier(filtersView, @"map.filter.continent.EU") : nil;
            CHECK(moreFilters && filtersView && eu, "More Filters opens its places");
            if (filtersView) snapshot(filtersView.window, "map-filters");
            setBox(eu, true);
            CHECK([mapSummary() hasPrefix:@"0 grid squares (0 confirmed), 1 DXCC (1 confirmed)"] &&
                      [moreFilters.title isEqualToString:@"More Filters (1)..."],
                  "a continent filter keeps Europe's QSOs (1A0C, the only call the test country file places): %s, %s",
                  mapSummary().UTF8String, moreFilters.title.UTF8String);
            setBox(eu, false);
            NSTokenField *stateTokens = (NSTokenField *)viewWithIdentifier(filtersView, @"map.filter.states");
            stateTokens.objectValue = @[ @"CT" ];
            [stateTokens sendAction:stateTokens.action to:stateTokens.target];
            CHECK([mapSummary() hasPrefix:@"1 grid square (1 confirmed"], "a state filter keeps Connecticut's QSO: %s",
                  mapSummary().UTF8String);
            {  // the state, which the toolbar doesn't show, is a tag there; clicked, it goes
                NSView *chips = viewWithIdentifier(mapw.contentView, @"map.chips");
                NSButton *tag = chips.subviews.count ? (NSButton *)chips.subviews.firstObject : nil;
                CHECK(tag && [tag.title hasPrefix:@"CT"], "a state from More Filters: its tag in the toolbar (%s)", tag.title.UTF8String);
                [tag performClick:nil];
                CHECK([mapSummary() hasPrefix:@"4 grid squares"] && chips.subviews.count == 0,
                      "the tag clicked: the state filter gone");
            }
            [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.clear") performClick:nil];
            CHECK([mapSummary() hasPrefix:@"4 grid squares"] && [moreFilters.title isEqualToString:@"More Filters..."],
                  "Clear shows every QSO again");
            CHECK(viewWithIdentifier(filtersView, @"map.parkplaces.open") && !viewWithIdentifier(mapw.contentView, @"map.group.filters"),
                  "POTA parks in is a row of More Filters, and the sidebar has no Filters card");
            [filtersView.window orderOut:nil];

            // US counties and cities, down to city level (the 1:10m detail): Madison, Wisconsin.
            NSButton *countiesBox = mapBox(@"overlay", @"counties"), *citiesBox = mapBox(@"overlay", @"cities");
            NSButton *countyLabels = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.labels.counties");
            NSButton *cityLabels = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.labels.cities");
            CHECK(countiesBox && citiesBox && countyLabels && cityLabels && countiesBox != countyLabels && citiesBox != cityLabels &&
                      countiesBox.state == NSControlStateValueOff && citiesBox.state == NSControlStateValueOff && !countyLabels.enabled && !cityLabels.enabled,
                  "US counties and Cities start off, and their Labels boxes with them");
            setBox(countiesBox, true), setBox(citiesBox, true);
            CHECK(countyLabels.enabled && cityLabels.enabled, "US counties and Cities on: their Labels boxes work");
            CHECK(menuAction(regionMenu, @"North America"), "Region → North America for counties");
            snapshot(mapw, "map-counties-cities");
            for (int i = 0; i < 8 && std::atof(zoomShown().c_str()) < 30; ++i) {
                NSPoint at = pointFor(-89.40, 43.07);
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 2)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 2)];
            }
            CHECK(std::atof(zoomShown().c_str()) >= 12, "zoomed in to city level, where the 1:10m detail draws: %s", zoomShown().c_str());
            snapshot(mapw, "map-city-detail");
            CHECK(!findButton(mapw.contentView, @"Apple Maps"), "no Apple Maps button");
            setBox(countiesBox, false), setBox(citiesBox, false);

            // IOTA: the overlay needs IOTA's group list, which Settings downloads when asked.
            NSButton *iotaBox = mapBox(@"overlay", @"iota"), *iotaShow = mapBox(@"show", @"iota");
            NSButton *iotaLabels = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.labels.iota");
            CHECK(iotaBox && iotaLabels && iotaBox != iotaLabels && iotaBox.state == NSControlStateValueOff && !iotaLabels.enabled,
                  "the IOTA overlay starts off, its Labels box with it");
            setBox(iotaBox, true);
            CHECK(iotaLabels.enabled && [labelContaining(mapw.contentView, @"IOTA:") hasPrefix:@"IOTA: download IOTA's group list first"],
                  "IOTA without the group list says where to get it: %s", labelContaining(mapw.contentView, @"IOTA").UTF8String);
            run("Settings...");
            NSWindow *isw = settingsWindow();
            openSettingsGroup(isw, @"settings.iota");
            NSView *iotaSection = isw ? viewWithIdentifier(isw.contentView, @"settings.iota") : nil;
            CHECK(iotaSection && [labelContaining(iotaSection, @"Not installed") length] && infoButtonIn(iotaSection) != nil,
                  "Settings: IOTA Groups, not installed, explained with an i");
            [findButton(iotaSection, @"Download") performClick:nil];
            for (int i = 0; i < 30 && ![labelContaining(iotaSection, @"groups,") length]; ++i) pump(0.05);
            CHECK([labelContaining(iotaSection, @"4 groups, downloaded") length] > 0 &&
                      [[NSFileManager defaultManager] fileExistsAtPath:[tmp stringByAppendingPathComponent:@"ADIFLint-iota-groups.json"]],
                  "IOTA's group list downloaded (the 4 good groups of the test file) into the config folder: %s",
                  labelContaining(iotaSection, @"group").UTF8String);
            doneWithSettings();
            setBox(iotaShow, true);  // the groups worked, filled
            [findButton(mapw.contentView, @"World") performClick:nil];
            [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(1.5, 58.0), 0)];  // the North Sea, in EU-005's box
            CHECK([labelContaining(mapw.contentView, @"EU-005") hasPrefix:@"IOTA EU-005 Test Group Atlantic: 1 QSO (G4ABC)."],
                  "hovering a worked IOTA group: %s", labelContaining(mapw.contentView, @"IOTA").UTF8String);
            NSPoint northSea = pointFor(1.5, 58.0);
            [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, northSea, 1)];
            [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, northSea, 1)];
            CHECK([qsoList.dataSource numberOfRowsInTableView:qsoList] == 1 && [cell(qsoList, 0, @"call") isEqualToString:@"G4ABC"],
                  "a click on the IOTA group lists its QSO");
            [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-84.0, 20.5), 0)];  // the sea south of Cuba, in NA-046's box
            CHECK([labelContaining(mapw.contentView, @"NA-046") hasPrefix:@"IOTA NA-046 Test Group Caribbean: not worked."],
                  "hovering an IOTA group not worked: %s", labelContaining(mapw.contentView, @"IOTA").UTF8String);
            [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(179.0, -17.0), 0)];  // OC-016, across the 180th meridian
            NSString *west = labelContaining(mapw.contentView, @"OC-016");
            [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-179.9, -17.0), 0)];
            CHECK([west hasPrefix:@"IOTA OC-016"] && [labelContaining(mapw.contentView, @"OC-016") hasPrefix:@"IOTA OC-016"],
                  "an IOTA group across the 180th meridian, on both sides");
            snapshot(mapw, "map-iota");
            pick(proj, [proj itemAtIndex:3].title);
            [findButton(mapw.contentView, @"World") performClick:nil];
            snapshot(mapw, "map-iota-globe");
            pick(proj, @"Equirectangular");
            setBox(iotaBox, false), setBox(iotaShow, false);

            // POTA: the overlay needs POTA's park list, which Settings downloads when asked; then a pin
            // at each park hunted (W2CD's US-1234) or activated, at the park itself, and a ring at each other.
            auto showBox = [&](double w, double s, double e, double n) {
                SEL sel = NSSelectorFromString(@"showWest:south:east:north:");
                NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[mapView methodSignatureForSelector:sel]];
                inv.target = mapView;
                inv.selector = sel;
                [inv setArgument:&w atIndex:2];
                [inv setArgument:&s atIndex:3];
                [inv setArgument:&e atIndex:4];
                [inv setArgument:&n atIndex:5];
                [inv invoke];
            };
            NSButton *potaBox = mapBox(@"overlay", @"pota"), *potaShow = mapBox(@"show", @"pota");
            NSButton *potaLabels = mapBox(@"labels", @"pota");
            CHECK(potaBox && potaLabels && potaShow && potaBox != potaLabels && potaBox.state == NSControlStateValueOff &&
                      potaShow.state == NSControlStateValueOn && potaLabels.enabled,
                  "POTA: Show (the parks you worked) starts on, Overlay (the rest) off");
            setBox(potaBox, true);
            CHECK(potaLabels.enabled && [labelContaining(mapw.contentView, @"POTA:") hasPrefix:@"POTA: download POTA's park list first"],
                  "POTA without the park list says where to get it: %s", labelContaining(mapw.contentView, @"POTA").UTF8String);
            run("Settings...");
            NSWindow *psw = settingsWindow();
            openSettingsGroup(psw, @"settings.pota");
            NSView *potaSection = psw ? viewWithIdentifier(psw.contentView, @"settings.pota") : nil;
            CHECK(potaSection && [labelContaining(potaSection, @"Not installed") length] && infoButtonIn(potaSection) != nil,
                  "Settings: POTA Parks, not installed, explained with an i");
            auto downloadParks = [&](NSString *expect) {
                [(findButton(potaSection, @"Download") ?: findButton(potaSection, @"Update")) performClick:nil];
                for (int i = 0; i < 40 && ![labelContaining(potaSection, expect) length]; ++i) pump(0.05);
                NSString *status = labelContaining(potaSection, @"active)");
                return std::string(status ? status.UTF8String : "");
            };
            std::string potaStatus = downloadParks(@"7 parks");
            CHECK(potaStatus.find("7 parks (6 active), downloaded") == 0 &&
                      [[NSFileManager defaultManager] fileExistsAtPath:[tmp stringByAppendingPathComponent:@"ADIFLint-pota-parks.csv"]],
                  "POTA's park list downloaded (the test file's 7 parks) into the config folder: %s", potaStatus.c_str());
            doneWithSettings();
            {  // Start Activation finds a park by name as you type; choosing one puts its reference after those before it
                run("Start Activation...");
                NSWindow *aw = windowTitled(@"Start Activation");
                NSComboBox *refs = aw ? (NSComboBox *)viewWithIdentifier(aw.contentView, @"activation.refs") : nil;
                NSString *was = refs.stringValue;
                auto type = [&](NSString *text) {
                    refs.stringValue = text;
                    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:refs];
                    pump(0.05);
                    return [refs.dataSource numberOfItemsInComboBox:refs];
                };
                auto item = [&](NSInteger i) { return (NSString *)[refs.dataSource comboBox:refs objectValueForItemAtIndex:i]; };
                NSInteger all = type(@"test park");
                NSString *last = all ? item(all - 1) : @"";
                NSString *completed = [refs.dataSource comboBox:refs completedString:@"us-200"];
                NSInteger north = type(@"US-7929, north");
                NSString *first = north ? item(0) : @"";
                [refs selectItemAtIndex:0];
                [[NSNotificationCenter defaultCenter] postNotificationName:NSComboBoxSelectionDidChangeNotification object:refs];
                pump(0.1);
                CHECK(refs && all == 7 && [last hasPrefix:@"US-2003  Test Park Closed"] && [last hasSuffix:@"(inactive)"] && north == 1 &&
                          [first isEqualToString:@"US-2001  Test Park North (US-NJ)"] && [refs.stringValue isEqualToString:@"US-7929,US-2001"] &&
                          [completed isEqualToString:@"US-2001"],
                      "a park by name as you type: %ld for \"test park\" (the closed one last: %s), %s chosen: %s; \"us-200\" completes to %s",
                      (long)all, last.UTF8String, first.UTF8String, refs.stringValue.UTF8String, completed.UTF8String);
                type(was);
                [aw orderOut:nil];
            }
            std::string mapDoc = H.doc;  // and an activation of US-2004
            H.doc += "<CALL:5>W9ACT <QSO_DATE:8>20261010 <TIME_ON:4>1300 <BAND:3>40m <MODE:2>CW <MY_POTA_REF:7>US-2004 <EOR>\n";
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.3);
            run("Map & Explorer...");
            [findButton(mapw.contentView, @"World") performClick:nil];
            snapshot(mapw, "map-pota-world");
            showBox(-75.6, 40.2, -73.8, 41.5);
            NSPoint hunted = pointFor(-74.40, 40.70);  // its badge, at the park
            [mapView mouseMoved:mouse(NSEventTypeMouseMoved, hunted, 0)];
            CHECK([labelContaining(mapw.contentView, @"US-1234") hasPrefix:@"POTA US-1234 Test Park Hunted (US-NJ): hunted, 1 QSO (W2CD)."],
                  "hovering a hunted park's badge: %s", labelContaining(mapw.contentView, @"POTA").UTF8String);
            [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, hunted, 1)];
            [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, hunted, 1)];
            CHECK([qsoList.dataSource numberOfRowsInTableView:qsoList] == 1 && [cell(qsoList, 0, @"call") isEqualToString:@"W2CD"],
                  "a click on the park's badge lists its QSO");
            // POTA parks in: the parks you haven't worked show only in your station's location at first
            // (EN52wa: US-IL), so New Jersey's are hidden; then a location and one of its counties, then everywhere.
            NSString *(^mapStatusText)(void) = ^NSString * { return ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.status")).stringValue; };
            NSString *(^hoverText)(void) = ^NSString * { return ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.hover")).stringValue; };
            auto anyWindowView = [&](NSString *ident) -> NSView * {
                for (NSWindow *w in NSApp.windows)
                    if (NSView *v = viewWithIdentifier(w.contentView, ident)) return v;
                return nil;
            };
            {
                NSButton *placesButton = (NSButton *)anyWindowView(@"map.parkplaces.open");  // a row of More Filters
                [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.60, 41.05), 0)];
                CHECK([placesButton.title isEqualToString:@"US-IL\u2026"] && ![hoverText() containsString:@"US-2001"],
                      "POTA parks in: your station's location at first (%s); a New Jersey park not worked is hidden: %s", placesButton.title.UTF8String,
                      hoverText().UTF8String);
                [placesButton.window orderFront:nil];  // its popover opens from the button, in the window that has it
                [placesButton performClick:nil];
                pump(0.2);
                NSTokenField *locations = (NSTokenField *)anyWindowView(@"map.parkplaces.locations");
                NSTokenField *counties = (NSTokenField *)anyWindowView(@"map.parkplaces.counties");
                NSButton *homeButton = (NSButton *)anyWindowView(@"map.parkplaces.home");
                CHECK(locations && counties && [locations.objectValue isEqual:@[ @"US-IL" ]] && [homeButton.title isEqualToString:@"Your Station's (US-IL)"],
                      "the popover: the locations and the home button (%s)", homeButton.title.UTF8String);
                locations.objectValue = @[ @"us-nj" ];
                [locations sendAction:locations.action to:locations.target];
                counties.objectValue = @[ @"NJ,Sussex" ];
                [counties sendAction:counties.action to:counties.target];
                [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.60, 41.05), 0)];
                NSString *inSussex = hoverText();
                [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-75.20, 40.45), 0)];
                CHECK([placesButton.title isEqualToString:@"US-NJ, 1 county\u2026"] && [inSussex hasPrefix:@"POTA US-2001 Test Park North (US-NJ)"] &&
                          ![hoverText() containsString:@"US-2002"],
                      "US-NJ, Sussex County: its park shows, Pennsylvania's doesn't (%s; %s)", placesButton.title.UTF8String, inSussex.UTF8String);
                [(NSButton *)anyWindowView(@"map.parkplaces.all") performClick:nil];
                CHECK([placesButton.title isEqualToString:@"everywhere\u2026"] && [locations.objectValue count] == 0 && [counties.objectValue count] == 0,
                      "Everywhere: every park again (%s)", placesButton.title.UTF8String);
                [anyWindowView(@"map.parkplaces").window orderOut:nil];
                [placesButton.window orderOut:nil];
            }
            [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.60, 41.05), 0)];
            CHECK([labelContaining(mapw.contentView, @"US-2001") hasPrefix:@"POTA US-2001 Test Park North (US-NJ): not worked."],
                  "hovering a park not worked: %s", labelContaining(mapw.contentView, @"POTA").UTF8String);
            [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.90, 40.80), 0)];
            CHECK(![labelContaining(mapw.contentView, @"US-2003") length], "an inactive park isn't drawn");
            pump(0.3);  // the list of parks in view follows the view
            snapshot(mapw, "map-pota");
            showBox(-88.8, 41.7, -87.6, 42.5);
            NSPoint activated = pointFor(-88.20, 42.10);
            [mapView mouseMoved:mouse(NSEventTypeMouseMoved, activated, 0)];
            CHECK([labelContaining(mapw.contentView, @"US-2004") hasPrefix:@"POTA US-2004 Test Park Activated (US-IL): activated by you, 1 QSO."],
                  "hovering a park you activated: %s", labelContaining(mapw.contentView, @"POTA").UTF8String);
            // The list beside the map: the parks it marks, nearest first to the place chosen (here a grid square
            // typed); a click on a row chooses the park on the map, one on the map its row; a double-click zooms in.
            // Then the contacts in view, and the spots (none until the Spots layer shows).
            {
                NSView *panel = viewWithIdentifier(mapw.contentView, @"map.list");
                NSTableView *rowsTable = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
                NSSegmentedControl *kind = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
                NSPopUpButton *from = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.list.from");
                NSTextField *grid = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.list.grid");
                NSSegmentedControl *units = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.units");
                NSButton *toggle = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.list.toggle");
                NSTextField *title = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.list.title");
                NSTextField *hint = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.list.hint");
                kind.selectedSegment = 2;  // Parks
                [kind sendAction:kind.action to:kind.target];
                CHECK(panel && !panel.hidden && toggle.state == NSControlStateValueOn && rowsTable && kind.segmentCount == 7 && from && grid && units &&
                          [[kind labelForSegment:4] hasPrefix:@"Recent ("] && [[kind labelForSegment:5] hasPrefix:@"Issues ("] &&
                          [[kind labelForSegment:6] hasPrefix:@"DXCC ("],
                      "the list under the map shows: Selected, Contacts, Parks, Spots, Recent, Issues, DXCC (%s, %s)", [kind labelForSegment:5].UTF8String,
                      [kind labelForSegment:6].UTF8String);
                {  // DXCC Progress: the entities worked, by band and mode (● confirmed, ○ worked); Issues: Check Log's problems in
                   // the QSOs shown, a double-click on one going to it in the log.
                    auto showKind = [&](NSInteger k) {
                        kind.selectedSegment = k;
                        [kind sendAction:kind.action to:kind.target];
                        pump(0.3);
                    };
                    {  // flags: before a QSO's country (the UN's for 4U1UN, added for this; none for the Order of Malta) and in the
                       // selected panel's title; off in Style Options
                        std::string savedDoc = H.doc;
                        H.doc += "<CALL:5>4U1UN <QSO_DATE:8>20261010 <TIME_ON:4>1300 <BAND:3>20m <MODE:2>CW <DXCC:3>289 <EOR>\n";
                        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                        pump(0.5);
                        showKind(4);
                        NSString *un = @"\U0001F1FA\U0001F1F3 ";
                        NSInteger unRow = -1, maltaRow = -1;
                        for (NSInteger row = 0; row < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++row) {
                            if ([cell(rowsTable, row, @"call") isEqualToString:@"4U1UN"]) unRow = row;
                            if ([cell(rowsTable, row, @"call") isEqualToString:@"1A0C"]) maltaRow = row;
                        }
                        NSString *unCountry = unRow >= 0 ? cell(rowsTable, unRow, @"country") : @"";
                        bool malta = maltaRow >= 0 && [cell(rowsTable, maltaRow, @"country") isEqualToString:@"Sov Mil Order of Malta"];
                        showKind(6);  // DXCC: the entity's row, chosen, names it with its flag over the selected panel
                        NSInteger entityRow = -1;
                        for (NSInteger row = 0; row < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++row)
                            if ([cell(rowsTable, row, @"entity") hasPrefix:[un stringByAppendingString:@"United Nations"]]) entityRow = row;
                        [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)std::max<NSInteger>(entityRow, 0)] byExtendingSelection:NO];
                        [rowsTable.delegate tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification
                                                                                                        object:rowsTable]];
                        NSString *titled = entityRow >= 0 ? ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue : @"";
                        bool off = styleSet(@"flags", false);
                        closeStyle();
                        showKind(4);
                        NSString *plain = unRow >= 0 ? cell(rowsTable, unRow, @"country") : @"";
                        styleSet(@"flags", true);
                        closeStyle();
                        CHECK([unCountry hasPrefix:un] && malta && [titled hasPrefix:un] && off && plain.length && ![plain hasPrefix:un],
                              "flags: the UN's before 4U1UN's country (%s), none for SMOM (%d), in the title (%s); off in Style Options (%s)",
                              unCountry.UTF8String, malta, titled.UTF8String, plain.UTF8String);
                        H.doc = savedDoc;
                        notify(SCN_MODIFIED, 0, 0, SC_MOD_DELETETEXT);
                        pump(0.5);
                    }
                    showKind(6);
                    NSInteger entities = [rowsTable.dataSource numberOfRowsInTableView:rowsTable];
                    bool slots = entities == 1 && [cell(rowsTable, 0, @"entity") isEqualToString:@"Sov Mil Order of Malta"] &&
                                 [cell(rowsTable, 0, @"b20m") isEqualToString:@"\u25CF"] && [cell(rowsTable, 0, @"cw") isEqualToString:@"\u25CF"] &&
                                 cell(rowsTable, 0, @"b40m").length == 0 && [[kind labelForSegment:6] isEqualToString:@"DXCC (1)"];
                    [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
                    [rowsTable.delegate tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification object:rowsTable]];
                    NSString *chosenTitle = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue;
                    CHECK(slots && [chosenTitle hasPrefix:@"Sov Mil Order of Malta"] && kind.selectedSegment == 6,
                          "DXCC Progress: %ld entity, 20m and CW confirmed, chosen on the map (%s)", (long)entities, chosenTitle.UTF8String);
                    {  // The header's search: a call found chooses its QSOs (1A0C, without a grid: its entity on the map); a grid square
                       // and the rest in its menu.
                        NSSearchField *find = (NSSearchField *)viewWithIdentifier(mapw.contentView, @"map.find");
                        find.stringValue = @"1a0c";
                        [find sendAction:find.action to:find.target];
                        pump(0.3);
                        bool callFound = kind.selectedSegment == 0 && [rowsTable.dataSource numberOfRowsInTableView:rowsTable] == 1 &&
                                         [cell(rowsTable, 0, @"call") isEqualToString:@"1A0C"] &&
                                         [((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue hasPrefix:@"Sov Mil Order"];
                        NSButton *backButton = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.list.back");
                        bool backShown = !backButton.hidden && [backButton.title isEqualToString:@"\u2190 Back to DXCC"];
                        [backButton performClick:nil];
                        pump(0.2);
                        CHECK(backShown && kind.selectedSegment == 6 && backButton.hidden, "a click choosing QSOs switched the list: Back to DXCC (%s)",
                              backButton.title.UTF8String);
                        find.stringValue = @"EN52";
                        [find.menu.delegate menuNeedsUpdate:find.menu];
                        NSString *first = find.menu.numberOfItems ? [find.menu itemAtIndex:0].title : @"";
                        find.stringValue = @"";
                        CHECK(find && callFound && [first isEqualToString:@"Grid square EN52"], "the search: 1A0C's QSO chosen (%d); EN52 offers %s", callFound,
                              first.UTF8String);
                        showKind(5);
                    }
                    std::string was = H.doc;
                    H.doc += "<CALL:5>K1BAD<QSO_DATE:8>20261341<TIME_ON:4>1200<BAND:3>20m<MODE:2>CW<GRIDSQUARE:4>FN31<EOR>\n";
                    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                    pump(0.3);
                    showKind(5);
                    NSInteger bad = -1;
                    for (NSInteger k = 0; k < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++k)
                        if ([cell(rowsTable, k, @"call") isEqualToString:@"K1BAD"] && [cell(rowsTable, k, @"field") isEqualToString:@"QSO_DATE"]) bad = k;
                    NSString *problem = bad >= 0 ? cell(rowsTable, bad, @"problem") : @"";
                    if (bad >= 0) {
                        [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)bad] byExtendingSelection:NO];
                        H.pos = 0;
                        [NSApp sendAction:rowsTable.doubleAction to:rowsTable.target from:rowsTable];
                        pump(0.2);
                    }
                    size_t record = H.doc.find("<CALL:5>K1BAD");
                    CHECK(bad >= 0 && problem.length > 0 && [[kind labelForSegment:5] hasPrefix:@"Issues ("] && H.pos >= (intptr_t)record,
                          "Issues: K1BAD's QSO_DATE (%s); a double-click goes to it (%ld, the record at %zu)", problem.UTF8String, (long)H.pos, record);
                    H.doc = was;
                    H.pos = 0;
                    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                    pump(0.3);
                    showKind(2);  // Parks again
                }
                showBox(-75.6, 40.2, -73.8, 41.5);
                [from selectItemAtIndex:2];
                [from sendAction:from.action to:from.target];
                grid.stringValue = @"FN20sq";
                [grid sendAction:grid.action to:grid.target];
                units.selectedSegment = 1;
                [units sendAction:units.action to:units.target];
                pump(0.3);
                auto column = [&](NSString *ident) {
                    std::string out;
                    for (NSInteger r = 0; r < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++r)
                        out += (out.empty() ? "" : " ") + std::string(cell(rowsTable, r, ident).UTF8String);
                    return out;
                };
                CHECK(column(@"ref") == "US-1234 US-2001 US-2002 US-2006" && [title.stringValue isEqualToString:@"Parks in View (4)"] && !grid.hidden &&
                          [cell(rowsTable, 0, @"name") isEqualToString:@"Test Park Hunted"] && [cell(rowsTable, 1, @"distance") isEqualToString:@"42 km"] &&
                          [cell(rowsTable, 1, @"bearing") hasSuffix:@"°"],
                      "the parks in view, nearest FN20sq first (not the inactive one): %s; %s, %s %s", column(@"ref").c_str(), title.stringValue.UTF8String,
                      cell(rowsTable, 1, @"distance").UTF8String, cell(rowsTable, 1, @"bearing").UTF8String);
                units.selectedSegment = 0;
                [units sendAction:units.action to:units.target];
                CHECK([cell(rowsTable, 1, @"distance") isEqualToString:@"26 mi"], "in miles: %s", cell(rowsTable, 1, @"distance").UTF8String);
                // The search and the distance limit narrow the list (and say so); cleared, every park again.
                NSSearchField *search = (NSSearchField *)viewWithIdentifier(mapw.contentView, @"map.list.search");
                NSPopUpButton *within = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.list.within");
                search.stringValue = @"north";
                [search sendAction:search.action to:search.target];
                CHECK(column(@"ref") == "US-2001" && [hint.stringValue hasPrefix:@"1 of 4 matches the search and distance."],
                      "the search keeps the parks it finds: %s (%s)", column(@"ref").c_str(), hint.stringValue.UTF8String);
                search.stringValue = @"";
                [search sendAction:search.action to:search.target];
                [within selectItemWithTag:50];  // in miles now: 50 mi, about 80 km
                [within sendAction:within.action to:within.target];
                std::string near50mi = column(@"ref");
                units.selectedSegment = 1;
                [units sendAction:units.action to:units.target];
                CHECK(near50mi == "US-1234 US-2001 US-2002 US-2006" && column(@"ref") == "US-1234 US-2001" && [within.titleOfSelectedItem isEqualToString:@"Within 50 km"],
                      "the distance limit, in the units chosen: within 50 mi %s; within 50 km %s", near50mi.c_str(), column(@"ref").c_str());
                [within selectItemAtIndex:0];
                [within sendAction:within.action to:within.target];
                units.selectedSegment = 0;
                units.selectedSegment = 1;
                [units sendAction:units.action to:units.target];
                [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
                CHECK([mapStatusText() hasPrefix:@"POTA US-2001 Test Park North (US-NJ): not worked."] &&
                          [((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue isEqualToString:@"US-2001  Test Park North"],
                      "a row chosen: the park chosen on the map, titled in the contact panel: %s", mapStatusText().UTF8String);
                // Its halo, and Style Options' spotlight: away from the park the map dims.
                NSPoint farAway = pointFor(-75.8, 40.1);  // in FN20, a worked square, its colour away from the park
                NSColor *unlit = colourAt(mapImage(), farAway);
                CHECK(styleSet(@"spotlight", true), "Style Options: Spotlight what's chosen");
                NSColor *dimmed = colourAt(mapImage(), farAway);
                double faded = std::fabs(dimmed.redComponent - unlit.redComponent) + std::fabs(dimmed.greenComponent - unlit.greenComponent) +
                               std::fabs(dimmed.blueComponent - unlit.blueComponent);
                CHECK(faded > 0.2, "the spotlight fades the rest of the map toward its background (%.2f apart)", faded);
                snapshot(mapw, "map-spotlight");
                styleSet(@"spotlight", false);
                closeStyle();
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, pointFor(-74.40, 40.70), 1)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, pointFor(-74.40, 40.70), 1)];
                CHECK(rowsTable.selectedRow == 0, "a park clicked on the map: its row chosen (%ld)", (long)rowsTable.selectedRow);
                // Contacts in view: W2CD (FN20) and K1AB (FN31pr), nearest FN20sq first; K1AB's row chooses its square.
                kind.selectedSegment = 1;
                [kind sendAction:kind.action to:kind.target];
                CHECK([title.stringValue isEqualToString:@"Contacts in View (2)"] && column(@"call") == "W2CD K1AB" && [cell(rowsTable, 0, @"band") isEqualToString:@"20m"] &&
                          [rowsTable.tableColumns[1].title isEqualToString:@"Call"],
                      "Contacts: the QSOs in view, nearest first (%s: %s)", title.stringValue.UTF8String, column(@"call").c_str());
                snapshot(mapw, "map-list-contacts");
                [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
                NSInteger stays = kind.selectedSegment;
                kind.selectedSegment = 0;  // Selected: the square's QSOs
                [kind sendAction:kind.action to:kind.target];
                CHECK(stays == 1 && [mapStatusText() hasPrefix:@"FN31: 1 QSO, confirmed (K1AB)"] && [rowsTable.dataSource numberOfRowsInTableView:rowsTable] == 1 &&
                          [cell(rowsTable, 0, @"call") isEqualToString:@"K1AB"] && [title.stringValue isEqualToString:@"Selected (1)"],
                      "a contact chosen (the list staying on Contacts): its square on the map, its QSO under Selected (%s)", mapStatusText().UTF8String);
                kind.selectedSegment = 3;
                [kind sendAction:kind.action to:kind.target];
                CHECK([title.stringValue isEqualToString:@"Spots in View (0)"] && [hint.stringValue hasPrefix:@"Tick the Spots layer's Show"],
                      "Spots: none until the Spots layer shows (%s)", hint.stringValue.UTF8String);
                snapshot(mapw, "map-list-spots-off");
                kind.selectedSegment = 2;
                [kind sendAction:kind.action to:kind.target];
                [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
                double before = std::atof(zoomShown().c_str());
                [NSApp sendAction:rowsTable.doubleAction to:rowsTable.target from:rowsTable];
                pump(0.3);
                CHECK(std::atof(zoomShown().c_str()) >= 300 && before < 100 && [mapStatusText() hasPrefix:@"POTA US-2001"] && rowsTable.selectedRow == 0 &&
                          [title.stringValue isEqualToString:@"Parks in View (1)"],
                      "a double-click zooms to the park (%s, was %.0f): %s; %s", zoomShown().c_str(), before, title.stringValue.UTF8String,
                      mapStatusText().UTF8String);
                snapshot(mapw, "map-pota-park");
                CGFloat low = mapView.frame.size.height;
                [toggle performClick:nil];
                [mapw.contentView layoutSubtreeIfNeeded];
                CHECK(panel.hidden && mapView.frame.size.height > low + 100, "List hides the list and the map takes the room (%.0f to %.0f)", low,
                      mapView.frame.size.height);
                [toggle performClick:nil];
                [mapw.contentView layoutSubtreeIfNeeded];
                CHECK(!panel.hidden && overlaps(mapw.contentView) == 0, "and shows it again; nothing overlaps (%d)", overlaps(mapw.contentView));
                [from selectItemAtIndex:0];
                [from sendAction:from.action to:from.target];
            }
            // Park Outlines (Settings → POTA Parks): US-NJ from a stand-in Overpass (US-2001's area) and PAD-US
            // ("Test Park Hunted", matched to US-1234 by name and place); US-2006 gets none.
            {
                NSString *outDir = [tmp stringByAppendingPathComponent:@"outline-fixtures"];
                [[NSFileManager defaultManager] createDirectoryAtPath:[outDir stringByAppendingPathComponent:@"outlines"] withIntermediateDirectories:YES
                                                           attributes:nil
                                                                error:nil];
                NSString *overpass = @"{\"version\":0.6,\"elements\":[{\"type\":\"way\",\"id\":1,\"geometry\":[{\"lat\":41.03,\"lon\":-74.63},"
                                     @"{\"lat\":41.03,\"lon\":-74.57},{\"lat\":41.08,\"lon\":-74.57},{\"lat\":41.08,\"lon\":-74.63},{\"lat\":41.03,\"lon\":-74.63}],"
                                     @"\"tags\":{\"communication:amateur_radio:pota\":\"US-2001\",\"name\":\"North Woods\"}}]}";
                NSString *padus = @"{\"features\":[{\"attributes\":{\"Unit_Nm\":\"Test Park Hunted\",\"Des_Tp\":\"SP\"},\"geometry\":{\"rings\":"
                                  @"[[[-74.43,40.68],[-74.37,40.68],[-74.37,40.73],[-74.43,40.73],[-74.43,40.68]]]}},"
                                  @"{\"attributes\":{\"Unit_Nm\":\"Test Park Hunted\",\"Des_Tp\":\"SP\"},\"geometry\":{\"rings\":"
                                  @"[[[-80.0,30.0],[-79.9,30.0],[-79.9,30.1],[-80.0,30.0]]]}}]}";
                [overpass writeToFile:[outDir stringByAppendingPathComponent:@"outlines/interpreter"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
                [padus writeToFile:[outDir stringByAppendingPathComponent:@"outlines/query"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
                std::string fixtures = getenv("ADIFLINT_FAKE_LOOKUP_DIR") ?: "";
                setenv("ADIFLINT_FAKE_LOOKUP_DIR", outDir.UTF8String, 1);
                run("Settings...");
                NSComboBox *where = (NSComboBox *)viewWithIdentifier(psw.contentView, @"settings.outlines.location");
                NSTextField *outlinesStatus = (NSTextField *)viewWithIdentifier(psw.contentView, @"settings.outlines.status");
                NSTextField *outlinesSummary = (NSTextField *)viewWithIdentifier(psw.contentView, @"settings.outlines.summary");
                CHECK(where && [where indexOfItemWithObjectValue:@"US-NJ"] != NSNotFound && [where indexOfItemWithObjectValue:@"US-IL"] != NSNotFound &&
                          [outlinesSummary.stringValue isEqualToString:@"None downloaded."] &&
                          labelContaining(psw.contentView, @"No park outlines downloaded yet") != nil,
                      "Settings: Park Outlines offers the park list's locations; none downloaded (%s)", outlinesSummary.stringValue.UTF8String);
                where.stringValue = @"US-IL";
                [where sendAction:where.action to:where.target];
                CHECK([outlinesStatus.stringValue isEqualToString:@"US-IL: 1 park; not downloaded."], "a location chosen: its parks, not downloaded (%s)",
                      outlinesStatus.stringValue.UTF8String);
                where.stringValue = @"us-nj";
                [(NSButton *)viewWithIdentifier(psw.contentView, @"settings.outlines.download") performClick:nil];
                for (int i = 0; i < 60 && ![outlinesStatus.stringValue containsString:@"have an outline"]; ++i) pump(0.05);
                NSString *log = [NSString stringWithContentsOfFile:[outDir stringByAppendingPathComponent:@"uploads.log"] encoding:NSUTF8StringEncoding
                                                             error:nil] ?: @"";
                CHECK([outlinesStatus.stringValue isEqualToString:@"US-NJ: 2 of 3 parks have an outline (OSM 1, PAD-US 1)."] &&
                          [log containsString:@"OUTLINES POST https://overpass-api.de/api/interpreter data=%5Bout%3Ajson%5D"] &&
                          [log containsString:@"OUTLINES POST https://edits.nationalmap.gov/arcgis/rest/services/PAD-US/PAD_US_4_1/MapServer/0/query "] &&
                          [log containsString:@"where=State_Nm%3D%27NJ%27%20AND%20%28UPPER%28Unit_Nm%29%20LIKE%20%27%25TEST%25HUNTED%25%27"] &&
                          [[NSFileManager defaultManager] fileExistsAtPath:[tmp stringByAppendingPathComponent:@"parks/US-NJ.outlines"]],
                      "US-NJ's outlines: OSM's for US-2001, PAD-US's matched for US-1234, saved (%s)", outlinesStatus.stringValue.UTF8String);
                CHECK([labelContaining(psw.contentView, @"2 of 3 parks have an outline") length] > 0 &&
                          viewWithIdentifier(psw.contentView, @"settings.outlines.remove") != nil &&
                          [outlinesSummary.stringValue hasPrefix:@"1 location, "] &&
                          [outlinesSummary.stringValue hasSuffix:@": 2 of 3 parks have an outline (67%)."],
                      "a card for the location, summed up: %s", outlinesSummary.stringValue.UTF8String);
                [where sendAction:where.action to:where.target];
                CHECK([outlinesStatus.stringValue hasPrefix:@"US-NJ: 2 of 3 parks have an outline (OSM 1, PAD-US 1), downloaded 20"] &&
                          [where.stringValue isEqualToString:@"US-NJ"] &&
                          [outlinesStatus.stringValue hasSuffix:@". Download again to update."],
                      "the location chosen again: what it has, and when (%s)", outlinesStatus.stringValue.UTF8String);
                [potaSection scrollRectToVisible:potaSection.bounds];
                [psw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(potaSection) == 0, "Settings: POTA Parks with outlines downloaded does not overlap (%d)", overlaps(potaSection));
                snapshot(psw, "settings-pota-outlines");
                doneWithSettings();
                setenv("ADIFLINT_FAKE_LOOKUP_DIR", fixtures.c_str(), 1);
                showBox(-75.6, 40.2, -73.8, 41.5);
                [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.585, 41.072), 0)];  // in US-2001's area, away from its ring
                CHECK([hoverText() hasPrefix:@"POTA US-2001"] && [hoverText() containsString:@"not worked. Outline: OSM."],
                      "inside a park's outline: the park, and where its outline is from (%s)", hoverText().UTF8String);
                [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.375, 40.684), 0)];  // in US-1234's matched outline
                CHECK([hoverText() hasPrefix:@"POTA US-1234"] && [hoverText() containsString:@"Outline: PAD-US, matched by name: Test Park Hunted."],
                      "inside a matched outline: said so (%s)", hoverText().UTF8String);
                snapshot(mapw, "map-pota-outlines");
                showBox(-74.72, 40.62, -74.28, 41.12);  // a region's fit stops at about 8 degrees: zoom in from there
                for (int k = 0; k < 5; ++k) [findButton(mapw.contentView, @"+") performClick:nil];
                snapshot(mapw, "map-pota-outlines-near");
                // Style Options: outline only. US-2001's outline, big enough now, is drawn without its badge (the
                // badge's pale disc beside its tree gone); the pointer still finds the park in it.
                {
                    NSPoint parkAt = pointFor(-74.60, 41.05);
                    NSPoint onDisc = NSMakePoint(parkAt.x + 0.5 * 9, parkAt.y + 0.5 * 9);  // on the disc, off the tree and the ring
                    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, pointFor(-74.70, 40.75), 1)];  // a square chosen: no halo near the park
                    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, pointFor(-74.70, 40.75), 1)];
                    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.70, 40.75), 0)];  // the pointer away: no hover ring
                    auto pale = [&]() {
                        NSColor *c = colourAt(mapImage(), onDisc);
                        return c.redComponent > 0.8 && c.redComponent - c.blueComponent > 0.06;
                    };
                    bool badge = pale();
                    CHECK(stylePick(@"parkOutlines", @"Outline only"), "Style Options: Parks with an outline: Outline only");
                    bool gone = !pale();
                    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, parkAt, 0)];
                    CHECK(badge && gone && [hoverText() hasPrefix:@"POTA US-2001 Test Park North (US-NJ): not worked."],
                          "outline only: the badge gone (it was %s), the park found in its outline: %s", badge ? "there" : "missing",
                          hoverText().UTF8String);
                    snapshot(mapw, "map-pota-outline-only");
                    CHECK(stylePick(@"parkOutlines", @"Badge and outline"), "and back to a badge on the outline");
                    closeStyle();
                }
                NSString *credit = [mapView performSelector:@selector(creditLine)];
                CHECK([credit isEqualToString:@"© OpenStreetMap contributors · PAD-US 4.1 (USGS)"], "the outlines' sources credited: %s",
                      credit.UTF8String);
                run("Settings...");
                [(NSButton *)viewWithIdentifier(psw.contentView, @"settings.outlines.remove") performClick:nil];
                CHECK(![[NSFileManager defaultManager] fileExistsAtPath:[tmp stringByAppendingPathComponent:@"parks/US-NJ.outlines"]] &&
                          [outlinesSummary.stringValue isEqualToString:@"None downloaded."],
                      "Remove: the location's card is gone");
                doneWithSettings();
                [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-74.585, 41.072), 0)];
                CHECK(![labelContaining(mapw.contentView, @"Outline: OSM") length], "no outline once removed");
            }
            // Many parks: dots instead of rings, no counts, and each still found by the pointer.
            {
                NSString *many = [tmp stringByAppendingPathComponent:@"many-parks"];
                [[NSFileManager defaultManager] createDirectoryAtPath:[many stringByAppendingPathComponent:@"pota"] withIntermediateDirectories:YES
                                                           attributes:nil
                                                                error:nil];
                std::string csv = "\"reference\",\"name\",\"active\",\"entityId\",\"locationDesc\",\"latitude\",\"longitude\",\"grid\"\r\n";
                for (int i = 0; i < 3000; ++i) {
                    char row[160];
                    snprintf(row, sizeof row, "\"US-%04d\",\"Test Park %d\",\"1\",\"291\",\"US-WI\",\"%.3f\",\"%.3f\",\"\"\r\n", 5000 + i, i,
                             44.2 + (i % 60) * 0.01, -89.8 + (i / 60) * 0.01);
                    csv += row;
                }
                [@(csv.c_str()) writeToFile:[many stringByAppendingPathComponent:@"pota/all_parks_ext.csv"] atomically:YES encoding:NSUTF8StringEncoding
                                      error:nil];
                std::string fixtures = getenv("ADIFLINT_FAKE_LOOKUP_DIR") ?: "";
                setenv("ADIFLINT_FAKE_LOOKUP_DIR", many.UTF8String, 1);
                run("Settings...");
                std::string manyStatus = downloadParks(@"3,000 parks");
                setenv("ADIFLINT_FAKE_LOOKUP_DIR", fixtures.c_str(), 1);
                doneWithSettings();
                CHECK(manyStatus.find("3,000 parks (3,000 active)") == 0, "a list of 3,000 parks: %s", manyStatus.c_str());
                [findButton(mapw.contentView, @"World") performClick:nil];
                showBox(-89.9, 44.1, -89.2, 44.9);
                [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(-89.8, 44.2), 0)];  // US-5000, the first test park
                CHECK([labelContaining(mapw.contentView, @"US-5000") hasPrefix:@"POTA US-5000 Test Park 0 (US-WI): not worked."] &&
                          ![labelContaining(mapw.contentView, @"not worked here") length],
                      "3,000 parks in view: dots, no counts, each found by the pointer: %s", labelWithLines(mapw.contentView, 3).UTF8String);
                [findButton(mapw.contentView, @"World") performClick:nil];
                snapshot(mapw, "map-pota-dots");
                run("Settings...");
                downloadParks(@"7 parks");  // back to the test file's parks
                doneWithSettings();
            }
            setBox(potaBox, false);
            H.doc = mapDoc;
            notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
            pump(0.3);
            run("Map & Explorer...");
            [findButton(mapw.contentView, @"World") performClick:nil];
            snapshot(mapw, "map-light-band");
            CHECK(!menuState(programsMenu, @"IOTA (islands): 1") && menuAction(programsMenu, @"IOTA (islands)") &&
                      menuState(programsMenu, @"IOTA (islands): 1") && menuState(programsMenu, @"SOTA (summits): none"),
                  "Other programs: IOTA starts hidden and can be shown; the common programs are listed");
            auto setting = [&](NSString *key) -> NSString * {  // as ADIFLint.ini has it
                NSString *ini = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil];
                for (NSString *l in [ini componentsSeparatedByString:@"\n"])
                    if ([l hasPrefix:[key stringByAppendingString:@"="]]) return [l substringFromIndex:key.length + 1];
                return @"";
            };
            {  // Other programs' own box: off hides them all, on brings back those shown before (IOTA too, now).
                NSButton *others = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.show.others");
                bool wasOn = others.state == NSControlStateValueOn;
                setBox(others, false);
                bool allHidden = !menuState(programsMenu, @"IOTA (islands): 1") && !menuState(programsMenu, @"WWFF");
                setBox(others, true);
                CHECK(wasOn && allHidden && menuState(programsMenu, @"IOTA (islands): 1") && menuState(programsMenu, @"WWFF") &&
                          others.state == NSControlStateValueOn,
                      "Other programs' box: off hides them all, on brings them back as they were");
            }
            {  // The Layers section's groups close on their own (remembered); a Labels box off for a hidden
               // layer is faded; the palettes are a click each, as Style Options has them.
                NSControl *areas = (NSControl *)viewWithIdentifier(mapw.contentView, @"map.layergroup.areas.header");
                NSControl *sun = (NSControl *)viewWithIdentifier(mapw.contentView, @"map.layergroup.sun.header");
                NSButton *gridBox = mapBox(@"show", @"grid");
                auto hiddenIn = [](NSView *v) { return v.isHiddenOrHasHiddenAncestor || v.frame.size.height < 1; };
                bool openFirst = !hiddenIn(gridBox) && !hiddenIn(viewWithIdentifier(mapw.contentView, @"map.greyline"));
                [areas performClick:nil];
                [sun performClick:nil];
                [mapw.contentView layoutSubtreeIfNeeded];
                bool closed = hiddenIn(gridBox) && hiddenIn(viewWithIdentifier(mapw.contentView, @"map.greyline")) && !hiddenIn(mapBox(@"show", @"pota")) &&
                              [setting(@"mapLayerGroupsClosed") isEqualToString:@"areas,sun"];
                [areas performClick:nil];
                [sun performClick:nil];
                [mapw.contentView layoutSubtreeIfNeeded];
                CHECK(openFirst && closed && !hiddenIn(gridBox) && setting(@"mapLayerGroupsClosed").length == 0,
                      "Worked areas and Sun closed on their own, then open again (%s)", setting(@"mapLayerGroupsClosed").UTF8String);
                NSButton *stateLabels = mapBox(@"labels", @"counties"), *stateShow = mapBox(@"show", @"counties"), *stateAll = mapBox(@"overlay", @"counties");
                CHECK(stateShow.state == NSControlStateValueOff && stateAll.state == NSControlStateValueOff && !stateLabels.enabled &&
                          stateLabels.alphaValue < 0.6 && mapBox(@"labels", @"grid").alphaValue == 1,
                      "a Labels box for a hidden layer is faded (%.2f), a working one isn't", stateLabels.alphaValue);
                {  // Spots in Places: never worked, so nothing under Worked; All shows them, Labels their calls; the lines from the
                   // spotters a box of their own in the Spots section
                    NSGridView *places = (NSGridView *)viewWithIdentifier(mapw.contentView, @"map.layers.places");
                    NSInteger spotsRow = -1;
                    for (NSInteger r = 0; places && r < places.numberOfRows; ++r)
                        if ([[places cellAtColumnIndex:0 rowIndex:r].contentView.identifier isEqualToString:@"map.layername.spots"]) spotsRow = r;
                    NSView *worked = spotsRow >= 0 ? [places cellAtColumnIndex:1 rowIndex:spotsRow].contentView : nil;
                    NSView *all = spotsRow >= 0 ? [places cellAtColumnIndex:2 rowIndex:spotsRow].contentView : nil;
                    NSView *labels = spotsRow >= 0 ? [places cellAtColumnIndex:3 rowIndex:spotsRow].contentView : nil;
                    NSButton *lines = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.overlay.spots");
                    CHECK(spotsRow >= 0 && ![worked isKindOfClass:NSButton.class] && [all.identifier isEqualToString:@"map.show.spots"] &&
                              [labels.identifier isEqualToString:@"map.labels.spots"] && [lines.title isEqualToString:@"Lines from the spotters"] &&
                              [lines isDescendantOf:viewWithIdentifier(mapw.contentView, @"map.group.spots")],
                          "Spots in Places: All and Labels (nothing under Worked); the lines from the spotters in the Spots section (%s, %s)",
                          all.identifier.UTF8String, labels.identifier.UTF8String);
                }
                NSSegmentedControl *palettes = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.palette");
                NSInteger was = palettes.selectedSegment;
                palettes.selectedSegment = 3;
                [palettes sendAction:palettes.action to:palettes.target];
                bool light = [setting(@"mapPalette") isEqualToString:@"3"] && palettes.segmentCount == 5 &&
                             [[palettes toolTipForSegment:3] hasPrefix:@"Light"];
                palettes.selectedSegment = was;
                [palettes sendAction:palettes.action to:palettes.target];
                NSString *wasText = @(std::to_string(was).c_str());
                CHECK(light && [setting(@"mapPalette") isEqualToString:wasText],
                      "the sidebar's palettes: Light chosen with a click, then back (%s)", setting(@"mapPalette").UTF8String);
            }
            [mapw.contentView layoutSubtreeIfNeeded];
            CHECK(overlaps(mapw.contentView) == 0, "the map's controls do not overlap (%d)", overlaps(mapw.contentView));
            {  // The panes: the sidebar, the list under the map and the selected panel, each hidden (the map
               // takes the room) and shown again at its size
                [mapw.contentView layoutSubtreeIfNeeded];
                CGFloat wide = mapView.frame.size.width, tall = mapView.frame.size.height, sideWidth = inWindow(@"map.sidebar").size.width;
                NSArray<NSButton *> *toggles = @[
                    (NSButton *)viewWithIdentifier(mapw.contentView, @"map.sidebar.toggle"), (NSButton *)viewWithIdentifier(mapw.contentView, @"map.list.toggle"),
                    (NSButton *)viewWithIdentifier(mapw.contentView, @"map.selected.toggle")
                ];
                for (NSButton *t in toggles) [t performClick:nil];
                [mapw.contentView layoutSubtreeIfNeeded];
                CHECK(toggles.count == 3 && !shown(@"map.sidebar") && !shown(@"map.list") && !shown(@"map.selected") && mapView.frame.size.width > wide + 400 &&
                          mapView.frame.size.height > tall + 100 && overlaps(mapw.contentView) == 0,
                      "the panes hidden: the map %.0f x %.0f, was %.0f x %.0f", mapView.frame.size.width, mapView.frame.size.height, wide, tall);
                snapshot(mapw, "map-panes-hidden");
                for (NSButton *t in toggles) [t performClick:nil];
                [mapw.contentView layoutSubtreeIfNeeded];
                CHECK(shown(@"map.sidebar") && shown(@"map.list") && shown(@"map.selected") && std::fabs(mapView.frame.size.width - wide) < 3 &&
                          std::fabs(mapView.frame.size.height - tall) < 3 && std::fabs(inWindow(@"map.sidebar").size.width - sideWidth) < 3,
                      "and shown again at their sizes (%.0f x %.0f, was %.0f x %.0f; sidebar %.0f, was %.0f)", mapView.frame.size.width, mapView.frame.size.height,
                      wide, tall, inWindow(@"map.sidebar").size.width, sideWidth);
                {  // the toolbar's own three: Focus Map (the map alone, then the panes back), Copy Map, Save View...
                    NSButton *focus = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.toolbar.focus");
                    [toggles[1] performClick:nil];  // the list hidden first: Focus Map brings back only the panes it hid
                    [focus performClick:nil];
                    [mapw.contentView layoutSubtreeIfNeeded];
                    bool alone = !shown(@"map.sidebar") && !shown(@"map.list") && !shown(@"map.selected") && focus.state == NSControlStateValueOn;
                    [focus performClick:nil];
                    [mapw.contentView layoutSubtreeIfNeeded];
                    bool back = shown(@"map.sidebar") && !shown(@"map.list") && shown(@"map.selected") && focus.state == NSControlStateValueOff;
                    [toggles[1] performClick:nil];
                    CHECK(focus && alone && back, "Focus Map: the map alone (%d), then the panes it hid back (%d)", alone, back);
                    setenv("ADIFLINT_TEST_PASTEBOARD", "ADIFLintHarness", 1);
                    NSPasteboard *pb = [NSPasteboard pasteboardWithName:@"ADIFLintHarness"];
                    [pb clearContents];
                    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.toolbar.copy") performClick:nil];
                    NSData *copied = [pb dataForType:NSPasteboardTypePNG];
                    NSBitmapImageRep *copiedRep = copied ? [NSBitmapImageRep imageRepWithData:copied] : nil;
                    CHECK(copiedRep && copiedRep.pixelsWide == (NSInteger)(mapView.bounds.size.width * 2) && [pb dataForType:NSPasteboardTypeTIFF],
                          "Copy Map: the map as a PNG (and TIFF) on the clipboard, %ld px wide", (long)copiedRep.pixelsWide);
                    unsetenv("ADIFLINT_TEST_PASTEBOARD");
                    [pb releaseGlobally];
                    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.toolbar.saveview") performClick:nil];
                    pump(0.2);
                    NSTextField *named = nil;
                    for (NSWindow *w in NSApp.windows)
                        if (!named && w.visible) named = (NSTextField *)viewWithIdentifier(w.contentView, @"map.views.name");
                    CHECK(named, "the toolbar's Save View... asks for the view's name");
                    for (NSWindow *w in [NSApp.windows copy])
                        if (viewWithIdentifier(w.contentView, @"map.views.name")) [w orderOut:nil];
                }
                // History's Quick Views: the log, and what it reached on each layer; one chosen shows that layer's worked
                // areas among all of it; a layer changed by hand leaves none chosen.
                NSTableView *views = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.views");
                auto viewCell = [&](NSInteger row) {
                    return (NSTableCellView *)[views.delegate tableView:views viewForTableColumn:views.tableColumns.firstObject row:row];
                };
                auto viewCount = [&](NSInteger row) -> NSString * {
                    for (NSView *v in viewCell(row).subviews)
                        if ([v.identifier isEqualToString:@"count"]) return ((NSTextField *)v).stringValue;
                    return @"";
                };
                auto chooseView = [&](NSInteger row) { [views selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO]; };
                auto on = [&](NSString *kind, NSString *layer) { return mapBox(kind, layer).state == NSControlStateValueOn; };
                CHECK(views && [views.dataSource numberOfRowsInTableView:views] == 11 && [viewCell(0).textField.stringValue isEqualToString:@"All QSOs"] &&
                          [viewCount(0) isEqualToString:@"5"] && [viewCell(1).textField.stringValue isEqualToString:@"Needs confirmation"] &&
                          [viewCell(2).textField.stringValue isEqualToString:@"Grid squares"] && [viewCount(2) isEqualToString:@"4"] &&
                          [viewCell(4).textField.stringValue isEqualToString:@"US states"],
                      "History's Quick Views: %s %s, %s %s", viewCell(0).textField.stringValue.UTF8String, viewCount(0).UTF8String,
                      viewCell(2).textField.stringValue.UTF8String, viewCount(2).UTF8String);
                // Needs confirmation: the QSOs not confirmed (the Confirmed menu set for it), put back by another view.
                NSPopUpButton *confirmedMenu = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.confirmed");
                NSString *unconfirmed = viewCount(1);
                chooseView(1);
                CHECK(views.selectedRow == 1 && [confirmedMenu.titleOfSelectedItem isEqualToString:@"Not confirmed"] && unconfirmed.integerValue > 0 &&
                          unconfirmed.integerValue < 5 && [viewCount(0) isEqualToString:unconfirmed] && on(@"show", @"grid") && on(@"show", @"countries"),
                      "Needs confirmation: the %s QSOs not confirmed (All QSOs now %s), Confirmed: %s", unconfirmed.UTF8String, viewCount(0).UTF8String,
                      confirmedMenu.titleOfSelectedItem.UTF8String);
                chooseView(4);
                CHECK(views.selectedRow == 4 && on(@"show", @"states") && on(@"overlay", @"states") && !on(@"show", @"grid") && !on(@"show", @"countries") &&
                          [confirmedMenu.titleOfSelectedItem isEqualToString:@"All QSOs"] && [viewCount(0) isEqualToString:@"5"],
                      "US states chosen: the worked states among all of them, the squares and countries not shaded; the Confirmed menu put back");
                snapshot(mapw, "map-view-states");
                setBox(mapBox(@"show", @"cq"), true);
                CHECK(views.selectedRow == -1, "a layer changed by hand: no Quick View chosen");
                chooseView(0);
                CHECK(views.selectedRow == 0 && on(@"show", @"grid") && on(@"show", @"countries") && on(@"show", @"pota") && !on(@"show", @"states") &&
                          !on(@"show", @"cq"),
                      "All QSOs: squares, countries and parks again");
                {  // Save View...: US states with CQ zones too, saved as your own; All QSOs, then it again; removed from its menu.
                    chooseView(4);
                    setBox(mapBox(@"show", @"cq"), true);
                    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.views.save") performClick:nil];
                    pump(0.2);
                    NSTextField *name = nil;
                    NSButton *saveOk = nil;
                    for (NSWindow *w in NSApp.windows) {
                        if (!name) name = (NSTextField *)viewWithIdentifier(w.contentView, @"map.views.name");
                        if (!saveOk) saveOk = (NSButton *)viewWithIdentifier(w.contentView, @"map.views.saveok");
                    }
                    name.stringValue = @"States and CQ";
                    [saveOk performClick:nil];
                    pump(0.2);
                    NSInteger rowsNow = [views.dataSource numberOfRowsInTableView:views];
                    bool saved = rowsNow == 12 && [viewCell(11).textField.stringValue isEqualToString:@"States and CQ"] && views.selectedRow == 11;
                    chooseView(0);
                    bool back = !on(@"show", @"states") && !on(@"show", @"cq");
                    chooseView(11);
                    bool mine = on(@"show", @"states") && on(@"show", @"cq") && !on(@"show", @"grid") && views.selectedRow == 11;
                    NSMenu *viewMenu = views.menu;
                    [viewMenu.delegate menuNeedsUpdate:viewMenu];
                    NSString *removeTitle = viewMenu.numberOfItems ? [viewMenu itemAtIndex:0].title : @"";
                    if (viewMenu.numberOfItems) [viewMenu performActionForItemAtIndex:0];
                    for (NSWindow *w in [NSApp.windows copy])
                        if (viewWithIdentifier(w.contentView, @"map.views.saving")) [w orderOut:nil];
                    CHECK(name && saved && back && mine && [removeTitle isEqualToString:@"Remove \u201CStates and CQ\u201D"] &&
                              [views.dataSource numberOfRowsInTableView:views] == 11,
                          "your own Quick View: saved (%ld rows), chosen again (%d), removed (%s)", (long)rowsNow, mine, removeTitle.UTF8String);
                    chooseView(0);
                }
                {  // Awards (History): DXCC and WAS toward their goals; a name shows its layer.
                    NSView *awards = viewWithIdentifier(mapw.contentView, @"map.awards");
                    NSMutableArray *labels = [NSMutableArray array];
                    collect(awards, NSTextField.class, labels);
                    NSMutableArray *texts = [NSMutableArray array];
                    for (NSTextField *f in labels) [texts addObject:f.stringValue];
                    NSString *all = [texts componentsJoinedByString:@"|"];
                    NSButton *was = findButton(awards, @"WAS");
                    [was performClick:nil];
                    pump(0.2);
                    CHECK(shown(@"map.group.awards") && [all containsString:@" / 100"] && [all containsString:@" / 50"] && [all containsString:@" / 40"] &&
                              was && views.selectedRow == 4 && on(@"show", @"states"),
                          "Awards: %s; WAS shows the US states (%ld)", all.UTF8String, (long)views.selectedRow);
                    chooseView(0);
                }
                // The toolbar: what the map shows (the QSOs and their dates); a filter on, Clear can clear it; the
                // continent menu and a place chosen in More Filters (a tag, which removes it when clicked).
                NSPopUpButton *bands = findPopupWith(mapw.contentView, @"All bands");
                NSButton *clearButton = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.clear");
                NSTextField *scope = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.scope");
                CHECK([scope.stringValue hasPrefix:@"5 QSOs on the map"] && !clearButton.enabled, "the toolbar says what the map shows: %s", scope.stringValue.UTF8String);
                CGFloat allWide = bands.cell.cellSize.width;
                [bands selectItemWithTitle:@"15m"];
                [bands sendAction:bands.action to:bands.target];
                CHECK([bands.cell respondsToSelector:@selector(prefix)] && [[(id)bands.cell prefix] isEqualToString:@"Band:"] &&
                          bands.cell.cellSize.width > allWide && [clearButton.title isEqualToString:@"Clear (1)"] &&
                          [clearButton.toolTip isEqualToString:@"Clear: 15m"],
                      "the band menu says Band: while it filters (%.0f, was %.0f); %s, %s", bands.cell.cellSize.width, allWide, clearButton.title.UTF8String,
                      clearButton.toolTip.UTF8String);
                {  // The header's title line, and when QSL Sync last downloaded (a click opens it).
                    NSTextField *title = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.summary");
                    NSButton *synced = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.synced");
                    [synced performClick:nil];
                    pump(0.2);
                    NSWindow *sync = nil;
                    for (NSWindow *w in NSApp.windows)
                        if (w.visible && [w.title isEqualToString:@"Uploads & Confirmations"]) sync = w;
                    CHECK([title.stringValue hasPrefix:@"Operating Map"] && [synced.title hasPrefix:@"QSL"] && sync, "the header: %s; %s opens QSL Sync",
                          title.stringValue.UTF8String, synced.title.UTF8String);
                    [sync orderOut:nil];
                }
                CHECK(clearButton.enabled && [scope.stringValue hasPrefix:@"1 of 5 QSOs on the map"], "one filter on: Clear enabled, %s", scope.stringValue.UTF8String);
                [bands selectItemAtIndex:0];
                [bands sendAction:bands.action to:bands.target];
                NSPopUpButton *continents = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.continent");
                [continents selectItemWithTitle:@"Europe"];
                [continents sendAction:continents.action to:continents.target];
                CHECK([scope.stringValue hasPrefix:@"1 of 5 QSOs on the map"] && clearButton.enabled, "the continent menu: Europe's QSO (%s)", scope.stringValue.UTF8String);
                [continents selectItemAtIndex:0];
                [continents sendAction:continents.action to:continents.target];
                // Confirmation by service: on LoTW and not on LoTW split the log.
                {
                    NSPopUpButton *confirmedBy = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.confirmed");
                    auto pickTitle = [&](NSPopUpButton *p, NSString *title) {
                        [p selectItemWithTitle:title];
                        [p sendAction:p.action to:p.target];
                        return scope.stringValue.integerValue;
                    };
                    NSInteger lotw = pickTitle(confirmedBy, @"Confirmed on LoTW"), notLotw = pickTitle(confirmedBy, @"Not confirmed on LoTW"),
                              anyWay = pickTitle(confirmedBy, @"Confirmed");
                    pickTitle(confirmedBy, @"All QSOs");
                    CHECK(confirmedBy.numberOfItems == 7 && lotw + notLotw == 5 && lotw <= anyWay && scope.stringValue.integerValue == 5,
                          "confirmed on LoTW %ld, not on LoTW %ld, by any %ld", (long)lotw, (long)notLotw, (long)anyWay);
                    // Custom Range: the dates from one day to another; none in 1990, all of them 1900 to 2100.
                    NSPopUpButton *datesMenu = findPopupWith(mapw.contentView, @"Last 30 days");
                    [datesMenu selectItemAtIndex:4];
                    [datesMenu sendAction:datesMenu.action to:datesMenu.target];
                    pump(0.2);
                    NSDatePicker *from = nil, *to = nil;
                    for (NSWindow *w in NSApp.windows) {
                        if (!from) from = (NSDatePicker *)viewWithIdentifier(w.contentView, @"map.dates.from");
                        if (!to) to = (NSDatePicker *)viewWithIdentifier(w.contentView, @"map.dates.to");
                    }
                    NSDateFormatter *day = [[NSDateFormatter alloc] init];
                    day.dateFormat = @"yyyyMMdd";
                    day.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
                    day.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
                    auto range = [&](NSString *a, NSString *b) {
                        from.dateValue = [day dateFromString:a];
                        to.dateValue = [day dateFromString:b];
                        [to sendAction:to.action to:to.target];
                        return scope.stringValue.integerValue;
                    };
                    NSInteger in1990 = range(@"19900101", @"19901231");
                    NSString *rangeTitle = datesMenu.titleOfSelectedItem;
                    NSInteger wide = range(@"19000101", @"21001231");
                    CHECK(from && to && in1990 == 0 && [rangeTitle isEqualToString:@"1990-01-01 to 1990-12-31"] && wide == 5 && datesMenu.indexOfSelectedItem == 4,
                          "a custom range of dates: %ld in 1990 (%s), %ld 1900 to 2100", (long)in1990, rangeTitle.UTF8String, (long)wide);
                    for (NSWindow *w in [NSApp.windows copy])
                        if (viewWithIdentifier(w.contentView, @"map.dates")) [w orderOut:nil];
                    [datesMenu selectItemAtIndex:0];
                    [datesMenu sendAction:datesMenu.action to:datesMenu.target];
                    // More Filters: which records (those without a grid square), and how far from your station.
                    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.more") performClick:nil];
                    pump(0.2);
                    NSPopUpButton *recordsMenu = nil;
                    NSTextField *withinField = nil;
                    for (NSWindow *w in NSApp.windows) {
                        if (!recordsMenu) recordsMenu = (NSPopUpButton *)viewWithIdentifier(w.contentView, @"map.filter.records");
                        if (!withinField) withinField = (NSTextField *)viewWithIdentifier(w.contentView, @"map.filter.within");
                    }
                    NSInteger noGrid = pickTitle(recordsMenu, @"Without a grid square");
                    pickTitle(recordsMenu, @"All records");
                    withinField.stringValue = @"1";
                    [withinField sendAction:withinField.action to:withinField.target];
                    NSInteger near = scope.stringValue.integerValue;
                    NSButton *withinChip = nil;
                    for (NSView *v in viewWithIdentifier(mapw.contentView, @"map.chips").subviews)
                        if ([v isKindOfClass:NSButton.class] && [((NSButton *)v).title hasPrefix:@"Within 1 km"]) withinChip = (NSButton *)v;
                    [withinChip performClick:nil];
                    CHECK(noGrid == 1 && withinField.enabled && near < 5 && withinChip && scope.stringValue.integerValue == 5 && withinField.stringValue.length == 0,
                          "More Filters: %ld QSO without a grid square; %ld within 1 km of the station, its tag removes it (%d %d %s, %s)", (long)noGrid, (long)near, withinField.enabled,
                          withinChip != nil, scope.stringValue.UTF8String, withinField.stringValue.UTF8String);
                    for (NSWindow *w in [NSApp.windows copy])
                        if (viewWithIdentifier(w.contentView, @"map.filters")) [w orderOut:nil];
                }
                // Center: the map on what was chosen, at its zoom.
                [findButton(mapw.contentView, @"World") performClick:nil];
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, pointFor(12.43, 41.9), 1)];  // 1A's dot
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, pointFor(12.43, 41.9), 1)];
                for (int i = 0; i < 3; ++i) [findButton(mapw.contentView, @"+") performClick:nil];  // about the middle: the dot moves off it
                std::string zoomBefore = zoomShown();
                NSButton *center = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.center");
                [center performClick:nil];
                NSRect clear = ((NSValue *)[mapView valueForKey:@"clearRect"]).rectValue;
                NSPoint middle = [mapView convertPoint:NSMakePoint(NSMidX(clear), NSMidY(clear)) toView:nil], dot = pointFor(12.43, 41.9);
                CHECK(center.enabled && std::hypot(dot.x - middle.x, dot.y - middle.y) < 3 && zoomShown() == zoomBefore,
                      "Center: 1A's dot in the middle of the map (%.1f px off), at the same zoom (%s, was %s)", std::hypot(dot.x - middle.x, dot.y - middle.y),
                      zoomShown().c_str(), zoomBefore.c_str());
                {  // Home view: this view set as Home (the Home button's menu); World, then Home comes back to it; forgotten, it can't be again.
                    NSButton *homeButton = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.home");
                    NSMenu *homeMenu = homeButton.menu;
                    [homeMenu.delegate menuNeedsUpdate:homeMenu];
                    bool nothingToForget = homeMenu.numberOfItems == 2 && ![homeMenu itemAtIndex:1].enabled;
                    [homeMenu performActionForItemAtIndex:0];
                    [findButton(mapw.contentView, @"World") performClick:nil];
                    [homeButton performClick:nil];
                    NSPoint again = pointFor(12.43, 41.9);
                    double off = std::hypot(again.x - middle.x, again.y - middle.y);
                    [homeMenu.delegate menuNeedsUpdate:homeMenu];
                    bool canForget = [homeMenu itemAtIndex:1].enabled;
                    [homeMenu performActionForItemAtIndex:1];
                    [homeMenu.delegate menuNeedsUpdate:homeMenu];
                    CHECK(nothingToForget && off < 3 && zoomShown() == zoomBefore && canForget && ![homeMenu itemAtIndex:1].enabled,
                          "the Home view: back to the view set (%.1f px off, %s), then forgotten", off, zoomShown().c_str());
                }
                // Reference layers: faint and strong draw the grid and the overlays differently.
                [findButton(mapw.contentView, @"World") performClick:nil];
                setBox(mapBox(@"overlay", @"grid"), true);
                CHECK(stylePick(@"reference", @"Faint"), "Style Options: Reference layers Faint");
                NSData *faint = [mapImage() TIFFRepresentation];
                stylePick(@"reference", @"Strong");
                NSData *strong = [mapImage() TIFFRepresentation];
                CHECK(faint.length && ![faint isEqualToData:strong], "faint and strong reference layers differ");
                stylePick(@"reference", @"Subtle");
                {  // Larger map text (the legend taller), and the worked areas not confirmed hatched (the map differs).
                    CGFloat legendTall = ((NSValue *)[mapView valueForKey:@"legendFrame"]).rectValue.size.height;
                    bool large = stylePick(@"textSize", @"Large");
                    [mapView display];
                    CGFloat legendLarge = ((NSValue *)[mapView valueForKey:@"legendFrame"]).rectValue.size.height;
                    stylePick(@"textSize", @"Standard");
                    {  // IO91, worked but not confirmed, big enough to hatch
                        double box[4] = {-3.5, 50.5, 1.5, 52.5};
                        SEL sel = NSSelectorFromString(@"showWest:south:east:north:");
                        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[mapView methodSignatureForSelector:sel]];
                        inv.target = mapView;
                        inv.selector = sel;
                        for (int i = 0; i < 4; ++i) [inv setArgument:&box[i] atIndex:2 + i];
                        [inv invoke];
                    }
                    NSData *plain = [mapImage() TIFFRepresentation];
                    bool hatched = styleSet(@"hatch", true);
                    NSData *withHatch = [mapImage() TIFFRepresentation];
                    styleSet(@"hatch", false);
                    [findButton(mapw.contentView, @"World") performClick:nil];
                    CHECK(large && legendLarge > legendTall + 5 && hatched && ![plain isEqualToData:withHatch],
                          "Style Options: Large map text (the legend %.0f, was %.0f); hatching what isn't confirmed (%d %d; squares %d)", legendLarge, legendTall,
                          hatched, ![plain isEqualToData:withHatch], mapBox(@"show", @"grid").state == NSControlStateValueOn);
                }
                closeStyle();
                {  // A layer's own menu (right-click its name): Only This Layer shows it alone.
                    NSMenu *layerMenu = viewWithIdentifier(mapw.contentView, @"map.layername.states").menu;
                    [layerMenu.delegate menuNeedsUpdate:layerMenu];
                    NSMutableArray *titles = [NSMutableArray array];
                    for (NSMenuItem *i in layerMenu.itemArray)
                        if (!i.isSeparatorItem) [titles addObject:i.title];
                    NSInteger onlyAt = [layerMenu indexOfItemWithTitle:@"Only This Layer"];
                    if (onlyAt >= 0) [layerMenu performActionForItemAtIndex:onlyAt];
                    bool alone = mapBox(@"show", @"states").state == NSControlStateValueOn && mapBox(@"show", @"grid").state == NSControlStateValueOff &&
                                 mapBox(@"overlay", @"grid").state == NSControlStateValueOff;
                    CHECK([[titles componentsJoinedByString:@","] isEqualToString:@"Worked,All,Labels,Only This Layer,Worked Areas' Shading"] && alone,
                          "a layer's menu: %s; Only This Layer (%d)", [titles componentsJoinedByString:@","].UTF8String, alone);
                    setBox(mapBox(@"show", @"states"), false), setBox(mapBox(@"overlay", @"states"), false);
                    setBox(mapBox(@"overlay", @"grid"), true);
                }
                snapshotView(viewWithIdentifier(windowIdentified(@"map.style.window").contentView, @"map.style.pane"), "map-style");
                closeStyle();
            }
            {  // At its smallest the header and the panes fit, the map keeps its room; nothing overlaps or runs off the window.
                NSRect was = mapw.frame;
                NSSize least = mapw.contentMinSize;
                [mapw setFrame:NSMakeRect(was.origin.x, was.origin.y, least.width, least.height + NSHeight(mapw.frame) - NSHeight(mapw.contentView.frame))
                       display:YES];
                [mapw.contentView layoutSubtreeIfNeeded];
                NSRect toggle = inWindow(@"map.selected.toggle");
                NSRect watchAt = inWindow(@"map.watch"), panelAt = inWindow(@"map.selected");
                CHECK(overlaps(mapw.contentView) == 0 && NSMaxX(toggle) <= NSWidth(mapw.contentView.bounds) + 0.5 && mapView.frame.size.width >= 419.5 &&
                          shown(@"map.sidebar") && shown(@"map.selected") && inWindow(@"map.sidebar").size.width >= 279.5 && panelAt.size.width >= 239.5 &&
                          (NSIsEmptyRect(watchAt) || NSMaxX(watchAt) <= NSMaxX(panelAt)),
                      "the smallest Map window: nothing overlaps (%d), the panes' buttons within it (%.0f of %.0f), the map %.0f wide, the sidebar %.0f "
                      "and the selected panel %.0f at their least, Watch within it",
                      overlaps(mapw.contentView), NSMaxX(toggle), NSWidth(mapw.contentView.bounds), mapView.frame.size.width,
                      inWindow(@"map.sidebar").size.width, panelAt.size.width);
                snapshot(mapw, "map-narrow");
                [mapw setFrame:was display:YES];
                [mapw.contentView layoutSubtreeIfNeeded];
            }
            // Back to the defaults for any later run with this config.
            [style(@"reset") performClick:nil];
            CHECK([((NSPopUpButton *)style(@"palette")).titleOfSelectedItem isEqualToString:@"Standard"] &&
                      ((NSButton *)style(@"rings")).state == NSControlStateValueOff &&
                      [((NSPopUpButton *)style(@"line")).titleOfSelectedItem isEqualToString:@"Solid"] &&
                      [((NSPopUpButton *)style(@"width")).titleOfSelectedItem isEqualToString:@"Medium"],
                  "Style Options → Reset to Defaults");
            closeStyle();
            menuAction(programsMenu, @"IOTA (islands)");
            pick(colour, @"Colour by confirmation");
            setBox(linesBox, false);

            // ── Map Detail: Settings cuts a region out of the (made-up) build; the Map draws it ──
            auto zoomMap = [&](double factor) {
                SEL sel = NSSelectorFromString(@"zoomBy:");
                NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[mapView methodSignatureForSelector:sel]];
                inv.target = mapView;
                inv.selector = sel;
                [inv setArgument:&factor atIndex:2];
                [inv invoke];
            };
            auto mapZoom = [&]() { return [[mapView valueForKey:@"zoom"] doubleValue]; };
            auto osmShown = [&]() {
                mapImage();  // draws it
                return (bool)[[mapView valueForKey:@"osmDrawn"] boolValue];
            };
            {
                pick(proj, @"Equirectangular");
                [findButton(mapw.contentView, @"World") performClick:nil];
                run("Settings...");
                NSWindow *setw = settingsWindow();
                NSPopUpButton *region = (NSPopUpButton *)viewWithIdentifier(setw.contentView, @"settings.mapdetail.region");
                NSSegmentedControl *level = (NSSegmentedControl *)viewWithIdentifier(setw.contentView, @"settings.mapdetail.level");
                NSView *regionCards = viewWithIdentifier(setw.contentView, @"settings.mapdetail.regions");
                NSTextField *detailStatus = (NSTextField *)viewWithIdentifier(setw.contentView, @"settings.mapdetail.status");
                NSView *section = viewWithIdentifier(setw.contentView, @"settings.mapdetail");
                auto waitFor = [&](NSString *text) {
                    for (int i = 0; i < 400 && ![detailStatus.stringValue containsString:text]; ++i) pump(0.05);
                    return (bool)[detailStatus.stringValue containsString:text];
                };
                NSInteger wi = [region indexOfItemWithRepresentedObject:@"state:WI"];
                CHECK(region && wi >= 0 && [[region itemAtIndex:wi].title isEqualToString:@"Wisconsin (US)"] && level.segmentCount == 3 &&
                          [region indexOfItemWithRepresentedObject:@"country:Italy"] > wi && [labelContaining(regionCards, @"None downloaded yet.") containsString:@"None"],
                      "Map Detail: states, then countries; three levels; nothing downloaded yet");
                [region selectItemAtIndex:wi];
                level.selectedSegment = 2;  // Detailed: zoom 15, streets and buildings
                [findButton(section, @"Check Size") performClick:nil];
                CHECK(waitFor(@"Press Download") && [detailStatus.stringValue hasPrefix:@"Wisconsin, Streets and buildings (zoom 15): "] &&
                          [detailStatus.stringValue containsString:@"build of 2026-10-18"] && findButton(section, @"Download").enabled,
                      "Check Size reads the newest build's index: %s", detailStatus.stringValue.UTF8String);
                [findButton(section, @"Download") performClick:nil];
                CHECK(waitFor(@"Downloaded Wisconsin"), "Download: %s", detailStatus.stringValue.UTF8String);
                NSString *kept = [tmp stringByAppendingPathComponent:@"maps/Wisconsin z15 20261018.pmtiles"];
                CHECK([[NSFileManager defaultManager] fileExistsAtPath:kept] && labelContaining(regionCards, @"Wisconsin") != nil &&
                          labelContaining(regionCards, @"Detailed: streets and buildings") != nil,
                      "the region kept in the settings folder's maps (a card in Map Detail)");
                if (setw) {
                    openSettingsGroup(setw, @"settings.mapdetail");
                    [section scrollRectToVisible:section.bounds];
                    [setw.contentView layoutSubtreeIfNeeded];
                    CHECK(overlaps(setw.contentView) == 0, "Settings with Map Detail does not overlap (%d)", overlaps(setw.contentView));
                    snapshot(setw, "settings-map-detail");
                }
                doneWithSettings();

                // The Map: Testville's lake, park, buildings and streets; past 1,024x where the detail is.
                showBox(-89.395, 43.066, -89.372, 43.079);
                zoomMap(16);
                bool z11 = osmShown() && mapZoom() <= 1024;  // a town's worth: zoom 10 or 11 tiles
                NSColor *sea = colourAt(mapImage(), pointFor(-89.46, 43.072));  // the tile's water, outside the made-up land
                zoomMap(16);
                NSBitmapImageRep *img = mapImage();
                NSColor *lake = colourAt(img, pointFor(-89.395, 43.077)), *building = colourAt(img, pointFor(-89.37875, 43.07175)),
                        *land = colourAt(img, pointFor(-89.3735, 43.0775));
                int tileZoom = [[mapView valueForKey:@"osmZoom"] intValue];
                CHECK(z11 && osmShown() && mapZoom() > 1024 && colourGap(lake, sea) < 0.03 && colourGap(building, land) > 0.04,
                      "Map Detail drawn (zoom %.0f): the lake in the sea's colour (%.3f apart), a building apart from the land (%.3f)", mapZoom(),
                      colourGap(lake, sea), colourGap(building, land));
                // The tiles for the view, not for a box whole degrees wider (which took in hundreds of tiles and fell back to zoom 10).
                CHECK(tileZoom >= (int)std::floor(std::log2(mapZoom())) - 1, "Map Detail at %.0fx draws zoom %d tiles", mapZoom(), tileZoom);
                snapshot(mapw, "map-detail");
                [findButton(mapw.contentView, @"World") performClick:nil];
                CHECK(!osmShown(), "the whole world: the base map only");

                // Offline: no check; then Remove.
                run("Settings...");
                runItem("Offline Mode");
                [findButton(section, @"Check Size") performClick:nil];
                CHECK(waitFor(@"Offline mode is on"), "offline: Map Detail asks for nothing: %s", detailStatus.stringValue.UTF8String);
                runItem("Offline Mode");
                [findButton(regionCards, @"Remove") performClick:nil];
                CHECK(![[NSFileManager defaultManager] fileExistsAtPath:kept] && [labelContaining(regionCards, @"None downloaded yet.") containsString:@"None"] &&
                          [detailStatus.stringValue isEqualToString:@"Removed."],
                      "Remove deletes the region: %s", detailStatus.stringValue.UTF8String);
                showBox(-89.395, 43.066, -89.372, 43.079);
                CHECK(!osmShown() && mapZoom() <= 1024, "without it, the base map and 1,024x at most");
                [findButton(mapw.contentView, @"World") performClick:nil];
                doneWithSettings();
            }

            // ── Spots: Spothole and PSKReporter from fixtures written now (their times matter), and a
            // DX cluster on a loopback port that sends a login prompt and, once logged in, a spot. ──
            {
                long long now = (long long)time(nullptr);
                NSString *spotDir = [tmp stringByAppendingPathComponent:@"spotfeeds"];
                for (NSString *sub in @[ @"spothole", @"pskreporter" ])
                    [[NSFileManager defaultManager] createDirectoryAtPath:[spotDir stringByAppendingPathComponent:sub]
                                              withIntermediateDirectories:YES
                                                               attributes:nil
                                                                    error:nil];
                [[NSFileManager defaultManager] copyItemAtPath:[@(argv[2]) stringByAppendingPathComponent:@"spothole/options.json"]
                                                        toPath:[spotDir stringByAppendingPathComponent:@"spothole/options.json"]
                                                         error:nil];
                NSString *mapSpots = [NSString stringWithFormat:
                    @"[{\"id\":\"m1\",\"dx_call\":\"JA1XYZ\",\"freq\":14025000,\"mode\":\"CW\",\"time\":%lld,\"activities\":[],\"activity_refs\":[],"
                    @"\"dx_grid\":\"PM95\",\"dx_latitude\":35.6,\"dx_longitude\":139.7,\"dx_location_good\":false,\"de_call\":\"W3LPL-#\","
                    @"\"de_latitude\":39.3,\"de_longitude\":-76.6,\"comment\":\"CW 20 dB 25 WPM CQ\",\"source\":\"RBN\",\"received_time\":%lld},"
                    @"{\"id\":\"m2\",\"dx_call\":\"K9ABC\",\"freq\":7185000,\"mode\":\"SSB\",\"time\":%lld,\"activities\":[\"POTA\"],"
                    @"\"activity_refs\":[{\"id\":\"US-1234\",\"activity\":\"POTA\",\"name\":\"Test Park\",\"grid\":\"EN53xb\"}],\"dx_latitude\":43.07,"
                    @"\"dx_longitude\":-89.4,\"dx_location_good\":true,\"de_call\":\"N9XYZ\",\"source\":\"POTA\",\"received_time\":%lld},"
                    @"{\"id\":\"m3\",\"dx_call\":\"W7SOTA\",\"freq\":14062000,\"mode\":\"CW\",\"time\":%lld,\"activities\":[\"SOTA\"],"
                    @"\"activity_refs\":[{\"id\":\"W7A/AE-001\"}],\"source\":\"SOTA\",\"received_time\":%lld},"
                    @"{\"id\":\"m4\",\"dx_call\":\"VK2OLD\",\"freq\":14025000,\"mode\":\"CW\",\"time\":%lld,\"source\":\"Cluster\",\"received_time\":%lld},"
                    @"{\"id\":\"m5\",\"dx_call\":\"1A0KM\",\"freq\":7010000,\"mode\":\"CW\",\"time\":%lld,\"activities\":[],\"activity_refs\":[],"
                    @"\"dx_latitude\":41.9,\"dx_longitude\":12.43,\"dx_location_good\":true,\"de_call\":\"IK0XYZ\",\"source\":\"Cluster\",\"received_time\":%lld}]",
                    now - 300, now - 290, now - 120, now - 100, now - 60, now - 50, now - 5000, now - 4990, now - 30, now - 25];
                [mapSpots writeToFile:[spotDir stringByAppendingPathComponent:@"spothole/map-spots.json"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
                NSString *psk = [NSString stringWithFormat:
                    @"<?xml version=\"1.0\"?><receptionReports><receptionReport receiverCallsign=\"G4RCV\" receiverLocator=\"IO91wm\" "
                    @"senderCallsign=\"K9TST\" senderLocator=\"EN52\" frequency=\"14074123\" flowStartSeconds=\"%lld\" mode=\"FT8\" sNR=\"-15\" />"
                    @"</receptionReports>", now - 200];
                [psk writeToFile:[spotDir stringByAppendingPathComponent:@"pskreporter/query.xml"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
                std::string fixtures = getenv("ADIFLINT_FAKE_LOOKUP_DIR") ?: "";
                setenv("ADIFLINT_FAKE_LOOKUP_DIR", spotDir.UTF8String, 1);
                NSString *spotLog = [spotDir stringByAppendingPathComponent:@"uploads.log"];
                auto requests = [&]() {
                    return std::string(([NSString stringWithContentsOfFile:spotLog encoding:NSUTF8StringEncoding error:nil] ?: @"").UTF8String);
                };
                auto count = [](const std::string &hay, const std::string &needle) {
                    size_t n = 0;
                    for (size_t p = hay.find(needle); p != std::string::npos; p = hay.find(needle, p + 1)) ++n;
                    return n;
                };

                // The cluster: "login: ", then after the call a spot at today's time; it notes what it heard and when it closed.
                __block std::string heard;
                __block size_t scanned = 0;  // how far `heard` has been read for dx commands
                __block bool clientClosed = false;
                int lfd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
                sockaddr_in a{};
                a.sin_family = AF_INET;
                a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
                socklen_t alen = sizeof a;
                bind(lfd, (sockaddr *)&a, sizeof a);
                listen(lfd, 2);
                getsockname(lfd, (sockaddr *)&a, &alen);
                int clusterPort = ntohs(a.sin_port);
                dispatch_source_t acceptSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)lfd, 0, dispatch_get_main_queue());
                __block dispatch_source_t readSrc = nil;
                dispatch_source_set_event_handler(acceptSrc, ^{
                    int cfd = accept(lfd, nullptr, nullptr);
                    if (cfd < 0) return;
                    const char hello[] = "Welcome to the test node\r\nlogin: ";
                    write(cfd, hello, sizeof hello - 1);
                    readSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)cfd, 0, dispatch_get_main_queue());
                    dispatch_source_set_event_handler(readSrc, ^{
                        char buf[512];
                        ssize_t n = read(cfd, buf, sizeof buf);
                        if (n <= 0) {
                            clientClosed = true;
                            dispatch_source_cancel(readSrc);
                            return;
                        }
                        bool first = heard.find("\r\n") == std::string::npos;
                        heard.append(buf, (size_t)n);
                        if (first && heard.find("\r\n") != std::string::npos) {
                            time_t t = (time_t)time(nullptr);
                            struct tm tm{};
                            gmtime_r(&t, &tm);
                            char line[160];
                            snprintf(line, sizeof line, "DX de K1TTT:      7012.0  DL1ABC       up 1 JO62                       %02d%02dZ FN32\r\n",
                                     tm.tm_hour, tm.tm_min);
                            write(cfd, line, strlen(line));
                        }
                        // A spot posted ("dx 7012.0 DL1ABC CW"): echoed back as the node sends spots.
                        for (size_t e; (e = heard.find("\r\n", scanned)) != std::string::npos; scanned = e + 2) {
                            std::string got = heard.substr(scanned, e - scanned);
                            char freq[32] = "", call[32] = "", remark[64] = "";
                            if (got.rfind("dx ", 0) != 0 || sscanf(got.c_str() + 3, "%31s %31s %63[^\r]", freq, call, remark) < 2) continue;
                            time_t t = (time_t)time(nullptr);
                            struct tm tm{};
                            gmtime_r(&t, &tm);
                            char echo[200];
                            snprintf(echo, sizeof echo, "DX de K9TST:      %s  %-12s %-30s %02d%02dZ\r\n", freq, call, remark, tm.tm_hour, tm.tm_min);
                            write(cfd, echo, strlen(echo));
                        }
                    });
                    dispatch_source_set_cancel_handler(readSrc, ^{ close(cfd); });
                    dispatch_resume(readSrc);
                });
                dispatch_resume(acceptSrc);

                // Settings → Spots: the cluster on the loopback port, PSKReporter with an address.
                run("Settings...");
                NSWindow *setw = settingsWindow();
                auto setField = [&](NSString *ident, NSString *value) {
                    NSTextField *f = (NSTextField *)viewWithIdentifier(setw.contentView, ident);
                    f.stringValue = value;
                };
                CHECK(viewWithIdentifier(setw.contentView, @"settings.spots") != nil &&
                          ((NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.spothole")).state == NSControlStateValueOn &&
                          ((NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.psk")).state == NSControlStateValueOn &&
                          !viewWithIdentifier(setw.contentView, @"settings.spots.card.node.c1"),
                      "Settings has Spot Sources: Spothole and PSKReporter on at first, no DX cluster node");
                // A node, added as an account is: Add..., DX Cluster Node, its form (the known nodes offered), Add Node.
                [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.add") performClick:nil];
                pump(0.2);
                NSWindow *addSheet = setw.attachedSheet;
                NSView *addContent = addSheet.contentView;
                NSView *clusterChoice = viewWithIdentifier(addContent, @"spots.add.cluster");
                CHECK(addSheet && clusterChoice && !viewWithIdentifier(addContent, @"spots.add.clubsota"),
                      "Add Spot Source: a DX cluster node (ClubsOTA is in the list already, with its account)");
                [(NSButton *)clusterChoice performClick:nil];
                NSComboBox *nodeBox = (NSComboBox *)viewWithIdentifier(addContent, @"settings.spots.add.node");
                NSPopUpButton *insert = (NSPopUpButton *)viewWithIdentifier(addContent, @"settings.spots.add.insert");
                CHECK(nodeBox && !viewWithIdentifier(addContent, @"settings.spots.add.form").hidden && nodeBox.numberOfItems >= 15 &&
                          [insert indexOfItemWithTitle:@"CC Cluster: set/skimmer (skimmer (RBN) spots on)"] > 0,
                      "the node's form: %ld known nodes, the commands each software documents", (long)nodeBox.numberOfItems);
                [(NSButton *)viewWithIdentifier(addContent, @"settings.spots.add.save") performClick:nil];
                CHECK(setw.attachedSheet == addSheet &&
                          [((NSTextField *)viewWithIdentifier(addContent, @"settings.spots.add.problem")).stringValue hasPrefix:@"Choose a node"],
                      "no node chosen: Add Node says so");
                nodeBox.stringValue = [NSString stringWithFormat:@"127.0.0.1:%d", clusterPort];
                ((NSTextField *)viewWithIdentifier(addContent, @"settings.spots.add.nodeName")).stringValue = @"Test node";
                ((NSTextField *)viewWithIdentifier(addContent, @"settings.spots.add.login")).stringValue = @"k9tst";
                ((NSTextField *)viewWithIdentifier(addContent, @"settings.spots.add.commands")).stringValue = @"set/skimmer; sh/dx 5";
                [addSheet.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(addSheet.contentView) == 0, "Add Spot Source does not overlap");
                snapshot(addSheet, "settings-spots-add");
                [(NSButton *)viewWithIdentifier(addContent, @"settings.spots.add.save") performClick:nil];
                pump(0.3);
                NSString *iniNow = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding
                                                                error:nil];
                CHECK(!setw.attachedSheet && viewWithIdentifier(setw.contentView, @"settings.spots.card.node.c1") &&
                          ((NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.switch.c1")).state == NSControlStateValueOn &&
                          [iniNow containsString:@"spotsCluster.c1.host=127.0.0.1"] && [iniNow containsString:@"spotsCluster.c1.login=k9tst"] &&
                          viewWithIdentifier(setw.contentView, @"settings.spots.capability.cluster.spotting"),
                      "the node added, on: its card in the list, its Spots and Spotting pills");
                NSView *usedPill = viewWithIdentifier(setw.contentView, @"settings.spots.capability.cluster.spotting");
                CHECK([[usedPill valueForKey:@"title"] isEqualToString:@"Used for spotting"],
                      "the only node that takes spots is Used for spotting (%s)", ((NSString *)[usedPill valueForKey:@"title"]).UTF8String);
                openSettingsGroup(setw, @"settings.spots");
                [setw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(setw.contentView) == 0, "Spot Sources' cards do not overlap");
                snapshot(setw, "settings-spot-sources");
                // Its chevron opens its card, with its own settings in it.
                [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.chevron.node.c1") performClick:nil];
                NSString *expectedNode = [NSString stringWithFormat:@"127.0.0.1:%d", clusterPort];
                CHECK(!viewWithIdentifier(setw.contentView, @"settings.spots.body.node.c1").hidden &&
                          [((NSTextField *)viewWithIdentifier(setw.contentView, @"settings.spots.c1.nodeName")).stringValue isEqualToString:@"Test node"] &&
                          [((NSComboBox *)viewWithIdentifier(setw.contentView, @"settings.spots.c1.node")).stringValue isEqualToString:expectedNode] &&
                          ((NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.c1.post")).state == NSControlStateValueOn,
                      "a node's card opens to its own settings");
                [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.chevron.node.c1") performClick:nil];
                {  // A second node, moved to the top (as dragging does): it is Used for spotting; then removed.
                    [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.add") performClick:nil];
                    pump(0.2);
                    NSWindow *sheet2 = setw.attachedSheet;
                    [(NSButton *)viewWithIdentifier(sheet2.contentView, @"spots.add.cluster") performClick:nil];
                    NSComboBox *box2 = (NSComboBox *)viewWithIdentifier(sheet2.contentView, @"settings.spots.add.node");
                    NSInteger iz = [box2 indexOfItemWithObjectValue:@"cluster.iz3mez.it:8000"];
                    [box2 selectItemAtIndex:iz];
                    [[NSNotificationCenter defaultCenter] postNotificationName:NSComboBoxSelectionDidChangeNotification object:box2];  // as a click does
                    bool readOnly = iz >= 0 && ((NSButton *)viewWithIdentifier(sheet2.contentView, @"settings.spots.add.post")).state == NSControlStateValueOff;
                    box2.stringValue = @"127.0.0.1:1";
                    ((NSTextField *)viewWithIdentifier(sheet2.contentView, @"settings.spots.add.login")).stringValue = @"k9tst";
                    ((NSButton *)viewWithIdentifier(sheet2.contentView, @"settings.spots.add.post")).state = NSControlStateValueOn;
                    [(NSButton *)viewWithIdentifier(sheet2.contentView, @"settings.spots.add.save") performClick:nil];
                    pump(0.3);
                    NSView *c2 = viewWithIdentifier(setw.contentView, @"settings.spots.card.node.c2");
                    NSView *grip2 = nil;
                    NSMutableArray *imgs = [NSMutableArray array];
                    collect(c2, NSImageView.class, imgs);
                    for (NSView *v in imgs)
                        if ([NSStringFromClass(v.class) isEqualToString:@"ADIFCardGrip"]) grip2 = v;
                    if (grip2) [grip2 performSelector:@selector(moveToTop:) withObject:nil];
                    pump(0.3);
                    NSString *ini2 = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding
                                                                  error:nil];
                    NSString *p1 = [viewWithIdentifier(setw.contentView, @"settings.spots.capability.cluster.spotting") valueForKey:@"title"],
                             *p2 = [viewWithIdentifier(setw.contentView, @"node.c2.spotting") valueForKey:@"title"];
                    NSStackView *cards = (NSStackView *)viewWithIdentifier(setw.contentView, @"settings.spots.cards");
                    CHECK(readOnly && c2 && grip2 && cards.arrangedSubviews.firstObject.identifier &&
                              [cards.arrangedSubviews.firstObject.identifier isEqualToString:@"settings.spots.card.node.c2"] &&
                              [ini2 containsString:@"spotsOrder=node.c2,"] && [ini2 containsString:@"spotsClusterIds=c2,c1"] &&
                              [p2 isEqualToString:@"Used for spotting"] && [p1 isEqualToString:@"Spotting"],
                          "a node from the list that wants a password isn't posted to at first (%d); moved to the top, a node is Used "
                          "for spotting (%s / %s)",
                          readOnly, p2.UTF8String, p1.UTF8String);
                    [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.c2.remove") performClick:nil];
                    pump(0.3);
                    CHECK(!viewWithIdentifier(setw.contentView, @"settings.spots.card.node.c2") &&
                              [[viewWithIdentifier(setw.contentView, @"settings.spots.capability.cluster.spotting") valueForKey:@"title"]
                                  isEqualToString:@"Used for spotting"],
                          "removed: the first node is Used for spotting again");
                }
                setField(@"settings.spots.email", @"test@example.org");
                setField(@"settings.spots.pskCall", @"k9tst");  // PSKReporter's callsign (no Your Station callsign here)
                [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.save") performClick:nil];
                [setw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(setw.contentView) == 0, "Settings with Spots does not overlap");
                doneWithSettings();
                CHECK(requests().empty(), "nothing is fetched before the Spots layer shows");

                // Live: the spots layer shows (its first time, with the spots' list and the countries worked, no squares);
                // the three feeds start. The menu's Live Map... is the way in.
                [mapw makeKeyAndOrderFront:nil];
                NSSegmentedControl *liveSwitch = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.workflow");
                run("Live Map...");
                CHECK(liveSwitch.selectedSegment == 1, "Live Map... opens the Map in Live (%ld)", (long)liveSwitch.selectedSegment);
                CHECK(mapBox(@"show", @"spots").state == NSControlStateValueOn && mapBox(@"show", @"grid").state == NSControlStateValueOff &&
                          mapBox(@"show", @"countries").state == NSControlStateValueOn && shown(@"map.group.spots") &&
                          ((NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind")).selectedSegment == 3,
                      "Live, the first time: the spots and their list, the countries worked, no squares");
                {  // Live's find: a grid is zoomed to and outlined; a call is placed (no callbook here: by its spot or country) and marked
                    NSView *foundMap = nil;
                    std::function<void(NSView *)> seek = [&](NSView *v) {
                        if ([NSStringFromClass(v.class) isEqualToString:@"ADIFMapView"]) foundMap = v;
                        for (NSView *sub in v.subviews)
                            if (!foundMap) seek(sub);
                    };
                    seek(mapw.contentView);
                    NSSearchField *find = (NSSearchField *)viewWithIdentifier(mapw.contentView, @"map.find");
                    double before = [[foundMap valueForKey:@"zoom"] doubleValue];
                    find.stringValue = @"FN31";
                    [find sendAction:find.action to:find.target];
                    pump(0.2);
                    bool gridMarked = [[foundMap valueForKey:@"hasFound"] boolValue] && [[foundMap valueForKey:@"zoom"] doubleValue] > before;
                    find.stringValue = @"FN31PR61";
                    [find sendAction:find.action to:find.target];
                    pump(0.2);
                    bool grid8 = [[foundMap valueForKey:@"hasFound"] boolValue] && [[foundMap valueForKey:@"zoom"] doubleValue] > before * 100;
                                        find.stringValue = @"1A0KM";
                    [find sendAction:find.action to:find.target];
                    pump(0.6);
                    NSTextField *hover = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.hover");
                    bool callMarked = [[foundMap valueForKey:@"hasFound"] boolValue] && [[foundMap valueForKey:@"zoom"] doubleValue] >= 6;
                    if (SEL clear = NSSelectorFromString(@"clearFound"); [foundMap respondsToSelector:clear])  // returns nothing: called as such
                        ((void (*)(id, SEL))[foundMap methodForSelector:clear])(foundMap, clear);
                    find.stringValue = @"";
                    CHECK(foundMap && gridMarked && grid8 && callMarked, "Live's find: FN31 zoomed to and outlined (%d), FN31PR61 closer (%d); 1A0KM placed and marked (%d) (%s)", gridMarked, grid8,
                          callMarked, hover.stringValue.UTF8String);
                }
                auto popoverView = [&](NSString *ident) -> NSView * {
                    for (NSWindow *w in NSApp.windows)
                        if (NSView *v = viewWithIdentifier(w.contentView, ident)) return v;
                    return nil;
                };
                [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.open") performClick:nil];
                pump(0.2);
                NSTextField *spotStatus = (NSTextField *)popoverView(@"map.spots.status");
                for (int k = 0; k < 40 && ![spotStatus.stringValue hasPrefix:@"5 stations on the map"]; ++k) pump(0.1);
                std::string req = requests();
                CHECK([spotStatus.stringValue hasPrefix:@"5 stations on the map, from 6 spots."] &&
                          [spotStatus.stringValue containsString:@"DX cluster: connected to 127.0.0.1"] &&
                          [spotStatus.stringValue containsString:@"as K9TST"] && [spotStatus.stringValue containsString:@"PSKReporter: 1 report of K9TST"],
                      "the feeds' spots on the map: an RBN, a POTA and a DX spot from Spothole, the cluster's, PSKReporter's; SOTA dropped, "
                      "the old one filtered (%s)",
                      spotStatus.stringValue.UTF8String);
                CHECK(count(req, "SPOTHOLE https://spothole.app/api/v3/spots?activity=") == 1 && req.find("NO_ACTIVITY") != std::string::npos &&
                          req.find("POTA") != std::string::npos && req.find("SOTA") == std::string::npos &&
                          req.find("allow_qrt=false&limit=1000&max_age=86400") != std::string::npos,
                      "Spothole asked once, for the programs and plain DX, never SOTA: %s", req.c_str());
                CHECK(count(req, "PSKREPORTER https://retrieve.pskreporter.info/query?callsign=K9TST&flowStartSeconds=-3600&rronly=1"
                                 "&rptlimit=1000&appcontact=test%40example.org") == 1,
                      "PSKReporter asked once, for the callsign on either side, with the address given");
                CHECK(heard == "K9TST\r\nset/skimmer\r\nsh/dx 5\r\n", "the cluster heard the login and the commands: '%s'", heard.c_str());
                [mapw.contentView layoutSubtreeIfNeeded];
                if (NSView *pv = popoverView(@"map.spots")) {
                    CHECK(overlaps(pv.window.contentView) == 0, "the Spots popover does not overlap");
                    snapshot(pv.window, "map-spots-popover");
                }

                // The popover's filters: a source unticked, a program chosen.
                NSButton *fromSpothole = (NSButton *)popoverView(@"map.spots.source.0");
                setBox(fromSpothole, false);
                CHECK([spotStatus.stringValue hasPrefix:@"2 stations on the map"], "Spothole's spots hidden: %s", spotStatus.stringValue.UTF8String);
                setBox(fromSpothole, true);
                NSPopUpButton *programPop = (NSPopUpButton *)popoverView(@"map.spots.program");
                [programPop selectItemWithTitle:@"POTA"];
                [programPop sendAction:programPop.action to:programPop.target];
                CHECK([spotStatus.stringValue hasPrefix:@"1 station on the map"], "only POTA spots: %s", spotStatus.stringValue.UTF8String);
                [programPop selectItemWithTitle:@"Plain DX spots"];
                [programPop sendAction:programPop.action to:programPop.target];
                CHECK([spotStatus.stringValue hasPrefix:@"4 stations on the map"], "only plain DX spots: %s", spotStatus.stringValue.UTF8String);
                [programPop selectItemAtIndex:0];
                [programPop sendAction:programPop.action to:programPop.target];
                for (NSWindow *w in [NSApp.windows copy])
                    if (viewWithIdentifier(w.contentView, @"map.spots")) [w orderOut:nil];

                // A click on the cluster's spot (JO62, Berlin) describes it; Use in New QSO fills New QSO.
                [findButton(mapw.contentView, @"World") performClick:nil];
                pump(0.1);
                NSPoint berlin = pointFor(13.0, 52.5);
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, berlin, 1)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, berlin, 1)];
                NSString *described = labelContaining(mapw.contentView, @"DL1ABC on 7012 kHz");
                NSButton *useSpot = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.use");
                CHECK([described containsString:@"by K1TTT (DX cluster); not in this log."] && !useSpot.hidden,
                      "a spot clicked: %s", described.UTF8String);
                {  // Its information in the order you work it: what to tune, why, then the details, the source last but Heard by
                    // (the rows a spot has: DL1ABC's country isn't in the test country file, nor its mode in the spot)
                    std::string info = ((NSString *)[mapView performSelector:@selector(infoText)]).UTF8String;
                    size_t last = 0, found = 0;
                    bool inOrder = true;
                    for (const char *label : {"Frequency: ", "Mode: ", "Band: ", "For this log: ", "Reference: ", "Name: ", "Spotted: ", "Comment: ", "Signal report: ",
                                              "Distance: ", "In this log: ", "Grid: ", "Country: ", "Position: ", "Source: ", "Heard by: "})
                        if (size_t at = info.find(std::string("\n") + label); at != std::string::npos) inOrder &= at > last, last = at, ++found;
                    CHECK(inOrder && found >= 8 && info.find("\nFrequency: ") < info.find("\nSpotted: ") && info.find("\nDistance: ") < info.find("\nSource: "),
                          "the spot's information in operating order: %s", [@(info.c_str()) stringByReplacingOccurrencesOfString:@"\n" withString:@" | "].UTF8String);
                }
                {  // Under the pointer, its ring turns: two long dashes, as large as the spot's own ring; away from it, gone
                    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, berlin, 0)];
                    pump(0.1);
                    NSView *ringsView = viewWithIdentifier(mapView, @"map.hoverRings");
                    NSArray<CALayer *> *rings = ringsView.layer.sublayers;
                    CAShapeLayer *ring = (CAShapeLayer *)rings.firstObject;
                    bool shown = rings.count == 1 && !ring.hidden;
                    CABasicAnimation *turn = (CABasicAnimation *)[ring animationForKey:@"turn"];
                    bool reduced = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
                    bool turning = reduced || (turn && [turn.toValue doubleValue] > 0);
                    double circumference = shown ? M_PI * CGRectGetWidth(CGPathGetBoundingBox(ring.path)) : 0;
                    bool dashed = shown && ring.lineDashPattern.count == 2 && [ring.lineDashPattern.firstObject doubleValue] > circumference / 4;
                    bool own = shown && CGRectGetWidth(CGPathGetBoundingBox(ring.path)) <= 13;  // a spot's ring, 12 points across, no larger
                    [mapView mouseExited:mouse(NSEventTypeMouseMoved, berlin, 0)];
                    pump(0.1);
                    CHECK(ringsView && shown && turning && dashed && own && ring.hidden,
                          "a spot under the pointer: its own ring in two long dashes, turning (%d %d %d %d); away, gone", shown, turning, dashed, own);
                }
                if (mapw) snapshot(mapw, "map-spots");
                // The list beside the map, of spots: each station spotted in view, with its frequency, mode and age;
                // a row chooses the spot as a click on it does.
                {
                    NSSegmentedControl *kind = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
                    NSTableView *rowsTable = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
                    NSTextField *title = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.list.title");
                    kind.selectedSegment = 3;
                    [kind sendAction:kind.action to:kind.target];
                    NSInteger rows = [rowsTable.dataSource numberOfRowsInTableView:rowsTable], dl = -1;
                    for (NSInteger r = 0; r < rows; ++r)
                        if ([cell(rowsTable, r, @"call") isEqualToString:@"DL1ABC"]) dl = r;
                    CHECK(rows >= 3 && [title.stringValue hasPrefix:@"Spots in View ("] && dl >= 0 && [cell(rowsTable, dl, @"khz") isEqualToString:@"7012"] &&
                              rowsTable.selectedRow == dl,
                          "Spots: the stations spotted in view (%s), DL1ABC on 7012 kHz chosen as on the map (row %ld)", title.stringValue.UTF8String, (long)dl);
                    [rowsTable deselectAll:nil];
                    if (dl >= 0) [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)dl] byExtendingSelection:NO];
                    CHECK([labelContaining(mapw.contentView, @"DL1ABC on 7012 kHz") length] && !useSpot.hidden, "a spot's row chooses the spot");
                    [mapw.contentView layoutSubtreeIfNeeded];
                    NSScrollView *listScroll = rowsTable.enclosingScrollView;
                    CHECK(NSMaxX([rowsTable rectOfColumn:rowsTable.numberOfColumns - 1]) <= NSWidth(listScroll.contentView.bounds) + 0.5,
                          "the spots' columns fit the panel (%.0f of %.0f)", NSMaxX([rowsTable rectOfColumn:rowsTable.numberOfColumns - 1]),
                          NSWidth(listScroll.contentView.bounds));
                    snapshot(mapw, "map-list-spots");
                    // A POTA activator's spot (K9ABC, from Spothole): POTA's tree as its mark in the list, and on the map
                    // the park badge with the spot's ring round it (its pale disc beside the tree), found to its ring.
                    NSInteger k9 = -1;
                    for (NSInteger r = 0; r < rows; ++r)
                        if ([cell(rowsTable, r, @"call") isEqualToString:@"K9ABC"]) k9 = r;
                    auto markOf = [&](NSInteger r) {
                        NSTextField *m = (NSTextField *)[rowsTable.delegate tableView:rowsTable viewForTableColumn:[rowsTable tableColumnWithIdentifier:@"mark"]
                                                                                 row:r];
                        return m.attributedStringValue;
                    };
                    CHECK(k9 >= 0 && dl >= 0 && markOf(k9).containsAttachments && !markOf(dl).containsAttachments,
                          "a POTA spot's row has POTA's tree, a plain spot's a dot");
                    // Colour by applies to spots: by confirmation, what each means for the log (1A0KM on 40m: the SMOM
                    // worked only on 20m, a new band; DL1ABC: an entity the test country data doesn't know, grey); by band
                    // and by mode, their own.
                    NSInteger sm = -1;
                    for (NSInteger r = 0; r < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++r)
                        if ([cell(rowsTable, r, @"call") isEqualToString:@"1A0KM"]) sm = r;
                    auto markColour = [&](NSInteger r) {
                        NSTextField *m = (NSTextField *)[rowsTable.delegate tableView:rowsTable viewForTableColumn:[rowsTable tableColumnWithIdentifier:@"mark"]
                                                                                 row:r];
                        return [m.textColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
                    };
                    pick(colour, @"Colour by confirmation");
                    [kind sendAction:kind.action to:kind.target];
                    NSColor *smNeed = markColour(sm), *dlNeed = markColour(dl);
                    {  // POTA activators' spots by their park: the legend has a park not hunted and one hunted (VoiceOver's actions name them)
                        [mapView display];
                        NSMutableArray *names = [NSMutableArray array];
                        for (NSAccessibilityCustomAction *a in mapView.accessibilityCustomActions) [names addObject:a.name];
                        NSString *all = [names componentsJoinedByString:@" | "];
                        CHECK([all containsString:@"POTA activators: a park you haven't hunted"] && [all containsString:@"POTA activators: a park you've hunted"],
                              "the legend: POTA activators by their park (%s)", all.UTF8String);
                    }
                    pick(colour, @"Colour by band");
                    [kind sendAction:kind.action to:kind.target];
                    NSColor *smBand = markColour(sm);
                    pick(colour, @"Colour by mode");
                    [kind sendAction:kind.action to:kind.target];
                    NSColor *smMode = markColour(sm);
                    CHECK(sm >= 0 && ![smNeed isEqual:dlNeed] && ![smNeed isEqual:smBand] && ![smBand isEqual:smMode],
                          "spots follow Colour by: what they mean for the log, their band, their mode");
                    pick(colour, @"Colour by confirmation");
                    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, pointFor(12.43, 41.9), 1)];
                    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, pointFor(12.43, 41.9), 1)];
                    std::string smInfo = ((NSString *)[mapView performSelector:@selector(infoText)]).UTF8String;
                    CHECK(smInfo.find("For this log: new band for Sov Mil Order of Malta (40m)") != std::string::npos,
                          "the spot says what it means for the log: %s", smInfo.c_str());
                    {  // JA1XYZ's spot gives no grid and no good place: at its country's centre, its distance rough; 1A0KM's place is good
                        NSInteger ja = -1;
                        for (NSInteger r = 0; r < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++r)
                            if ([cell(rowsTable, r, @"call") isEqualToString:@"JA1XYZ"]) ja = r;
                        CHECK(ja >= 0 && [cell(rowsTable, ja, @"distance") hasPrefix:@"\u2248 "] && ![cell(rowsTable, sm, @"distance") hasPrefix:@"\u2248"],
                              "a spot at its country's centre: a rough distance (%s), one with a good place not (%s)",
                              ja >= 0 ? cell(rowsTable, ja, @"distance").UTF8String : "", cell(rowsTable, sm, @"distance").UTF8String);
                    }
                    // The status bar: the contact (the station's DXCC entity's bands and modes, and your QSOs with the call), and
                    // the situation (today, the spots most wanted as links, the bands on the air, the sun at home).
                    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(12.43, 41.9), 0)];
                    NSTextField *slots = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.slots");
                    CHECK(!slots.hidden && [slots.stringValue hasPrefix:@"Sov Mil Order of Malta:"] && [slots.stringValue containsString:@" 20 "] &&
                              [slots.stringValue containsString:@"1A0KM not in this log"],
                          "the contact: the spotted station's entity, its bands and modes, the call not in the log (%s)", slots.stringValue.UTF8String);
                    NSButton *wantedLink = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.wanted.0");
                    NSString *air = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.air")).stringValue;
                    NSString *today = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.today")).stringValue;
                    NSString *bands = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.bands.line")).stringValue;
                    CHECK(wantedLink && [wantedLink.attributedTitle.string isEqualToString:@"1A0KM 40m new band"] && ![air containsString:@"On the air: "] &&
                              [air containsString:@"Sun at EN52WA: "] && [today hasPrefix:@"Today (UTC): "] && shown(@"map.bands.section") &&
                              [bands rangeOfString:@" spotted"].location != NSNotFound && viewWithIdentifier(mapw.contentView, @"map.band.40m"),
                          "the situation: %s; %s; %s; band conditions: %s", wantedLink.attributedTitle.string.UTF8String, today.UTF8String, air.UTF8String,
                          bands.UTF8String);
                    {  // A band's name in Band conditions sets the band filter, and clears it again.
                        NSButton *forty = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.band.40m");
                        NSPopUpButton *bandMenu = findPopupWith(mapw.contentView, @"All bands");
                        [forty performClick:nil];
                        NSString *chosenBand = bandMenu.titleOfSelectedItem;
                        bool focused = [((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.bands.line")).stringValue hasPrefix:@"40m: "];
                        NSString *bandHeading = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.bands.caption")).stringValue;
                        NSString *fewer = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.scope")).stringValue;
                        [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.band.40m") performClick:nil];
                        NSString *allHeading = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.bands.caption")).stringValue;
                        CHECK([chosenBand isEqualToString:@"40m"] && focused && bandMenu.indexOfSelectedItem == 0,
                              "Band conditions: 40m chosen sets the band filter and its line (%s), again clears it", chosenBand.UTF8String);
                        CHECK([bandHeading isEqualToString:@"Band conditions: every band, 40m in focus"] && [allHeading isEqualToString:@"Band conditions"] &&
                                  [fewer rangeOfString:@" of "].location != NSNotFound && [fewer containsString:@"stations on the map"],
                              "the band filter: Band conditions says it shows every band (%s, then %s); the toolbar says how many the filters keep (%s)",
                              bandHeading.UTF8String, allHeading.UTF8String, fewer.UTF8String);
                    }
                    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, berlin, 1)];
                    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, berlin, 1)];
                    [wantedLink performClick:nil];
                    std::string chosenInfo = ((NSString *)[mapView performSelector:@selector(infoText)]).UTF8String;
                    CHECK(chosenInfo.find("1A0KM\n") == 0, "a wanted spot's link chooses it on the map: %s", chosenInfo.c_str());
                    snapshot(mapw, "map-status");
                    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, berlin, 1)];  // DL1ABC again, for Use in New QSO below
                    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, berlin, 1)];
                    kind.selectedSegment = 2;
                    [kind sendAction:kind.action to:kind.target];
                    showBox(-90.2, 42.6, -88.6, 43.5);
                    NSPoint madison = pointFor(-89.4, 43.07);
                    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, NSMakePoint(madison.x - 60, madison.y - 60), 0)];
                    NSColor *disc = colourAt(mapImage(), NSMakePoint(madison.x + 0.5 * 6.5, madison.y + 0.5 * 6.5));
                    [mapView mouseMoved:mouse(NSEventTypeMouseMoved, NSMakePoint(madison.x + 9.5, madison.y), 0)];
                    NSString *onRing = hoverText();  // what the pointer is on, in the footer
                    CHECK(disc.redComponent > 0.8 && disc.redComponent - disc.blueComponent > 0.06 && [onRing containsString:@"K9ABC on 7185 kHz"],
                          "a POTA spot on the map: the park badge (%.2f %.2f %.2f), found at its ring: %s", disc.redComponent, disc.greenComponent,
                          disc.blueComponent, onRing.UTF8String);
                    snapshot(mapw, "map-pota-spot");
                    [findButton(mapw.contentView, @"World") performClick:nil];
                }
                [useSpot performClick:nil];
                pump(0.3);
                NSWindow *qwSpot = qsoWindow();
                CHECK(qwSpot && [qsoControl(qwSpot, @"CALL").stringValue isEqualToString:@"DL1ABC"] &&
                          [qsoControl(qwSpot, @"FREQ").stringValue isEqualToString:@"7.012"] && !qsoControl(qwSpot, @"SIG"),
                      "the spot in New QSO, with no program rows for a plain DX spot");
                if (qwSpot) {
                    qsoControl(qwSpot, @"CALL").stringValue = @"";
                    [findButton(panelView(qwSpot), @"Close") performClick:nil];  // docked (the console open): its frame closed
                }

                // Spots... and Refresh sit in the Markers row; Refresh works while spots show.
                NSView *spotsOpen = viewWithIdentifier(mapw.contentView, @"map.spots.open");
                NSButton *refreshButton = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.refresh");
                NSView *moreFiltersView = viewWithIdentifier(mapw.contentView, @"map.filter.more");
                CHECK(spotsOpen && refreshButton && refreshButton.enabled && spotsOpen.superview == refreshButton.superview &&
                          spotsOpen.superview != moreFiltersView.superview && [refreshButton.accessibilityLabel isEqualToString:@"Refresh Spots"],
                      "Spots... and Refresh in the Markers row, Refresh on while spots show");
                // The station that heard a spot: an RBN skimmer near Baltimore, its own marker; clicked, it says what it heard.
                NSPoint skimmer = pointFor(-76.6, 39.3);
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, skimmer, 1)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, skimmer, 1)];
                NSString *spotterText = labelContaining(mapw.contentView, @"W3LPL-#, a spotter");
                CHECK([spotterText containsString:@"heard 1 station: JA1XYZ 20m."] && [spotterText containsString:@"A Reverse Beacon Network skimmer."] &&
                          useSpot.hidden,
                      "a spotter clicked: %s", spotterText.UTF8String);
                // PSKReporter: your signal is the spot; G4RCV (London), which heard it, is a spotter.
                auto infoText = [&]() { return std::string(((NSString *)[mapView performSelector:@selector(infoText)]).UTF8String); };
                NSPoint london = pointFor(-0.1, 51.5);
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, london, 1)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, london, 1)];
                NSString *heardYou = labelContaining(mapw.contentView, @"G4RCV, a spotter: heard 1 station: K9TST 20m.");
                std::string box = infoText();
                CHECK(heardYou && box.find("G4RCV\n") == 0 && box.find("Grid: IO91wm") != std::string::npos &&
                          box.find("Position: 51.52\u00B0 N, 0.13\u00B0 W (from its grid)") != std::string::npos &&
                          box.find("Heard: K9TST 20m FT8   -15 dB") != std::string::npos,
                      "a station that heard your signal, and its information box: %s", box.c_str());
                // A skimmer's spot gives its signal report.
                NSPoint tokyo = pointFor(139.7, 35.6);
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, tokyo, 1)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, tokyo, 1)];
                NSString *skimmed = labelContaining(mapw.contentView, @"JA1XYZ on 14025 kHz CW");
                CHECK([skimmed containsString:@"by W3LPL-# (Spothole)"] && [skimmed containsString:@"Signal report +20 dB."], "a skimmer's spot: %s",
                      skimmed.UTF8String);
                box = infoText();
                CHECK(box.find("JA1XYZ\nFrequency: 14025 kHz\nMode: CW\nBand: 20m\nSpotted: ") == 0 &&
                          box.find("Source: Spothole (RBN)") != std::string::npos && box.find("Location:") == std::string::npos &&
                          box.find("Signal report: +20 dB") != std::string::npos && box.find("Position: 35.60\u00B0 N, 139.70\u00B0 E (from the spot)") != std::string::npos &&
                          box.find("Distance: ") != std::string::npos && box.find("In this log: not in this log") != std::string::npos &&
                          box.find("Comment: CW 20 dB 25 WPM CQ") != std::string::npos && box.find("Heard by: W3LPL-#   +20 dB") != std::string::npos,
                      "a spot's information box: %s", box.c_str());
                if (mapw) snapshot(mapw, "map-spot-info");
                NSPoint ocean = pointFor(-40, -40);  // the South Atlantic: nothing there
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, ocean, 1)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, ocean, 1)];
                CHECK(infoText().empty(), "clicking elsewhere closes the information box");
                // Refresh keeps to the feeds' limits: Spothole asked under a minute ago, PSKReporter under five; the cluster is live.
                [refreshButton performClick:nil];
                pump(0.3);
                NSString *refreshed = labelContaining(mapw.contentView, @"Spothole: asked");
                req = requests();
                CHECK([refreshed containsString:@"Spothole: asked less than a minute ago."] &&
                          [refreshed containsString:@"DX cluster: connected to Test node; spots arrive as the node sends them."] &&
                          [refreshed containsString:@"PSKReporter: asked at most once in 5 minutes; next at "] && count(req, "SPOTHOLE ") == 1 &&
                          count(req, "PSKREPORTER ") == 1,
                      "Refresh keeps to the feeds' limits: %s", refreshed.UTF8String);
                // Style Options → Spots: spotters hidden take their markers away; label details are kept.
                CHECK(stylePick(@"spotters", @"Hidden") && styleSet(@"spotFreq", true) && styleSet(@"spotFade", false) && style(@"spotMode") &&
                          style(@"spotAge") && style(@"spotSnr"),
                      "Style Options has Spots: spotters, the label's details, fading");
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, skimmer, 1)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, skimmer, 1)];
                CHECK(!labelContaining(mapw.contentView, @"W3LPL-#, a spotter"), "spotters hidden: no spotter under the pointer");
                CHECK(stylePick(@"spotters", @"Faint grey") && stylePick(@"spotLines", @"Faint grey") &&
                          stylePick(@"spotLines", @"Faint, in the spot's colour"),
                      "spotters faint grey; the spotters' lines faint grey or faint");
                CHECK(stylePick(@"spotters", @"Markers and calls"), "spotters with their calls");
                if (mapw) snapshot(mapw, "map-spotters");
                if (NSView *sp = stylePanel()) {
                    CHECK(overlaps(sp) == 0, "Style Options with Spots: no overlaps (%d)", overlaps(sp));
                    snapshotView(viewWithIdentifier(windowIdentified(@"map.style.window").contentView, @"map.style.pane"), "map-style-spots");
                }
                {
                    NSString *ini = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"]
                                                              encoding:NSUTF8StringEncoding
                                                                 error:nil];
                    CHECK([ini containsString:@"mapSpotLabelFreq=1"] && [ini containsString:@"mapSpotFade=0"] &&
                              [ini containsString:@"mapSpotterStyle=3"] && [ini containsString:@"mapSpotLineStyle=1"],
                          "the spot style is kept");
                }
                stylePick(@"spotters", @"Markers"), stylePick(@"spotLines", @"In the spot's colour"), styleSet(@"spotFreq", false),
                    styleSet(@"spotFade", true);
                // Settings → Spots: PSKReporter around the grid square; switching doesn't ask again within five minutes.
                run("Settings...");
                openSettingsGroup(setw, @"settings.spots");  // its status line, in Settings' own window
                {  // PSKReporter's card, open
                    NSView *pskBody = viewWithIdentifier(setw.contentView, @"settings.spots.body.psk");
                    if (pskBody.hidden) [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.chevron.psk") performClick:nil];
                }
                NSPopUpButton *pskQuery = (NSPopUpButton *)viewWithIdentifier(setw.contentView, @"settings.spots.pskQuery");
                CHECK(pskQuery.numberOfItems == 4, "Settings offers PSKReporter by callsign, around the grid square, the ARRL section's region or the state");
                [pskQuery selectItemAtIndex:1];
                [pskQuery sendAction:pskQuery.action to:pskQuery.target];
                pump(0.5);
                NSString *pskSaid = labelContaining(setw.contentView, @"asked at most once");
                CHECK([pskSaid containsString:@"PSKReporter: asked at most once in 5 minutes; next at "] && count(requests(), "PSKREPORTER ") == 1,
                      "around the grid: no new question within five minutes (%s)", pskSaid.UTF8String);
                [pskQuery selectItemAtIndex:0];
                [pskQuery sendAction:pskQuery.action to:pskQuery.target];
                // Another callsign to ask PSKReporter about; kept, and still no question within five minutes.
                NSTextField *pskCall = (NSTextField *)viewWithIdentifier(setw.contentView, @"settings.spots.pskCall");
                pskCall.stringValue = @"k1abc";
                [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.save") performClick:nil];
                pump(0.3);
                {
                    NSString *ini = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"]
                                                              encoding:NSUTF8StringEncoding
                                                                 error:nil];
                    CHECK([ini containsString:@"spotsPskCall=K1ABC"] && count(requests(), "PSKREPORTER ") == 1,
                          "PSKReporter's callsign kept (upper case); no new question within five minutes");
                }
                pskCall.stringValue = @"K9TST";
                [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.save") performClick:nil];
                doneWithSettings();
                // Night Mode: every ADIF Lint window dark and through the red filter, the Map in its Night palette; off again.
                run("Night Mode");
                auto nightOn = [](NSWindow *w) {
                    return w && [w.appearance.name isEqualToString:NSAppearanceNameDarkAqua] && w.contentView.contentFilters.count == 1 &&
                           w.contentView.layerUsesCoreImageFilters;
                };
                NSView *stylew = stylePanel();
                NSControl *palettePick = style(@"palette");
                CHECK(nightOn(mapw) && nightOn(setw) && stylew && nightOn(styleWindow()) && palettePick && !palettePick.enabled,
                      "Night Mode: the Map, Settings and Map Style red on black; the palette set by it");
                [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.open") performClick:nil];
                pump(0.2);
                NSView *spotsContent = popoverView(@"map.spots");
                CHECK(spotsContent && spotsContent.contentFilters.count == 1, "Night Mode: the Spots popover too");
                {  // the styles' Info popover too: every popover is hosted by the theme, none opts in on its own
                    NSPopUpButton *styleActions = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.operatingStyle.menu");
                    [styleActions.menu.delegate menuNeedsUpdate:styleActions.menu];
                    NSInteger at = [styleActions.menu indexOfItemWithTitle:@"Info..."];
                    if (at > 0) [styleActions.menu performActionForItemAtIndex:at];
                    pump(0.2);
                    NSView *infoContent = popoverView(@"map.operatingStyle.info");
                    CHECK(infoContent && infoContent.contentFilters.count == 1, "Night Mode: the styles' Info popover too");
                    for (NSWindow *w in [NSApp.windows copy])
                        if (viewWithIdentifier(w.contentView, @"map.operatingStyle.info")) [w orderOut:nil];
                }
                for (NSWindow *w in [NSApp.windows copy])
                    if (viewWithIdentifier(w.contentView, @"map.spots")) [w orderOut:nil];
                if (mapw) snapshot(mapw, "map-night");
                run("Night Mode");
                CHECK(mapw.contentView.contentFilters.count == 0 && !mapw.appearance && style(@"palette").enabled,
                      "Night Mode off: the windows as they were (filters %lu, appearance %s, palette %d)", (unsigned long)mapw.contentView.contentFilters.count,
                      mapw.appearance.name.UTF8String ?: "none", (int)style(@"palette").enabled);
                for (NSWindow *w in NSApp.windows)
                    if ([w.identifier isEqualToString:@"map.style"]) [w orderOut:nil];
                for (NSWindow *w in NSApp.windows)
                    if ([w.identifier isEqualToString:@"map.style"]) [w orderOut:nil];

                // More Filters' Spots. Who hears one station: DL1ABC (the cluster's spot), with K1TTT, which heard it.
                [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.more") performClick:nil];
                pump(0.2);
                NSButton *onlyBox = (NSButton *)popoverView(@"map.spots.only");
                NSTextField *onlyCall = (NSTextField *)popoverView(@"map.spots.onlyCall");
                CHECK(onlyBox && onlyCall && [onlyBox isDescendantOf:popoverView(@"map.filters")] && !viewWithIdentifier(mapw.contentView, @"map.spots.only") &&
                          onlyBox.state == NSControlStateValueOff && [onlyBox.title isEqualToString:@"Show who hears"],
                      "Who hears, in More Filters' Spots (no longer in the sidebar), off at first");
                onlyCall.stringValue = @"dl1abc";
                [onlyCall sendAction:onlyCall.action to:onlyCall.target];
                [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.open") performClick:nil];
                pump(0.2);
                spotStatus = (NSTextField *)popoverView(@"map.spots.status");
                CHECK(onlyBox.state == NSControlStateValueOn && [onlyCall.stringValue isEqualToString:@"DL1ABC"] &&
                          [spotStatus.stringValue hasPrefix:@"1 station on the map"],
                      "a callsign typed: who hears it (%s)", spotStatus.stringValue.UTF8String);
                {  // The markers are the stations that heard it: each said as "heard DL1ABC", never as a spot made by DL1ABC.
                    NSTableView *listTable = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
                    NSSegmentedControl *listKind = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
                    NSInteger kindWas = listKind.selectedSegment;
                    listKind.selectedSegment = 3;  // Spots
                    [listKind sendAction:listKind.action to:listKind.target];
                    pump(0.2);
                    std::string cells;
                    bool heardSaid = false, spottedBy = false;
                    for (NSInteger r = 0; listTable && r < [listTable.dataSource numberOfRowsInTableView:listTable]; ++r)
                        for (NSTableColumn *col in listTable.tableColumns) {
                            NSString *t = cell(listTable, r, col.identifier);
                            heardSaid |= [t isEqualToString:@"heard DL1ABC"];
                            spottedBy |= [col.identifier isEqualToString:@"spotter"] && [t isEqualToString:@"DL1ABC"];
                            if (t.length) cells += std::string(t.UTF8String) + "|";
                        }
                    CHECK(heardSaid && !spottedBy, "Who hears: the list says each station heard DL1ABC (%s)", cells.c_str());
                    listKind.selectedSegment = kindWas;
                    [listKind sendAction:listKind.action to:listKind.target];
                    pump(0.2);
                }
                setBox(onlyBox, false);
                CHECK(![spotStatus.stringValue hasPrefix:@"1 station on the map"], "Who hears off: every station again (%s)",
                      spotStatus.stringValue.UTF8String);
                {  // Stations spotted and Heard by, alone and together; a tag removes one
                    NSTokenField *spotted = (NSTokenField *)popoverView(@"map.filter.spotted"), *heardBy = (NSTokenField *)popoverView(@"map.filter.heardBy");
                    auto scope = [&]() {
                        pump(0.2);
                        return std::string(((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.scope")).stringValue.UTF8String);
                    };
                    auto calls = [&](NSTokenField *t, NSArray *list) {
                        t.objectValue = list;
                        [t sendAction:t.action to:t.target];
                    };
                    calls(spotted, @[ @"dl1abc" ]);
                    std::string one = scope();
                    calls(heardBy, @[ @"K1TTT" ]);
                    std::string both = scope();
                    if (NSView *filters = popoverView(@"map.filters")) snapshot(filters.window, "map-filters-spots");
                    calls(heardBy, @[ @"N0BODY" ]);
                    std::string none = scope();
                    NSButton *tag = nil;
                    for (NSView *v in viewWithIdentifier(mapw.contentView, @"map.chips").subviews)
                        if ([v isKindOfClass:NSButton.class] && [((NSButton *)v).title hasPrefix:@"Heard by: N0BODY"]) tag = (NSButton *)v;
                    [tag performClick:nil];
                    std::string untagged = scope();
                    calls(spotted, @[]);
                    std::string all = scope();
                    auto count = [](const std::string &t) {  // "●  1 of 5 stations on the map": 1
                        size_t of = t.find(" of ");
                        size_t from = of == std::string::npos ? 0 : t.rfind(' ', of - 1);
                        return of == std::string::npos ? -1 : std::atoi(t.substr(from + 1, of - from - 1).c_str());
                    };
                    CHECK(count(one) == 1 && count(both) == 1 && count(none) == 0 && tag && count(untagged) == 1 && count(all) > 1,
                          "Stations spotted DL1ABC (%s); heard by K1TTT too (%s), by N0BODY (%s); its tag removed (%s); none chosen (%s)", one.c_str(),
                          both.c_str(), none.c_str(), untagged.c_str(), all.c_str());
                }
                for (NSWindow *w in [NSApp.windows copy])
                    if (viewWithIdentifier(w.contentView, @"map.spots")) [w orderOut:nil];

                // Spot when logging: DL1ABC logged from its spot. New QSO's two boxes, off at first; ticked, Log QSO posts a
                // dx command the node echoes, and the box stays ticked; the same station on the same band within 10 minutes isn't.
                [findButton(mapw.contentView, @"World") performClick:nil];
                pump(0.1);
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, berlin, 1)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, berlin, 1)];
                [useSpot performClick:nil];
                pump(0.3);
                if (getenv("ADIFLINT_SNAPSHOT_DIR"))  // the Contact Map of the spotted station, its Spot Info card on
                    if (NSWindow *cm = showPanel(@"contactmap", @"Static Map")) {
                        [cm setContentSize:NSMakeSize(560, 380)];
                        [cm.contentView display];
                        snapshot(cm, "contact-map-spot");
                        [cm performClose:nil];
                        pump(0.2);
                    }
                NSWindow *qwLog = qsoWindow();
                NSButton *spotCluster = (NSButton *)viewWithIdentifier(panelView(qwLog), @"qso.spot.cluster");
                NSButton *spotPota = (NSButton *)viewWithIdentifier(panelView(qwLog), @"qso.spot.pota");
                NSTextField *spotLine = (NSTextField *)viewWithIdentifier(panelView(qwLog), @"qso.spot.status");
                size_t (^dxSent)(void) = ^size_t {  // a block: heard is __block
                    size_t n = 0;
                    for (size_t at = heard.find("\r\ndx 7012.0 DL1ABC"); at != std::string::npos; at = heard.find("\r\ndx 7012.0 DL1ABC", at + 1)) ++n;
                    return n;
                };
                auto logIt = [&]() {
                    qsoControl(qwLog, @"CALL").stringValue = @"DL1ABC";
                    qsoControl(qwLog, @"FREQ").stringValue = @"7.012";
                    qsoControl(qwLog, @"MODE").stringValue = @"CW";
                    [findButton(panelView(qwLog), @"Log QSO") performClick:nil];
                    pump(0.3);
                };
                pump(0.6);  // the spots' change notice: the cluster is connected
                CHECK(spotCluster && spotPota && spotCluster.state == NSControlStateValueOff && spotPota.state == NSControlStateValueOff &&
                          spotCluster.enabled && [spotCluster.toolTip containsString:@"(127.0.0.1:"] && spotPota.enabled &&
                          [spotPota.toolTip containsString:@"POTA activation"] && spotLine.hidden,
                      "New QSO's spot boxes: both editable; the cluster can (connected), pota.app can't (not activating): '%s'",
                      spotPota.toolTip.UTF8String);
                setBox(spotPota, true);
                CHECK(spotPota.state == NSControlStateValueOn, "an unavailable spot option can still be selected");
                setBox(spotPota, false);
                NSTextField *stationLine = (NSTextField *)viewWithIdentifier(panelView(qwLog), @"qso.station.summary");
                NSView *stationPopup = viewWithIdentifier(panelView(qwLog), @"qso.station");
                CHECK([stationLine.stringValue isEqualToString:@"KW9D \u00B7 EN52wa \u00B7 5 W \u00B7 Elecraft T1"] &&
                          NSMinY([stationPopup convertRect:stationPopup.bounds toView:nil]) >
                              NSMinY([qsoControl(qwLog, @"CALL") convertRect:qsoControl(qwLog, @"CALL").bounds toView:nil]),
                      "New QSO's first row: the station's profile and what it writes (%s)", stationLine.stringValue.UTF8String);
                logIt();
                CHECK(dxSent() == 0 && spotLine.hidden, "logged with the boxes off: nothing spotted, nothing said");
                setBox(spotCluster, true);
                logIt();
                for (int k = 0; k < 30 && ![spotLine.stringValue containsString:@"spotted"]; ++k) pump(0.1);
                CHECK(heard.find("\r\ndx 7012.0 DL1ABC CW\r\n") != std::string::npos && dxSent() == 1 && !spotLine.hidden &&
                          [spotLine.stringValue hasPrefix:@"DX cluster: spotted (DX de K9TST:"],
                      "ticked: Log QSO spots DL1ABC on the cluster, the mode as its comment, and says the node's echo (%s)",
                      spotLine.stringValue.UTF8String);
                CHECK(overlaps(panelView(qwLog)) == 0, "New QSO with the spot line does not overlap");
                snapshot(qwLog, "new-qso-spotted");
                logIt();
                CHECK(dxSent() == 1 && spotCluster.state == NSControlStateValueOn &&
                          [spotLine.stringValue isEqualToString:@"DX cluster: DL1ABC was spotted on 40m in the last 10 minutes."],
                      "the box stays ticked; the same station on the same band again within 10 minutes isn't spotted (%s)",
                      spotLine.stringValue.UTF8String);
                setBox(spotCluster, false);
                // HRDLog.net On Air: the box shows with its account; ticked, the QSO's frequency, mode and rig go there.
                NSButton *spotHrdlog = (NSButton *)viewWithIdentifier(panelView(qwLog), @"qso.spot.hrdlog");
                NSButton *spotOhc = (NSButton *)viewWithIdentifier(panelView(qwLog), @"qso.spot.openhamclock");
                NSString *fakeLog = [@(getenv("ADIFLINT_FAKE_LOOKUP_DIR")) stringByAppendingPathComponent:@"uploads.log"];
                auto sentLog = [&] { return std::string(([NSString stringWithContentsOfFile:fakeLog encoding:NSUTF8StringEncoding error:nil] ?: @"").UTF8String); };
                CHECK(spotHrdlog && !spotHrdlog.hiddenOrHasHiddenAncestor && spotOhc && !spotOhc.hiddenOrHasHiddenAncestor &&
                          [spotOhc.toolTip containsString:@"grid (GRIDSQUARE)"],
                      "the account boxes show with their accounts: HRDLog.net On Air, and OpenHamClock (it needs the grid: %s)",
                      spotOhc.toolTip.UTF8String);
                setBox(spotHrdlog, true);
                qsoControl(qwLog, @"CALL").stringValue = @"DL2XYZ";
                qsoControl(qwLog, @"FREQ").stringValue = @"7.012";
                qsoControl(qwLog, @"MODE").stringValue = @"CW";
                [findButton(panelView(qwLog), @"Log QSO") performClick:nil];
                for (int k = 0; k < 30 && ![spotLine.stringValue containsString:@"On Air: 7012"]; ++k) pump(0.1);
                CHECK(sentLog().find("HRDLOG ONAIR TEST 7012000 CW") != std::string::npos && [spotLine.stringValue containsString:@"HRDLog.net On Air: 7012"] &&
                          sentLog().find("HRDLOG ONAIR") != std::string::npos && sentLog().find("Code=") == std::string::npos,
                      "On Air: the frequency in Hz and the mode sent, never the upload code in the log (%s)", spotLine.stringValue.UTF8String);
                setBox(spotHrdlog, false);
                [findButton(panelView(qwLog), @"Close") performClick:nil];  // docked (the console open): its frame closed
                {  // Start Logging restores the Map, Log Table and New QSO frames
                    for (NSString *key in NSUserDefaults.standardUserDefaults.dictionaryRepresentation.allKeys)
                        if ([key hasPrefix:@"NSSplitView Subview Frames adif.layout"]) [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
                    run("Start Logging");
                    pump(0.3);
                    NSWindow *host = windowTitled(@"Operating Console");
                    NSWindow *mapw0 = mapw;
                    NSWindow *qwL = qsoWindow(), *tw = windowTitled(@"Log Table");
                    NSTableView *tt = tw ? findTable(panelView(tw)) : nil;
                    CHECK(host && host.visible && panelShown(qwL) && mapw0.visible && panelShown(tw),
                          "Start Logging: Map, Log Table and New QSO share the logging layout");
                    // Its Map: Live, the last five minutes' spots, plain DX (no POTA), at 2.5×.
                    pump(0.2);
                    if (mapw0) {
                        NSView *mc = mapw0.contentView;
                        NSTextField *zoomText = nil;
                        std::function<void(NSView *)> seekZoom = [&](NSView *v) {
                            if ([v isKindOfClass:NSTextField.class] && [((NSTextField *)v).stringValue hasSuffix:@"×"]) zoomText = (NSTextField *)v;
                            for (NSView *k in v.subviews) seekZoom(k);
                        };
                        seekZoom(mc);
                        CHECK(((NSSegmentedControl *)viewWithIdentifier(mc, @"map.workflow")).selectedSegment == 1 &&
                                  ((NSPopUpButton *)viewWithIdentifier(mc, @"map.filter.age")).indexOfSelectedItem == 1 &&
                                  ((NSPopUpButton *)viewWithIdentifier(mc, @"map.filter.pota")).indexOfSelectedItem == 3 &&
                                  [zoomText.stringValue isEqualToString:@"2.5×"],
                              "Start Logging's Map: Live, the last 5 minutes, plain DX, at 2.5× (%s)", zoomText.stringValue.UTF8String);
                        // Back as the tests after expect: the whole world in view (the list shows the stations in view), the
                        // last 30 minutes' spots, every program.
                        NSButton *world = nil;
                        std::function<void(NSView *)> seekWorld = [&](NSView *v) {
                            if ([v isKindOfClass:NSButton.class] && [v.toolTip hasPrefix:@"The whole world"]) world = (NSButton *)v;
                            for (NSView *k in v.subviews) seekWorld(k);
                        };
                        seekWorld(mc);
                        CHECK(world != nil, "the Map's World button");
                        [world performClick:nil];
                        NSPopUpButton *age = (NSPopUpButton *)viewWithIdentifier(mc, @"map.filter.age"), *program = (NSPopUpButton *)viewWithIdentifier(mc, @"map.filter.pota");
                        [age selectItemAtIndex:4];
                        [age sendAction:age.action to:age.target];
                        [program selectItemAtIndex:0];
                        [program sendAction:program.action to:program.target];
                    }
                    {  // The Clocks panel (Panels menu): UTC and local time at first, ticking. Control-click between the clocks adds
                       // and removes them; a clock's own menu sets how it looks; dragged, a clock moves; New QSO has none of its own.
                        NSMenuItem *show = nil;
                        std::function<void(NSMenu *)> seekPanel = [&](NSMenu *m) {
                            for (NSMenuItem *mi in m.itemArray) {
                                if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.clocks"]) show = mi;
                                if (mi.submenu) seekPanel(mi.submenu);
                            }
                        };
                        seekPanel(NSApp.mainMenu);
                        if (show) [show.menu performActionForItemAtIndex:[show.menu indexOfItem:show]];
                        pump(0.3);
                        NSWindow *cw = windowIdentified(@"clocks.window");
                        NSView *shelf = cw ? viewWithIdentifier(cw.contentView, @"clocks.shelf") : nil;
                        auto clockOf = [&](NSString *zone) {
                            NSString *ident = [zone isEqualToString:@"UTC"]     ? @"clock.utc"
                                              : [zone isEqualToString:@"local"] ? @"clock.local"
                                                                                : [@"clock." stringByAppendingString:zone];
                            return cw ? viewWithIdentifier(cw.contentView, ident) : nil;
                        };
                        NSView *utcClock = clockOf(@"UTC"), *localClock = clockOf(@"local");
                        NSString *utcSpoken = utcClock.accessibilityLabel;
                        CHECK(show && cw.visible && utcClock && localClock && NSWidth(utcClock.frame) > 100 && [utcSpoken hasPrefix:@"UTC"] &&
                                  [utcSpoken rangeOfString:@"^UTC .*\\d\\d:\\d\\d:\\d\\d$" options:NSRegularExpressionSearch].location != NSNotFound &&
                                  !viewWithIdentifier(cw.contentView, @"clocks.add") && !viewWithIdentifier(panelView(qwL), @"clock.utc"),
                              "Clocks: UTC and local time, ticking (%s); no Add Clock button; none in New QSO", utcSpoken.UTF8String);
                        auto saved = [&](NSString *key) {
                            NSString *f = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil];
                            NSRange at = [f rangeOfString:[NSString stringWithFormat:@"\n%@=", key]];
                            if (at.location == NSNotFound) return std::string();
                            NSString *rest = [f substringFromIndex:NSMaxRange(at)];
                            return std::string([rest componentsSeparatedByString:@"\n"].firstObject.UTF8String);
                        };
                        // A menu's item by its titles (a submenu's, then its item's), chosen.
                        auto choose = [&](NSMenu *m, NSArray<NSString *> *path) {
                            for (NSUInteger i = 0; m && i + 1 < path.count; ++i) m = [m itemWithTitle:path[i]].submenu;
                            NSInteger at = m ? [m indexOfItemWithTitle:path.lastObject] : -1;
                            if (at < 0 || ![m itemAtIndex:at].enabled) return false;
                            [m performActionForItemAtIndex:at];
                            pump(0.1);
                            return true;
                        };
                        auto state = [&](NSMenu *m, NSArray<NSString *> *path) {
                            for (NSUInteger i = 0; m && i + 1 < path.count; ++i) m = [m itemWithTitle:path[i]].submenu;
                            return [m itemWithTitle:path.lastObject].state == NSControlStateValueOn;
                        };
                        auto cityTitle = [&](NSString *zone) {
                            NSString *city = [[zone componentsSeparatedByString:@"/"].lastObject stringByReplacingOccurrencesOfString:@"_" withString:@" "];
                            return [NSString stringWithFormat:@"%@ (%@)", city, [[NSTimeZone timeZoneWithName:zone] abbreviationForDate:NSDate.date]];
                        };
                        // Add Clock, from the panel's own menu.
                        bool added = choose(shelf.menu, @[ @"Add Clock", cityTitle(@"America/Chicago") ]);
                        NSView *cityClock = clockOf(@"America/Chicago");
                        NSString *citySpoken = cityClock.accessibilityLabel;
                        NSMenu *others = [[shelf.menu itemWithTitle:@"Add Clock"].submenu itemWithTitle:@"Other Time Zones"].submenu;
                        [others.delegate menuNeedsUpdate:others];  // made when it opens
                        NSMenu *americas = [others itemWithTitle:@"America"].submenu;
                        CHECK(added && [citySpoken hasPrefix:@"CHICAGO \u00B7 C"] && saved(@"clockZones") == "UTC,local,America/Chicago" &&
                                  [americas itemWithTitle:cityTitle(@"America/Chicago")].state == NSControlStateValueOn &&
                                  ![americas itemWithTitle:cityTitle(@"America/Chicago")].enabled && [americas itemWithTitle:cityTitle(@"America/Denver")].enabled,
                              "Clocks: Chicago added from the panel's menu (%s), ticked in Other Time Zones", citySpoken.UTF8String);

                        // How a clock looks, from its own menu: kept, and only what differs from the first look.
                        NSString *chi = @"America/Chicago";
                        bool looked = choose(clockOf(chi).menu, @[ @"Style", @"Dial" ]) && choose(clockOf(chi).menu, @[ @"Colour", @"Red" ]) &&
                                      choose(clockOf(chi).menu, @[ @"Size", @"Large" ]) && choose(clockOf(chi).menu, @[ @"Label Size", @"Small" ]) &&
                                      choose(clockOf(chi).menu, @[ @"Show Date" ]) && choose(clockOf(chi).menu, @[ @"Time Format", @"12-Hour" ]) &&
                                      choose(clockOf(chi).menu, @[ @"Time Format", @"Show Seconds" ]);
                        cityClock = clockOf(chi);
                        citySpoken = cityClock.accessibilityLabel;
                        NSMenu *own = cityClock.menu;
                        CHECK(looked && viewWithIdentifier(cityClock, @"clock.face") && !viewWithIdentifier(cityClock, @"clock.digits") &&
                                  !viewWithIdentifier(cityClock, @"clock.date") &&
                                  [citySpoken rangeOfString:@"^CHICAGO \u00B7 C[SD]T \\d{1,2}:\\d\\d (AM|PM)$" options:NSRegularExpressionSearch].location !=
                                      NSNotFound &&
                                  saved(@"clockLooks") == "America/Chicago style=analog face=dial colour=red size=large label=small date=no hours=12 seconds=no" &&
                                  state(own, @[ @"Style", @"Analog" ]) && state(own, @[ @"Style", @"Dial" ]) && !state(own, @[ @"Style", @"Studio" ]) &&
                                  state(own, @[ @"Colour", @"Red" ]) && !state(own, @[ @"Colour", @"By Time Zone" ]) && state(own, @[ @"Size", @"Large" ]) &&
                                  state(own, @[ @"Label Size", @"Small" ]) && !state(own, @[ @"Show Date" ]) && state(own, @[ @"Time Format", @"12-Hour" ]) &&
                                  !state(own, @[ @"Time Format", @"Show Seconds" ]),
                              "Clocks: Chicago's own look, an analog Dial, red, large, 12-hour without seconds or the date (%s; %s)", citySpoken.UTF8String,
                              saved(@"clockLooks").c_str());
                        [cw.contentView layoutSubtreeIfNeeded];
                        NSRect seen = [cityClock convertRect:cityClock.bounds toView:cw.contentView];
                        CHECK(NSHeight(seen) > 150 && NSContainsRect(cw.contentView.bounds, seen), "Clocks: the panel grew to show the large analog clock whole (%s in %s)",
                              NSStringFromRect(seen).UTF8String, NSStringFromRect(cw.contentView.bounds).UTF8String);
                        choose(clockOf(chi).menu, @[ @"Style", @"Digital" ]);
                        cityClock = clockOf(chi);
                        NSView *digits = viewWithIdentifier(cityClock, @"clock.digits");
                        CHECK(digits && !viewWithIdentifier(cityClock, @"clock.face") && [[digits valueForKey:@"meridiem"] length] == 2 &&
                                  [[digits valueForKey:@"text"] length] == 5 && state(cityClock.menu, @[ @"Style", @"Digital" ]) &&
                                  !state(cityClock.menu, @[ @"Style", @"Dial" ]),
                              "Clocks: digital again, 12-hour (%s %s)", [[digits valueForKey:@"text"] UTF8String], [[digits valueForKey:@"meridiem"] UTF8String]);
                        CHECK(state(cityClock.menu, @[ @"Style", @"LED" ]) && !state(cityClock.menu, @[ @"Style", @"VFD" ]), "Clocks: the digital face is LED at first");
                        // The VFD face: dot-matrix digits, kept as digital=vfd; then LED again.
                        choose(clockOf(chi).menu, @[ @"Style", @"VFD" ]);
                        cityClock = clockOf(chi);
                        NSView *vfd = viewWithIdentifier(cityClock, @"clock.vfd");
                        [cw.contentView layoutSubtreeIfNeeded];
                        CHECK(vfd && !viewWithIdentifier(cityClock, @"clock.digits") && !viewWithIdentifier(cityClock, @"clock.face") &&
                                  [[vfd valueForKey:@"text"] length] == 5 && [[vfd valueForKey:@"meridiem"] length] == 2 && NSWidth(vfd.frame) > 40 &&
                                  state(cityClock.menu, @[ @"Style", @"VFD" ]) && !state(cityClock.menu, @[ @"Style", @"LED" ]) &&
                                  state(cityClock.menu, @[ @"Style", @"Digital" ]) && saved(@"clockLooks").find("digital=vfd colour=red") != std::string::npos,  // its analog face is still remembered
                              "Clocks: the VFD face (%s; %s)", NSStringFromRect(vfd.frame).UTF8String, saved(@"clockLooks").c_str());
                        snapshot(cw, "clocks-vfd");
                        choose(clockOf(chi).menu, @[ @"Style", @"LED" ]);
                        cityClock = clockOf(chi);
                        CHECK(viewWithIdentifier(cityClock, @"clock.digits") && !viewWithIdentifier(cityClock, @"clock.vfd") &&
                                  saved(@"clockLooks").find("digital=") == std::string::npos,
                              "Clocks: LED again, and nothing kept for it (%s)", saved(@"clockLooks").c_str());

                        // Dragged: a line shows where it will go, and it goes there; dropped where it is, nothing moves.
                        FakeDrag *drag = [[FakeDrag alloc] init];
                        drag.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
                        id<NSDraggingInfo> info = (id<NSDraggingInfo>)(id)drag;
                        NSPasteboardType clockType = shelf.registeredDraggedTypes.firstObject;
                        auto pickUp = [&](NSString *zone) {
                            [drag.draggingPasteboard clearContents];
                            [drag.draggingPasteboard setString:zone forType:clockType];
                        };
                        auto lineShown = [&]() {
                            for (NSView *v in shelf.subviews)
                                if ([NSStringFromClass(v.class) isEqualToString:@"ADIFDropLine"] && !v.hidden) return true;
                            return false;
                        };
                        auto over = [&](NSString *zone, CGFloat across) {  // that far across a clock (0 to 1), in the window
                            [cw.contentView layoutSubtreeIfNeeded];  // where it is seen after the last drop
                            NSView *c = clockOf(zone);
                            NSRect r = [c convertRect:c.bounds toView:nil];
                            drag.draggingLocation = NSMakePoint(NSMinX(r) + NSWidth(r) * across, NSMidY(r));
                            return [(id<NSDraggingDestination>)shelf draggingUpdated:info];
                        };
                        pickUp(@"UTC");
                        NSDragOperation moving = over(chi, 0.9);
                        bool showed = lineShown();
                        bool dropped = [(id<NSDraggingDestination>)shelf performDragOperation:info];
                        std::string afterDrop = saved(@"clockZones");
                        pickUp(@"UTC");
                        over(@"local", 0.1);
                        bool back = [(id<NSDraggingDestination>)shelf performDragOperation:info];
                        pickUp(@"local");
                        over(@"local", 0.4);
                        bool stayShowed = lineShown();
                        bool stayed = [(id<NSDraggingDestination>)shelf performDragOperation:info];
                        [drag.draggingPasteboard clearContents];
                        [drag.draggingPasteboard setString:@"something else" forType:NSPasteboardTypeString];
                        NSDragOperation foreign = over(@"local", 0.5);
                        CHECK(moving == NSDragOperationMove && showed && dropped && afterDrop == "local,America/Chicago,UTC" && back &&
                                  saved(@"clockZones") == "UTC,local,America/Chicago" && !stayShowed && !stayed && foreign == NSDragOperationNone &&
                                  !lineShown(),
                              "Clocks: UTC dragged to the end (%s) and back (%s); dropped where it was, nothing moves", afterDrop.c_str(),
                              saved(@"clockZones").c_str());
                        // Without a pointer: VoiceOver's Move Left and Move Right.
                        NSArray<NSAccessibilityCustomAction *> *actions = clockOf(@"local").accessibilityCustomActions;
                        bool movedLeft = actions.count == 2 && [actions[0].name isEqualToString:@"Move Left"] && actions[0].handler();
                        std::string afterLeft = saved(@"clockZones");
                        actions = clockOf(@"local").accessibilityCustomActions;
                        if (actions.count == 2) actions[1].handler();
                        CHECK(movedLeft && afterLeft == "local,UTC,America/Chicago" && saved(@"clockZones") == "UTC,local,America/Chicago",
                              "Clocks: Move Left and Move Right as VoiceOver's actions (%s)", afterLeft.c_str());

                        {  // London, Tokyo and Sydney too, each face, for the picture; then removed
                            choose(clockOf(chi).menu, @[ @"Colour", @"By Time Zone" ]);
                            choose(clockOf(chi).menu, @[ @"Size", @"Medium" ]);
                            choose(clockOf(chi).menu, @[ @"Label Size", @"Medium" ]);
                            choose(clockOf(chi).menu, @[ @"Show Date" ]);
                            choose(clockOf(chi).menu, @[ @"Time Format", @"Show Seconds" ]);
                            choose(clockOf(chi).menu, @[ @"Time Format", @"24-Hour" ]);
                            choose(clockOf(@"local").menu, @[ @"Time Format", @"12-Hour" ]);
                            NSArray<NSString *> *cities = @[ @"Europe/London", @"Asia/Tokyo", @"Australia/Sydney" ];
                            NSArray<NSString *> *faces = @[ @"Studio", @"Dial", @"Minimal" ];
                            for (NSUInteger i = 0; i < cities.count; ++i) {
                                choose(shelf.menu, @[ @"Add Clock", cityTitle(cities[i]) ]);
                                choose(clockOf(cities[i]).menu, @[ @"Style", faces[i] ]);
                            }
                            choose(clockOf(@"Asia/Tokyo").menu, @[ @"Colour", @"Amber" ]);
                            choose(clockOf(@"Australia/Sydney").menu, @[ @"Colour", @"Violet" ]);
                            [cw setContentSize:NSMakeSize(640, 380)];
                            [cw.contentView layoutSubtreeIfNeeded];
                            [cw setContentSize:NSMakeSize(640, std::ceil(shelf.intrinsicContentSize.height) + 28)];  // as tall as the clocks
                            [cw.contentView layoutSubtreeIfNeeded];
                            CHECK(overlaps(cw.contentView) == 0, "Clocks: nothing overlaps (%d)", overlaps(cw.contentView));
                            snapshot(cw, "clocks");
                            for (NSString *zone in cities) choose(shelf.menu, @[ @"Remove Clock", cityTitle(zone) ]);
                            choose(clockOf(@"local").menu, @[ @"Time Format", @"24-Hour" ]);
                        }
                        // Removed from the panel's menu, its look goes with it; the last clock stays.
                        bool removed = choose(shelf.menu, @[ @"Remove Clock", cityTitle(chi) ]);
                        std::string zonesLeft = saved(@"clockZones"), looksLeft = saved(@"clockLooks");
                        choose(shelf.menu, @[ @"Remove Clock", @"UTC" ]);
                        bool lastStays = !choose(shelf.menu, @[ @"Remove Clock", [[shelf.menu itemWithTitle:@"Remove Clock"].submenu itemAtIndex:0].title ]) &&
                                         ![clockOf(@"local").menu itemWithTitle:@"Remove This Clock"].enabled;
                        std::string oneLeft = saved(@"clockZones");
                        choose(shelf.menu, @[ @"Add Clock", @"UTC" ]);
                        pickUp(@"UTC");
                        over(@"local", 0.1);
                        [(id<NSDraggingDestination>)shelf performDragOperation:info];
                        CHECK(removed && zonesLeft == "UTC,local" && looksLeft.empty() && oneLeft == "local" && lastStays &&
                                  saved(@"clockZones") == "UTC,local" && !clockOf(chi),
                              "Clocks: Chicago removed from the panel's menu, its look too (%s; '%s'); the last clock stays (%s)", zonesLeft.c_str(),
                              looksLeft.c_str(), oneLeft.c_str());
                        [cw performClose:nil];
                        pump(0.2);
                    }
                    if (qwL) {  // within the frame as it is seen, with a long note: the note wraps, nothing widens it
                        NSView *qc = panelView(qwL);
                        NSTextField *note = (NSTextField *)viewWithIdentifier(qc, @"newqso.note");
                        NSString *was = note.stringValue;
                        note.stringValue = @"Also written, from the profile Profile 1: MY_STATE IN, MY_RIG QMX, TX_PWR 5 W, MY_ANTENNA EFHW, "
                                           @"MY_CITY Indianapolis, MY_COUNTY Marion";
                        [host.contentView layoutSubtreeIfNeeded];
                        [host.contentView layoutSubtreeIfNeeded];  // the note's height follows its width
                        NSClipView *clip = qc.enclosingScrollView.contentView;
                        CGFloat seen = clip ? NSWidth(clip.bounds) : NSWidth(qc.bounds);
                        NSRect nr = note ? [note convertRect:note.bounds toView:qc] : NSZeroRect;
                        // What it needs fits the Operating Console's least frame (420; the panel table's least sizes, Windowing/Panels.mm): at 493 (the
                        // problems' column 150 wide) the clocks and notes ran past a narrow frame's edge.
                        CHECK(qc.fittingSize.width <= 420, "New QSO needs no more than its least frame: %.0f wide", qc.fittingSize.width);
                        CHECK(clip && NSWidth(qc.frame) <= seen + 0.5 && note && NSMaxX(nr) <= seen &&
                                  (NSHeight(nr) > 20 || note.attributedStringValue.size.width <= NSWidth(nr) + 1),  // wrapped, or it fits on one line
                              "New QSO with a long note: as wide as its frame (%.0f of %.0f), the note wrapped (to %.0f, %.0f high)", NSWidth(qc.frame), seen,
                              NSMaxX(nr), NSHeight(nr));
                        note.stringValue = was;
                    }
                    // The Log Table's New File... and Open File..., before Bulk Edit Selected...
                    NSButton *newFile = tw ? (NSButton *)viewWithIdentifier(panelView(tw), @"table.newFile") : nil;
                    NSButton *openFile = tw ? (NSButton *)viewWithIdentifier(panelView(tw), @"table.openFile") : nil;
                    NSButton *bulk = tw ? findButton(panelView(tw), @"Bulk Edit Selected...") : nil;
                    CHECK(newFile && openFile && bulk &&
                              [newFile convertRect:newFile.bounds toView:nil].origin.x < [openFile convertRect:openFile.bounds toView:nil].origin.x &&
                              [openFile convertRect:openFile.bounds toView:nil].origin.x < [bulk convertRect:bulk.bounds toView:nil].origin.x,
                          "Log Table: New File... and Open File... before Bulk Edit Selected...");
                    // The layouts: Console Layout Options' items (the menu bar's Logging & Operating).
                    NSMutableArray<NSMenuItem *> *layouts = [NSMutableArray array];
                    std::function<void(NSMenu *)> findLayouts = [&](NSMenu *m) {
                        [m.delegate menuNeedsUpdate:m];
                        for (NSMenuItem *mi in m.itemArray) {
                            if (mi.action == NSSelectorFromString(@"presetChosen:")) [layouts addObject:mi];
                            if (mi.submenu) findLayouts(mi.submenu);
                        }
                    };
                    findLayouts(NSApp.mainMenu);
                    auto resetLayout = [&](NSMenu *options) {  // Restore Default Layout, when the chosen layout was changed
                        [options.delegate menuNeedsUpdate:options];
                        for (NSMenuItem *r in options.itemArray)
                            if ([r.identifier isEqualToString:@"org.nextpad.adiflint.layouts.reset"] && r.enabled)
                                return [options performActionForItemAtIndex:[options indexOfItem:r]], true;
                        return false;
                    };
                    auto chooseAsChanged = [&](NSInteger i) {  // a layout as you left it
                        NSMenuItem *mi = layouts[(NSUInteger)i];
                        [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
                    };
                    auto chooseLayout = [&](NSInteger i) {  // a layout as it comes: a layout keeps your changes, so the tests' own are reset
                        chooseAsChanged(i);
                        resetLayout(layouts[(NSUInteger)i].menu);
                    };
                    NSInteger count = (NSInteger)layouts.count;
                    CHECK(count == 13, "Start Logging: all 13 layouts to choose (%ld)", (long)count);
                    NSMenu *layoutMenu = layouts.firstObject.menu;
                    auto menuItem = [&](NSString *identifier) -> NSMenuItem * {
                        for (NSMenuItem *mi in layoutMenu.itemArray)
                            if ([mi.identifier isEqualToString:identifier]) return mi;
                        return nil;
                    };
                    NSInteger standard = [layoutMenu indexOfItem:menuItem(@"org.nextpad.adiflint.layouts.standard")];
                    NSInteger operating = [layoutMenu indexOfItem:menuItem(@"org.nextpad.adiflint.layouts.operating")];
                    NSInteger visible = [layoutMenu indexOfItem:menuItem(@"org.nextpad.adiflint.layouts.visible")];
                    NSMenuItem *removeLayout = menuItem(@"org.nextpad.adiflint.layouts.delete");
                    CHECK(standard >= 0 && operating > standard && visible > operating &&
                              [layoutMenu itemAtIndex:standard].title.length && [layoutMenu itemAtIndex:operating].title.length &&
                              [layoutMenu itemAtIndex:visible].title.length &&
                              [[layouts.firstObject title] isEqualToString:@"All-in-One"] &&
                              [[layouts.lastObject title] isEqualToString:@"Portable"] &&
                              [layouts.firstObject.toolTip isEqualToString:@"QSO, log and spots with map and details below"],
                          "Console Layout Options groups short preset names and retains descriptions as tooltips");
                    CHECK(removeLayout && !removeLayout.enabled, "Delete Saved Layout is disabled for a built-in layout");
                    for (NSInteger i = 0; i < count; ++i) {
                        chooseLayout(i);
                        pump(0.3);
                        [host.contentView layoutSubtreeIfNeeded];
                        std::vector<NSRect> rects;
                        std::string bad;
                        for (NSWindow *w : {mapw0, tw, qwL}) {
                            if (!panelShown(w)) continue;
                            NSView *c = panelView(w);
                            NSRect r = [c convertRect:c.visibleRect toView:nil];
                            for (const NSRect &o : rects)
                                if (NSIntersectionRect(o, r).size.width > 1 && NSIntersectionRect(o, r).size.height > 1) bad += " overlap";
                            rects.push_back(r);
                        }
                        for (NSWindow *w : {qwL, tw})
                            for (NSString *title : {@"Log QSO", @"Close", @"Fields...", @"Spots...", @"Contest..."}) {
                                NSButton *btn = findButton(panelView(w), title);
                                if (!btn || btn.hidden) continue;
                                NSRect vis = btn.visibleRect;
                                if (vis.size.width < btn.bounds.size.width - 0.5 || vis.size.height < btn.bounds.size.height - 0.5)
                                    bad += std::string(" ") + title.UTF8String + " cut off";
                            }
                        CHECK(bad.empty(), "Operating Console %ld: no frame over another, New QSO's buttons in view (%s)", (long)i, bad.c_str());
                    }
                    {  // every layout at the window's least size: no button or menu cut off in any frame
                        std::function<void(NSView *, std::string &)> cut = [&](NSView *v, std::string &out) {
                            if (v.hidden) return;
                            if ([v isKindOfClass:NSScrollView.class] && ![NSStringFromClass([((NSScrollView *)v).documentView class]) isEqualToString:@"ADIFConsoleBody"]) return;
                            if ([v isKindOfClass:NSButton.class] || [v isKindOfClass:NSPopUpButton.class]) {
                                NSRect vr = v.visibleRect;
                                if (v.bounds.size.width > 4 && (vr.size.width < v.bounds.size.width - 0.5 || vr.size.height < v.bounds.size.height - 0.5))
                                    out += std::string(" [") + (([v isKindOfClass:NSButton.class] ? ((NSButton *)v).title : @"menu") ?: @"").UTF8String + "]";
                            }
                            for (NSView *k in v.subviews) cut(k, out);
                        };
                        for (NSInteger i = 0; i < count; ++i) {
                            chooseLayout(i);
                            [host setContentSize:host.contentMinSize];
                            pump(0.3);
                            std::string o;
                            for (NSWindow *w : {mapw0, tw, qwL}) {
                                if (!panelShown(w)) continue;  // not in this layout: its content back in its own (hidden) window
                                std::string one;
                                cut(panelView(w), one);
                                if (!one.empty()) o += std::string(" | ") + w.title.UTF8String + ":" + one;
                            }
                            CHECK(o.empty(), "Operating Console %ld at its least size (%s): no button or menu cut off (%s)", (long)i,
                                  NSStringFromSize(host.contentMinSize).UTF8String, o.c_str());
                        }
                        [host setFrame:NSMakeRect(0, 90, 1728, 994) display:YES];
                    }
                    {  // the window at its least: the buttons move, none is lost
                        [host setContentSize:host.contentMinSize];
                        pump(0.3);
                        [host.contentView layoutSubtreeIfNeeded];
                        std::string bad;
                        for (NSString *title : {@"Log QSO", @"Close", @"Fields...", @"Spots...", @"Contest..."}) {
                            NSButton *btn = findButton(panelView(qwL), title);
                            if (btn && (btn.visibleRect.size.width < btn.bounds.size.width - 0.5 || btn.visibleRect.size.height < btn.bounds.size.height - 0.5))
                                bad += std::string(" ") + title.UTF8String;
                        }
                        CHECK(bad.empty(), "Operating Console at its least size: New QSO's buttons all in view (%s)", bad.c_str());
                        NSTextField *st = (NSTextField *)viewWithIdentifier(host.contentView, @"console.status");
                        NSTextField *clk = (NSTextField *)viewWithIdentifier(host.contentView, @"console.clock");
                        CHECK(st && clk && st.stringValue.length > 0 && [clk.stringValue hasSuffix:@"UTC"] && NSMinY(st.frame) >= 0,
                              "Operating Console: a status bar with the log and the UTC time (%s; %s)", st.stringValue.UTF8String, clk.stringValue.UTF8String);
                        [host setFrame:NSMakeRect(0, 90, 1728, 994) display:YES];
                        pump(0.2);
                    }
                    if (count) chooseLayout(0);
                    pump(0.3);
                    qsoControl(qwL, @"CALL").stringValue = @"W1LAY";
                    qsoControl(qwL, @"FREQ").stringValue = @"14.074";
                    qsoControl(qwL, @"MODE").stringValue = @"FT8";
                    if (NSTextField *grid = qsoControl(qwL, @"GRIDSQUARE")) grid.stringValue = @"FN42";
                    [findButton(panelView(qwL), @"Log QSO") performClick:nil];
                    pump(0.5);
                    NSString *chosenCall = @"none";
                    NSString *callColumn = @"";
                    for (NSTableColumn *c in tt.tableColumns)
                        if ([c.title isEqualToString:@"CALL"]) callColumn = c.identifier;
                    if (tt.selectedRow >= 0) chosenCall = cell(tt, tt.selectedRow, callColumn);
                    CHECK([chosenCall isEqualToString:@"W1LAY"], "the QSO logged is chosen in the Log Table (%s)", chosenCall.UTF8String);
                    {  // A frame dragged onto another's header becomes a tab there; a tab brings its panel forward; both are kept
                        auto framesOf = [&]() {
                            std::vector<NSView *> out;
                            std::function<void(NSView *)> seek = [&](NSView *v) {
                                if ([NSStringFromClass(v.class) isEqualToString:@"ADIFConsoleFrame"]) out.push_back(v);
                                for (NSView *k in v.subviews) seek(k);
                            };
                            seek(host.contentView);
                            return out;
                        };
                        auto headerOf = [&](NSView *f) -> NSView * {
                            for (NSView *k in f.subviews)
                                if ([NSStringFromClass(k.class) isEqualToString:@"ADIFConsoleHeader"]) return k;
                            return nil;
                        };
                        auto frameShowing = [&](NSWindow *w) -> NSView * {  // the frame whose front panel is that window's
                            for (NSView *f : framesOf())
                                if ([panelView(w) isDescendantOf:f]) return f;
                            return nil;
                        };
                        auto ini = [&]() {
                            return [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil] ?: @"";
                        };
                        NSView *qf = frameShowing(qwL), *lf = frameShowing(tw);
                        size_t before = framesOf().size();
                        FakeDrag *fake = [[FakeDrag alloc] init];
                        fake.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
                        [fake.draggingPasteboard clearContents];
                        [fake.draggingPasteboard setString:[[lf valueForKey:@"index"] stringValue] forType:@"org.nextpad.adiflint.frame"];
                        id<NSDraggingInfo> info = (id<NSDraggingInfo>)(id)fake;
                        NSView *qh = headerOf(qf);
                        NSRect qhr = qh ? [qh convertRect:qh.bounds toView:nil] : NSZeroRect;
                        NSRect qbr = qf ? [qf convertRect:qf.bounds toView:nil] : NSZeroRect;
                        fake.draggingLocation = NSMakePoint(NSMidX(qbr), NSMidY(qbr) - NSHeight(qbr) / 4);  // its body: they would swap
                        NSDragOperation overBody = qf ? [(id<NSDraggingDestination>)qf draggingUpdated:info] : NSDragOperationNone;
                        bool bodyMarked = qf.layer.borderWidth > 0;
                        fake.draggingLocation = NSMakePoint(NSMidX(qhr), NSMidY(qhr));  // its header: a tab there
                        NSDragOperation overHeader = qf ? [(id<NSDraggingDestination>)qf draggingUpdated:info] : NSDragOperationNone;
                        bool headerMarked = qf.layer.borderWidth == 0;
                        NSDragOperation overItself = lf ? [(id<NSDraggingDestination>)lf draggingUpdated:info] : NSDragOperationMove;
                        bool dropped = qf && [(id<NSDraggingDestination>)qf performDragOperation:info];
                        pump(0.3);
                        [host.contentView layoutSubtreeIfNeeded];
                        NSView *both = frameShowing(tw);
                        NSSegmentedControl *tabs = both ? (NSSegmentedControl *)viewWithIdentifier(both, @"frame.tabs") : nil;
                        NSArray *items = [both valueForKey:@"items"];
                        NSString *saved = ini();
                        CHECK(qf && lf && qf != lf && overBody == NSDragOperationMove && bodyMarked && overHeader == NSDragOperationMove && headerMarked &&
                                  overItself == NSDragOperationNone && dropped && framesOf().size() == before - 1 && tabs && !tabs.hidden &&
                                  tabs.segmentCount == 2 && items.count == 2 && [[tabs labelForSegment:tabs.selectedSegment] isEqualToString:@"Log Table"] &&
                                  panelShown(tw) && panelShown(qwL) && !frameShowing(qwL) &&
                                  [saved containsString:@"{\"stack\":[\"newqso\",\"logtable\"],\"front\":1}"],
                              "The Log Table's frame dropped on New QSO's header: one frame, two tabs, the Log Table in front, New QSO behind "
                              "its tab, the layout saved (%zu to %zu frames; %ld tabs)",
                              before, framesOf().size(), (long)tabs.segmentCount);
                        if (tabs) {
                            NSInteger qsoTab = -1;
                            for (NSInteger k = 0; k < tabs.segmentCount; ++k)
                                if ([[tabs labelForSegment:k] isEqualToString:@"QSO"]) qsoTab = k;
                            tabs.selectedSegment = qsoTab;
                            [tabs sendAction:tabs.action to:tabs.target];
                            pump(0.3);
                            NSView *front = frameShowing(qwL);
                            NSSegmentedControl *after = front ? (NSSegmentedControl *)viewWithIdentifier(front, @"frame.tabs") : nil;
                            CHECK(qsoTab >= 0 && front && !frameShowing(tw) && after && [[after labelForSegment:after.selectedSegment] isEqualToString:@"QSO"] &&
                                      [findButton(panelView(qwL), @"Log QSO") window] == host && panelShown(tw),
                                  "New QSO's tab: New QSO in front, the Log Table behind its tab and still open");
                        }
                        chooseLayout(0);  // as it was
                        pump(0.3);
                        CHECK(framesOf().size() == before && frameShowing(qwL) && frameShowing(tw) && frameShowing(qwL) != frameShowing(tw),
                              "The layout chosen again: a frame each, no tabs");
                        // The Map's list is hidden while the Log Table shares the console. The Log Table's frame
                        // closed, then the Map's: the Map opens in its place again. In a layout without it, the Map
                        // opens on its own with its list at its size (it came back with no height, its search
                        // field's button over the status bar).
                        auto closeFrameOf = [&](NSWindow *w) {
                            NSView *f = frameShowing(w);
                            NSButton *close = nil;
                            std::function<void(NSView *)> seek = [&](NSView *v) {
                                if ([v isKindOfClass:NSButton.class] && [v.toolTip isEqualToString:@"Close this frame"]) close = (NSButton *)v;
                                for (NSView *k in v.subviews) seek(k);
                            };
                            if (f) seek(f);
                            [close performClick:nil];
                            pump(0.3);
                            return close != nil;
                        };
                        chooseLayout(8);  // Map over the log, QSO on the right
                        pump(0.3);
                        NSView *mapList = viewWithIdentifier(mapw0.contentView, @"map.list");
                        bool hiddenWithLog = mapList.hidden;
                        bool closedBoth = closeFrameOf(tw) && closeFrameOf(mapw0);
                        run("Map & Explorer...");
                        pump(0.5);
                        bool mapBack = frameShowing(mapw0) != nil;
                        chooseLayout(5);  // QSO and log only: no Map
                        pump(0.3);
                        run("Map & Explorer...");
                        pump(0.5);
                        mapList = viewWithIdentifier(mapw0.contentView, @"map.list");
                        CHECK(hiddenWithLog && closedBoth && mapBack && mapw0.visible && !frameShowing(mapw0) && mapList && !mapList.hidden &&
                                  NSHeight(mapList.frame) >= 110 && overlaps(mapw0.contentView) == 0,
                              "The Map's frame closed: it opens in its place again (%d); on its own, its list shown at its size (%.0f high)", mapBack,
                              NSHeight(mapList.frame));
                        [mapw0 performClose:nil];
                        chooseLayout(0);
                        pump(0.3);
                        {  // The frame's actions menu: what a drag does, from the keyboard and VoiceOver
                            auto actions = [&](NSWindow *w) -> NSMenu * {
                                NSView *f = frameShowing(w);
                                NSPopUpButton *more = f ? (NSPopUpButton *)viewWithIdentifier(f, @"frame.actions") : nil;
                                if (more) [more.menu.delegate menuNeedsUpdate:more.menu];  // as when it opens
                                return more.menu;
                            };
                            auto act = [&](NSMenu *m, NSString *ident, NSString *sub) {
                                for (NSMenuItem *mi in m.itemArray) {
                                    if (![mi.identifier isEqualToString:ident]) continue;
                                    if (!sub) return mi.enabled ? ([m performActionForItemAtIndex:[m indexOfItem:mi]], pump(0.3), true) : false;
                                    for (NSMenuItem *k in mi.submenu.itemArray)
                                        if ([k.title isEqualToString:sub]) return [mi.submenu performActionForItemAtIndex:[mi.submenu indexOfItem:k]], pump(0.3), true;
                                }
                                return false;
                            };
                            auto detailsCall = [&]() -> NSString * {
                                for (NSWindow *w in NSApp.windows)
                                    if ([w.title isEqualToString:@"QSO Details"] && panelShown(w))
                                        return ((NSTextField *)viewWithIdentifier(panelView(w), @"qsodetails.call")).stringValue ?: @"";
                                return @"(closed)";
                            };
                            NSWindow *qdw = nil;
                            for (NSWindow *w in NSApp.windows)
                                if ([w.title isEqualToString:@"QSO Details"]) qdw = w;
                            auto typeCall = [&](NSString *c) {
                                qsoControl(qwL, @"CALL").stringValue = c;
                                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qwL, @"CALL")];
                                pump(0.4);
                            };
                            typeCall(@"W9DET");
                            NSString *shownFirst = detailsCall();
                            bool closed = qdw && act(actions(qdw), @"frame.actions.close", nil) && !qdw.visible;
                            typeCall(@"W9NEW");  // QSO Details closed: not worked out
                            NSMenu *qsoActions = actions(qwL);
                            bool splitOff = true;
                            for (NSMenuItem *mi in qsoActions.itemArray)
                                if ([mi.identifier isEqualToString:@"frame.actions.split"]) splitOff = !mi.enabled;
                            bool added = act(qsoActions, @"frame.actions.addTab", @"QSO Details");
                            NSView *both = frameShowing(qdw);
                            NSArray *items = [both valueForKey:@"items"];
                            CHECK([shownFirst isEqualToString:@"W9DET"] && closed && splitOff && added && items.count == 2 && [detailsCall() isEqualToString:@"W9NEW"],
                                  "Frame actions: Close closes QSO Details; Add Tab opens it as a tab in New QSO's frame, worked out for the call as it "
                                  "opens (%s, then %s); Move to Its Own Frame off with one tab",
                                  shownFirst.UTF8String, detailsCall().UTF8String);
                            size_t tabbed = framesOf().size();
                            bool split = act(actions(qdw), @"frame.actions.split", nil);
                            CHECK(split && framesOf().size() == tabbed + 1 && frameShowing(qdw) && frameShowing(qwL) && frameShowing(qdw) != frameShowing(qwL) &&
                                      [[frameShowing(qwL) valueForKey:@"items"] count] == 1,
                                  "Frame actions: Move QSO Details to Its Own Frame gives it a frame again (%zu to %zu frames)", tabbed, framesOf().size());
                            bool logTab = act(actions(qwL), @"frame.actions.addTab", @"Log Table");
                            CHECK(logTab && frameShowing(tw) && !frameShowing(qwL) && [[frameShowing(tw) valueForKey:@"items"] count] == 2,
                                  "Frame actions: Add Tab moves the Log Table from its frame into New QSO's, in front of it");
                            typeCall(@"");
                            chooseLayout(0);
                            pump(0.3);
                        }
                        {  // Regions: a frame's region split in two (Split Down), its frames side by side, a frame to the console's edge,
                           // one dropped near another's edge; a panel chosen into a frame too small for it gets the room it needs; and
                           // the layout keeps all of it (a closed panel's place too) until Restore Default Layout.
                            auto menuOf = [&](NSWindow *w) -> NSMenu * {
                                NSView *f = frameShowing(w);
                                NSPopUpButton *more = f ? (NSPopUpButton *)viewWithIdentifier(f, @"frame.actions") : nil;
                                if (more) [more.menu.delegate menuNeedsUpdate:more.menu];
                                return more.menu;
                            };
                            auto item = [&](NSMenu *m, NSString *ident) -> NSMenuItem * {
                                for (NSMenuItem *mi in m.itemArray)
                                    if ([mi.identifier isEqualToString:ident]) return mi;
                                return nil;
                            };
                            auto choose = [&](NSMenuItem *mi, NSString *sub) {
                                NSMenu *m = sub ? mi.submenu : mi.menu;
                                NSInteger at = sub ? [m indexOfItemWithTitle:sub] : [m indexOfItem:mi];
                                if (!mi || at < 0 || !(sub ? [m itemAtIndex:at] : mi).enabled) return false;
                                [m performActionForItemAtIndex:at];
                                pump(0.4);
                                [host.contentView layoutSubtreeIfNeeded];
                                return true;
                            };
                            auto rectOf = [&](NSWindow *w) {
                                NSView *f = frameShowing(w);
                                return f ? [f convertRect:f.bounds toView:nil] : NSZeroRect;
                            };
                            NSWindow *qdw = nil;
                            for (NSWindow *w in NSApp.windows)
                                if ([w.title isEqualToString:@"QSO Details"]) qdw = w;
                            chooseLayout(8);  // the Map over the log, New QSO on the right
                            pump(0.3);
                            size_t frames = framesOf().size();
                            NSMenu *qsoMenu = menuOf(qwL);
                            bool aloneInRow = !item(qsoMenu, @"frame.actions.oneAbove").state && item(qsoMenu, @"frame.actions.sideBySide").state;
                            bool splitDown = choose(item(qsoMenu, @"frame.actions.splitDown"), @"QSO Details");
                            if (!qdw)
                                for (NSWindow *w in NSApp.windows)
                                    if ([w.title isEqualToString:@"QSO Details"]) qdw = w;
                            NSRect q = rectOf(qwL), d = rectOf(qdw);
                            CHECK(aloneInRow && splitDown && framesOf().size() == frames + 1 && std::fabs(NSMinX(q) - NSMinX(d)) < 2 && NSMaxY(d) <= NSMinY(q) + 2 &&
                                      std::fabs(NSWidth(q) - NSWidth(d)) < 2,
                                  "Split Down: New QSO's region in two, QSO Details below it (%s under %s)", NSStringFromRect(d).UTF8String,
                                  NSStringFromRect(q).UTF8String);
                            NSMenu *detailsMenu = menuOf(qdw);
                            bool above = item(detailsMenu, @"frame.actions.oneAbove").state == NSControlStateValueOn;
                            bool turned = choose(item(detailsMenu, @"frame.actions.sideBySide"), nil);
                            q = rectOf(qwL), d = rectOf(qdw);
                            CHECK(above && turned && std::fabs(NSMinY(q) - NSMinY(d)) < 2 && NSMinX(d) >= NSMaxX(q) - 2,
                                  "Side by Side: New QSO and QSO Details beside each other (%s, %s)", NSStringFromRect(q).UTF8String, NSStringFromRect(d).UTF8String);
                            NSRect all = [framesOf().front().superview convertRect:framesOf().front().superview.bounds toView:nil];
                            for (NSView *f : framesOf()) all = NSUnionRect(all, [f convertRect:f.bounds toView:nil]);
                            bool moved = choose(item(menuOf(qdw), @"frame.actions.move"), @"To the Left Edge");
                            d = rectOf(qdw);
                            CHECK(moved && std::fabs(NSMinX(d) - NSMinX(all)) < 2 && NSHeight(d) >= NSHeight(all) - 2,
                                  "Move Frame to the left edge: QSO Details the whole height on the left (%s in %s)", NSStringFromRect(d).UTF8String,
                                  NSStringFromRect(all).UTF8String);
                            // QSO Details' frame dropped near the bottom edge of the log's: below the log, the log's region in two.
                            NSView *df = frameShowing(qdw), *lfr = frameShowing(tw);
                            FakeDrag *edge = [[FakeDrag alloc] init];
                            edge.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
                            [edge.draggingPasteboard clearContents];
                            [edge.draggingPasteboard setString:[[df valueForKey:@"index"] stringValue] forType:@"org.nextpad.adiflint.frame"];
                            NSRect lr = [lfr convertRect:lfr.bounds toView:nil];
                            edge.draggingLocation = NSMakePoint(NSMidX(lr), NSMinY(lr) + 6);
                            bool edgeMarked = [(id<NSDraggingDestination>)lfr draggingUpdated:(id<NSDraggingInfo>)(id)edge] == NSDragOperationMove && !lfr.layer.borderWidth;
                            bool edgeDropped = [(id<NSDraggingDestination>)lfr performDragOperation:(id<NSDraggingInfo>)(id)edge];
                            pump(0.4);
                            [host.contentView layoutSubtreeIfNeeded];
                            NSRect l = rectOf(tw);
                            d = rectOf(qdw);
                            CHECK(edgeMarked && edgeDropped && NSMaxY(d) <= NSMinY(l) + 2 && std::fabs(NSMinX(d) - NSMinX(l)) < 2,
                                  "A frame dropped near the log's bottom edge: below the log (%s under %s)", NSStringFromRect(d).UTF8String, NSStringFromRect(l).UTF8String);
                            // The Map chosen in QSO Details' frame (the header's menu): they swap, and the Map's frame gets what the Map needs.
                            NSPopUpButton *contents = nil;
                            std::function<void(NSView *)> seekChoice = [&](NSView *v) {
                                if ([v isKindOfClass:NSPopUpButton.class] && [v.accessibilityLabel isEqualToString:@"Frame contents"]) contents = (NSPopUpButton *)v;
                                for (NSView *k in v.subviews) seekChoice(k);
                            };
                            seekChoice(frameShowing(qdw));
                            [contents selectItemWithTitle:@"Interactive Map"];
                            [contents sendAction:contents.action to:contents.target];
                            pump(0.4);
                            [host.contentView layoutSubtreeIfNeeded];
                            NSRect m = rectOf(mapw0);
                            CHECK(contents && NSWidth(m) >= 720 - 1 && NSHeight(m) >= 460 + 24 - 1 && frameShowing(qdw),
                                  "The Map chosen in a small frame: it swaps in, its frame at least the Map's least size (%s)", NSStringFromRect(m).UTF8String);
                            // The layout keeps it all: another chosen, then this one again; a closed panel's place too.
                            closeFrameOf(tw);
                            NSMenu *options = layouts.firstObject.menu;
                            chooseAsChanged(0);
                            pump(0.3);
                            chooseAsChanged(8);
                            pump(0.3);
                            bool kept = frameShowing(qdw) != nil && !frameShowing(tw);
                            [options.delegate menuNeedsUpdate:options];
                            bool resettable = item(options, @"org.nextpad.adiflint.layouts.reset").enabled;
                            NSButton *logButton = (NSButton *)viewWithIdentifier(mapw0.contentView, @"map.logtable");
                            [logButton performClick:nil];
                            pump(0.4);
                            bool placed = frameShowing(tw) != nil && panelShown(tw);
                            bool reset = resetLayout(options);
                            pump(0.4);
                            [options.delegate menuNeedsUpdate:options];
                            CHECK(kept && resettable && logButton && placed && reset && !frameShowing(qdw) && frameShowing(tw) && frameShowing(mapw0) &&
                                      framesOf().size() == frames && !item(options, @"org.nextpad.adiflint.layouts.reset").enabled,
                                  "Another layout and back: the changes kept, the Log Table opening in its place (%d %d); Restore Default Layout: as the layout comes", kept,
                                  placed);
                            chooseLayout(0);
                            pump(0.3);
                        }
                        {  // Night Mode in the console: themed once, by the console; a panel that leaves it themed on its own again
                            auto filtersAbove = [&](NSView *v) {
                                int n = 0;
                                for (NSView *p = v; p; p = p.superview) n += p.contentFilters.count > 0;
                                return n;
                            };
                            chooseLayout(8);  // the Map, the log and New QSO in the console
                            pump(0.3);
                            NSView *call = qsoControl(qwL, @"CALL"), *workflow = viewWithIdentifier(mapw0.contentView, @"map.workflow");
                            run("Night Mode");
                            pump(0.2);
                            int qsoOn = filtersAbove(call), mapOn = filtersAbove(workflow);
                            bool dark = [host.appearance.name isEqualToString:NSAppearanceNameDarkAqua];
                            chooseLayout(0);  // the Map out of the console
                            pump(0.3);
                            run("Map & Explorer...");
                            pump(0.3);
                            int alone = filtersAbove(workflow);
                            bool own = workflow.window == mapw0 && mapw0.visible;
                            run("Night Mode");
                            pump(0.2);
                            CHECK(dark && qsoOn == 1 && mapOn == 1 && own && alone == 1 && filtersAbove(call) == 0 && filtersAbove(workflow) == 0,
                                  "Night Mode in the console: New QSO and the Map tinted once, by the console (%d, %d); the Map on its own tinted by its "
                                  "window (%d); off, none (%d, %d)",
                                  qsoOn, mapOn, alone, filtersAbove(call), filtersAbove(workflow));
                            [mapw0 performClose:nil];
                            pump(0.2);
                        }
                        {  // Map Style as a tab beside the Map in the console (the frame's Add Tab), then closed
                            chooseLayout(8);
                            pump(0.3);
                            NSView *mapFrame = frameShowing(mapw0);
                            NSPopUpButton *more = mapFrame ? (NSPopUpButton *)viewWithIdentifier(mapFrame, @"frame.actions") : nil;
                            [more.menu.delegate menuNeedsUpdate:more.menu];
                            NSMenuItem *addTab = nil;
                            for (NSMenuItem *mi in more.menu.itemArray)
                                if ([mi.identifier isEqualToString:@"frame.actions.addTab"]) addTab = mi;
                            NSInteger styleAt = [addTab.submenu indexOfItemWithTitle:@"Map Appearance"];
                            if (styleAt >= 0) [addTab.submenu performActionForItemAtIndex:styleAt];
                            pump(0.4);
                            NSWindow *styleW = windowIdentified(@"map.style.window");
                            NSView *tabbed = frameShowing(styleW);
                            NSArray *items = [tabbed valueForKey:@"items"];
                            CHECK(styleAt >= 0 && [styleW valueForKey:@"dockHost"] == host && tabbed && items.count == 2 && !frameShowing(mapw0) &&
                                      viewWithIdentifier(tabbed, @"map.style"),
                                  "Map Style as a tab in the Map's frame: in front, the Map behind its tab");
                            [styleW performClose:nil];  // its frame's tab closes
                            pump(0.3);
                            CHECK(!styleW.visible && frameShowing(mapw0) && [[frameShowing(mapw0) valueForKey:@"items"] count] == 1,
                                  "Map Style closed: the Map alone in its frame again");
                            chooseLayout(0);
                            pump(0.3);
                        }
                        {  // Save Layout As...: the console as it is, the Map's panes too, as a layout of your own; chosen again; deleted
                            NSMenu *options = layouts.firstObject.menu;
                            auto item = [&](NSString *ident) -> NSMenuItem * {
                                [options.delegate menuNeedsUpdate:options];  // as when it opens
                                for (NSMenuItem *mi in options.itemArray)
                                    if ([mi.identifier isEqualToString:ident]) return mi;
                                return nil;
                            };
                            auto ini = [&]() {
                                return [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil] ?: @"";
                            };
                            chooseLayout(8);  // Map over the log, QSO on the right
                            pump(0.3);
                            NSButton *sideToggle = (NSButton *)viewWithIdentifier(mapw0.contentView, @"map.sidebar.toggle");
                            NSView *sidebar = viewWithIdentifier(mapw0.contentView, @"map.sidebar");
                            if (sideToggle.state == NSControlStateValueOn) [sideToggle performClick:nil];
                            pump(0.2);
                            bool sideHidden = sidebar.hidden;
                            NSMenuItem *saveAs = item(@"org.nextpad.adiflint.layouts.save");
                            bool canSave = saveAs.enabled;
                            if (saveAs) [options performActionForItemAtIndex:[options indexOfItem:saveAs]];
                            pump(0.3);
                            NSWindow *sheet = host.attachedSheet;
                            NSTextField *name = sheet ? (NSTextField *)viewWithIdentifier(sheet.contentView, @"layouts.name") : nil;
                            NSButton *ok = sheet ? (NSButton *)viewWithIdentifier(sheet.contentView, @"layouts.save") : nil;
                            name.stringValue = @"  Test Evening  ";
                            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:name];
                            NSString *okTitle = ok.title;
                            [ok performClick:nil];
                            pump(0.3);
                            NSMenuItem *mine = item(@"org.nextpad.adiflint.layouts.mine.Test Evening");
                            NSString *saved = ini();
                            CHECK(sideHidden && canSave && sheet && name && [okTitle isEqualToString:@"Save"] && !host.attachedSheet && mine &&
                                      mine.state == NSControlStateValueOn && [saved containsString:@"consoleLayouts={\"v\":1,\"layouts\":[{\"name\":\"Test Evening\""] &&
                                      [saved containsString:@"\"selected\":true,\"sidebar\":false}}}}]}"] && removeLayout.enabled,
                                  "Save Layout As...: a sheet for its name; the console and the Map's hidden sidebar kept as \"Test Evening\", listed and ticked");
                            chooseLayout(0);
                            pump(0.3);
                            [sideToggle performClick:nil];  // the sidebar shown again outside your layout
                            pump(0.2);
                            mine = item(@"org.nextpad.adiflint.layouts.mine.Test Evening");
                            bool unticked = mine.state == NSControlStateValueOff && !mapw0.visible;
                            bool deleteDisabled = !removeLayout.enabled;
                            if (mine) [options performActionForItemAtIndex:[options indexOfItem:mine]];
                            pump(0.5);
                            CHECK(unticked && deleteDisabled && mapw0.visible && frameShowing(mapw0) && frameShowing(tw) && frameShowing(qwL) && sidebar.hidden &&
                                      item(@"org.nextpad.adiflint.layouts.mine.Test Evening").state == NSControlStateValueOn,
                                  "Your layout chosen: the Map, the log and New QSO back in their frames, the Map's sidebar hidden as it was saved");
                            if (saveAs) [options performActionForItemAtIndex:[options indexOfItem:saveAs]];
                            pump(0.3);
                            sheet = host.attachedSheet;
                            name = sheet ? (NSTextField *)viewWithIdentifier(sheet.contentView, @"layouts.name") : nil;
                            ok = sheet ? (NSButton *)viewWithIdentifier(sheet.contentView, @"layouts.save") : nil;
                            NSString *offered = name.stringValue, *again = ok.title;
                            [(NSButton *)viewWithIdentifier(sheet.contentView, @"layouts.cancel") performClick:nil];
                            pump(0.2);
                            CHECK([offered isEqualToString:@"Test Evening"] && [again isEqualToString:@"Replace"] && !host.attachedSheet,
                                  "Save Layout As... again: your layout's name offered, Replace; Cancel keeps it as it was (%s, %s)", offered.UTF8String, again.UTF8String);
                            [sideToggle performClick:nil];
                            pump(0.2);
                            NSMenuItem *remove = item(@"org.nextpad.adiflint.layouts.delete");
                            NSMenuItem *gone = remove.submenu.itemArray.firstObject;
                            if (gone) [remove.submenu performActionForItemAtIndex:0];
                            pump(0.2);
                            CHECK(remove.enabled && [remove.title isEqualToString:@"Delete Saved Layout..."] &&
                                      [gone.title isEqualToString:@"Test Evening"] && !item(@"org.nextpad.adiflint.layouts.mine.Test Evening") &&
                                      !item(@"org.nextpad.adiflint.layouts.delete").enabled && ![ini() containsString:@"Test Evening"] && !sidebar.hidden,
                                  "Delete Saved Layout: your layout gone from the menu and settings; the console stays as it is");
                            chooseLayout(0);
                            pump(0.3);
                        }
                    }
                    [host performClose:nil];
                    pump(0.2);
                    CHECK(!host.visible && !qwL.visible && !mapw0.visible && !tw.visible,
                          "Operating Console closes with its frames");
                    {  // After all the docking above, each panel's own view keeps none of the least sizes its frames gave it
                        // (WINDOWING_ARCHITECTURE.md G18: those constraints sit on the view, so leaving a frame kept them).
                        auto leftover = [](NSWindow *w, CGFloat width) {
                            int n = 0;
                            NSView *c = w.contentView;
                            for (NSLayoutConstraint *k in c.constraints)
                                if (k.firstItem == c && !k.secondItem && k.relation == NSLayoutRelationGreaterThanOrEqual &&
                                    k.firstAttribute == NSLayoutAttributeWidth && k.constant == width)
                                    ++n;
                            return n;
                        };
                        int mapLeft = leftover(mapw0, 720), logLeft = leftover(tw, 380);  // the panel table's least sizes, Windowing/Panels.mm
                        CHECK(mapLeft == 0 && logLeft == 0, "Undocked, the Map and the Log Table keep none of the console's least sizes (%d, %d left)",
                              mapLeft, logLeft);
                    }
                    // The Map again, on its own (the tests after use it): as a user would, from the menu.
                    run("Map & Explorer...");
                    pump(0.3);
                    CHECK(mapw.visible && mapw.contentView.window == mapw && [viewWithIdentifier(mapw.contentView, @"map.workflow") window] == mapw,
                          "Map & Explorer after the console closed: the Map in its own window again");
                    {  // Start Contest: the console in the Contest layout (New QSO over the log, the Map beside them), then the Contest window
                        run("Start Contest...");
                        pump(0.5);
                        NSWindow *contestW = nil;
                        for (NSWindow *w in NSApp.windows)
                            if (w.visible && viewWithIdentifier(w.contentView, @"contest.preset")) contestW = w;
                        NSWindow *qwC = qsoWindow();
                        CHECK(host.visible && [mapw valueForKey:@"dockHost"] == host && dockedIn(tw) == host && dockedIn(qwC) == host &&
                                  !panelShown(windowTitled(@"QSO Details")) && contestW,
                              "Start Contest: the console in the Contest layout (New QSO, the log, the Map), and the Contest window");
                        [contestW performClose:nil];
                        [host performClose:nil];
                        pump(0.3);
                        run("Map & Explorer...");
                        pump(0.3);
                    }
                }

                // Off and on again: PSKReporter isn't asked again within five minutes; the cluster closes and reconnects.
                setBox(mapBox(@"show", @"spots"), false);
                for (int k = 0; k < 20 && !clientClosed; ++k) pump(0.1);
                CHECK(clientClosed, "hiding the layer closes the cluster connection");
                setBox(mapBox(@"show", @"spots"), true);
                pump(0.5);
                req = requests();
                CHECK(count(req, "PSKREPORTER ") == 1 && count(req, "SPOTHOLE ") == 1,
                      "shown again: PSKReporter not asked again within five minutes, nor Spothole within two");

                // Live's Quick Views: the spots by what they mean for the log. Each workflow is as it was left when
                // you come back to it.
                {
                    NSSegmentedControl *wf = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.workflow");
                    NSTableView *views = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.views");
                    NSTableView *rowsTable = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
                    NSSegmentedControl *listKind = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
                    auto toWorkflow = [&](NSInteger w) {
                        wf.selectedSegment = w;
                        [wf sendAction:wf.action to:wf.target];
                        pump(0.3);
                    };
                    auto isOn = [&](NSString *kind, NSString *layer) { return mapBox(kind, layer).state == NSControlStateValueOn; };
                    auto viewCount = [&](NSInteger row) -> NSString * {
                        NSView *c = [views.delegate tableView:views viewForTableColumn:views.tableColumns.firstObject row:row];
                        for (NSView *v in c.subviews)
                            if ([v.identifier isEqualToString:@"count"]) return ((NSTextField *)v).stringValue;
                        return @"";
                    };
                    listKind.selectedSegment = 3;  // the spots' list
                    [listKind sendAction:listKind.action to:listKind.target];
                    {  // Live's toolbar: its DXCC menu chooses the Quick View; its program menu keeps POTA's spots, or none.
                        NSPopUpButton *dxccMenu = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.dxccNeed");
                        NSPopUpButton *potaMenu = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.pota");
                        [dxccMenu selectItemWithTitle:@"New band"];
                        [dxccMenu sendAction:dxccMenu.action to:dxccMenu.target];
                        pump(0.3);
                        bool newBand = views.selectedRow == 3 && [rowsTable.dataSource numberOfRowsInTableView:rowsTable] == 1;
                        std::string nbRows = std::to_string((long)views.selectedRow) + ":";
                        for (NSInteger r = 0; r < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++r) nbRows += std::string(" ") + cell(rowsTable, r, @"call").UTF8String;
                        [dxccMenu selectItemAtIndex:0];
                        [dxccMenu sendAction:dxccMenu.action to:dxccMenu.target];
                        [potaMenu selectItemWithTitle:@"POTA only"];
                        [potaMenu sendAction:potaMenu.action to:potaMenu.target];
                        pump(0.3);
                        bool potaOnly = [rowsTable.dataSource numberOfRowsInTableView:rowsTable] == 1 && [cell(rowsTable, 0, @"call") isEqualToString:@"K9ABC"];
                        NSString *clearTitle = ((NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.clear")).title;
                        [potaMenu selectItemAtIndex:0];
                        [potaMenu sendAction:potaMenu.action to:potaMenu.target];
                        pump(0.3);
                        CHECK(!dxccMenu.hidden && newBand && potaOnly && [clearTitle isEqualToString:@"Clear (1)"] && views.selectedRow == 0 &&
                                  [rowsTable.dataSource numberOfRowsInTableView:rowsTable] > 1,
                              "Live's DXCC menu (New band: %d [%s]) and program menu (POTA only: %d; %s)", newBand, nbRows.c_str(), potaOnly, clearTitle.UTF8String);
                    }
                    {  // Live's toolbar: when the feeds last brought spots; how new and from which source.
                        NSPopUpButton *age = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.age");
                        NSPopUpButton *source = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.source");
                        NSString *scopeNow = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.scope")).stringValue;
                        bool shownInLive = !age.hidden && !source.hidden && source.numberOfItems == 5;  // All, and Spothole, DX cluster, PSKReporter, ClubsOTA
                        [source selectItemAtIndex:1];  // Spothole only
                        [source sendAction:source.action to:source.target];
                        pump(0.2);
                        NSInteger onlySpothole = [rowsTable.dataSource numberOfRowsInTableView:rowsTable];
                        [source selectItemAtIndex:0];
                        [source sendAction:source.action to:source.target];
                        pump(0.2);
                        NSInteger all = [rowsTable.dataSource numberOfRowsInTableView:rowsTable];
                        CHECK(shownInLive && [scopeNow containsString:@"updated"] && onlySpothole <= all && source.indexOfSelectedItem == 0 &&
                                  [age.titleOfSelectedItem isEqualToString:@"Last 30 minutes"],
                              "Live's toolbar: %s; age and source menus (%ld of %ld rows from Spothole)", scopeNow.UTF8String, (long)onlySpothole, (long)all);
                    }
                    CHECK(wf.selectedSegment == 1 && [views.dataSource numberOfRowsInTableView:views] == 9 && [viewCount(3) isEqualToString:@"1"] &&
                              viewCount(1).integerValue == viewCount(2).integerValue + 1 && [viewCount(7) isEqualToString:@"0"],
                          "Live's Quick Views: Needed on its band %s (New DXCC %s), New band %s, My watch list %s", viewCount(1).UTF8String,
                          viewCount(2).UTF8String, viewCount(3).UTF8String, viewCount(7).UTF8String);
                    [views selectRowIndexes:[NSIndexSet indexSetWithIndex:3] byExtendingSelection:NO];  // New band: 1A0KM (40m, new for the SMOM)
                    pump(0.2);
                    CHECK([rowsTable.dataSource numberOfRowsInTableView:rowsTable] == 1 && [cell(rowsTable, 0, @"call") isEqualToString:@"1A0KM"] &&
                              [cell(rowsTable, 0, @"need") isEqualToString:@"New on 40m"],
                          "New band: only 1A0KM on the map and in the list, new on 40m (%ld, %s)", (long)[rowsTable.dataSource numberOfRowsInTableView:rowsTable],
                          cell(rowsTable, 0, @"need").UTF8String);
                    // The selected panel's facts for the spot, and the row's own menu.
                    [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
                    [rowsTable.delegate tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification object:rowsTable]];
                    NSMutableArray *factLabels = [NSMutableArray array];
                    collect(viewWithIdentifier(mapw.contentView, @"map.chosen.facts"), NSTextField.class, factLabels);
                    NSMutableArray *factTexts = [NSMutableArray array];
                    for (NSTextField *f in factLabels) [factTexts addObject:f.stringValue];
                    NSString *facts = [factTexts componentsJoinedByString:@"|"];
                    CHECK([facts containsString:@"Frequency|7.010 MHz (40m)"] && [facts containsString:@"Spotter|IK0XYZ"] && [facts containsString:@"Grid|Unavailable"] &&
                              [facts containsString:@"Name|not in your log"],
                          "the spot's facts: %s", facts.UTF8String);
                    // With QRZ.com as New QSO's Look up, the name of a call not in the log is asked of it, once.
                    {
                        NSWindow *qwName = qsoWindow();
                        NSStackView *lr = qwName ? lookupRow(qwName) : nil;
                        NSPopUpButton *lookupPop = lr ? (NSPopUpButton *)lr.arrangedSubviews[1] : nil;
                        [lookupPop selectItemWithTag:2];
                        [lookupPop sendAction:lookupPop.action to:lookupPop.target];
                        auto nameFact = [&]() -> std::string {
                            NSMutableArray *labels = [NSMutableArray array];
                            collect(viewWithIdentifier(mapw.contentView, @"map.chosen.facts"), NSTextField.class, labels);
                            for (NSUInteger i = 0; i + 1 < labels.count; ++i)
                                if ([((NSTextField *)labels[i]).stringValue isEqualToString:@"Name"]) return ((NSTextField *)labels[i + 1]).stringValue.UTF8String;
                            return "(none)";
                        };
                        [rowsTable.delegate tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification object:rowsTable]];
                        std::string first = nameFact();
                        for (int k = 0; k < 30 && nameFact().find("asking") != std::string::npos; ++k) pump(0.1);
                        CHECK(lookupPop && (first == "asking QRZ.com..." || first == "not in your log or QRZ.com") &&
                                  nameFact() == "not in your log or QRZ.com",
                              "a spot's name from QRZ.com: '%s', then '%s'", first.c_str(), nameFact().c_str());
                        [lookupPop selectItemWithTitle:@"Country data"];
                        [lookupPop sendAction:lookupPop.action to:lookupPop.target];
                    }
                    NSMenu *rowMenu = rowsTable.menu;
                    [rowMenu.delegate menuNeedsUpdate:rowMenu];
                    NSMutableArray *menuTitles = [NSMutableArray array];
                    for (NSMenuItem *i in rowMenu.itemArray) [menuTitles addObject:i.title];
                    CHECK([[menuTitles componentsJoinedByString:@","] isEqualToString:@"New QSO,Center,Zoom to It,Watch 1A0KM"], "a spot's own menu: %s",
                          [menuTitles componentsJoinedByString:@","].UTF8String);
                    // Watch: the station on your watch list; a star in the list, first among the spots, in My watch
                    // list and under the bell, whose menu chooses it.
                    NSButton *watch = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.watch");
                    NSButton *bell = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.bell");
                    CHECK(watch && !watch.hidden && [watch.title isEqualToString:@"Watch"] && bell && bell.title.length == 0, "Watch shown for the spot (%s)",
                          watch.title.UTF8String);
                    [watch performClick:nil];
                    pump(0.2);
                    CHECK([watch.title isEqualToString:@"Watching"] && [bell.title isEqualToString:@"1"] && [viewCount(7) isEqualToString:@"1"] &&
                              [cell(rowsTable, 0, @"watch") isEqualToString:@"\u2605"] && [cell(rowsTable, 0, @"need") hasPrefix:@"Watched + New on 40m"] &&
                              labelContaining(viewWithIdentifier(mapw.contentView, @"map.selected"), @"On your watch list (1A0KM)"),
                          "watched: %s, bell %s, My watch list %s, %s", watch.title.UTF8String, bell.title.UTF8String, viewCount(7).UTF8String,
                          cell(rowsTable, 0, @"need").UTF8String);
                    NSMenu *bellMenu = bell.menu;  // also its right-click menu
                    [bellMenu.delegate menuNeedsUpdate:bellMenu];
                    NSInteger bellSpot = -1;
                    for (NSInteger k = 0; k < bellMenu.numberOfItems; ++k)
                        if ([[bellMenu itemAtIndex:k].title hasPrefix:@"1A0KM  7.010"]) bellSpot = k;
                    CHECK(bellMenu.numberOfItems > 2 && [[bellMenu itemAtIndex:0].title isEqualToString:@"1 watched station spotted"] && bellSpot == 1 &&
                              [[bellMenu itemAtIndex:bellMenu.numberOfItems - 1].title isEqualToString:@"Edit Watch List..."],
                          "the bell's menu: %s, %s", [bellMenu itemAtIndex:0].title.UTF8String, bellMenu.numberOfItems > 1 ? [bellMenu itemAtIndex:1].title.UTF8String : "");
                    [views selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];  // All spots: the watched one first, best opportunity
                    pump(0.2);
                    CHECK([cell(rowsTable, 0, @"call") isEqualToString:@"1A0KM"], "the watched station first among all the spots (%s)",
                          cell(rowsTable, 0, @"call").UTF8String);
                    [rowsTable deselectAll:nil];
                    if (bellSpot >= 0) [bellMenu performActionForItemAtIndex:bellSpot];
                    pump(0.2);
                    CHECK(rowsTable.selectedRow == 0 && [cell(rowsTable, 0, @"call") isEqualToString:@"1A0KM"] && [watch.title isEqualToString:@"Watching"],
                          "the bell's 1A0KM chooses its spot (row %ld)", (long)rowsTable.selectedRow);
                    // The editor: the list as tokens; emptied, nothing is watched.
                    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.watch.edit") performClick:nil];
                    pump(0.2);
                    NSTokenField *tokens = nil;
                    for (NSWindow *w in NSApp.windows)
                        if (!tokens) tokens = (NSTokenField *)viewWithIdentifier(w.contentView, @"map.watch.tokens");
                    CHECK(tokens && [[(NSArray *)tokens.objectValue componentsJoinedByString:@","] isEqualToString:@"1A0KM"], "the watch list's editor: %s",
                          [[(NSArray *)tokens.objectValue componentsJoinedByString:@","] UTF8String]);
                    tokens.objectValue = @[];
                    [tokens sendAction:tokens.action to:tokens.target];
                    pump(0.2);
                    CHECK([watch.title isEqualToString:@"Watch"] && bell.title.length == 0 && [viewCount(7) isEqualToString:@"0"],
                          "emptied: nothing watched (%s, bell %s)", watch.title.UTF8String, bell.title.UTF8String);
                    for (NSWindow *w in [NSApp.windows copy])
                        if (viewWithIdentifier(w.contentView, @"map.watch.tokens")) [w orderOut:nil];
                    [views selectRowIndexes:[NSIndexSet indexSetWithIndex:3] byExtendingSelection:NO];  // New band again, for the picture
                    pump(0.2);
                    [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
                    [rowsTable.delegate tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification object:rowsTable]];
                    {  // The path from your station to the chosen spot: dashed in the accent colour, its distance and bearing in a tag
                       // at its middle (EN52WA to the SMOM's centre, over the Atlantic); none with nothing chosen.
                        [findButton(mapw.contentView, @"World") performClick:nil];
                        double la1 = 42.0 * M_PI / 180, lo1 = -89.0 * M_PI / 180, la2 = 41.9 * M_PI / 180, lo2 = 12.4 * M_PI / 180;
                        double x = std::cos(la1) * std::cos(lo1) + std::cos(la2) * std::cos(lo2), y = std::cos(la1) * std::sin(lo1) + std::cos(la2) * std::sin(lo2),
                               z = std::sin(la1) + std::sin(la2);
                        NSPoint mid = pointFor(std::atan2(y, x) * 180 / M_PI, std::atan2(z, std::hypot(x, y)) * 180 / M_PI);
                        NSColor *accent = [NSColor.controlAccentColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
                        (void)accent;
                        auto tagNear = [&]() {  // the tag's blue (the accent, as the view draws it) round the middle, in many places
                            NSBitmapImageRep *rep = mapImage();
                            int blue = 0;
                            for (int dx = -60; dx <= 60; dx += 3)
                                for (int dy = -6; dy <= 6; dy += 3) {
                                    NSColor *c = colourAt(rep, NSMakePoint(mid.x + dx, mid.y + dy));
                                    blue += c && c.blueComponent > 0.85 && c.blueComponent - c.redComponent > 0.5;
                                }
                            return blue >= 12;
                        };
                        bool withPath = tagNear();
                        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, pointFor(-140, -50), 1)];  // the empty Pacific
                        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, pointFor(-140, -50), 1)];
                        bool without = tagNear();
                        CHECK(withPath && !without, "the chosen spot's path from your station, its distance in a tag at the middle (%d, then %d)", withPath,
                              without);
                        [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
                        [rowsTable.delegate tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification
                                                                                                        object:rowsTable]];
                    }
                    snapshot(mapw, "map-live");
                    {  // The reasons' arrows: Needed on 40m shows the entity in the list's DXCC (the spot stays chosen); Details says who
                       // heard it and the entity.
                        NSButton *firstWhy = nil;  // the DXCC reason (the watch list's comes first for a watched station)
                        for (int k = 0; k < 6 && !firstWhy; ++k)
                            if (NSButton *b = (NSButton *)viewWithIdentifier(mapw.contentView, [NSString stringWithFormat:@"map.why.%d", k]))
                                if ([b.toolTip containsString:@"DXCC"]) firstWhy = b;
                        NSString *tip = firstWhy.toolTip ?: @"";
                        [firstWhy performClick:nil];
                        pump(0.2);
                        NSInteger dxRow = rowsTable.selectedRow;
                        NSString *entityRow = dxRow >= 0 ? cell(rowsTable, dxRow, @"entity") : @"";
                        NSString *stillChosen = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue;
                        NSString *details = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.details")).stringValue;
                        CHECK(firstWhy && [tip containsString:@"DXCC"] && listKind.selectedSegment == 6 && [entityRow isEqualToString:@"Sov Mil Order of Malta"] &&
                                  [stillChosen hasPrefix:@"1A0KM"] && shown(@"map.details.section") && [details containsString:@"Heard by"] &&
                                  [details containsString:@"IK0XYZ"] && [details containsString:@"DXCC 246"],
                              "the reason's arrow: the DXCC list at %s, %s still chosen; details: %s", entityRow.UTF8String, stillChosen.UTF8String,
                              [details stringByReplacingOccurrencesOfString:@"\n" withString:@" | "].UTF8String);
                        listKind.selectedSegment = 3;
                        [listKind sendAction:listKind.action to:listKind.target];
                    }
                    {  // The legend, top right: a click on "new band or mode" hides 1A0KM (new on 40m) from the map and the list, and
                       // another shows it again.
                        [views selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
                        pump(0.2);
                        NSRect legend = ((NSValue *)[mapView valueForKey:@"legendFrame"]).rectValue;
                        auto listed = [&]() {
                            for (NSInteger k = 0; k < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++k)
                                if ([cell(rowsTable, k, @"call") isEqualToString:@"1A0KM"]) return true;
                            return false;
                        };
                        bool before = listed(), hid = false;
                        NSInteger rowsBefore = [rowsTable.dataSource numberOfRowsInTableView:rowsTable];
                        for (CGFloat y = NSMaxY(legend) - 13; y > NSMinY(legend); y -= 16) {  // each row clicked off, looked at, and on again
                            NSPoint at = [mapView convertPoint:NSMakePoint(NSMidX(legend), y) toView:nil];
                            NSInteger was = [rowsTable.dataSource numberOfRowsInTableView:rowsTable];
                            [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 1)];
                            [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 1)];
                            pump(0.3);  // the list follows a sixth of a second later
                            if (!listed()) hid = [rowsTable.dataSource numberOfRowsInTableView:rowsTable] == was - 1;
                            [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 1)];
                            [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 1)];
                            pump(0.3);
                        }
                        NSRect inView = legend;
                        CHECK(before && hid && listed() && [rowsTable.dataSource numberOfRowsInTableView:rowsTable] == rowsBefore &&
                                  NSMaxX(inView) > NSMaxX(mapView.bounds) - 20 && NSMaxY(inView) > NSMaxY(mapView.bounds) - 20,
                              "the legend at the top right; its new-band entry hides 1A0KM, and shows it again (%d %d %d; %s in %s; %ld rows, was %ld)", before, hid,
                              listed(), NSStringFromRect(inView).UTF8String, NSStringFromRect(mapView.bounds).UTF8String,
                              (long)[rowsTable.dataSource numberOfRowsInTableView:rowsTable], (long)rowsBefore);
                        // Its entries as VoiceOver actions: Hide IOTA, then Show IOTA puts it back.
                        auto legendAction = [&](NSString *name) -> NSAccessibilityCustomAction * {
                            for (NSAccessibilityCustomAction *a in mapView.accessibilityCustomActions)
                                if ([a.name isEqualToString:name]) return a;
                            return nil;
                        };
                        NSArray *actions = mapView.accessibilityCustomActions;
                        bool hideNewDxcc = legendAction(@"Hide in the legend: new DXCC") != nil, showIota = false;
                        // IOTA's action, whichever is on offer (the rows clicked above may have left it hidden), then back.
                        bool hidden = legendAction(@"Show in the legend: IOTA") != nil;
                        NSString *first = hidden ? @"Show in the legend: IOTA" : @"Hide in the legend: IOTA",
                                 *second = hidden ? @"Hide in the legend: IOTA" : @"Show in the legend: IOTA";
                        if (NSAccessibilityCustomAction *a = legendAction(first)) {
                            a.handler();
                            pump(0.2);
                            [mapView display];
                            if (NSAccessibilityCustomAction *b = legendAction(second)) {
                                showIota = true;
                                b.handler();
                                pump(0.2);
                                [mapView display];
                            }
                        }
                        CHECK(actions.count >= 4 && hideNewDxcc && showIota, "the legend's entries are VoiceOver actions too (%lu)", (unsigned long)actions.count);
                    }
                    {  // The keyboard: ⌘] the next row (chosen on the map), ] with the map focused the same; ⌘D watch it and again stop;
                       // ⌘F the search.
                        [views selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
                        pump(0.2);
                        [rowsTable deselectAll:nil];
                        auto key = [&](NSString *k, NSEventModifierFlags mods) {
                            return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:mods timestamp:0
                                                windowNumber:mapw.windowNumber context:nil characters:k charactersIgnoringModifiers:k isARepeat:NO keyCode:0];
                        };
                        bool took = [mapw performKeyEquivalent:key(@"]", NSEventModifierFlagCommand)];
                        pump(0.2);
                        NSInteger first = rowsTable.selectedRow;
                        NSString *firstCall = first >= 0 ? cell(rowsTable, first, @"call") : @"";
                        NSString *chosenTitle = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue;
                        [mapw makeFirstResponder:mapView];
                        [mapView keyDown:key(@"]", 0)];
                        pump(0.2);
                        NSInteger second = rowsTable.selectedRow;
                        NSButton *watchNow = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.watch");
                        [mapw performKeyEquivalent:key(@"d", NSEventModifierFlagCommand)];
                        pump(0.2);
                        NSString *watching = watchNow.title;
                        [mapw performKeyEquivalent:key(@"d", NSEventModifierFlagCommand)];
                        pump(0.2);
                        [mapw performKeyEquivalent:key(@"f", NSEventModifierFlagCommand)];
                        NSResponder *focus = mapw.firstResponder;
                        bool findFocused = [focus isKindOfClass:NSTextView.class] && [((NSTextView *)focus).delegate isKindOfClass:NSSearchField.class];
                        CHECK(took && first == 0 && [chosenTitle hasPrefix:firstCall] && second == 1 && [watching isEqualToString:@"Watching"] &&
                                  [watchNow.title isEqualToString:@"Watch"] && findFocused,
                              "the keyboard: ⌘] chose %s (%s), ] the next (%ld); ⌘D %s and back; ⌘F the search (%d)", firstCall.UTF8String, chosenTitle.UTF8String,
                              (long)second, watching.UTF8String, findFocused);
                        [mapw makeFirstResponder:mapView];
                    }
                    // All spots again: Sort by nearest puts K9TST (90 km) first; Recent spots: the newest, a link to each.
                    [views selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
                    pump(0.2);
                    NSPopUpButton *sortMenu = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.list.sort");
                    bool bestFirst = [sortMenu.titleOfSelectedItem isEqualToString:@"Sort: Best opportunity"];
                    [sortMenu selectItemWithTitle:@"Sort: Nearest"];
                    [sortMenu sendAction:sortMenu.action to:sortMenu.target];
                    std::string order;
                    bool nearestFirst = true;
                    double was = -1;
                    for (NSInteger k = 0; k < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++k) {
                        double km = [[cell(rowsTable, k, @"distance") stringByReplacingOccurrencesOfString:@"," withString:@""]
                                        stringByReplacingOccurrencesOfString:@"\u2248 " withString:@""].doubleValue;
                        nearestFirst &= km >= was;
                        was = km;
                        order += std::string(cell(rowsTable, k, @"call").UTF8String) + "/" + cell(rowsTable, k, @"distance").UTF8String + " ";
                    }
                    CHECK(bestFirst && nearestFirst && [rowsTable.dataSource numberOfRowsInTableView:rowsTable] > 1, "Sort: Nearest (%s)", order.c_str());
                    [sortMenu selectItemWithTitle:@"Sort: Best opportunity"];
                    [sortMenu sendAction:sortMenu.action to:sortMenu.target];
                    NSButton *newest = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.recent.0");
                    [newest performClick:nil];
                    std::string chosenNow = ((NSString *)[mapView performSelector:@selector(infoText)]).UTF8String;
                    CHECK(newest && !viewWithIdentifier(mapw.contentView, @"map.recent.section").hidden &&
                              chosenNow.find(newest.attributedTitle.string.UTF8String) == 0,
                          "Recent spots: the newest (%s) chooses its spot (%s)", newest.attributedTitle.string.UTF8String, chosenNow.c_str());
                    setBox(mapBox(@"labels", @"spots"), false);
                    toWorkflow(0);
                    CHECK(wf.selectedSegment == 0 && !shown(@"map.group.spots") && [views.dataSource numberOfRowsInTableView:views] == 11,
                          "History: its own Quick Views, no Spots section");
                    toWorkflow(1);
                    CHECK(!isOn(@"labels", @"spots") && views.selectedRow == 0 && listKind.selectedSegment == 3 && shown(@"map.group.spots"),
                          "Live again as it was left: spot labels off, All spots chosen, the spots' list");
                    {  // Live's presets: DX Chase (the entities and bands you need, plain DX spots) and POTA (the activators), each its
                       // own; Live as it was after them.
                        auto listedCalls = [&]() {
                            pump(0.3);
                            std::string calls;
                            for (NSInteger k = 0; k < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++k)
                                calls += std::string(calls.empty() ? "" : " ") + cell(rowsTable, k, @"call").UTF8String;
                            return calls;
                        };
                        toWorkflow(2);
                        std::string dxChase = listedCalls();
                        bool dxView = views.selectedRow == 1 && !isOn(@"show", @"pota") && shown(@"map.group.spots");
                        toWorkflow(3);
                        std::string pota = listedCalls();
                        bool potaView = views.selectedRow == 6 && isOn(@"show", @"pota") && isOn(@"overlay", @"pota") && !isOn(@"show", @"countries");
                        {  // POTA is its activators only: Clear keeps that, and the program menu offers no other spots
                            NSPopUpButton *programs = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.pota");
                            [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.clear") performClick:nil];
                            std::string cleared = listedCalls();
                            CHECK(cleared == "K9ABC" && ![programs itemAtIndex:0].enabled && ![programs itemAtIndex:3].enabled && [programs itemAtIndex:1].enabled,
                                  "POTA: Clear keeps its activators only (%s); Any program and Plain DX only not offered", cleared.c_str());
                        }
                        toWorkflow(1);
                        CHECK(wf.segmentCount == 4 && dxView && dxChase == "1A0KM" && potaView && pota == "K9ABC" && views.selectedRow == 0 && isOn(@"show", @"countries"),
                              "DX Chase lists %s (Needed on its band, plain DX), POTA lists %s (the activators), Live as it was", dxChase.c_str(), pota.c_str());
                    }
                    setBox(mapBox(@"labels", @"spots"), true);
                    [views selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
                }

                // Offline: the feeds stop and say why.
                setBox(mapBox(@"show", @"spots"), false);
                run("Offline Mode");
                setBox(mapBox(@"show", @"spots"), true);
                [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.open") performClick:nil];
                pump(0.2);
                spotStatus = (NSTextField *)popoverView(@"map.spots.status");
                CHECK([spotStatus.stringValue containsString:@"Offline mode is on"] && count(requests(), "SPOTHOLE ") == 1,
                      "offline: no feed runs (%s)", spotStatus.stringValue.UTF8String);
                NSString *offScope = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.scope")).stringValue;
                CHECK([offScope containsString:@"Offline Mode: nothing is fetched"], "offline: the toolbar says so (%s)", offScope.UTF8String);
                for (NSWindow *w in [NSApp.windows copy])
                    if (viewWithIdentifier(w.contentView, @"map.spots")) [w orderOut:nil];
                {  // Only DX: DX Chase leaves out the stations in your own DXCC entity, the one your grid is in, with a tag
                   // saying so; unticked in Sources and Filters they are back; Live leaves nobody out. The country file
                   // here is the first 60 lines of AD1C's, without the United States, so home goes to Rome (JN61) for
                   // this: the Order of Malta is the only entity there, its land is Italy's, and 1A0KM is yours. Still
                   // offline: the spots stay as they were, and no feed runs while Settings is open.
                    NSSegmentedControl *wf = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.workflow");
                    NSTableView *views = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.views");
                    NSTableView *rowsTable = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
                    auto toWorkflow = [&](NSInteger w) {
                        wf.selectedSegment = w;
                        [wf sendAction:wf.action to:wf.target];
                        pump(0.3);
                    };
                    auto listedCalls = [&]() {
                        pump(0.3);
                        std::string calls;
                        for (NSInteger k = 0; k < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++k)
                            calls += std::string(calls.empty() ? "" : " ") + cell(rowsTable, k, @"call").UTF8String;
                        return calls;
                    };
                    auto dxTag = [&]() -> NSButton * {
                        for (NSView *v in viewWithIdentifier(mapw.contentView, @"map.chips").subviews)
                            if ([v isKindOfClass:NSButton.class] && [((NSButton *)v).title hasPrefix:@"Only DX"]) return (NSButton *)v;
                        return nil;
                    };
                    auto setHome = [&](NSString *grid) -> NSString * {  // Your Station's grid saved; the one it had
                        run("Settings...");
                        NSWindow *sw = settingsWindow();
                        openSettingsGroup(sw, @"settings.station");
                        NSTextField *field = sw ? (NSTextField *)viewWithIdentifier(sw.contentView, @"settings.station.grid") : nil;
                        NSView *station = sw ? viewWithIdentifier(sw.contentView, @"settings.station") : nil;
                        NSString *was = field.stringValue ?: @"";
                        field.stringValue = grid;
                        [findButton(station ?: sw.contentView, @"Save") performClick:nil];
                        closeSettings();
                        return was;
                    };
                    NSString *home = setHome(@"JN61");  // "" here: home is the log's MY_GRIDSQUARE
                    toWorkflow(1);
                    toWorkflow(2);  // the Map again, from Rome
                    [views selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
                    std::string dxOnly = listedCalls();
                    bool tagged = dxTag() != nil;
                    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.open") performClick:nil];
                    pump(0.2);
                    NSButton *dxBox = (NSButton *)popoverView(@"map.spots.dxOnly");
                    std::string boxTitle = dxBox.title.UTF8String ?: "";
                    bool ticked = dxBox.state == NSControlStateValueOn && dxBox.enabled;
                    [dxBox performClick:nil];
                    std::string everyone = listedCalls();
                    bool untagged = dxTag() == nil;
                    [dxBox performClick:nil];  // on again: DX Chase as it was
                    for (NSWindow *w in [NSApp.windows copy])
                        if (viewWithIdentifier(w.contentView, @"map.spots")) [w orderOut:nil];
                    toWorkflow(1);
                    std::string live = listedCalls();
                    bool liveTagless = dxTag() == nil;
                    setHome(home);
                    toWorkflow(2);
                    [views selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];  // Needed on its band, as DX Chase was
                    std::string back = listedCalls();
                    toWorkflow(1);  // Live, as the Map was
                    CHECK(tagged && ticked && boxTitle == "Only DX: not Sov Mil Order of Malta" && untagged && liveTagless &&
                              dxOnly.find("1A0KM") == std::string::npos && dxOnly.find("JA1XYZ") != std::string::npos &&
                              everyone.find("1A0KM") != std::string::npos && live.find("1A0KM") != std::string::npos && back == "1A0KM",
                          "DX Chase from Rome, Only DX: %s (%s; unticked: %s; Live: %s; home '%s' again: %s), its tag (%d %d %d)", boxTitle.c_str(),
                          dxOnly.c_str(), everyone.c_str(), live.c_str(), home.UTF8String, back.c_str(), tagged, untagged, liveTagless);
                }
                run("Offline Mode");
                setBox(mapBox(@"show", @"spots"), false);
                dispatch_source_cancel(acceptSrc);
                close(lfd);
                setenv("ADIFLINT_FAKE_LOOKUP_DIR", fixtures.c_str(), 1);
            }

            // Operating styles (docs/OPERATING_STYLES_PLAN.md): the toolbar's style menu sets the
            // Map for Social, Chasing, Contest or Portable; each keeps its changes; Reset, Restore
            // Previous Layout and What Changed; the map's place never moves.
            run("Map & Explorer...");
            pump(0.2);
            if (NSSegmentedControl *styleBar = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.operatingStyle")) {
                NSPopUpButton *styleActions = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.operatingStyle.menu");
                auto iniValue = [&](const std::string &key) {
                    NSString *f = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil];
                    std::string s = "\n" + std::string((f ?: @"").UTF8String), at = "\n" + key + "=";
                    size_t i = s.find(at);
                    if (i == std::string::npos) return std::string();
                    i += at.size();
                    return s.substr(i, s.find('\n', i) - i);
                };
                const std::vector<std::string> watched = {"mapWorkflow", "mapQuickView", "mapPalette", "mapTextSize", "mapRings", "mapShowSpots", "mapGreyLine",
                                                          "mapDayNight", "mapDxcc", "mapSpotLabels", "mapShowCq", "mapCqZones", "mapShowPota", "mapSpotsProgram",
                                                          "mapContacts", "mapPaths"};
                auto values = [&]() {
                    std::string v;
                    for (const std::string &k : watched) v += k + "=" + iniValue(k) + " ";
                    return v;
                };
                auto place = [&]() {  // the map's centre and zoom
                    double lon = 0, lat = 0, zoom = 0;
                    SEL sel = NSSelectorFromString(@"viewLon:lat:zoom:");
                    if (![mapView respondsToSelector:sel]) return std::string("?");
                    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[mapView methodSignatureForSelector:sel]];
                    inv.target = mapView;
                    inv.selector = sel;
                    double *l = &lon, *a = &lat, *z = &zoom;
                    [inv setArgument:&l atIndex:2];
                    [inv setArgument:&a atIndex:3];
                    [inv setArgument:&z atIndex:4];
                    [inv invoke];
                    char b[64];
                    snprintf(b, sizeof b, "%.3f,%.3f,%.3f", lon, lat, zoom);
                    return std::string(b);
                };
                // A style: its segment clicked. Anything else: the menu beside them (No Style, Reset, Restore, What Changed).
                NSArray<NSString *> *const styleIds = @[ @"social", @"chasing", @"contest", @"portable" ];
                auto styleItem = [&](NSString *title) -> NSInteger {
                    [styleActions.menu.delegate menuNeedsUpdate:styleActions.menu];  // as when it opens
                    for (NSInteger k = 1; k < styleActions.menu.numberOfItems; ++k)
                        if ([[styleActions.menu itemAtIndex:k].title hasPrefix:title]) return k;
                    return -1;
                };
                auto inPopover = [&](NSString *ident) -> NSView * {
                    for (NSWindow *w in NSApp.windows)
                        if (w.visible)
                            if (NSView *v = viewWithIdentifier(w.contentView, ident)) return v;
                    return nil;
                };
                auto closePopovers = [&]() {
                    for (NSWindow *w in [NSApp.windows copy])
                        if (viewWithIdentifier(w.contentView, @"map.operatingStyle.info")) [w orderOut:nil];
                };
                std::function<bool(NSString *)> styleMenu = [&](NSString *titleOrId) -> bool {
                    if ([titleOrId isEqualToString:@"Restore Previous Layout"]) {  // Info's button
                        styleMenu(@"Info...");
                        NSButton *b = (NSButton *)inPopover(@"map.operatingStyle.restore");
                        bool ok = b.enabled;
                        if (ok) [b performClick:nil];
                        pump(0.3);
                        closePopovers();
                        return ok;
                    }
                    NSUInteger seg = [styleIds indexOfObject:titleOrId];
                    if (seg != NSNotFound) {
                        [styleBar setSelected:YES forSegment:(NSInteger)seg];
                        [styleBar sendAction:styleBar.action to:styleBar.target];
                        pump(0.3);
                        return true;
                    }
                    NSInteger i = styleItem(titleOrId);
                    if (i > 0 && [styleActions.menu itemAtIndex:i].enabled) [styleActions.menu performActionForItemAtIndex:i];
                    pump(0.3);
                    return i > 0;
                };
                auto styleShown = [&]() -> std::string {  // the chosen segment's label ("" none)
                    for (NSInteger k = 0; k < styleBar.segmentCount; ++k)
                        if ([styleBar isSelectedForSegment:k]) return [styleBar labelForSegment:k].UTF8String;
                    return "";
                };
                NSSegmentedControl *wfBar = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.workflow");
                NSTableView *quick = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.views");
                std::string start = values(), where = place();
                CHECK(styleShown().empty(), "the styles: none chosen at first (%s)", styleShown().c_str());
                {  // Arrange Panels: on at first; off for the checks of the map's settings (its own checks come at the end)
                    NSInteger at = styleItem(@"Arrange Panels");
                    bool onAtFirst = at > 0 && [styleActions.menu itemAtIndex:at].state == NSControlStateValueOn;
                    styleMenu(@"Arrange Panels");
                    at = styleItem(@"Arrange Panels");
                    CHECK(onAtFirst && at > styleItem(@"Info...") && [styleActions.menu itemAtIndex:at].state == NSControlStateValueOff &&
                              iniValue("stylesArrangePanels") == "0",
                          "the styles' menu: Arrange Panels, on at first, after Info; off when chosen");
                }
                CHECK(styleBar.accessibilityLabel.length && styleBar.segmentCount == 4 && [[styleBar labelForSegment:0] isEqualToString:@"Social"] &&
                          [[styleBar labelForSegment:3] isEqualToString:@"Portable"] && styleActions && styleItem(@"No Style") == 1 && styleItem(@"Reset") > 1 &&
                          styleItem(@"Save") > styleItem(@"Reset") && styleItem(@"Info...") > styleItem(@"Save") &&
                          ![styleActions.menu itemAtIndex:styleItem(@"Save")].enabled,
                      "the styles: four segments, as the workflows', labelled for VoiceOver; their menu No Style, Reset, Save, Info");

                styleMenu(@"chasing");
                CHECK(wfBar.selectedSegment == 2 && quick.selectedRow == 1 && iniValue("mapOperatingStyle") == "chasing" && iniValue("mapGreyLine") == "1" &&
                          styleShown() == "Chasing",
                      "Chasing: DX Chase, Needed on its band, the grey line (%s)", values().c_str());
                CHECK(place() == where, "a style leaves the map where it was (%s, was %s)", place().c_str(), where.c_str());
                styleMenu(@"Info...");
                NSGridView *changes = nil;
                for (NSWindow *w in NSApp.windows)
                    if (!changes) changes = (NSGridView *)viewWithIdentifier(w.contentView, @"map.operatingStyle.changes");
                bool workflowRow = false;
                for (NSInteger r = 1; changes && r < changes.numberOfRows; ++r)
                    if ([((NSTextField *)[changes cellAtColumnIndex:0 rowIndex:r].contentView).stringValue isEqualToString:@"Workflow"] &&
                        [((NSTextField *)[changes cellAtColumnIndex:2 rowIndex:r].contentView).stringValue isEqualToString:@"DX Chase"])
                        workflowRow = true;
                CHECK(changes && changes.numberOfRows > 2 && workflowRow, "What Changed lists each setting, Workflow to DX Chase among them (%ld rows)",
                      changes ? (long)changes.numberOfRows : -1L);
                snapshot(mapw, "map-style-chasing");
                if (changes) snapshot(changes.window, "map-style-changes");
                closePopovers();
                styleMenu(@"Restore Previous Layout");
                CHECK(values() == start && wfBar.selectedSegment == 1 && iniValue("mapOperatingStyle").empty(),
                      "Restore Previous Layout: exactly as before (%s; was %s)", values().c_str(), start.c_str());

                styleMenu(@"chasing");  // again: as it was left
                NSButton *greyLine = findButton(mapw.contentView, @"Grey line");
                setBox(greyLine, false);
                pump(0.2);
                CHECK(iniValue("mapGreyLine") == "0" && styleShown() == "Chasing \u2022",
                      "a change to Chasing marks it changed (%s)", styleShown().c_str());
                styleMenu(@"contest");
                CHECK(wfBar.selectedSegment == 1 && quick.selectedRow == 0 && iniValue("mapPalette") == "2" && iniValue("mapSpotLabels") == "1" &&
                          iniValue("mapShowCq") == "1" && iniValue("mapDxcc") == "0" && iniValue("mapStyleChasingSaved") == "1",
                      "Contest: Live, All spots, high contrast, spot labels and CQ zones; Chasing kept (%s)", values().c_str());
                styleMenu(@"chasing");
                CHECK(wfBar.selectedSegment == 2 && iniValue("mapGreyLine") == "0" && iniValue("mapPalette") == "0" &&
                          styleShown() == "Chasing \u2022",
                      "Chasing again as it was left: the grey line off (%s)", values().c_str());
                styleMenu(@"Reset");
                CHECK(iniValue("mapGreyLine") == "1" && styleShown() == "Chasing" && iniValue("mapStyleChasingSaved").empty(),
                      "Reset Chasing: its defaults again (%s)", values().c_str());
                styleMenu(@"Restore Previous Layout");
                CHECK(iniValue("mapGreyLine") == "0", "Restore Previous Layout undoes Reset (grey line %s)", iniValue("mapGreyLine").c_str());
                std::string chasing = values();
                styleMenu(@"portable");
                CHECK(wfBar.selectedSegment == 0 && quick.selectedRow == 10 && iniValue("mapShowSpots") == "0" && iniValue("mapPalette") == "2" &&
                          iniValue("mapTextSize") == "1" && iniValue("mapRings") == "1" && iniValue("mapContacts") == "1" && iniValue("mapGrid") == "0" &&
                          place() == where,
                      "Portable: History, Contacts, no spots or grid, high contrast, large text, rings; the map where it was (%s)", values().c_str());
                snapshot(mapw, "map-style-portable");
                styleMenu(@"Restore Previous Layout");
                CHECK(values() == chasing && iniValue("mapOperatingStyle") == "chasing", "Restore Previous Layout: Chasing exactly as it was (%s)", values().c_str());
                styleMenu(@"No Style");
                CHECK(values() == chasing && iniValue("mapOperatingStyle").empty() && styleShown().empty(),
                      "No Style: the map stays as it is (%s)", values().c_str());

                // Save: these settings the style's own defaults; Reset gives them back; Info has the recommended again.
                styleMenu(@"chasing");
                setBox(greyLine, true);
                setBox(greyLine, false);
                pump(0.2);
                bool changedBefore = styleShown() == "Chasing \u2022";
                styleMenu(@"Save");
                CHECK(changedBefore && styleShown() == "Chasing" && iniValue("mapStyleChasingMine") == "1" &&
                          [styleBar.selectedSegmentBezelColor isEqual:NSColor.systemOrangeColor],
                      "Save: Chasing's own defaults now (no dot), its segment in Chasing's orange (%s)", styleShown().c_str());
                setBox(greyLine, true);
                pump(0.2);
                styleMenu(@"Reset");
                CHECK(iniValue("mapGreyLine") == "0" && styleShown() == "Chasing", "Reset: Chasing's saved defaults, the grey line off (%s)", iniValue("mapGreyLine").c_str());
                styleMenu(@"Info...");
                NSTextField *infoTitle = nil;
                bool yours = false;
                if (NSView *info = inPopover(@"map.operatingStyle.info"))
                    for (NSView *v in ((NSStackView *)info).arrangedSubviews)
                        if ([v isKindOfClass:NSTextField.class]) {
                            if (!infoTitle) infoTitle = (NSTextField *)v;
                            yours |= [((NSTextField *)v).stringValue isEqualToString:@"Its defaults: yours, saved with Save"];
                        }
                NSButton *recommended = (NSButton *)inPopover(@"map.operatingStyle.recommended");
                setBox(greyLine, true);  // something that differs, for the picture
                if (NSView *info = inPopover(@"map.operatingStyle.info")) snapshot(info.window, "map-style-info");
                snapshot(mapw, "map-style-colour");
                setBox(greyLine, false);
                CHECK([infoTitle.stringValue isEqualToString:@"Chasing"] && yours && recommended, "Info: Chasing, its defaults yours, the recommended on offer");
                [recommended performClick:nil];
                pump(0.3);
                closePopovers();
                CHECK(iniValue("mapGreyLine") == "1" && iniValue("mapStyleChasingMine").empty() && styleShown() == "Chasing",
                      "Use Recommended Defaults: yours forgotten, the grey line on again");
                styleMenu(@"No Style");

                // What a style keeps (criterion 6): the band chosen and what is chosen on the map. Contest
                // stops what moves by itself (criterion 7): the beacons, which take turns every 10 seconds.
                NSPopUpButton *bandMenu = findPopupWith(mapw.contentView, @"All bands");
                NSInteger band20 = bandMenu ? [bandMenu indexOfItemWithTitle:@"20m"] : -1;
                if (band20 > 0) {
                    [bandMenu selectItemAtIndex:band20];
                    [bandMenu sendAction:bandMenu.action to:bandMenu.target];
                }
                NSButton *beacons = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.beacons");
                styleMenu(@"social");
                {  // a contact chosen, from the list's Contacts (its first row), as a click on it would
                    NSSegmentedControl *kinds = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
                    NSTableView *listed = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
                    kinds.selectedSegment = 1;
                    [kinds sendAction:kinds.action to:kinds.target];
                    pump(0.2);
                    if ([listed.dataSource numberOfRowsInTableView:listed] > 0) {
                        [listed selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
                        [listed.delegate tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification object:listed]];
                    }
                    pump(0.3);
                }
                NSTextField *chosenTitle = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title");
                NSString *chosenSocial = [chosenTitle.stringValue copy] ?: @"";
                styleMenu(@"portable");
                CHECK(band20 > 0 && bandMenu.indexOfSelectedItem == band20 && chosenSocial.length && [chosenTitle.stringValue isEqualToString:chosenSocial],
                      "Social to Portable: the band (%s) and what is chosen (%s, was %s) stay", bandMenu.titleOfSelectedItem.UTF8String,
                      chosenTitle.stringValue.UTF8String, chosenSocial.UTF8String);
                setBox(beacons, true);  // on in Portable: Contest turns them off
                std::string placed = place();
                styleMenu(@"contest");
                CHECK(iniValue("mapBeacons") == "0" && beacons.state == NSControlStateValueOff && bandMenu.indexOfSelectedItem == band20 && place() == placed &&
                          [chosenTitle.stringValue isEqualToString:chosenSocial],
                      "Contest: the beacons off, so nothing moves by itself; the band, what is chosen (%s) and the map's place (%s) kept",
                      chosenTitle.stringValue.UTF8String, place().c_str());
                // VoiceOver (criterion 8): Info reads as words, each cell a label.
                styleMenu(@"Info...");
                NSGridView *said = nil;
                for (NSWindow *w in NSApp.windows)
                    if (!said && w.visible) said = (NSGridView *)viewWithIdentifier(w.contentView, @"map.operatingStyle.changes");
                bool cellsSpoken = said && said.numberOfRows > 1;
                std::string unspoken;
                for (NSInteger r = 0; said && r < said.numberOfRows; ++r)
                    for (NSInteger c = 0; c < said.numberOfColumns; ++c) {
                        NSView *v = [said cellAtColumnIndex:c rowIndex:r].contentView;
                        // AppKit gives a label's accessibility to its cell: static text, its value the words.
                        if (![v isKindOfClass:NSTextField.class] || ![[((NSTextField *)v).cell accessibilityRole] isEqualToString:NSAccessibilityStaticTextRole] ||
                            ![[v.accessibilityValue description] isEqualToString:((NSTextField *)v).stringValue] || !((NSTextField *)v).stringValue.length)
                            cellsSpoken = false, unspoken += " " + std::to_string(r) + ":" + std::to_string(c) + "=" + v.accessibilityRole.UTF8String + "/" +
                                                                 std::to_string(v.isAccessibilityElement) + "/" + [v.accessibilityValue description].UTF8String;
                    }
                CHECK(cellsSpoken, "VoiceOver: What Changed reads as words, a label a cell (%ld rows;%s)", said ? (long)said.numberOfRows : -1L, unspoken.c_str());
                closePopovers();
                styleMenu(@"Restore Previous Layout");
                CHECK(iniValue("mapBeacons") == "1" && beacons.state == NSControlStateValueOn, "Restore Previous Layout: the beacons on again (%s, box %ld, style %s)",
                      iniValue("mapBeacons").c_str(), (long)beacons.state, iniValue("mapOperatingStyle").c_str());
                setBox(beacons, false);
                [bandMenu selectItemAtIndex:0];
                [bandMenu sendAction:bandMenu.action to:bandMenu.target];

                // The keyboard and VoiceOver (criterion 8): the menu first in the toolbar's Tab order, before the
                // workflow; labelled, its value the style; each item named; What Changed in words, each cell a label.
                [mapw recalculateKeyViewLoop];
                NSInteger styleAt = -1, workflowAt = -1, step = 0;
                NSView *loopStart = mapw.contentView, *k = loopStart;
                do {
                    if (k == styleBar) styleAt = step;
                    if (k == wfBar) workflowAt = step;
                    k = k.nextKeyView;
                    ++step;
                } while (k && k != loopStart && step < 5000);
                CHECK(styleAt >= 0 && workflowAt > styleAt && !styleBar.refusesFirstResponder,
                      "the keyboard: the style menu in the Tab order, before the workflow (%ld, %ld)", (long)styleAt, (long)workflowAt);
                [styleActions.menu.delegate menuNeedsUpdate:styleActions.menu];
                bool named = styleActions.accessibilityLabel.length > 0;
                for (NSInteger i = 1; i < styleActions.menu.numberOfItems; ++i) {
                    NSMenuItem *mi = [styleActions.menu itemAtIndex:i];
                    if (!mi.separatorItem && !mi.title.length) named = false;
                }
                for (NSInteger i = 0; i < styleBar.segmentCount; ++i)
                    if (![styleBar labelForSegment:i].length || ![styleBar toolTipForSegment:i].length) named = false;
                NSString *spokenValue = [styleBar.accessibilityValue description] ?: @"";
                std::string shown = styleShown();
                std::string bare = shown.substr(0, shown.find(" \u2022"));
                CHECK([styleBar.accessibilityLabel isEqualToString:@"Operating style"] && spokenValue.length && [spokenValue hasPrefix:@(bare.c_str())] && named,
                      "VoiceOver: the styles labelled (%s), their value the style (%s, shown %s), every segment and menu item named and explained",
                      styleBar.accessibilityLabel.UTF8String, spokenValue.UTF8String, shown.c_str());
                styleMenu(@"No Style");

                // Operating Aids (Stage 3): New QSO's strip in Social and Portable, on a log of its own (NOTES
                // among its fields; K1ABC worked before with notes; one QSO uploaded to QRZ.com, one not).
                {
                    std::string wasDoc = H.doc, wasPath = H.path;
                    H.doc = "aids\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                            "<CALL:5>K1ABC <QSO_DATE:8>20261001 <TIME_ON:4>1200 <BAND:3>40m <MODE:3>SSB <NAME:3>Bob <QTH:6>Boston <RST_SENT:2>59 "
                            "<RST_RCVD:2>57 <NOTES:31>talked about his 3-element yagi <QRZCOM_QSO_UPLOAD_STATUS:1>Y <EOR>\n"
                            "<CALL:4>W9XY <QSO_DATE:8>20261002 <TIME_ON:4>1300 <BAND:3>20m <MODE:2>CW <NAME:3>Ann <QTH:7>Madison <RST_SENT:3>599 "
                            "<RST_RCVD:3>579 <NOTES:0> <EOR>\n";
                    H.path = std::string(tmp.UTF8String) + "/aids.adi";
                    notify(NPPN_BUFFERACTIVATED);
                    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                    pump(0.3);
                    run("New QSO...");
                    pump(0.3);
                    NSWindow *aw = qsoWindow();
                    // The aids are in their own panel (Panels menu): opened here, as from the menu.
                    auto showAidsPanel = [&]() {
                        NSMenuItem *show = nil;
                        std::function<void(NSMenu *)> seekPanel = [&](NSMenu *m) {
                            for (NSMenuItem *mi in m.itemArray) {
                                if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.aids"]) show = mi;
                                if (mi.submenu) seekPanel(mi.submenu);
                            }
                        };
                        seekPanel(NSApp.mainMenu);
                        if (show) [show.menu performActionForItemAtIndex:[show.menu indexOfItem:show]];
                        pump(0.3);
                        return windowIdentified(@"aids.window");
                    };
                    NSWindow *pw = showAidsPanel();
                    auto text = [&](NSString *ident) {
                        NSControl *c = pw ? (NSControl *)viewWithIdentifier(pw.contentView, ident) : nil;
                        return std::string((c ? c.stringValue : @"").UTF8String);
                    };
                    auto press = [&](NSString *ident) {
                        NSButton *b = pw ? (NSButton *)viewWithIdentifier(pw.contentView, ident) : nil;
                        [b performClick:nil];
                        pump(0.2);
                        return b != nil;
                    };
                    auto rowsSaid = [&]() {
                        std::string all;
                        for (int k = 0; k < 40; ++k)
                            if (NSView *v = viewWithIdentifier(pw.contentView, [NSString stringWithFormat:@"aids.row.%d", k]))
                                all += std::string(all.empty() ? "" : " | ") + ((NSTextField *)v).stringValue.UTF8String;
                        return all;
                    };
                    auto typeCall = [&](NSString *call) {
                        NSTextField *f = qsoControl(aw, @"CALL");
                        f.stringValue = call;
                        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:f];
                        pump(0.5);
                    };
                    // The aids' menu (Control-click them): an item by the start of its title, in any submenu.
                    auto optionsItem = [&](NSString *prefix) -> std::pair<NSMenu *, NSInteger> {
                        NSMenu *m = pw ? viewWithIdentifier(pw.contentView, @"aids").menu : nil;
                        std::function<std::pair<NSMenu *, NSInteger>(NSMenu *)> seek = [&](NSMenu *menu) -> std::pair<NSMenu *, NSInteger> {
                            for (NSInteger k = 0; k < menu.numberOfItems; ++k) {
                                NSMenuItem *mi = [menu itemAtIndex:k];
                                if (!mi.submenu && mi.enabled && [mi.title hasPrefix:prefix]) return {menu, k};
                                if (mi.submenu)
                                    if (auto f = seek(mi.submenu); f.first) return f;
                            }
                            return {nil, -1};
                        };
                        return m ? seek(m) : std::pair<NSMenu *, NSInteger>{nil, -1};
                    };
                    auto firstSuggestion = [&]() -> NSInteger {  // the row of the first suggestion (it has Skip)
                        for (int k = 0; k < 40; ++k)
                            if (viewWithIdentifier(pw.contentView, [NSString stringWithFormat:@"aids.skip.%d", k])) return k;
                        return -1;
                    };
                    auto scriptRow = [&](NSString *name) -> NSInteger {  // the row of the script of that name
                        for (int k = 0; k < 40; ++k)
                            if (text([NSString stringWithFormat:@"aids.name.%d", k]) == name.UTF8String) return k;
                        return -1;
                    };
                    auto option = [&](NSString *prefix) {
                        auto [menu, k] = optionsItem(prefix);
                        if (menu) [menu performActionForItemAtIndex:k];
                        pump(0.2);
                        return menu != nil;
                    };
                    CHECK(aw && text(@"aids.title").empty(), "Operating Aids: none with no style chosen");
                    styleMenu(@"social");
                    typeCall(@"K1ABC");
                    snapshot(pw, "aids-social");
                    [pw.contentView layoutSubtreeIfNeeded];
                    CHECK(overlaps(pw.contentView) == 0, "Operating Aids: each line in a place of its own (%d overlap)", overlaps(pw.contentView));
                    std::string social = rowsSaid();
                    CHECK(text(@"aids.title") == "Operating Aids (Social)" && social.find("Before: 1 QSO with K1ABC, the last 2026-10-01 on 40m SSB") == 0 &&
                              social.find("Your notes then: talked about his 3-element yagi") != std::string::npos,
                          "Social: your QSO with K1ABC before, and what you noted (%s)", social.c_str());
                    NSInteger s0 = firstSuggestion();
                    NSString *(^row)(NSInteger) = ^(NSInteger k) { return [NSString stringWithFormat:@"aids.row.%ld", (long)k]; };
                    NSString *(^named)(NSString *, NSInteger) = ^(NSString *what, NSInteger k) { return [NSString stringWithFormat:@"aids.%@.%ld", what, (long)k]; };
                    std::string first = s0 >= 0 ? text(row(s0)) : "", second = s0 >= 0 ? text(row(s0 + 1)) : "";
                    CHECK(s0 > 0 && !first.empty() && !second.empty() && social.find("rig and antenna") == std::string::npos &&
                              [((NSTextField *)viewWithIdentifier(pw.contentView, row(s0))).accessibilityLabel hasPrefix:@"Suggestion: "] &&
                              !viewWithIdentifier(pw.contentView, @"aids.menu") && viewWithIdentifier(pw.contentView, @"aids").menu &&
                              [((NSTextField *)viewWithIdentifier(pw.contentView, @"aids.title")).toolTip hasPrefix:@"Control-click"],
                          "Social: two suggestions, none about the antenna the notes have, each said to VoiceOver as a suggestion (%s; %s); "
                          "the menu is the aids' Control-click menu, not a button",
                          first.c_str(), second.c_str());
                    press(named(@"skip", s0));
                    CHECK(text(row(s0)) == second, "Skip: the next suggestion moves up (%s)", text(row(s0)).c_str());
                    // Note: a few words in NOTES, for you to finish; that topic isn't suggested again.
                    NSInteger noteRow = -1;
                    for (NSInteger k = s0; k < s0 + 4 && noteRow < 0; ++k)
                        if (viewWithIdentifier(pw.contentView, named(@"note", k))) noteRow = k;
                    std::string noted = noteRow >= 0 ? text(row(noteRow)) : "";
                    press(named(@"note", noteRow));
                    std::string notes = qsoControl(aw, @"NOTES").stringValue.UTF8String;
                    CHECK(noteRow >= 0 && notes.size() > 2 && notes.back() == ' ' && notes.find(':') != std::string::npos && rowsSaid().find(noted) == std::string::npos &&
                              [aw.firstResponder isKindOfClass:NSTextView.class],
                          "Note: \"%s\" in NOTES to finish, the caret there; %s not suggested again", notes.c_str(), noted.c_str());
                    s0 = firstSuggestion();
                    std::string dismissedText = text(row(s0));
                    press(named(@"dismiss", s0));
                    CHECK(!iniValue("aidsDismissed").empty() && rowsSaid().find(dismissedText) == std::string::npos,
                          "Dismiss: %s gone, and kept gone (%s)", dismissedText.c_str(), iniValue("aidsDismissed").c_str());
                    option(@"Minimal");
                    s0 = firstSuggestion();
                    bool minimal = s0 >= 0 && !viewWithIdentifier(pw.contentView, named(@"skip", s0 + 1));
                    option(@"Off");
                    bool offTitle = text(@"aids.title") == "Operating Aids (Social): off" && rowsSaid().empty();
                    option(@"Standard");
                    option(@"Station and antenna");  // a topic off
                    bool topicOff = iniValue("aidsTopicsOffSocial").find("station") != std::string::npos;
                    option(@"Station and antenna");
                    CHECK(minimal && offTitle && topicOff && iniValue("aidsLevelSocial") == "standard",
                          "Options: one suggestion, none (the title says off), two again; a topic turned off and on (%s)", iniValue("aidsTopicsOffSocial").c_str());
                    CHECK(optionsItem(@"Work and projects").first && [optionsItem(@"Work and projects").first itemAtIndex:optionsItem(@"Work and projects").second].state ==
                                                                          NSControlStateValueOff &&
                              optionsItem(@"Good practice").first,
                          "Options: work and projects (and stage of life) off until turned on; good practice a topic");
                    option(@"Bring Back Dismissed");
                    CHECK(iniValue("aidsDismissed").empty(), "Options: the dismissed suggestions brought back");
                    {  // The aids are in their panel only: closed and opened again, as they were (kept while it is closed); none in New QSO
                        std::string before = rowsSaid();
                        [pw performClose:nil];
                        pump(0.3);
                        bool closed = !pw.visible;
                        pw = showAidsPanel();
                        CHECK(closed && pw.visible && rowsSaid() == before && text(@"aids.title") == "Operating Aids (Social)" &&
                                  !viewWithIdentifier(aw.contentView, @"newqso.aids") && !viewWithIdentifier(aw.contentView, @"aids"),
                              "Operating Aids in their own panel: closed and opened again as they were (%s); none in New QSO", rowsSaid().c_str());
                    }
                    press(@"aids.hide");
                    bool hid = text(@"aids.title") == "Operating Aids (Social): hidden" && rowsSaid().empty() && viewWithIdentifier(pw.contentView, @"aids.show") &&
                               viewWithIdentifier(pw.contentView, @"aids").menu;
                    press(@"aids.show");
                    CHECK(hid && text(@"aids.title") == "Operating Aids (Social)" && !rowsSaid().empty(), "Hide for the session, then Show (the menu there all along)");
                    {  // Before: the earlier QSOs listed, with their name, QTH and reports; as many as the menu says
                        std::string said = rowsSaid();
                        bool listed = said.find("2026-10-01 12:00  ·  40m SSB  ·  Bob, Boston  ·  59/57") != std::string::npos;
                        option(@"None");
                        bool none = rowsSaid().find("Before:") == std::string::npos && iniValue("aidsHistorySocial") == "0";
                        option(@"The Last Three");
                        CHECK(listed && none && rowsSaid().find("Before:") != std::string::npos && iniValue("aidsHistorySocial") == "3",
                              "Previous QSOs: K1ABC's, with name, QTH and reports; none; three again (%s)", said.c_str());
                    }
                    {  // Scripts: for the mode (CW, chosen in the menu), written out with New QSO's fields, the station's and its Station Facts
                        NSPopUpButton *stationPopup = (NSPopUpButton *)viewWithIdentifier(aw.contentView, @"qso.station");
                        [stationPopup selectItemWithTitle:@"Portable"];
                        [stationPopup sendAction:stationPopup.action to:stationPopup.target];
                        pump(0.3);
                        option(@"CW");
                        NSInteger report = scriptRow(@"Report, name and QTH");
                        std::string said = report >= 0 ? text(row(report)) : "";
                        CHECK(iniValue("aidsScriptsMode") == "cw" && rowsSaid().find("Scripts · CW") != std::string::npos &&
                                  said.find("K1ABC DE KW9D R TNX FER CALL RST ") == 0 && said.find("NAME {MYNAME} {MYNAME}") != std::string::npos &&
                                  [viewWithIdentifier(pw.contentView, row(report)).toolTip containsString:@"{MYNAME}"],
                              "Scripts: CW's, K1ABC and KW9D written out; {MYNAME} not known yet, and said so (%s)", said.c_str());
                        // Station Facts, from the menu: Settings' Profiles, at New QSO's profile's facts.
                        option(@"Station Facts");
                        pump(0.2);
                        NSWindow *setWin = settingsWindow();
                        NSView *pcard = setWin ? viewWithIdentifier(setWin.contentView, @"settings.profile.Portable") : nil;
                        auto factBox = [&](NSString *ident) { return pcard ? (NSTextField *)viewWithIdentifier(pcard, ident) : nil; };
                        auto fact = [&](NSString *ident, NSString *value) { factBox(ident).stringValue = value; };
                        auto saveFacts = [&]() {
                            [findButton(pcard, @"Save") performClick:nil];
                            pump(0.3);
                        };
                        NSView *profilesPage = setWin ? viewWithIdentifier(setWin.contentView, @"settings.page.profiles") : nil;
                        bool forPortable = setWin.visible && profilesPage && !profilesPage.hidden && pcard &&
                                           !viewWithIdentifier(pcard, @"profile.body").hidden &&
                                           [factBox(@"profile.field.MY_RIG").stringValue isEqualToString:@"Elecraft T1"] &&
                                           [setWin.firstResponder isKindOfClass:NSTextView.class] &&
                                           ((NSTextView *)setWin.firstResponder).delegate == (id)factBox(@"profile.fact.NAME");
                        fact(@"profile.fact.NAME", @"Andy");
                        fact(@"profile.fact.QTH", @"Indianapolis");
                        fact(@"profile.fact.WEATHER", @"sunny");
                        fact(@"profile.field.TX_PWR", @"lots");
                        saveFacts();
                        bool refused = [factBox(@"profile.status").stringValue hasPrefix:@"Power is a number"];
                        fact(@"profile.field.TX_PWR", @"5");
                        saveFacts();
                        NSString *profilesFile = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint-profiles.adi"]
                                                                           encoding:NSUTF8StringEncoding
                                                                              error:nil];
                        report = scriptRow(@"Report, name and QTH");
                        said = report >= 0 ? text(row(report)) : "";
                        NSInteger weather = scriptRow(@"Your weather");
                        CHECK(forPortable && refused && [profilesFile containsString:@"<APP_ADIFLINT_FACT_NAME:4>Andy"] &&
                                  [profilesFile containsString:@"<APP_ADIFLINT_FACT_WEATHER:5>sunny"] && ![profilesFile containsString:@"<MY_NAME"] &&
                                  said.find("NAME Andy Andy QTH Indianapolis Indianapolis HW CPY? K1ABC DE KW9D KN") != std::string::npos &&
                                  weather >= 0 && text(row(weather)) == "WEATHER sunny",
                              "Station Facts: in Settings at the profile's facts; a power that isn't a number refused; kept with the profile, never as "
                              "a QSO's field; the scripts say them (%s)",
                              said.c_str());
                        closeSettings();
                        // Copy: the script as written out (the clipboard as it was afterwards).
                        NSString *savedClipboard = [NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString];
                        press(named(@"copy", report));
                        NSString *copied = [NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString];
                        [NSPasteboard.generalPasteboard clearContents];
                        if (savedClipboard) [NSPasteboard.generalPasteboard setString:savedClipboard forType:NSPasteboardTypeString];
                        CHECK(copied && said == copied.UTF8String, "Copy: the script as written out (%s)", copied.UTF8String);
                        // A script hidden from the menu, and shown again: kept in the scripts file.
                        option(@"Report, name and QTH");
                        NSString *scriptsFile = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint-scripts.adi"]
                                                                          encoding:NSUTF8StringEncoding
                                                                             error:nil];
                        bool hidden = scriptRow(@"Report, name and QTH") < 0 && [scriptsFile containsString:@"<APP_ADIFLINT_SCRIPT:16>social.cw.report"] &&
                                      [scriptsFile containsString:@"<APP_ADIFLINT_SCRIPT_SHOWN:1>N"];
                        option(@"Report, name and QTH");
                        CHECK(hidden && scriptRow(@"Report, name and QTH") >= 0, "Scripts: hidden from the menu, and shown again (kept in ADIFLint-scripts.adi)");
                    }
                    {  // How the aids look: text size, layout, font, colour; kept
                        NSView *av = viewWithIdentifier(pw.contentView, @"aids");
                        auto titleFont = [&]() { return ((NSTextField *)viewWithIdentifier(pw.contentView, @"aids.title")).font; };
                        std::function<bool(NSView *, NSString *)> has = [&](NSView *v, NSString *cls) {
                            for (NSView *k in v.subviews)
                                if ([NSStringFromClass(k.class) isEqualToString:cls] || has(k, cls)) return true;
                            return false;
                        };
                        option(@"Large");
                        bool large = titleFont().pointSize == 16 && iniValue("aidsTextSize") == "large";
                        option(@"Cards");
                        bool cards = has(av, @"ADIFAidCard");
                        [pw.contentView layoutSubtreeIfNeeded];
                        cards = cards && overlaps(pw.contentView) == 0;
                        option(@"Monospaced");
                        bool mono = titleFont().isFixedPitch;
                        option(@"The Operating Style's");
                        [pw setContentSize:NSMakeSize(440, 520)];
                        [pw.contentView layoutSubtreeIfNeeded];
                        snapshot(pw, "aids-scripts");
                        option(@"Medium");
                        option(@"Status Display");
                        [pw.contentView layoutSubtreeIfNeeded];
                        bool display = ((NSStackView *)av).edgeInsets.top == 8 && !has(av, @"ADIFAidCard") && overlaps(pw.contentView) == 0;  // the block drawn round them
                        option(@"Green");
                        snapshot(pw, "aids-display");
                        CHECK(large && cards && mono && display && iniValue("aidsLayout") == "display" && iniValue("aidsFont") == "monospaced" &&
                                  iniValue("aidsColour") == "green",
                              "Prompt Style: large text, cards, monospaced, the style's colour, a status display in green; kept");
                        option(@"Small");
                        option(@"List");
                        option(@"System");
                        option(@"Plain");
                        CHECK(((NSStackView *)av).edgeInsets.top == 0 && !has(av, @"ADIFAidCard") && titleFont().pointSize == NSFont.smallSystemFontSize,
                              "Prompt Style: back to a plain list");
                        option(@"From New QSO's Mode");
                    }
                    {  // Contest: the contest and its exchange (or that none is running), and contest practice
                        styleMenu(@"contest");
                        std::string contestSaid = rowsSaid();
                        NSInteger c0 = firstSuggestion();
                        CHECK(text(@"aids.title") == "Operating Aids (Contest)" &&
                                  (contestSaid.find("No contest is running") != std::string::npos || contestSaid.find("Copy their exchange") != std::string::npos) &&
                                  c0 >= 0 && !text(row(c0)).empty(),
                              "Contest: the contest, or that none is running, then practice (%s)", contestSaid.c_str());
                    }
                    // Portable: the station's state as facts, then a brief suggestion.
                    styleMenu(@"portable");
                    typeCall(@"N0NEW");
                    snapshot(pw, "aids-portable");
                    std::string portable = rowsSaid();
                    CHECK(text(@"aids.title") == "Operating Aids (Portable)" && portable.find("Ready to log") != std::string::npos &&
                              portable.find("Duplicate check: not in this log") != std::string::npos && portable.find("Saved locally") != std::string::npos &&
                              portable.find("Waiting to sync: 1 QSO not yet uploaded to QRZ.com") != std::string::npos,
                          "Portable: ready, the duplicate check, saved, waiting to sync (%s)", portable.c_str());
                    {  // Portable's lighter network: the spots on, Spothole every 5 minutes, no DX cluster or live feed kept open
                        // (its requests logged in a folder of the test's own, not the repository's fixtures)
                        std::string wasFake = getenv("ADIFLINT_FAKE_LOOKUP_DIR") ?: "";
                        NSString *quiet = [tmp stringByAppendingPathComponent:@"portable-net"];
                        [[NSFileManager defaultManager] createDirectoryAtPath:quiet withIntermediateDirectories:YES attributes:nil error:nil];
                        setenv("ADIFLINT_FAKE_LOOKUP_DIR", quiet.UTF8String, 1);
                        NSButton *spotsBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.show.spots");
                        setBox(spotsBox, true);
                        pump(0.3);
                        [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.open") performClick:nil];
                        pump(0.2);
                        NSTextField *feeds = nil;
                        for (NSWindow *w in NSApp.windows)
                            if (!feeds) feeds = (NSTextField *)viewWithIdentifier(w.contentView, @"map.spots.status");
                        typeCall(@"N0NEW");
                        std::string said = rowsSaid();
                        CHECK([feeds.stringValue containsString:@"DX cluster: off in the Portable style"] &&
                                  said.find("Spots every 5 minutes; the DX cluster and live feeds stay off") != std::string::npos,
                              "Portable: the DX cluster off and the spots every 5 minutes, as the feeds and the aids say (%s)",
                              [feeds.stringValue stringByReplacingOccurrencesOfString:@"\n" withString:@" | "].UTF8String);
                        for (NSWindow *w in [NSApp.windows copy])
                            if (viewWithIdentifier(w.contentView, @"map.spots")) [w orderOut:nil];
                        setBox(spotsBox, false);
                        setenv("ADIFLINT_FAKE_LOOKUP_DIR", wasFake.c_str(), 1);
                    }
                    H.modified = true;
                    run("Offline Mode");
                    typeCall(@"K1ABC");
                    portable = rowsSaid();
                    CHECK(portable.find("Not saved yet") != std::string::npos && portable.find("Offline: 1 QSO waits to upload") != std::string::npos &&
                              portable.find("Offline Mode: nothing is fetched or sent") != std::string::npos,
                          "Portable: not saved yet, offline and waiting (%s)", portable.c_str());
                    run("Offline Mode");
                    H.modified = false;
                    styleMenu(@"chasing");
                    {  // Chasing (Stage 4): the spots ranked as opportunities, each explained; Next in the aids, the Map's button and keys; on after a QSO
                        wfBar.selectedSegment = 1;  // Live, all spots: several opportunities to step through (DX Chase keeps one here)
                        [wfBar sendAction:wfBar.action to:wfBar.target];
                        pump(0.3);
                        NSButton *liveSpots = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.show.spots");
                        bool spotsWere = liveSpots.state == NSControlStateValueOn;
                        if (!spotsWere) {
                            liveSpots.state = NSControlStateValueOn;
                            [liveSpots sendAction:liveSpots.action to:liveSpots.target];
                            pump(0.6);
                        }
                        if (NSTableView *quickViews = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.views"))
                            [quickViews selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
                        pump(0.5);
                        auto chosenCall = [&]() -> std::string {  // the spot chosen on the map, as the selected panel names it
                            NSTextField *t = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title");
                            return t ? std::string(t.stringValue.UTF8String) : std::string();
                        };
                        auto nextLine = [&]() -> std::pair<NSInteger, std::string> {
                            for (int k = 0; k < 6; ++k)
                                if (viewWithIdentifier(pw.contentView, [NSString stringWithFormat:@"aids.next.%d", k]))
                                    return {k, text([NSString stringWithFormat:@"aids.row.%d", k])};
                            return {-1, ""};
                        };
                        auto callIn = [](const std::string &line) {  // "Next: K1ABC on 14025 kHz CW. ..."
                            size_t on = line.find(" on ");
                            return line.size() > 6 && on != std::string::npos ? line.substr(6, on - 6) : std::string();
                        };
                        auto [row, line] = nextLine();
                        std::string named = callIn(line);
                        CHECK(text(@"aids.title") == "Operating Aids (Chasing)" && row >= 0 && line.find("Next: ") == 0 &&
                                  line.find("Spotted ") != std::string::npos && !named.empty(),
                              "Chasing's aids: the next opportunity, why it matters and how fresh, with Next (%s)", rowsSaid().c_str());
                        press([NSString stringWithFormat:@"aids.next.%ld", (long)row]);
                        pump(0.3);
                        std::string first = chosenCall();
                        auto [row2, line2] = nextLine();
                        NSButton *nextButton = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.next");
                        CHECK(!named.empty() && first.find(named) == 0 && nextButton && !nextButton.hidden && callIn(line2) != named,
                              "Next chooses on the map the opportunity the aids named (%s: %s), and they name the one after it (%s)", named.c_str(), first.c_str(),
                              line2.c_str());
                        [nextButton performClick:nil];
                        pump(0.3);
                        std::string second = chosenCall();
                        NSEvent *back = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                                                    modifierFlags:NSEventModifierFlagCommand | NSEventModifierFlagShift timestamp:0 windowNumber:mapw.windowNumber
                                                          context:nil characters:@"G" charactersIgnoringModifiers:@"g" isARepeat:NO keyCode:5];
                        bool took = [mapw performKeyEquivalent:back];
                        pump(0.3);
                        CHECK(!second.empty() && second != first && took && chosenCall() == first,
                              "Next Opportunity: the one after it (%s); Shift-Command-G the one before again (%s)", second.c_str(), chosenCall().c_str());
                        // Use it in New QSO and log it: on to the next opportunity.
                        if (NSButton *use = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.use")) [use performClick:nil];
                        pump(0.3);
                        std::string usedCall = qsoControl(aw, @"CALL").stringValue.UTF8String;
                        H.modified = true;
                        [findButton(aw.contentView, @"Log QSO") performClick:nil];
                        pump(1.0);
                        H.modified = false;
                        CHECK(!usedCall.empty() && first.find(usedCall) == 0 && !chosenCall().empty() && chosenCall().find(usedCall) != 0,
                              "Logged %s from the spot: on to the next opportunity (%s)", usedCall.c_str(), chosenCall().c_str());
                        if (!spotsWere) {
                            liveSpots.state = NSControlStateValueOff;
                            [liveSpots sendAction:liveSpots.action to:liveSpots.target];
                        }
                    }
                    styleMenu(@"No Style");
                    [aw orderOut:nil];
                    H.doc = wasDoc, H.path = wasPath;
                    notify(NPPN_BUFFERACTIVATED);
                    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                    pump(0.3);
                }
                {  // Arrange Panels on: a style puts the console in its layout; Save keeps yours; Restore Previous Layout; the recommended again
                    auto infoPanels = [&]() -> std::string {
                        styleMenu(@"Info...");
                        NSTextField *f = (NSTextField *)inPopover(@"map.operatingStyle.layout");
                        std::string t = f ? f.stringValue.UTF8String : "";
                        closePopovers();
                        return t;
                    };
                    auto chooseConsoleLayout = [&](NSString *name) {
                        std::function<NSMenuItem *(NSMenu *)> seek = [&](NSMenu *m) -> NSMenuItem * {
                            for (NSMenuItem *mi in m.itemArray) {
                                if ([mi.title isEqualToString:name]) return mi;
                                if (mi.submenu)
                                    if (NSMenuItem *f = seek(mi.submenu)) return f;
                            }
                            return nil;
                        };
                        if (NSMenuItem *mi = seek(NSApp.mainMenu)) {
                            [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
                            [mi.menu.delegate menuNeedsUpdate:mi.menu];  // as the layout comes (it keeps your changes)
                            for (NSMenuItem *r in mi.menu.itemArray)
                                if ([r.identifier isEqualToString:@"org.nextpad.adiflint.layouts.reset"] && r.enabled)
                                    [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:r]];
                        }
                        pump(0.5);
                    };
                    styleMenu(@"Arrange Panels");  // on again
                    styleMenu(@"chasing");
                    pump(0.5);
                    NSWindow *console = windowTitled(@"Operating Console");
                    NSWindow *spotsW = windowTitled(@"Activations & Spots"), *qsoW = qsoWindow();
                    std::string chasingPanels = infoPanels();
                    NSWindow *bulkLike = nil;
                    for (NSWindow *w in NSApp.windows)
                        if ([w isKindOfClass:NSPanel.class] && [w respondsToSelector:NSSelectorFromString(@"dockItem")] && [[w valueForKey:@"dockItem"] intValue] == 0) bulkLike = w;
                    CHECK(spotsW && ![spotsW isKindOfClass:NSPanel.class] && (spotsW.styleMask & NSWindowStyleMaskMiniaturizable) &&
                              (!bulkLike || ((NSPanel *)bulkLike).floatingPanel),
                          "Activations & Spots: a normal window (its filters are typed in); the task windows stay floating panels");
                    CHECK(console.visible && dockedIn(mapw) == console && dockedIn(spotsW) == console && dockedIn(qsoW) == console &&
                              chasingPanels == "Its panels: Chasing: the Map over the spots, New QSO and Operating Aids beside them",
                          "Arrange Panels: Chasing opens the console with the Map over the spots and New QSO beside them (%s)", chasingPanels.c_str());
                    chooseConsoleLayout(@"Map + Log");
                    NSWindow *logW = windowTitled(@"Log Table");
                    bool saveOn = [styleActions.menu itemAtIndex:styleItem(@"Save")].enabled;
                    styleMenu(@"Save");
                    std::string kept = iniValue("consoleStyleLayoutChasing"), ownPanels = infoPanels();
                    CHECK(saveOn && dockedIn(logW) == console && kept.find("\"logtable\"") != std::string::npos && kept.find("\"spots\"") == std::string::npos &&
                              ownPanels == "Its panels: Yours, kept with Save",
                          "Save with the panels moved: the console's arrangement kept as Chasing's own (%s)", ownPanels.c_str());
                    {  // The Map's Log Table button closes its frame, and opens it again in its place there, not as a window of its own
                        NSButton *logButton = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.logtable");
                        auto where = [&]() {
                            NSView *v = panelView(logW);
                            return NSStringFromRect([v convertRect:v.bounds toView:nil]);
                        };
                        NSString *was = where();
                        [logButton performClick:nil];
                        pump(0.4);
                        bool closed = dockedIn(logW) != console && !panelShown(logW) && logButton.state == NSControlStateValueOff;
                        [logButton performClick:nil];
                        pump(0.4);
                        NSString *now = where();
                        CHECK(logButton && closed && dockedIn(logW) == console && logButton.state == NSControlStateValueOn && [now isEqualToString:was],
                              "the Log Table button closes its frame (%d) and opens it in its place in the console again (%s, was %s)", closed,
                              now.UTF8String, was.UTF8String);
                    }
                    styleMenu(@"social");
                    pump(0.5);
                    NSWindow *detailsW = windowTitled(@"QSO Details");
                    bool social = dockedIn(detailsW) == console && dockedIn(logW) != console && dockedIn(mapw) == console;
                    bool restored = styleMenu(@"Restore Previous Layout");
                    pump(0.5);
                    CHECK(social && restored && styleShown() == "Chasing" && dockedIn(logW) == console && dockedIn(detailsW) != console && dockedIn(mapw) == console,
                          "Social arranges its panels (the Map, New QSO, QSO Details); Restore Previous Layout puts back Chasing and its own panels");
                    styleMenu(@"Info...");
                    if (NSButton *recommended = (NSButton *)inPopover(@"map.operatingStyle.recommended")) [recommended performClick:nil];
                    pump(0.5);
                    closePopovers();
                    CHECK(iniValue("consoleStyleLayoutChasing").empty() && dockedIn(spotsW) == console && dockedIn(logW) != console &&
                              infoPanels() == "Its panels: Chasing: the Map over the spots, New QSO and Operating Aids beside them",
                          "Use Recommended Defaults: Chasing's own panels forgotten, its built-in layout again");
                    styleMenu(@"No Style");
                    styleMenu(@"Arrange Panels");  // off, as the tests after expect
                    [console performClose:nil];
                    pump(0.3);
                    run("Map & Explorer...");
                    pump(0.3);
                    CHECK(iniValue("stylesArrangePanels") == "0" && mapw.visible && !dockedIn(mapw) && styleShown().empty(),
                          "No Style moves nothing; the console closed, the Map on its own again");
                }
                wfBar.selectedSegment = 1;  // Live, as the tests left it
                [wfBar sendAction:wfBar.action to:wfBar.target];
                pump(0.2);
            } else {
                CHECK(false, "the Map's toolbar has the style menu");
            }

            // The panels in the toolbar, right of the styles and workflows: New QSO, the Log Table, Activations & Spots, the
            // Contact Map and QSO Details, then the Map's panes; each on while it shows, a click opening or closing it.
            run("Map & Explorer...");
            pump(0.2);
            {
                std::string wasFake = getenv("ADIFLINT_FAKE_LOOKUP_DIR") ?: "";
                NSString *quiet = [tmp stringByAppendingPathComponent:@"panels-net"];  // Spots asks for spots: logged here, not in the fixtures
                [[NSFileManager defaultManager] createDirectoryAtPath:quiet withIntermediateDirectories:YES attributes:nil error:nil];
                setenv("ADIFLINT_FAKE_LOOKUP_DIR", quiet.UTF8String, 1);
                NSView *group = viewWithIdentifier(mapw.contentView, @"map.toolbar.panes");
                NSView *wf = viewWithIdentifier(mapw.contentView, @"map.workflow");
                bool placed = group && !viewWithIdentifier(viewWithIdentifier(mapw.contentView, @"map.header"), @"map.logtable") &&
                              [viewWithIdentifier(mapw.contentView, @"map.sidebar.toggle") isDescendantOf:viewWithIdentifier(mapw.contentView, @"map.toolbar.leading")] &&
                              [[viewWithIdentifier(mapw.contentView, @"map.toolbar.leading") subviews].firstObject.identifier isEqualToString:@"map.sidebar.toggle"] &&
                              [((NSStackView *)group).arrangedSubviews.lastObject.identifier isEqualToString:@"map.selected.toggle"] &&
                              NSMaxX(group.frame) >= NSWidth(group.superview.bounds) - 1 && std::fabs(NSMidY(group.frame) - NSMidY(wf.frame)) < 2;
                std::string failed;
                for (NSString *ident in @[ @"map.newqso", @"map.logtable", @"map.spotstable", @"map.contactmap", @"map.qsodetails" ]) {
                    NSButton *b = (NSButton *)viewWithIdentifier(mapw.contentView, ident);
                    if (b.state == NSControlStateValueOn) [b performClick:nil], pump(0.3);  // already open: closed first
                    [b performClick:nil];
                    pump(0.4);
                    bool on = b.state == NSControlStateValueOn;
                    [b performClick:nil];
                    pump(0.4);
                    if (!b || !on || b.state != NSControlStateValueOff) failed += std::string(" ") + ident.UTF8String + (on ? " (stayed on)" : " (not on)");
                }
                CHECK(placed && failed.empty(), "Apple's order: the sidebar button first, the panels' buttons right of the workflows, the selected panel's last (%d); each panel's on while it shows, off once closed:%s",
                      placed, failed.c_str());
                setenv("ADIFLINT_FAKE_LOOKUP_DIR", wasFake.c_str(), 1);
            }

            // Documentation screenshots (ADIFLINT_DOCS=1, with ADIFLINT_SNAPSHOT_DIR): the map and
            // the Log Table on the sample log above. tools/docs-screenshots.sh runs this.
            if (getenv("ADIFLINT_DOCS")) {
                H.doc = demoLog();
                H.path = std::string(tmp.UTF8String) + "/sample.adi";
                notify(NPPN_BUFFERACTIVATED);
                notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                pump(0.3);
                run("Map & Explorer...");
                if (NSSegmentedControl *wf = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.workflow")) {  // History: the log
                    wf.selectedSegment = 0;
                    [wf sendAction:wf.action to:wf.target];
                }
                [mapView mouseExited:(NSEvent *_Nonnull)nil];  // the footer's hint, not the tests' last message
                if (NSTextField *spotsOf = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.spots.onlyCall")) {  // the tests' station
                    spotsOf.stringValue = @"";
                    [spotsOf sendAction:spotsOf.action to:spotsOf.target];
                }
                auto box = [&](NSString *title, bool on) {
                    // The layer boxes by what the controls were once called; the rest by title.
                    NSDictionary *ids = @{@"Worked squares" : @"show.grid", @"DXCC" : @"show.countries", @"Parks" : @"show.pota",
                                          @"Worked states" : @"show.states",
                                          @"Grid squares" : @"overlay.grid", @"Countries" : @"overlay.countries", @"US states" : @"overlay.states",
                                          @"CQ zones" : @"overlay.cq", @"ITU zones" : @"overlay.itu", @"US counties" : @"overlay.counties",
                                          @"Cities" : @"overlay.cities", @"Contacts" : @"contacts", @"My station" : @"mine"};
                    NSButton *b = ids[title] ? (NSButton *)viewWithIdentifier(mapw.contentView, [@"map." stringByAppendingString:ids[title]])
                                             : findButton(mapw.contentView, title);
                    if (!b || (b.state == NSControlStateValueOn) == on) return;
                    b.state = on ? NSControlStateValueOn : NSControlStateValueOff;
                    [b sendAction:b.action to:b.target];
                };
                auto lines = [&](bool on) { setBox(linesBox, on); };
                for (NSString *t in @[ @"Worked squares", @"DXCC", @"Parks", @"Grid squares", @"Countries", @"US states", @"CQ zones", @"ITU zones" ])
                    box(t, false);
                box(@"Contacts", true), box(@"My station", true);
                pick(colour, @"Colour by band");
                pick(proj, [proj itemAtIndex:3].title);
                lines(true);
                stylePick(@"width", @"Thin");
                [findButton(mapw.contentView, @"World") performClick:nil];
                snapshot(mapw, "docs-map-globe");
                lines(false);
                box(@"Contacts", false), box(@"Worked squares", true), box(@"CQ zones", true);
                pick(proj, @"Equal Earth");
                [findButton(mapw.contentView, @"World") performClick:nil];
                snapshot(mapw, "docs-map-zones");
                box(@"CQ zones", false), box(@"Worked squares", false), box(@"Countries", true), box(@"Contacts", true);
                pick(proj, @"Mercator");
                menuAction(regionMenu, @"Europe");
                snapshot(mapw, "docs-map-europe");
                box(@"Countries", false), box(@"Contacts", false), box(@"Worked states", true);
                pick(colour, @"Colour by confirmation");
                pick(proj, @"Equirectangular");
                menuAction(regionMenu, @"North America");
                snapshot(mapw, "docs-map-states");
                {  // History's Quick View of US states, for the window's picture
                    NSTableView *views = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.views");
                    [views selectRowIndexes:[NSIndexSet indexSetWithIndex:4] byExtendingSelection:NO];
                    menuAction(regionMenu, @"North America");
                    NSScrollView *side = views.enclosingScrollView;  // the sidebar at its top: the Quick Views
                    while (side && ![side.superview.identifier isEqualToString:@"map.sidebar"]) side = side.superview.enclosingScrollView;
                    if (side) {
                        [side.contentView scrollToPoint:NSZeroPoint];
                        [side reflectScrolledClipView:side.contentView];
                    }
                    snapshot(mapw, "docs-map-history");
                    [views selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
                    box(@"Worked states", true);
                }
                box(@"Worked states", false), box(@"US states", false), box(@"DXCC", true);
                [findButton(mapw.contentView, @"World") performClick:nil];
                snapshot(mapw, "docs-map-dxcc");
                pick(proj, [proj itemAtIndex:3].title);
                snapshot(mapw, "docs-map-dxcc-globe");
                // City level, Madison to Chicago: the 1:10m detail, counties and cities, a pin at each contact.
                box(@"DXCC", false), box(@"Contacts", true), box(@"US counties", true), box(@"Cities", true);
                pick(colour, @"Colour by band");
                pick(proj, @"Equirectangular");
                {
                    double w = -90.6, s = 42.3, e = -87.4, n = 43.9;
                    SEL sel = NSSelectorFromString(@"showWest:south:east:north:");
                    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[mapView methodSignatureForSelector:sel]];
                    inv.target = mapView;
                    inv.selector = sel;
                    [inv setArgument:&w atIndex:2];
                    [inv setArgument:&s atIndex:3];
                    [inv setArgument:&e atIndex:4];
                    [inv setArgument:&n atIndex:5];
                    [inv invoke];
                }
                snapshot(mapw, "docs-map-city");
                // Map Detail on real OpenStreetMap data, when given a downloaded region (it isn't
                // in the repository): downtown Madison, with the contacts there.
                if (const char *real = getenv("ADIFLINT_DOCS_MAPDETAIL")) {
                    NSString *maps = [tmp stringByAppendingPathComponent:@"maps"], *copy = [maps stringByAppendingPathComponent:@"Illinois z15 20261020.pmtiles"];
                    [[NSFileManager defaultManager] createDirectoryAtPath:maps withIntermediateDirectories:YES attributes:nil error:nil];
                    [[NSFileManager defaultManager] copyItemAtPath:@(real) toPath:copy error:nil];
                    pump(0.2);
                    box(@"US counties", false), box(@"Cities", false), box(@"Contacts", true);
                    showBox(-89.68, 39.78, -89.62, 39.82);  // downtown Springfield, Illinois
                    zoomMap(8);
                    pump(0.2);
                    snapshot(mapw, "docs-map-detail-town");
                    zoomMap(4);
                    snapshot(mapw, "docs-map-detail");
                    showBox(-89.6600, 39.7950, -89.6480, 39.8020);  // the State Capitol, at street level
                    zoomMap(16), zoomMap(16);
                    snapshot(mapw, "docs-map-detail-streets");
                    stylePick(@"palette", @"Light (for printing)");
                    snapshot(mapw, "docs-map-detail-light");
                    stylePick(@"palette", @"Night (red)");
                    snapshot(mapw, "docs-map-detail-night");
                    stylePick(@"palette", @"Standard");
                    closeStyle();
                    [[NSFileManager defaultManager] removeItemAtPath:copy error:nil];
                    pump(0.2);
                }
                box(@"US counties", false), box(@"Cities", false);
                stylePick(@"palette", @"Colour-blind safe");
                pick(proj, @"Equal Earth");
                [findButton(mapw.contentView, @"World") performClick:nil];
                snapshot(mapw, "docs-map-colour-blind");
                // Day and night with the grey line, at the time of a QSO in Tokyo's square (PM95). The spots
                // hidden: a fixture's spot (JA1XYZ) is in Tokyo, drawn over the square.
                stylePick(@"palette", @"Standard");
                box(@"Contacts", false), box(@"Worked squares", true);
                NSButton *spotsBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.show.spots");
                bool spotsWereOn = spotsBox.state == NSControlStateValueOn;
                if (spotsWereOn) {
                    spotsBox.state = NSControlStateValueOff;
                    [spotsBox sendAction:spotsBox.action to:spotsBox.target];
                }
                [findButton(mapw.contentView, @"World") performClick:nil];
                {
                    NSPoint at = pointFor(139.69, 35.68);
                    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 1)];
                    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 1)];
                }
                CHECK(labelContaining(mapw.contentView, @"PM95:") != nil, "docs: a click on PM95 selects it");
                styleSet(@"dayNight", true), styleSet(@"greyLine", true), stylePick(@"sunTime", @"The selected QSO's time");
                snapshot(mapw, "docs-map-day-night");
                stylePick(@"sunTime", @"Now"), styleSet(@"dayNight", false), styleSet(@"greyLine", false);
                box(@"Worked squares", false);
                if (spotsWereOn) {
                    spotsBox.state = NSControlStateValueOn;
                    [spotsBox sendAction:spotsBox.action to:spotsBox.target];
                }
                // Propagation: the beacons on the world map, space weather in the header (the fixtures' NOAA SWPC files).
                {
                    NSButton *beaconsBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.beacons");
                    setBox(beaconsBox, true);
                    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.solar") performClick:nil];
                    pump(0.2);
                    for (NSWindow *w in NSApp.windows)
                        if (NSButton *on = (NSButton *)viewWithIdentifier(w.contentView, @"map.solar.on")) setBox(on, true);
                    pump(0.6);
                    for (NSWindow *w in [NSApp.windows copy])
                        if (viewWithIdentifier(w.contentView, @"map.solar.on")) [w orderOut:nil];
                    pick(proj, @"Equirectangular");
                    [findButton(mapw.contentView, @"World") performClick:nil];
                    snapshot(mapw, "docs-map-propagation");
                    setBox(beaconsBox, false);
                    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.solar") performClick:nil];
                    pump(0.2);
                    for (NSWindow *w in NSApp.windows)
                        if (NSButton *on = (NSButton *)viewWithIdentifier(w.contentView, @"map.solar.on")) setBox(on, false);
                    for (NSWindow *w in [NSApp.windows copy])
                        if (viewWithIdentifier(w.contentView, @"map.solar.on")) [w orderOut:nil];
                }
                // Terrain over the Alps.
                NSButton *terrainOn = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.terrain");
                NSPopUpButton *terrainHow = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.terrain.strength");
                [terrainHow selectItemWithTitle:@"Strong"];
                [terrainHow sendAction:terrainHow.action to:terrainHow.target];
                setBox(terrainOn, true);
                CHECK(terrainOn && terrainOn.state == NSControlStateValueOn, "docs: terrain");
                showBox(3, 42.5, 17, 49);
                snapshot(mapw, "docs-map-terrain");
                setBox(terrainOn, false);
                // Back to the defaults.
                stylePick(@"palette", @"Standard");
                stylePick(@"width", @"Medium");
                closeStyle();
                pick(colour, @"Colour by confirmation");
                pick(proj, @"Equirectangular");
                box(@"Contacts", false);
                for (NSString *t in @[ @"Worked squares", @"DXCC", @"Parks", @"Grid squares" ]) box(t, true);
                [mapw orderOut:nil];
                run("Log Table...");
                if (NSWindow *ltw = windowTitled(@"Log Table")) {
                    [ltw.contentView layoutSubtreeIfNeeded];
                    snapshot(ltw, "docs-log-table");
                    [ltw orderOut:nil];
                }
                run("Log Summary...");  // its charts, on the sample log
                if (NSWindow *sumw = windowTitled(@"Log Summary")) {
                    NSSegmentedControl *viewSwitch = (NSSegmentedControl *)viewWithIdentifier(sumw.contentView, @"summary.view");
                    viewSwitch.selectedSegment = 1;
                    [viewSwitch sendAction:viewSwitch.action to:viewSwitch.target];
                    pump(0.2);
                    if (NSView *charts = viewWithIdentifier(sumw.contentView, @"summary.charts")) snapshotView(charts, "docs-summary-charts");
                    viewSwitch.selectedSegment = 0;
                    [viewSwitch sendAction:viewSwitch.action to:viewSwitch.target];
                    [sumw orderOut:nil];
                }
                // The Operating Console on the sample log: Start Logging's layout (the Map over the log, New QSO beside), QSO
                // Details split in under New QSO and the Clocks under it, a call typed: the guide's and the README's picture.
                run("Start Logging");
                pump(0.5);
                if (NSWindow *console = windowTitled(@"Operating Console")) {
                    NSMenuItem *resetItem = nil;
                    std::function<void(NSMenu *)> seekReset = [&](NSMenu *m) {
                        for (NSMenuItem *mi in m.itemArray) {
                            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.reset"]) resetItem = mi;
                            if (mi.submenu) seekReset(mi.submenu);
                        }
                    };
                    auto resetLayout = [&]() {
                        resetItem = nil;
                        seekReset(NSApp.mainMenu);
                        if (resetItem) {
                            [resetItem.menu.delegate menuNeedsUpdate:resetItem.menu];
                            if (resetItem.enabled) [resetItem.menu performActionForItemAtIndex:[resetItem.menu indexOfItem:resetItem]];
                        }
                        pump(0.4);
                    };
                    resetLayout();  // as it comes
                    [console setContentSize:NSMakeSize(1600, 1000)];
                    auto frameOf = [&](NSWindow *w) -> NSView * {
                        NSView *found = nil;
                        std::function<void(NSView *)> seek = [&](NSView *v) {
                            if ([NSStringFromClass(v.class) isEqualToString:@"ADIFConsoleFrame"] && [panelView(w) isDescendantOf:v]) found = v;
                            for (NSView *k in v.subviews) seek(k);
                        };
                        seek(console.contentView);
                        return found;
                    };
                    auto splitDown = [&](NSWindow *w, NSString *panel) {
                        NSView *f = frameOf(w);
                        NSPopUpButton *more = f ? (NSPopUpButton *)viewWithIdentifier(f, @"frame.actions") : nil;
                        [more.menu.delegate menuNeedsUpdate:more.menu];
                        for (NSMenuItem *mi in more.menu.itemArray)
                            if ([mi.identifier isEqualToString:@"frame.actions.splitDown"]) {
                                NSInteger at = [mi.submenu indexOfItemWithTitle:panel];
                                if (at >= 0) [mi.submenu performActionForItemAtIndex:at];
                            }
                        pump(0.4);
                    };
                    NSWindow *qsoW = qsoWindow();
                    splitDown(qsoW, @"QSO Details");
                    NSWindow *detailsW = nil;
                    for (NSWindow *w in NSApp.windows)
                        if ([w.title isEqualToString:@"QSO Details"]) detailsW = w;
                    if (detailsW) splitDown(detailsW, @"Clocks");
                    qsoControl(qsoW, @"CALL").stringValue = @"DL2XYZ";
                    qsoControl(qsoW, @"GRIDSQUARE").stringValue = @"JO62qm";
                    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qsoW, @"CALL")];
                    pump(1.2);
                    [console.contentView layoutSubtreeIfNeeded];
                    snapshot(console, "docs-operating-console");
                    qsoControl(qsoW, @"CALL").stringValue = @"";
                    qsoControl(qsoW, @"GRIDSQUARE").stringValue = @"";
                    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qsoW, @"CALL")];
                    resetLayout();
                    [console performClose:nil];
                    pump(0.3);
                }
            }
            [mapw orderOut:nil];
        }

        // ── Offline Mode: every request refused, links not opened; the menu tick and Settings agree ──
        {
            FuncItem *off = byName["Offline Mode"];
            auto ticked = [&]() { return H.checks[(uintptr_t)off->_cmdID] == 1; };
            auto ini = [&]() {
                NSString *t = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding error:nil];
                return [t containsString:@"\noffline=1\n"];
            };
            runItem("Offline Mode");
            CHECK(ticked() && ini(), "Offline Mode: ticked and saved");
            run("Spots & Hunting...");
            NSWindow *spw = windowTitled(@"Activations & Spots");
            [findButton(spw.contentView, @"Refresh") performClick:nil];
            for (int i = 0; i < 40 && !labelContaining(spw.contentView, @"Offline mode is on"); ++i) pump(0.05);
            CHECK(labelContaining(spw.contentView, @"Offline mode is on") != nil, "offline: Spots makes no request and says why: %s",
                  labelWithLines(spw.contentView, 4).UTF8String);
            [spw orderOut:nil];
            NSString *urlLog = [tmp stringByAppendingPathComponent:@"urls.txt"];
            setenv("ADIFLINT_TEST_URL_LOG", urlLog.UTF8String, 1);
            run("Start Activation...");
            NSWindow *aw = windowTitled(@"Start Activation");
            NSButton *potaApp = findButton(aw.contentView, @"Open pota.app Uploads");
            [potaApp performClick:nil];
            NSString *urls = [NSString stringWithContentsOfFile:urlLog encoding:NSUTF8StringEncoding error:nil];
            CHECK([urls isEqualToString:@"refused https://pota.app/#/user/logs\n"], "offline: pota.app not opened: %s", urls.UTF8String);
            run("Settings...");
            NSWindow *setw = settingsWindow();
            NSSwitch *box = (NSSwitch *)viewWithIdentifier(setw.contentView, @"settings.offline.switch");
            CHECK(box.state == NSControlStateValueOn, "Settings shows Offline Mode on");
            if (setw) {
                [setw.contentView layoutSubtreeIfNeeded];
                CHECK(overlaps(setw.contentView) == 0, "Settings does not overlap with Offline Mode (%d)", overlaps(setw.contentView));
            }
            box.state = NSControlStateValueOff;
            [box sendAction:box.action to:box.target];
            CHECK(!ticked() && !ini(), "Offline Mode off from Settings: the menu tick follows");
            [potaApp performClick:nil];
            urls = [NSString stringWithContentsOfFile:urlLog encoding:NSUTF8StringEncoding error:nil];
            CHECK([urls isEqualToString:@"opened https://pota.app/#/user/logs\n"], "online again: pota.app opens: %s", urls.UTF8String);
            unsetenv("ADIFLINT_TEST_URL_LOG");
            [aw orderOut:nil];
            doneWithSettings();
        }

        // ── The panel table (Panels.mm): the layouts' ids, the Panels menu and the console's frames agree, and each panel shows
        // from its Panels menu item and hides again. Last, so what it opens and closes changes nothing a later check sees. ──
        {
            NSMenuItem *panelsItem = nil;
            std::function<void(NSMenu *)> seekPanels = [&](NSMenu *m) {
                for (NSMenuItem *mi in m.itemArray) {
                    if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.menu.panels"]) panelsItem = mi;
                    if (mi.submenu) seekPanels(mi.submenu);
                }
            };
            seekPanels(NSApp.mainMenu);
            NSMenu *menu = panelsItem.submenu;
            NSString *const prefix = @"org.nextpad.adiflint.panels.";
            auto entries = [&]() {  // the Panels menu as it opens: each panel's id and item ("Show Clocks", or "Hide Clocks" while it shows)
                [menu.delegate menuNeedsUpdate:menu];
                std::vector<std::pair<std::string, NSMenuItem *>> out;
                for (NSMenuItem *mi in menu.itemArray)
                    if ([mi.identifier hasPrefix:prefix]) out.push_back({[mi.identifier substringFromIndex:prefix.length].UTF8String, mi});
                return out;
            };
            auto nameOf = [](NSMenuItem *mi) { return mi.title.length > 5 ? [mi.title substringFromIndex:5] : @""; };  // less "Show " or "Hide "
            const std::vector<std::string> &known = adif::layout::knownPanels();
            std::vector<std::pair<std::string, NSMenuItem *>> list = entries();
            std::string bad;
            for (const std::string &id : known) {
                size_t count = (size_t)std::count_if(list.begin(), list.end(), [&](const auto &e) { return e.first == id; });
                if (count != 1) bad += " " + id + ": " + std::to_string(count) + " entries;";
            }
            for (const auto &[id, mi] : list) {
                if (!contains(known, id.c_str())) bad += " " + id + ": not a layout id;";
                if (![mi.representedObject isEqual:@(id.c_str())]) bad += " " + id + ": its menu item stands for another;";
            }
            CHECK(menu && bad.empty() && list.size() == known.size() && (NSInteger)list.size() == menu.numberOfItems,
                  "the panel table: one entry for each of the layouts' %zu panel ids, each with its Panels menu item (%zu items;%s)", known.size(),
                  list.size(), bad.c_str());

            // The console's frame menu lists each panel in the Panels menu's order, then Empty; its dock item names that panel again.
            std::map<std::string, int> itemOfPanel;
            run("Start Logging");
            pump(0.5);
            NSWindow *console = windowTitled(@"Operating Console");
            NSPopUpButton *contents = nil;
            std::function<void(NSView *)> seekChoice = [&](NSView *v) {
                if (!contents && [v isKindOfClass:NSPopUpButton.class] && [v.accessibilityLabel isEqualToString:@"Frame contents"]) contents = (NSPopUpButton *)v;
                for (NSView *k in v.subviews) seekChoice(k);
            };
            if (console.visible) seekChoice(console.contentView);
            bad.clear();
            std::set<NSInteger> tags;
            for (size_t i = 0; contents && i < list.size(); ++i) {
                NSMenuItem *ci = (NSInteger)i < contents.numberOfItems ? [contents itemAtIndex:(NSInteger)i] : nil;
                if (![ci.title isEqualToString:nameOf(list[i].second)] || ci.tag <= 0 || ci.tag > (NSInteger)list.size() || !tags.insert(ci.tag).second)
                    bad += " " + list[i].first + ": " + (ci ? std::string(ci.title.UTF8String) + " " + std::to_string(ci.tag) : std::string("none")) + ";";
                else
                    itemOfPanel[list[i].first] = (int)ci.tag;
            }
            NSMenuItem *none = contents.numberOfItems ? [contents itemAtIndex:contents.numberOfItems - 1] : nil;
            CHECK(contents && bad.empty() && contents.numberOfItems == (NSInteger)list.size() + 1 && [none.title isEqualToString:@"Empty"] && none.tag == 0,
                  "the console's frame menu: each panel in the Panels menu's order, each by its own dock item, then Empty (%ld items;%s)",
                  (long)contents.numberOfItems, bad.c_str());
            [console performClose:nil];
            pump(0.3);

            // Each panel from its Panels menu item: shown (its menu item says Hide, a window of its dock item shows), then hidden
            // again; each panel left as it was found.
            auto states = [&]() {
                std::map<std::string, bool> out;
                for (const auto &[id, mi] : entries()) out[id] = [mi.title hasPrefix:@"Hide "];
                return out;
            };
            auto choose = [&](const std::string &id) {
                for (const auto &[pid, mi] : entries())
                    if (pid == id) [menu performActionForItemAtIndex:[menu indexOfItem:mi]];
                pump(0.3);
            };
            auto windowShows = [&](int item) {
                for (NSWindow *w in NSApp.windows)
                    if (item > 0 && [w respondsToSelector:@selector(dockItem)] && [[w valueForKey:@"dockItem"] intValue] == item && w.visible) return true;
                return false;
            };
            const std::map<std::string, bool> found = states();
            bad.clear();
            for (const auto &[id, mi] : entries()) {
                NSString *name = nameOf(mi);
                const std::map<std::string, bool> before = states();
                bool was = before.at(id);
                choose(id);
                bool firstShows = windowShows(itemOfPanel[id]);
                NSString *first = states().at(id) ? [@"Hide " stringByAppendingString:name] : [@"Show " stringByAppendingString:name];
                choose(id);
                bool secondShows = windowShows(itemOfPanel[id]);
                NSString *second = states().at(id) ? [@"Hide " stringByAppendingString:name] : [@"Show " stringByAppendingString:name];
                NSString *onTitle = was ? second : first, *offTitle = was ? first : second;
                bool on = was ? secondShows : firstShows, off = was ? firstShows : secondShows;
                if (![onTitle isEqualToString:[@"Hide " stringByAppendingString:name]] || ![offTitle isEqualToString:[@"Show " stringByAppendingString:name]] ||
                    !on || off)
                    bad += " " + id + " (" + onTitle.UTF8String + ", " + offTitle.UTF8String + ", window " + (on ? "shown" : "not shown") + " then " +
                           (off ? "shown" : "hidden") + ");";
                for (const auto &[other, shows] : before)  // another it opened (the Map with Map Appearance): as it was
                    if (states().at(other) != shows) choose(other);
            }
            CHECK(menu && bad.empty() && states() == found,
                  "each panel from its Panels menu item: shown (Hide, its window shows), then hidden (Show), each left as it was (%s)", bad.c_str());
        }

        CHECK(messageProc(0, 0, 0) == TRUE, "messageProc answers");
        notify(NPPN_SHUTDOWN);

        for (uint32_t m : H.unknown) CHECK(false, "plugin sent a message the harness does not model: %u", m);
        [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
        std::printf("%d/%d host checks passed\n", gChecks - gFailures, gChecks);
        return gFailures ? 1 : 0;
    }
}
