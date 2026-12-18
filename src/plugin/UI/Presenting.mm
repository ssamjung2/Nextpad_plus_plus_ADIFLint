// Popovers, sheets, the open and save panels and Export CSV's save (Presenting.h): each made and hosted as the plugin's always were.
#import "UI/Presenting.h"
#import "UI/Theme.h"
#import "UI/ToolPane.h"
#import "Foundation/Files.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include "adif_tools.h"

#include <cstdlib>

using namespace adifhost;
using namespace files;

namespace ui {

NSPopover *popover(NSPopoverBehavior behaviour, NSView *content) {
    NSViewController *vc = [[NSViewController alloc] init];
    vc.view = content;
    NSPopover *pop = [[NSPopover alloc] init];
    pop.behavior = behaviour;
    pop.contentViewController = vc;
    theme::hostPopover(pop);  // its content is set: tinted now in Night Mode
    return pop;
}

bool sheet(NSWindow *sheet, NSWindow *parent, void (^handler)(NSModalResponse returnCode)) {
    theme::host(sheet);  // before it shows, so the Night sweep never takes it for one of Nextpad++'s windows
    if (!parent) return false;
    [parent beginSheet:sheet completionHandler:handler];
    return true;
}

void tellNotOpened(NSWindow *window, NSString *why) {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = T(@"Offline mode is on");
    alert.informativeText = why;
    [alert addButtonWithTitle:T(@"OK")];
    theme::host(alert.window);  // before it shows, as every sheet is
    if (window) [alert beginSheetModalForWindow:window completionHandler:nil];  // a window with a sheet up queues it until that ends
    else [alert runModal];
}

// File dialogs. The test harness sets these variables to skip them.
void runPanel(NSSavePanel *panel, NSWindow *window, void (^done)(NSURL *url)) {
    if (window.visible) {  // a window with a sheet up already queues this one until it ends (NSWindow's beginSheet:)
        [panel beginSheetModalForWindow:window
                      completionHandler:^(NSModalResponse r) {
                          // Off the window before `done`, which may put up a sheet of its own (NSSavePanel.h: "the open/save panel
                          // sheet may still be on screen. If you require the sheet to be offscreen (for example, to show an alert),
                          // first call [savePanel orderOut:nil]").
                          [panel orderOut:nil];
                          done(r == NSModalResponseOK ? panel.URL : nil);
                      }];
        return;
    }
    done([panel runModal] == NSModalResponseOK ? panel.URL : nil);
}

static NSSavePanel *savePanel(NSString *suggested, NSArray<NSString *> *extensions) {
    NSSavePanel *p = [NSSavePanel savePanel];
    p.nameFieldStringValue = suggested;
    NSMutableArray<UTType *> *types = [NSMutableArray array];
    for (NSString *ext in extensions)
        if (UTType *t = [UTType typeWithFilenameExtension:ext]) [types addObject:t];
    p.allowedContentTypes = types;
    p.canCreateDirectories = YES;
    return p;
}

static NSOpenPanel *openPanel(NSString *message, bool folder, NSArray<NSString *> *extensions) {
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.message = T(message);
    p.canChooseFiles = !folder;
    p.canChooseDirectories = folder;
    p.allowsMultipleSelection = NO;
    p.canCreateDirectories = folder;
    if (!folder) {
        NSMutableArray<UTType *> *types = [NSMutableArray array];
        for (NSString *ext in extensions ?: @[ @"adi", @"adif" ])
            if (UTType *t = [UTType typeWithFilenameExtension:ext]) [types addObject:t];
        p.allowedContentTypes = types;
    }
    return p;
}

void chooseSave(NSWindow *window, NSString *suggested, NSArray<NSString *> *extensions, void (^chosen)(const std::string &path)) {
    if (const char *dir = getenv("ADIFLINT_TEST_SAVE_DIR")) return chosen(std::string(dir) + "/" + ADIFStd(suggested));
    runPanel(savePanel(suggested, extensions), window, ^(NSURL *url) { chosen(url ? ADIFStd(url.path) : std::string()); });
}

void chooseOpen(NSWindow *window, NSString *message, bool folder, NSArray<NSString *> *extensions, void (^chosen)(const std::string &path)) {
    if (const char *env = getenv(folder ? "ADIFLINT_TEST_FOLDER" : "ADIFLINT_TEST_OPEN_FILE")) return chosen(env);
    runPanel(openPanel(message, folder, extensions), window, ^(NSURL *url) { chosen(url ? ADIFStd(url.path) : std::string()); });
}

void exportCsv(const std::vector<adif::Record> &recs, const std::vector<std::string> &columns, ADIFToolPane *w) {
    try {
        std::string name = documentName();
        std::string text = adif::toCsv(recs, columns);  // now: the records may change while the panel is up
        const size_t count = recs.size();
        chooseSave(w.view.window, ADIFString(stem(path().empty() ? std::string("log") : name) + ".csv"), @[ @"csv" ], ^(const std::string &dest) {
            if (dest.empty()) return;
            NppHandle h = scintilla();
            std::string error;
            if (!writeFile(dest, text, &error)) {
                if (w) [w setStatus:ADIFString(trf("Could not save: {why}", {{"why", error}})) severity:2];
                else showTip(h, trf("ADIF Lint: could not save the CSV file: {why}", {{"why", error}}));
                return;
            }
            std::string done = trf("Saved {records} to {file}.", {{"records", plural(count, "record")}, {"file", fileName(dest)}});
            if (w) [w setStatus:ADIFString(done) severity:-1];
            else showTip(h, "ADIF Lint: " + done);
        });
    } catch (...) {
    }
}

}  // namespace ui
