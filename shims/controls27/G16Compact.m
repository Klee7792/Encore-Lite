#import "G16ControlPalette.h"

// Older page controls add room outside the dots for pointer interaction and
// scrubbing. The new style uses the content size plus directional padding.
// Ask the original indicator store for its layout so custom symbols retain
// their actual size. Avoid changing animation and gesture recognition.
static BOOL returnsSize(Method m, unsigned args) {
    if (!m || method_getNumberOfArguments(m) != args + 2)
        return NO;
    char type[80] = {0};
    method_getReturnType(m, type, sizeof type);
    if (strcmp(type, @encode(CGSize)))
        return NO;
    if (args) {
        method_getArgumentType(m, 2, type, sizeof type);
        if (strcmp(type, @encode(NSInteger)))
            return NO;
    }
    if (args == 2) {
        method_getArgumentType(m, 3, type, sizeof type);
        if (strcmp(type, @encode(BOOL)))
            return NO;
    }
    return YES;
}
@interface ELG16PageFit : NSObject
@property (weak) UIPageControl *owner;
@property CGSize content, full;
@property NSInteger count;
@end
@implementation ELG16PageFit
@end
static char pageFitKey;

// The legacy layout subtracts a second scrub allowance while asking the
// indicator store how many dots fit. Return all of them only if the host
// actually has room. Constrained layouts keep the native scrolling window.
// A control that runs up or down; the setting is new in iOS 16.
static BOOL upright(UIPageControl *page) {
    if (G16Since(16))
        return page.direction == UIPageControlDirectionTopToBottom || page.direction == UIPageControlDirectionBottomToTop;
    return NO;
}

static CGFloat fittingLength(id store, CGFloat proposed) {
    ELG16PageFit *fit = objc_getAssociatedObject(store, &pageFitKey);
    UIPageControl *page = fit.owner;
    if (!page || page.numberOfPages != fit.count ||
        UIContentSizeCategoryIsAccessibilityCategory(page.traitCollection.preferredContentSizeCategory))
        return proposed;
    BOOL vertical = upright(page);
    CGSize bounds = page.bounds.size;
    if (bounds.width < fit.full.width || bounds.height < fit.full.height)
        return proposed;
    return MAX(proposed, vertical ? fit.content.height : fit.content.width);
}
static void installFitting(void) {
    Class c = NSClassFromString(@"_UIPageIndicatorStore");
#ifdef G16_HOST_TEST
    SEL sel = NSSelectorFromString(@"sizeForMaximumContentSizeFittingLength:hasExpandedActiveIndicator:");
    const int argc = 4;
#else
    SEL sel = NSSelectorFromString(@"sizeForMaximumContentSizeFittingLength:");
    const int argc = 3;
#endif
    Method m = class_getInstanceMethod(c, sel);
    if (!m || method_getNumberOfArguments(m) != argc)
        return;
    char type[80];
    method_getReturnType(m, type, sizeof type);
    if (strcmp(type, @encode(CGSize)))
        return;
    method_getArgumentType(m, 2, type, sizeof type);
    if (strcmp(type, @encode(CGFloat)))
        return;
    IMP native = method_getImplementation(m);
#ifdef G16_HOST_TEST
    method_getArgumentType(m, 3, type, sizeof type);
    if (strcmp(type, @encode(BOOL)))
        return;
    IMP hook = imp_implementationWithBlock(^CGSize(id store, CGFloat length, BOOL expanded) {
        return ((CGSize (*)(id, SEL, CGFloat, BOOL))native)(
            store, sel, expanded ? length : fittingLength(store, length), expanded);
    });
#else
    IMP hook = imp_implementationWithBlock(^CGSize(id store, CGFloat length) {
        return ((CGSize (*)(id, SEL, CGFloat))native)(store, sel, fittingLength(store, length));
    });
#endif
    class_replaceMethod(c, sel, hook, method_getTypeEncoding(m));
}
static CGSize pageSize(id provider, NSInteger count, CGSize native) {
    UIPageControl *page = (id)G16Ivar(provider, "_pageControl");
    if (![page isMemberOfClass:UIPageControl.class] || count < 1 || count > page.numberOfPages ||
        UIContentSizeCategoryIsAccessibilityCategory(page.traitCollection.preferredContentSizeCategory))
        return native;
    SEL getter = NSSelectorFromString(@"indicatorStore");
    Method g = class_getInstanceMethod(object_getClass(provider), getter);
    if (!g || method_getNumberOfArguments(g) != 2 || method_getTypeEncoding(g)[0] != '@')
        return native;
    id store = ((id (*)(id, SEL))method_getImplementation(g))(provider, getter);
    SEL measure = NSSelectorFromString(@"contentSizeForNumberOfPages:");
    Method m = class_getInstanceMethod(object_getClass(store), measure);
    CGSize size;
    if (returnsSize(m, 1)) {
        size = ((CGSize (*)(id, SEL, NSInteger))method_getImplementation(m))(store, measure, count);
    } else {
#ifdef G16_HOST_TEST
        // The newer Mac test runtime adds a timer-progress parameter.
        measure = NSSelectorFromString(@"contentSizeForNumberOfPages:hasExpandedActiveIndicator:");
        m = class_getInstanceMethod(object_getClass(store), measure);
        if (!returnsSize(m, 2))
            return native;
        size = ((CGSize (*)(id, SEL, NSInteger, BOOL))method_getImplementation(m))(store, measure, count, NO);
#else
        return native;
#endif
    }
    if (size.width <= 0 || size.height <= 0 || !isfinite(size.width + size.height))
        return native;
    BOOL vertical = upright(page);
    CGSize content = size;
    if (page.backgroundStyle != UIPageControlBackgroundStyleMinimal) {
        size.width += vertical ? G16_PAGE_CROSS_PADDING : G16_PAGE_MAIN_PADDING;
        size.height += vertical ? G16_PAGE_MAIN_PADDING : G16_PAGE_CROSS_PADDING;
    }
    if (count == MIN(page.numberOfPages, G16_PAGE_INTRINSIC_COUNT)) {
        ELG16PageFit *fit = objc_getAssociatedObject(store, &pageFitKey);
        if (!fit) {
            fit = [ELG16PageFit new];
            objc_setAssociatedObject(store, &pageFitKey, fit, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        fit.owner = page;
        fit.count = page.numberOfPages;
        fit.content = content;
        fit.full = size;
    }
    return size;
}
static void pageMetrics(void) {
    Class c = NSClassFromString(@"_UIInteractivePageControlVisualProvider");
    SEL size = @selector(sizeForNumberOfPages:);
    Method m = class_getInstanceMethod(c, size);
    if (!returnsSize(m, 1))
        return;
    IMP old = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^CGSize(id provider, NSInteger count) {
        CGSize native = ((CGSize (*)(id, SEL, NSInteger))old)(provider, size, count);
        return pageSize(provider, count, native);
    });
    class_replaceMethod(c, size, hook, method_getTypeEncoding(m));
    SEL intrinsic = @selector(intrinsicContentSize);
    Method im = class_getInstanceMethod(c, intrinsic);
    if (!returnsSize(im, 0))
        return;
    IMP orig = method_getImplementation(im);
    IMP ih = imp_implementationWithBlock(^CGSize(id provider) {
        CGSize native = ((CGSize (*)(id, SEL))orig)(provider, intrinsic);
        UIPageControl *page = (id)G16Ivar(provider, "_pageControl");
        return [page isKindOfClass:UIPageControl.class]
                   ? pageSize(provider, MIN(page.numberOfPages, G16_PAGE_INTRINSIC_COUNT), native)
                   : native;
    });
    class_replaceMethod(c, intrinsic, ih, method_getTypeEncoding(im));
}
static void segmentDivider(void) {
    Class meta = object_getClass(UISegmentedControl.class);
    SEL sel = NSSelectorFromString(@"_dividerWidthForTraitCollection:size:");
    Method m = class_getInstanceMethod(meta, sel);
    if (!m || method_getNumberOfArguments(m) != 4 || method_getTypeEncoding(m)[0] != 'd')
        return;
    char arg[16];
    method_getArgumentType(m, 2, arg, sizeof arg);
    if (arg[0] != '@')
        return;
    method_getArgumentType(m, 3, arg, sizeof arg);
    if (arg[0] != 'i')
        return;
    IMP old = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^CGFloat(Class receiver, UITraitCollection *traits, int size) {
        CGFloat native = ((CGFloat (*)(id, SEL, id, int))old)(receiver, sel, traits, size);
        if (receiver != UISegmentedControl.class ||
            traits.accessibilityContrast == UIAccessibilityContrastHigh)
            return native;
        return 0;
    });
    class_replaceMethod(meta, sel, hook, method_getTypeEncoding(m));
}

// Let both halves keep their native repeat timers, disabled state, actions,
// RTL mapping, increment images and custom artwork. Only replace stock plates.
static void stepper(UIView *element) {
    UIStepper *step = (id)G16Ivar(element, "_stepperControl");
    if (![step isKindOfClass:UIStepper.class] || ![element isDescendantOfView:step])
        return;
    UIView *left = G16Ivar(element, "_leftBackground"), *right = G16Ivar(element, "_rightBackground");
    UIView *middle = G16Ivar(element, "_middleView");
    UIControl *minus = (id)G16Ivar(element, "_minusButton"), *plus = (id)G16Ivar(element, "_plusButton");
    static char originalKey;
    NSArray *original = objc_getAssociatedObject(element, &originalKey);
    if (left.superview != element || right.superview != element || middle.superview != element ||
        ![plus isKindOfClass:UIControl.class] || ![minus isKindOfClass:UIControl.class] ||
        [step backgroundImageForState:UIControlStateNormal] || [step backgroundImageForState:step.state] ||
        [step dividerImageForLeftSegmentState:UIControlStateNormal rightSegmentState:UIControlStateNormal] ||
        element.bounds.size.height < 20 || element.bounds.size.width < element.bounds.size.height) {
        G16Remove(element);
        G16RestoreBackground(left);
        G16RestoreBackground(right);
        G16RestoreBackground(middle);
        if (original) {
            element.layer.cornerRadius = [original[0] doubleValue];
            element.layer.cornerCurve = original[1];
            element.clipsToBounds = [original[2] boolValue];
            objc_setAssociatedObject(element, &originalKey, nil, OBJC_ASSOCIATION_ASSIGN);
        }
        return;
    }
    if (!original)
        objc_setAssociatedObject(element, &originalKey,
                                 @[
                                     @(element.layer.cornerRadius),
                                     element.layer.cornerCurve ?: kCACornerCurveCircular,
                                     @(element.clipsToBounds)
                                 ],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // The legacy renderer caches its original 94-point size even after a
    // sizeThatFits call updates the control. Keep both visible halves within
    // the control hit area and leave the one-point divider between them.
    BOOL standardPhone = step.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
                         CGSizeEqualToSize(step.bounds.size, CGSizeMake(93, 32)) &&
                         element.superview == step && CGAffineTransformIsIdentity(element.transform) &&
                         plus.superview == element && minus.superview == element &&
                         (CGSizeEqualToSize(element.bounds.size, CGSizeMake(94, 32)) ||
                          CGSizeEqualToSize(element.bounds.size, step.bounds.size));
    if (standardPhone) {
        if (!CGRectEqualToRect(element.frame, step.bounds))
            element.frame = step.bounds;
        UIControl *first = minus.center.x < plus.center.x ? minus : plus;
        UIControl *last = first == minus ? plus : minus;
        CGRect leading = CGRectMake(0, 0, 46, 32), trailing = CGRectMake(47, 0, 46, 32);
        if (!CGRectEqualToRect(first.frame, leading))
            first.frame = leading;
        if (!CGRectEqualToRect(last.frame, trailing))
            last.frame = trailing;
    }
    CGFloat radius = element.bounds.size.height / 2;
    ELG16Glass *plate = G16Place(element, G16Regular, element.bounds, radius);
    if (!plate)
        return;
    plate.restingFill = G16StandardContrast(element) ? G16Well(.086, .078) : nil;
    // A one-point rounded rule sits immediately before the center.
    // It is owned by the plate, so a custom stepper background removes it.
    static char ruleKey;
    UIView *rule = objc_getAssociatedObject(plate, &ruleKey);
    if (!rule) {
        rule = [UIView new];
        rule.userInteractionEnabled = NO;
        rule.layer.cornerRadius = 0.5;
        [plate addSubview:rule];
        objc_setAssociatedObject(plate, &ruleKey, rule, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat x = floor(CGRectGetMidX(element.bounds) - 0.5);
    rule.frame = CGRectMake(x, 4, 1, element.bounds.size.height - 8);
    rule.backgroundColor = G16StandardContrast(element) ? G16Well(.298, .298)
                                                        : UIColor.opaqueSeparatorColor;
    G16Round(element, radius);
    G16HideBackground(left);
    G16HideBackground(right);
    G16HideBackground(middle);
    G16ObserveControl(plus, plate);
    G16ObserveControl(minus, plate);
}
// 24C64 measures the standard stepper at 46 + 1 + 46 points.
// Leave custom backgrounds, divider images and explicit frames to UIKit.
static void stepperSize(void) {
    Class cls = UIStepper.class;
    for (NSString *key in @[ @"sizeThatFits:", @"_intrinsicSizeWithinSize:" ]) {
        SEL sel = NSSelectorFromString(key);
        Method m = class_getInstanceMethod(cls, sel);
        char type[80];
        if (!m || method_getNumberOfArguments(m) != 3)
            continue;
        method_getReturnType(m, type, sizeof type);
        if (strcmp(type, @encode(CGSize)))
            continue;
        method_getArgumentType(m, 2, type, sizeof type);
        if (strcmp(type, @encode(CGSize)))
            continue;
        IMP old = method_getImplementation(m);
        IMP hook = imp_implementationWithBlock(^CGSize(UIStepper *step, CGSize limit) {
            CGSize result = ((CGSize (*)(id, SEL, CGSize))old)(step, sel, limit);
            if ([step isMemberOfClass:cls] &&
                step.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
                CGSizeEqualToSize(result, CGSizeMake(94, 32)) &&
                ![step backgroundImageForState:UIControlStateNormal] &&
                ![step dividerImageForLeftSegmentState:UIControlStateNormal
                                     rightSegmentState:UIControlStateNormal])
                result.width = 93;
            return result;
        });
        class_replaceMethod(cls, sel, hook, method_getTypeEncoding(m));
    }
}
void G16InstallCompact(void) {
    stepperSize();
    installFitting();
    pageMetrics();
    segmentDivider();
    G16HookLayout(@"UIStepperHorizontalVisualElement", ^(UIView *v) {
        stepper(v);
    });
}
