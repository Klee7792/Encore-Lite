// A compositional layout tells the app which items are visible (visibleItemsInvalidationHandler) after each pass over the cells. An app that asks for a
// new layout there gets it in the next pass on iOS 16. iOS 15 makes the next pass at once, inside of the one that has just told, and that one tells
// again: when an answer of Gemini came in, 100 passes deep UIKit gave up with an exception (issue 220). Here such a request waits for the next turn.
#import <objc/runtime.h>

typedef void (^VisibleItemsHandler)(NSArray<id<NSCollectionLayoutVisibleItem>> *, CGPoint, id<NSCollectionLayoutEnvironment>);
static void (*originalSetHandler)(NSCollectionLayoutSection *, SEL, VisibleItemsHandler);
static void (*originalInvalidateLayout)(UICollectionViewLayout *, SEL, UICollectionViewLayoutInvalidationContext *);
static int telling;                                            // main thread only

static void setHandler(NSCollectionLayoutSection *self, SEL command, VisibleItemsHandler handler) {
    originalSetHandler(self, command, !handler ? nil : ^(NSArray<id<NSCollectionLayoutVisibleItem>> *items, CGPoint offset, id<NSCollectionLayoutEnvironment> environment) {
        if (!NSThread.isMainThread) { handler(items, offset, environment); return; }
        telling++;
        @try { handler(items, offset, environment); } @finally { telling--; }
    });
}

static void invalidateLayoutLater(UICollectionViewLayout *self, SEL command, UICollectionViewLayoutInvalidationContext *context) {
    if (!NSThread.isMainThread || !telling) { originalInvalidateLayout(self, command, context); return; }
    __weak UICollectionViewLayout *layout = self;
    dispatch_async(dispatch_get_main_queue(), ^{ UICollectionViewLayout *still = layout; if (still) originalInvalidateLayout(still, command, context); });
}

static void installVisibleItems(void) {
    if (originalInvalidateLayout) return;                       // Methods15.m installs again when UIKit comes later: ours would call itself
    Class layout = objc_getClass("UICollectionViewCompositionalLayout");
    Method set = class_getInstanceMethod(objc_getClass("NSCollectionLayoutSection"), @selector(setVisibleItemsInvalidationHandler:));
    Method invalidate = class_getInstanceMethod(layout, @selector(invalidateLayoutWithContext:));
    if (!set || !invalidate || invalidate == class_getInstanceMethod(UICollectionViewLayout.class, @selector(invalidateLayoutWithContext:))) return;
    originalInvalidateLayout = (void *)method_setImplementation(invalidate, (IMP)invalidateLayoutLater);
    originalSetHandler = (void *)method_setImplementation(set, (IMP)setHandler);
}
