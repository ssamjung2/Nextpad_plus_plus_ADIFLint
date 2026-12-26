// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Presenting: see Presenting.h. Its parts: the popover and the sheet, the Offline Mode alert, and the open and save panels.
#import "UI/Presenting.h"
#import "UI/Theme.h"
#import "Foundation/L10n.h"
#import "Foundation/Strings.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#include <cstdlib>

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

void ask(NSWindow *window, NSString *ident, NSString *message, NSString *detail, NSArray<NSString *> *buttons,
         void (^answered)(NSInteger index), bool destructive) {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = message;
    alert.informativeText = detail;
    for (NSString *b in buttons) [alert addButtonWithTitle:b];
    for (NSUInteger i = 0; i < alert.buttons.count; ++i)
        alert.buttons[i].identifier = [NSString stringWithFormat:@"%@.%lu", ident, (unsigned long)i];
    // Escape in every language: NSAlert gives it only to a button titled "Cancel" (AppKit's documentation), so the last one takes it.
    if (alert.buttons.count > 1) alert.buttons.lastObject.keyEquivalent = @"\e";
    if (destructive && alert.buttons.count) alert.buttons.firstObject.hasDestructiveAction = YES;
    alert.window.identifier = ident;
    theme::host(alert.window);  // before it shows, as every sheet is
    void (^done)(NSModalResponse) = ^(NSModalResponse r) {
        if (answered) answered((NSInteger)(r - NSAlertFirstButtonReturn));
    };
    if (window) [alert beginSheetModalForWindow:window completionHandler:done];
    else done([alert runModal]);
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

// The harness's variables answer for the open and save panels, so a run never waits on one.
void chooseSave(NSWindow *window, NSString *suggested, NSArray<NSString *> *extensions, void (^chosen)(const std::string &path)) {
    if (const char *dir = getenv("ADIFLINT_TEST_SAVE_DIR")) return chosen(std::string(dir) + "/" + ADIFStd(suggested));
    runPanel(savePanel(suggested, extensions), window, ^(NSURL *url) { chosen(url ? ADIFStd(url.path) : std::string()); });
}

void chooseOpen(NSWindow *window, NSString *message, bool folder, NSArray<NSString *> *extensions, void (^chosen)(const std::string &path)) {
    if (const char *env = getenv(folder ? "ADIFLINT_TEST_FOLDER" : "ADIFLINT_TEST_OPEN_FILE")) return chosen(env);
    runPanel(openPanel(message, folder, extensions), window, ^(NSURL *url) { chosen(url ? ADIFStd(url.path) : std::string()); });
}

}  // namespace ui
