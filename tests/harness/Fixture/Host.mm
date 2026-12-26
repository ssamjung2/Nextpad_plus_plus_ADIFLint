// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The fixture's host: the simulated Nextpad++ and Scintilla. The messages the plugin sends, answered from the document and state in H
// (any other noted as one the host doesn't model, a failure at the end of the run); the notifications sent to it; the whole text
// replaced and typing as Scintilla tells them; the indicators and the autocompletion list as the checks read them. The declarations
// are in Harness.h.

#import "Harness.h"

Host H;
PBENOTIFIED gNotify;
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

// Scintilla's SCN_MODIFIED for a change it made at an action of the user's: a plugin's write is one.
static void told(int type, intptr_t at, intptr_t length) {
    H.modified = true;
    SCNotification n{};
    n.nmhdr.code = SCN_MODIFIED;
    n.position = at;
    n.length = length;
    n.modificationType = type | SC_PERFORMED_USER;
    gNotify(&n);
}

intptr_t sendMessage(uintptr_t handle, uint32_t msg, uintptr_t w, intptr_t l) {
    if (handle == kNpp) {
        switch (msg) {
            case NPPM_GETCURRENTSCINTILLA: *(int *)l = H.view; return 0;
            case NPPM_GETCURRENTBUFFERID: return H.bufferId;
            case NPPM_GETFULLCURRENTPATH: std::strncpy((char *)l, H.path.c_str(), 1023); return 0;
            case NPPM_GETPLUGINSCONFIGDIR: std::strncpy((char *)l, H.configDir.c_str(), 1023); return (intptr_t)H.configDir.size();
            case NPPM_ALLOCATEINDICATOR: *(int *)l = 9; return w == 7;
            case NPPM_SETMENUITEMCHECK: H.checks[w] = l; return 1;
            case NPPM_ISDARKMODEENABLED: return 0;
            case NPPM_DMM_REGISTERPANEL:
                if (!H.docksPanels) return 0;
                H.panelView = (__bridge NSView *)(void *)w;
                return 1;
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
                    H.readOnly = false;  // another document, editable until something says otherwise
                    notify(NPPN_BUFFERACTIVATED);
                    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
                });
                return 1;
            }
            case NPPM_SAVECURRENTFILEAS: {  // as the host: the document written there, and now that file
                std::string file = l ? (const char *)l : "";
                [[NSData dataWithBytes:H.doc.data() length:H.doc.size()] writeToFile:@(file.c_str()) atomically:YES];
                H.path = file;
                H.modified = false;  // saved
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
            case SCI_GETREADONLY: return H.readOnly;
            case SCI_SETREADONLY: H.readOnly = w != 0; return 0;
            case SCI_BEGINUNDOACTION: ++H.undoDepth; ++H.undoActions; return 0;
            case SCI_ENDUNDOACTION: --H.undoDepth; return 0;
            case SCI_SETTARGETRANGE: H.targetStart = (intptr_t)w; H.targetEnd = l; return 0;
            case SCI_TARGETWHOLEDOCUMENT: H.targetStart = 0; H.targetEnd = (intptr_t)H.doc.size(); return 0;
            case SCI_REPLACETARGET: {  // as Scintilla: the target deleted, then the text inserted, each told as it is done
                std::string text((const char *)l, w);
                intptr_t at = H.targetStart, gone = H.targetEnd - H.targetStart, delta = (intptr_t)text.size() - gone;
                if (H.pos >= H.targetEnd) H.pos += delta;  // Scintilla keeps the caret after the edit
                else if (H.pos > at) H.pos = at + (intptr_t)text.size();
                H.doc.erase((size_t)at, (size_t)gone);
                if (gone) told(SC_MOD_DELETETEXT, at, gone);
                H.doc.insert((size_t)at, text);
                if (!text.empty()) told(SC_MOD_INSERTTEXT, at, (intptr_t)text.size());
                H.targetEnd = at + (intptr_t)text.size();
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

void notify(unsigned code, int ch, intptr_t position, int modType, int updated, const char *text) {
    SCNotification n{};
    n.nmhdr.code = code;
    n.ch = ch;
    n.position = position;
    n.modificationType = modType;
    n.updated = updated;
    n.text = text;
    gNotify(&n);
}

void replaceDocument(const std::string &text) {
    SCNotification n{};
    n.nmhdr.code = SCN_MODIFIED;
    if (!H.doc.empty()) {
        n.length = (intptr_t)H.doc.size();
        n.modificationType = SC_MOD_DELETETEXT;
        H.doc.clear();
        gNotify(&n);
    }
    H.doc = text;
    n.length = (intptr_t)text.size();
    n.modificationType = SC_MOD_INSERTTEXT;
    gNotify(&n);
}

void type(char c) {
    H.doc.insert((size_t)H.pos, 1, c);
    ++H.pos;
    notify(SCN_MODIFIED, 0, H.pos - 1, SC_MOD_INSERTTEXT);
    notify(SCN_CHARADDED, (unsigned char)c);
}

void typeString(const char *s) {
    for (; *s; ++s) {
        type(*s);
        pump(0.01);
    }
}

bool filledAt(int indicator, intptr_t pos) {
    for (auto r : H.fills[indicator])
        if (r.first <= pos && pos < r.second) return true;
    return false;
}

size_t countFills(int indicator) { return H.fills[indicator].size(); }

bool listHas(const char *item) {
    std::string sep(1, H.acSeparator), hay = sep + H.acList + sep, needle = sep + item + sep;
    return hay.find(needle) != std::string::npos;
}

