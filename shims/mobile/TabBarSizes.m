// CoolMarket 16.7.7 (2612221): a page's tab bar (RXCPageView.TitlePageTabBar, a view with a collection view of its own) keeps the
// width of every title in an array and works it out in layoutSubviews, right after it has given that collection view its frame.
// On iOS 17 a frame given to a collection view does not lay it out at once, so the widths are there when the flow layout first
// asks for the size of item 0. On iOS 15 -[UICollectionView setFrame:] prepares the layout at once (collectionViewContentRect,
// _prepareToLoadData, prepareLayout), and collectionView:layout:sizeForItemAtIndexPath: reads an empty array, which Swift's bounds
// check ends with EXC_BREAKPOINT (CoolMarket+0x20F0698). The first frame of that one collection view is laid down the way
// UIScrollView does, without preparing the layout; the tab bar then works its widths out and calls reloadData and layoutIfNeeded
// itself, and the next layout pass has them.
#import <UIKit/UIKit.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <pthread.h>

typedef void (*SetFrame)(UICollectionView *, SEL, CGRect);
static SetFrame originalSetFrame;
static Class tabBar;

static void setFrameWithoutLayout(UICollectionView *view, SEL cmd, CGRect frame) {
    Class bar = tabBar;
    // In EncoreFixes.dylib the class may not be known yet when the library loads; it is looked for a few times here then.
    if (!bar && pthread_main_np()) {
        static unsigned tries;
        if (tries < 256) {
            tries++;
            bar = NSClassFromString(@"_TtC11RXCPageView15TitlePageTabBar");
            if (bar) tabBar = bar;
        }
    }
    if (pthread_main_np() && bar && ([view.dataSource isKindOfClass:bar] || [view.delegate isKindOfClass:bar])
        && view.frame.size.width == 0 && frame.size.width > 0) {
        struct objc_super parent = {view, [UIScrollView class]};
        ((void (*)(struct objc_super *, SEL, CGRect))objc_msgSendSuper)(&parent, cmd, frame);
        return;
    }
    originalSetFrame(view, cmd, frame);
}

__attribute__((constructor)) static void install(void) {
    tabBar = NSClassFromString(@"_TtC11RXCPageView15TitlePageTabBar");
    Class collection = NSClassFromString(@"UICollectionView");
    if (!collection) return;
    SEL selector = @selector(setFrame:);
    // Only UICollectionView's own setFrame: is replaced, never the one it may inherit from UIView.
    unsigned count = 0;
    Method *methods = class_copyMethodList(collection, &count);
    Method own = NULL;
    for (unsigned i = 0; i < count && !own; i++) if (method_getName(methods[i]) == selector) own = methods[i];
    free(methods);
    if (!own) return;
    originalSetFrame = (SetFrame)method_setImplementation(own, (IMP)setFrameWithoutLayout);
}
