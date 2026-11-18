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

// File dialogs. The test harness sets these variables to skip them.
std::string chooseSave(NSString *suggested, NSArray<NSString *> *extensions) {
    if (const char *dir = getenv("ADIFLINT_TEST_SAVE_DIR")) return std::string(dir) + "/" + ADIFStd(suggested);
    NSSavePanel *p = [NSSavePanel savePanel];
    p.nameFieldStringValue = suggested;
    NSMutableArray<UTType *> *types = [NSMutableArray array];
    for (NSString *ext in extensions)
        if (UTType *t = [UTType typeWithFilenameExtension:ext]) [types addObject:t];
    p.allowedContentTypes = types;
    p.canCreateDirectories = YES;
    if ([p runModal] != NSModalResponseOK || !p.URL) return "";
    return ADIFStd(p.URL.path);
}

std::string chooseOpen(NSString *message, bool folder, NSArray<NSString *> *extensions) {
    if (const char *env = getenv(folder ? "ADIFLINT_TEST_FOLDER" : "ADIFLINT_TEST_OPEN_FILE")) return env;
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
    if ([p runModal] != NSModalResponseOK || !p.URL) return "";
    return ADIFStd(p.URL.path);
}

void exportCsv(const std::vector<adif::Record> &recs, const std::vector<std::string> &columns, ADIFToolPane *w) {
    try {
        NppHandle h = scintilla();
        std::string name = documentName();
        std::string dest = chooseSave(ADIFString(stem(path().empty() ? std::string("log") : name) + ".csv"), @[ @"csv" ]);
        if (dest.empty()) return;
        std::string error;
        if (!writeFile(dest, adif::toCsv(recs, columns), &error)) {
            if (w) [w setStatus:ADIFString(trf("Could not save: {why}", {{"why", error}})) severity:2];
            else showTip(h, trf("ADIF Lint: could not save the CSV file: {why}", {{"why", error}}));
            return;
        }
        std::string done = trf("Saved {records} to {file}.", {{"records", plural(recs.size(), "record")}, {"file", fileName(dest)}});
        if (w) [w setStatus:ADIFString(done) severity:-1];
        else showTip(h, "ADIF Lint: " + done);
    } catch (...) {
    }
}

}  // namespace ui
