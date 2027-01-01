// The switches of the control app that are off. iOS empties /private/var/tmp when it starts, also after a userspace reboot, and until 0.6.14 they were only
// there: App Store compatibility was on again each time. Now they are in a folder next to patched.plist, which the sandboxes of appstored and the App Store
// let them see. It is mobile's, so that the control app can write to it (package/postinst). The older place still counts: it can be used by hand.
#pragma once
#import "PatchedApps.h"
#include <unistd.h>

#define EL_SETTINGS @"/usr/share/encore-lite/settings"
#define EL_STORE_OFF @"store.off"                               // App Store compatibility
#define EL_STORE_OFF_OLDER "/private/var/tmp/encore-installer.off"
#define EL_PATCHES_MANUAL @"patches.manual"                     // patches are not updated by themselves
#define EL_PATCHES_MANUAL_OLDER "/private/var/tmp/encore-choices/.manual"

static inline NSString *ELSettingFile(NSString *name) {
    static NSString *folder; static dispatch_once_t once;
    dispatch_once(&once, ^{ Dl_info own; folder = [ELRootOf(dladdr(&once, &own) && own.dli_fname ? @(own.dli_fname) : @"") stringByAppendingString:EL_SETTINGS]; });
    return [folder stringByAppendingPathComponent:name];
}
static inline BOOL ELStoreIsOff(void) {
    static NSString *file; static dispatch_once_t once; dispatch_once(&once, ^{ file = ELSettingFile(EL_STORE_OFF); });
    return !access(file.fileSystemRepresentation, F_OK) || !access(EL_STORE_OFF_OLDER, F_OK);
}
