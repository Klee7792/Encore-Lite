// The switches of the control app that are off. iOS empties /private/var/tmp when it starts, also after a userspace reboot, and until 0.6.14 they were only
// there: App Store compatibility was on again each time. Now they are in a folder next to patched.plist, which the sandboxes of appstored and the App Store
// let them see. It is mobile's (package/postinst), but where the sandbox of the control app is enforced, as under Dopamine, that is refused all the same: in 0.7.0
// a switch that was off at the update could not be turned on ("Operation not permitted"). What the app may always do is write to /private/var/tmp. So it says there
// what it wants, which counts at once, and encore-patch, which is root, takes it over (settleSwitches in patcher/main.mm). It can be used by hand, too.
#pragma once
#import "PatchedApps.h"
#include <unistd.h>

#define EL_SETTINGS @"/usr/share/encore-lite/settings"
#define EL_STORE_OFF @"store.off"                               // App Store compatibility
#define EL_STORE_OFF_OLDER "/private/var/tmp/encore-installer.off"
#define EL_STORE_ON_ASKED "/private/var/tmp/encore-installer.on"   // on, whatever the two above say
#define EL_PATCHES_MANUAL @"patches.manual"                     // patches are not updated by themselves
#define EL_PATCHES_MANUAL_OLDER "/private/var/tmp/encore-choices/.manual"
#define EL_PATCHES_AUTO_ASKED "/private/var/tmp/encore-choices/.automatic"

static inline NSString *ELSettingFile(NSString *name) {
    static NSString *folder; static dispatch_once_t once;
    dispatch_once(&once, ^{ Dl_info own; folder = [ELRootOf(dladdr(&once, &own) && own.dli_fname ? @(own.dli_fname) : @"") stringByAppendingString:EL_SETTINGS]; });
    return [folder stringByAppendingPathComponent:name];
}
static inline BOOL ELIsOff(NSString *setting, const char *older, const char *asked) {
    return access(asked, F_OK) && (!access(setting.fileSystemRepresentation, F_OK) || !access(older, F_OK));
}
static inline BOOL ELStoreIsOff(void) {
    static NSString *file; static dispatch_once_t once; dispatch_once(&once, ^{ file = ELSettingFile(EL_STORE_OFF); });
    return ELIsOff(file, EL_STORE_OFF_OLDER, EL_STORE_ON_ASKED);
}
