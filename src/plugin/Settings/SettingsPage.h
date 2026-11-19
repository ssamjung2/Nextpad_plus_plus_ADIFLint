// A Settings page (ADIFSettingsPage, a view controller each page's class extends) and the page table (settingspage::all).
#pragma once

#import <Cocoa/Cocoa.h>

#include <vector>

@class ADIFSettingsPanel;

// A page of Settings: its view is its sections, top to bottom, with a rule between them. Its groups (sectionGroup's) are its
// own, by identifier, and each group's heading says what is set in it. Settings holds the pages, the sidebar, search and the
// window.
@interface ADIFSettingsPage : NSViewController
@property(nonatomic, weak, readonly) ADIFSettingsPanel *settings;
- (instancetype)initWithSettings:(ADIFSettingsPanel *)settings;
- (NSArray<NSView *> *)sections;  // made once, when its view is: each page's own
// Its groups: registered as its sections are made.
- (void)registerGroup:(NSStackView *)group;
- (NSStackView *)groupNamed:(NSString *)ident;
- (void)say:(NSString *)text ofGroup:(NSString *)ident;            // the summary in a group's heading (hidden when empty)
- (void)markGroup:(NSString *)ident positive:(BOOL)positive;
- (void)putInHeader:(NSButton *)button ofGroup:(NSString *)ident;
- (void)summarizeGroups;            // what its groups' headings say, at a glance (Settings' summarize asks each page)
- (void)revealMatch:(NSView *)match;  // a setting search found on this page, shown: nothing more by default
- (NSSwitch *)toggleWithAction:(SEL)action;
// Settings', passed on, so that the pages' code reads as it did.
- (void)summarize;
- (void)selectCategory:(NSString *)key;
- (void)openGroup:(NSString *)ident;
- (void)showIntegration:(NSString *)integration;
- (void)showProfile:(NSString *)name facts:(BOOL)facts;
@end

namespace settingspage {

// A page: the sidebar, its heading, the pages' identifiers and labels, and the order search looks in follow from these.
struct Entry {
    NSString *key;     // settings.nav.<key>, settings.page.<key> ("application" is Preferences')
    NSString *title;   // English, N(): the sidebar's and the heading's
    NSString *about;   // English, N(): the line under the heading; search matches it
    NSString *symbol;  // its SF Symbol: 17 pt in the sidebar, 30 pt in the heading
    Class page;        // its ADIF…Page, made with initWithSettings:; Nil for a page that is still Settings' own sections
};
const std::vector<Entry> &all();  // in the sidebar's order (PageTable.mm)

}  // namespace settingspage
