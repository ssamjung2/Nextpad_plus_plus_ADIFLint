// Settings' Editor page: editing, ADX files and the ADIF version the checks follow.
#pragma once

#import "Settings/SettingsPage.h"

@interface ADIFEditorPage : ADIFSettingsPage
- (void)setEditorValidate:(BOOL)validate colour:(BOOL)colour autocomplete:(BOOL)autocomplete characters:(BOOL)characters;
- (void)setAdxCheck:(BOOL)on;
- (void)setCheckLogOnOpen:(BOOL)on;
- (void)setRecordPanel:(BOOL)on;  // the Record Panel shows (it can also be closed from its own close button)
- (void)setAdifVersion:(NSString *)version;
- (void)refreshAdifVersions;  // the versions the tables know now (a newer one read at run time: SpecUpdate.h)
@end
