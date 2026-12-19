// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The sheet asking for a TQSL certificate's passphrase, when a station profile chooses the certificate: see TqslPassphrase.h.
// Its parts: the sheet (made, checked, saved), and ensurePassphrase, which decides whether it is needed.
#import "Tools/TqslPassphrase.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Services/Lookup.h"
#import "UI/Theme.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "Services/TqslCertificates.h"
#import "Services/TqslCertificatesInternal.h"
#import "UI/Presenting.h"

namespace tqslcert {
namespace {

// The sheet asking for a certificate's passphrase: kept while it is open.
struct Prompt {
    NSWindow *sheet = nil;
    void (^done)(bool ready) = nil;
} prompt;

void finish(bool ready) {
    NSWindow *sheet = prompt.sheet;
    auto done = prompt.done;
    prompt = Prompt{};
    if (NSWindow *parent = sheet.sheetParent) [parent endSheet:sheet];
    else [sheet orderOut:nil];
    if (done) done(ready);
}

void ask(NSWindow *parent, const adif::TqslCertificate &c) {
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 460, 200) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    sheet.identifier = @"tqslcert.prompt";
    sheet.title = T(@"Certificate Passphrase");
    sheet.releasedWhenClosed = NO;
    NSTextField *title = [NSTextField labelWithString:TF(@"Passphrase for {call}", @{@"call" : ADIFString(c.call)})];
    title.font = [NSFont boldSystemFontOfSize:NSFont.systemFontSize];
    NSTextField *help = [NSTextField wrappingLabelWithString:TF(@"The {call} certificate (serial {serial}) has a passphrase. Enter it: ADIF Lint "
                                                                @"tests it against the certificate's key, keeps it in your Keychain and gives it to "
                                                                @"TQSL when you upload to LoTW.",
                                                                @{@"call" : ADIFString(c.call), @"serial" : ADIFString(c.serial)})];
    help.font = theme::small();
    help.textColor = theme::faint();
    NSSecureTextField *field = [[NSSecureTextField alloc] initWithFrame:NSZeroRect];
    field.identifier = @"tqslcert.passphrase";
    field.placeholderString = T(@"Passphrase");
    NSTextField *problem = [NSTextField wrappingLabelWithString:@""];
    problem.font = theme::small();
    problem.textColor = theme::error();
    problem.identifier = @"tqslcert.problem";
    NSButton *cancel = [NSButton buttonWithTitle:T(@"Cancel") target:nil action:nil];
    cancel.keyEquivalent = @"\033";
    cancel.identifier = @"tqslcert.cancel";
    NSButton *save = [NSButton buttonWithTitle:T(@"Save") target:nil action:nil];
    save.keyEquivalent = @"\r";
    save.identifier = @"tqslcert.save";
    ADIFOnAction(cancel, ^{ finish(false); });
    adif::TqslCertificate cert = c;
    ADIFOnAction(save, ^{
        NSString *typed = field.stringValue;
        switch (check(cert, typed)) {
            case adif::TqslKeyCheck::Wrong:
                problem.stringValue = typed.length ? T(@"That passphrase does not unlock this certificate.")
                                                   : TF(@"The {call} certificate has a passphrase: enter it.", @{@"call" : ADIFString(cert.call)});
                [field selectText:nil];
                return;
            case adif::TqslKeyCheck::NoPassphrase:
                ADIFForgetTqslPassphrase(ADIFString(cert.call));  // none needed: nothing to pass with -p
                break;
            case adif::TqslKeyCheck::Unlocked:
            case adif::TqslKeyCheck::NoKey:  // not testable here: kept as typed, as TQSL will check it
            case adif::TqslKeyCheck::Unreadable: {
                NSString *error = nil;
                if (!ADIFSaveTqslPassphrase(ADIFString(cert.call), typed, &error)) {
                    problem.stringValue = TF(@"The passphrase could not be saved in your Keychain: {why}", @{@"why" : error ?: @""});
                    return;
                }
                break;
            }
        }
        finish(true);
    });
    NSView *gap = [NSView new];  // the buttons at the lower right, as a sheet's are
    [gap setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *buttons = [NSStackView stackViewWithViews:@[ gap, cancel, save ]];
    buttons.spacing = theme::kSpacing;
    NSStackView *stack = [NSStackView stackViewWithViews:@[ title, help, field, problem, buttons ]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 10;
    stack.detachesHiddenViews = YES;
    stack.edgeInsets = NSEdgeInsetsMake(18, 20, 16, 20);
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [sheet.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:sheet.contentView.topAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:sheet.contentView.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:sheet.contentView.trailingAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:sheet.contentView.bottomAnchor],
        [sheet.contentView.widthAnchor constraintEqualToConstant:460],
        [help.widthAnchor constraintEqualToAnchor:stack.widthAnchor constant:-40],
        [field.widthAnchor constraintEqualToAnchor:help.widthAnchor],
        [problem.widthAnchor constraintEqualToAnchor:help.widthAnchor],
        [buttons.widthAnchor constraintEqualToAnchor:help.widthAnchor],
    ]];
    sheet.initialFirstResponder = field;
    prompt.sheet = sheet;
    if (!ui::sheet(sheet, parent.visible ? parent : nil)) {
        [sheet center];
        [sheet makeKeyAndOrderFront:nil];
    }
    [sheet makeFirstResponder:field];
}

}  // namespace

void ensurePassphrase(NSWindow *parent, const adif::TqslCertificate &c, bool askAnyway, void (^done)(bool ready)) {
    if (prompt.sheet) finish(false);  // one asking already: it is given up
    State s = state(c);
    if (!askAnyway && s != State::NeedsPassphrase) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(true); });
        return;
    }
    // The one TQSL password 1.10 and earlier kept for every certificate: it becomes this one's when it unlocks it.
    if (s == State::NeedsPassphrase)
        if (NSString *old = ADIFTqslPassword(); old.length && check(c, old) == adif::TqslKeyCheck::Unlocked &&
                                                 ADIFSaveTqslPassphrase(ADIFString(c.call), old, nil)) {
            dispatch_async(dispatch_get_main_queue(), ^{ done(true); });
            return;
        }
    prompt.done = done;
    ask(parent, c);
}

}  // namespace tqslcert
