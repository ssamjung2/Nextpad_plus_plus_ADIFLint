#import "Tools/TqslCertificate.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Services/Lookup.h"
#import "Foundation/PluginHost.h"
#import "UI/Theme.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "Tools/Uploads.h"
#import "UI/Presenting.h"

#include "adif_spec.h"

#include <algorithm>
#include <vector>

using namespace adifhost;

namespace tqslcert {
namespace {

// The key file's text for a certificate's callsign (keys/ in TQSL's folder), or "".
std::string keyFile(const adif::TqslCertificate &c) {
    std::string folder = uploads::tqslFolder();
    if (folder.empty()) return {};
    NSData *keys = [NSData dataWithContentsOfFile:ADIFString(folder + "/keys/" + adif::tqslKeyFileName(c.call))];
    return keys ? std::string((const char *)keys.bytes, keys.length) : std::string();
}

adif::TqslKeyCheck check(const adif::TqslCertificate &c, NSString *passphrase) {
    return adif::checkTqslPassphrase(keyFile(c), c.publicKey, (passphrase ?: @"").UTF8String);
}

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
    buttons.spacing = kADIFSpacing;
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

std::vector<adif::TqslCertificate> certificates() {
    std::vector<adif::TqslCertificate> certs;
    std::string folder = uploads::tqslFolder();
    if (!folder.empty())
        if (NSData *data = [NSData dataWithContentsOfFile:ADIFString(folder + "/certs/user")])
            certs = adif::parseTqslCertificates(std::string_view((const char *)data.bytes, data.length));
    std::stable_sort(certs.begin(), certs.end(), [](const adif::TqslCertificate &a, const adif::TqslCertificate &b) {
        return a.call != b.call ? a.call < b.call : a.expires > b.expires;
    });
    return certs;
}

bool expired(const adif::TqslCertificate &c) { return !c.expires.empty() && c.expires < utcNow("%Y-%m-%d"); }

std::string title(const adif::TqslCertificate &c) {
    return trf(expired(c) ? "{call} (serial {serial}, expired)" : "{call} (serial {serial})", {{"call", c.call}, {"serial", c.serial}});
}

std::string details(const adif::TqslCertificate &c) {
    const char *entity = c.dxcc ? adif::dxccEntityName(std::to_string(c.dxcc)) : nullptr;
    std::string out = entity ? std::to_string(c.dxcc) + " " + entity : c.dxcc ? std::to_string(c.dxcc) : std::string();
    std::string qsos = !c.qsoFrom.empty() && !c.qsoTo.empty() ? trf("QSOs {from} to {to}", {{"from", c.qsoFrom}, {"to", c.qsoTo}})
                       : !c.qsoFrom.empty()                  ? trf("QSOs from {date}", {{"date", c.qsoFrom}})
                       : !c.qsoTo.empty()                    ? trf("QSOs to {date}", {{"date", c.qsoTo}})
                                                             : std::string();
    if (!qsos.empty()) out += (out.empty() ? "" : ", ") + qsos;
    if (!c.expires.empty()) out += (out.empty() ? "" : ", ") + trf(expired(c) ? "expired {date}" : "valid until {date}", {{"date", c.expires}});
    return out;
}

State state(const adif::TqslCertificate &c) {
    NSString *saved = ADIFTqslPassphrase(ADIFString(c.call));
    switch (check(c, saved)) {
        case adif::TqslKeyCheck::Unlocked: return saved.length ? State::Ready : State::NoPassphrase;
        case adif::TqslKeyCheck::NoPassphrase: return State::NoPassphrase;
        case adif::TqslKeyCheck::Wrong: return State::NeedsPassphrase;
        case adif::TqslKeyCheck::NoKey: return State::NoKey;
        case adif::TqslKeyCheck::Unreadable: return State::Untestable;
    }
    return State::Untestable;
}

std::string describe(State s, const adif::TqslCertificate &c) {
    adif::i18n::Args args = {{"call", c.call}, {"serial", c.serial}};
    switch (s) {
        case State::Ready: return trf("The passphrase unlocks the {call} certificate (serial {serial}).", args) + " " + tr("It is kept in your Keychain.");
        case State::NoPassphrase: return trf("The {call} certificate has no passphrase: TQSL signs with it without asking.", args);
        case State::NeedsPassphrase: return trf("The {call} certificate has a passphrase: enter it.", args);
        case State::NoKey:
            return trf("This Mac has no key for the {call} certificate (serial {serial}), so the passphrase cannot be tested: TQSL signs with it "
                       "only where it was requested, or once its .p12 file is loaded in TQSL.",
                       args);
        case State::Untestable: return tr("The certificate's key is in a form ADIF Lint cannot test; if the passphrase is wrong, TQSL will ask for it.");
    }
    return {};
}

void ensurePassphrase(NSWindow *parent, const adif::TqslCertificate &c, bool askAnyway, void (^done)(bool ready)) {
    if (prompt.sheet) finish(false);  // one asking already: it is given up
    State s = state(c);
    if (!askAnyway && s != State::NeedsPassphrase) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(true); });
        return;
    }
    // The TQSL password Settings kept before certificates had their own: it becomes this one's when it unlocks it.
    if (s == State::NeedsPassphrase)
        if (NSString *old = ADIFTqslPassword(); old.length && check(c, old) == adif::TqslKeyCheck::Unlocked &&
                                                 ADIFSaveTqslPassphrase(ADIFString(c.call), old, nil)) {
            dispatch_async(dispatch_get_main_queue(), ^{ done(true); });
            return;
        }
    prompt.done = done;
    ask(parent, c);
}

bool tqslInstalled() {
    std::string app = uploads::tqslApplication();
    return !app.empty() && app.find(".app/") != std::string::npos;
}

void openTqsl() {
    std::string app = uploads::tqslApplication();
    size_t at = app.find(".app/");
    if (app.empty() || at == std::string::npos) return;
    NSURL *url = [NSURL fileURLWithPath:ADIFString(app.substr(0, at + 4))];
    [NSWorkspace.sharedWorkspace openApplicationAtURL:url configuration:[NSWorkspaceOpenConfiguration configuration] completionHandler:nil];
}

}  // namespace tqslcert
