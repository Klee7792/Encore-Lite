// The bars and controls of iOS 27 for apps that require iOS 26 or later: tab, navigation, tool and search bars, sheets, alerts, menus, lists, switches, sliders,
// segments and buttons. All of it is px86's Glass16, which has every size and motion from iOS 27.3; here is only what decides where it runs.
//
// An app that also supports an older iOS asks which one it is on, and lays itself out for the looks of that one. It is left alone. One that requires iOS 26 knows no
// other bars than these.
#import "G16.h"
#import "G16Metrics.h"
#import <objc/runtime.h>
#import "../common/RequiredVersion.h"

// Glass16's switches. Bars do not shrink by themselves: on iOS 26 an app has to ask for that.
unsigned G16Flags = G16Enabled | G16Apps | G16Controls | G16Refraction | G16Motion;
CGFloat G16Tint = 0.35;                        // exactly iOS 27
NSString *const G16MaterialChanged = @"EncoreControlsChanged";

// The keyboard and the status bar are not the app's, and these are for Apple's own apps.
void G16InstallBattery(void) {}
void G16InstallKeyboard(void) {}
void G16InstallKeys(void) {}
void G16InstallSpotlight(void) {}
void G16InstallSafari(void) {}
void G16InstallMusic(void) {}
void G16AppLight(UIView *view, BOOL contrast) {}
ELG16Glass *G16KeyboardGlass(UIView *content, UIView *backdrop, BOOL dark) { return nil; }

// A phone with a home button has bars of 49 and 44 points at its lower edge. The floating ones of iOS 27 need the 83 they have on all others, or they touch the edge.
static void tallBars(Class bar) {
    const SEL fits = @selector(sizeThatFits:); Method method = class_getInstanceMethod(bar, fits); if (!method) return;
    CGSize (*const old)(id, SEL, CGSize) = (void *)method_getImplementation(method);
    class_replaceMethod(bar, fits, imp_implementationWithBlock(^CGSize(UIView *view, CGSize size) {
        CGSize fit = old(view, fits, size); UIWindow *window = view.window; UIResponder *owner = view.superview.nextResponder;
        if (!window || window.safeAreaInsets.bottom > 0 || fit.height < 40 || fit.height > 60 || view.traitCollection.userInterfaceIdiom != UIUserInterfaceIdiomPhone
            || view.traitCollection.verticalSizeClass == UIUserInterfaceSizeClassCompact
            || !([owner isKindOfClass:UITabBarController.class] || [owner isKindOfClass:UINavigationController.class])) return fit;
        fit.height = G16_HOME_BAR_HEIGHT; return fit;
    }), method_getTypeEncoding(method));
}
// An app that ended right after it was opened, twice in a row, is opened without all this from then on, until it is updated.
static BOOL survives(NSBundle *app) {
    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *file = [caches URLByAppendingPathComponent:@"dev.px86.encore-lite.controls.plist"]; if (!file) return YES;
    NSString *version = [NSString stringWithFormat:@"%@ %@", app.infoDictionary[@"CFBundleVersion"], NSProcessInfo.processInfo.operatingSystemVersionString];
    NSDictionary *before = [NSDictionary dictionaryWithContentsOfURL:file]; NSInteger ended = [before[@"version"] isEqual:version] ? [before[@"ended"] integerValue] : 0;
    if (ended >= 2) { NSLog(@"Encore Lite: the bars and controls stay as they are on this iOS: the app ended twice"); return NO; }
    [NSFileManager.defaultManager createDirectoryAtURL:caches withIntermediateDirectories:YES attributes:nil error:nil];
    [@{@"version": version, @"ended": @(ended + 1)} writeToURL:file error:nil];
    void (^fine)(void) = ^{ [NSFileManager.defaultManager removeItemAtURL:file error:nil]; };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), dispatch_get_main_queue(), fine);
    // Leaving the app, and the system ending it in the background, is no mistake.
    for (NSNotificationName name in @[UIApplicationDidEnterBackgroundNotification, UIApplicationWillTerminateNotification])
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *n) { fine(); }];
    return YES;
}
static BOOL wanted(void) {
    NSBundle *app = NSBundle.mainBundle; NSDictionary *info = app.infoDictionary;
    if (![app.bundlePath.pathExtension isEqual:@"app"] || [info[@"UIDesignRequiresCompatibility"] boolValue]) return NO;
    const NSInteger here = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    if (here < 15 || here > 17 || NSClassFromString(@"G16Glass")) return NO;            // the last: Glass16 itself does this already
#ifndef ENCORE_CONTROLS_ALONE                       // built as a tweak to try a change: beside the library, which that file switches off
    if (!access("/private/var/tmp/encore-no-controls", F_OK)) return NO;
#endif
    return [[encoreRequiredVersion(info) componentsSeparatedByString:@"."].firstObject integerValue] >= 26;
}
__attribute__((constructor)) static void installControls27(void) {
    @autoreleasepool {
        if (!wanted() || !survives(NSBundle.mainBundle)) return;
        G16InstallUIKit(); tallBars(UITabBar.class); tallBars(UIToolbar.class);
    }
}
