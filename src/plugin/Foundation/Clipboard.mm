// The clipboard (Clipboard.h): the general pasteboard, or the tests' own.
#import "Foundation/Clipboard.h"

#include <cstdlib>

namespace clipboard {

NSPasteboard *pasteboard() {
    const char *name = getenv("ADIFLINT_TEST_PASTEBOARD");
    return name ? [NSPasteboard pasteboardWithName:@(name)] : NSPasteboard.generalPasteboard;
}

}  // namespace clipboard
