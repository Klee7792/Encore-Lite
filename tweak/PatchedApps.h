// Which apps encore-patch patches by itself after an update, by identifier: those it patched before, and new ones that wait for it. Only these are
// updated to versions for a newer iOS. encore-patch writes them (publish in patcher/main.mm) for EncoreInstaller, EncoreStore and the control app.
// The file is with Encore Lite's own data: the sandbox of appstored and the App Store does not let them read /private/var/tmp.
#pragma once
#import <Foundation/Foundation.h>
#include <dlfcn.h>

#define EL_PATCHED_FILE @"/usr/share/encore-lite/patched.plist"

// The folder of the jailbreak that holds this program or library, whichever kind it is: "" on rootful, /var/jb, or the one of RootHide.
static inline NSString *ELRootOf(NSString *own) {
    for (NSString *below in @[@"/usr/lib/", @"/Library/", @"/Applications/"]) {
        NSRange at = [own rangeOfString:below options:NSBackwardsSearch];
        if (at.length) return [own substringToIndex:at.location];
    }
    return @"/var/jb";
}
static inline NSArray<NSString *> *ELPatchedIn(NSString *file) {
    NSArray *all = [NSArray arrayWithContentsOfFile:file];
    return [[all ?: @[] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF MATCHES %@", @"[A-Za-z0-9._-]+"]] sortedArrayUsingSelector:@selector(compare:)];
}
static inline NSArray<NSString *> *ELPatchedApps(void) {
    static NSString *file; static dispatch_once_t once;
    dispatch_once(&once, ^{ Dl_info own; file = [ELRootOf(dladdr(&once, &own) && own.dli_fname ? @(own.dli_fname) : @"") stringByAppendingString:EL_PATCHED_FILE]; });
    return ELPatchedIn(file);
}
