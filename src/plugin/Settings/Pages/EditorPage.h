// Settings' Editor page: how the editor checks, colours and completes what you type, and the Record Panel.
#pragma once

#import "Settings/SettingsPage.h"

@interface ADIFEditorPage : ADIFSettingsPage
- (void)setEditorValidate:(BOOL)validate colour:(BOOL)colour autocomplete:(BOOL)autocomplete characters:(BOOL)characters;
- (void)setRecordPanel:(BOOL)on;  // the Record Panel shows (it can also be closed from its own close button)
@end
