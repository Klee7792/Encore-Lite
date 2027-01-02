#import "G16.h"

static char glassKey, targetKey, layoutKey, hiddenKey;

BOOL G16Is(UIView *view, NSString *name) {
    Class c = NSClassFromString(name);
    return c && [view isKindOfClass:c];
}
UIView *G16Ivar(id object, const char *key) {
    if (!object)
        return nil;
    Ivar ivar = class_getInstanceVariable(object_getClass(object), key);
    if (!ivar || !ivar_getTypeEncoding(ivar) || ivar_getTypeEncoding(ivar)[0] != '@')
        return nil;
    id value = object_getIvar(object, ivar);
    return [value isKindOfClass:UIView.class] ? value : nil;
}
UIView *G16Find(UIView *parent, NSString *name, NSInteger depth) {
    if (depth <= 0)
        return nil;
    for (UIView *v in parent.subviews) {
        if ([v isKindOfClass:ELG16Glass.class])
            continue;
        if (G16Is(v, name))
            return v;
        UIView *found = G16Find(v, name, depth - 1);
        if (found)
            return found;
    }
    return nil;
}
// iOS shows its blur again whenever it changes the look of a view, and puts a new one in for animations. Either
// would lie over the glass until the next layout.
static char hostKey;
static void keepHidden(Class c) {
    static char keptKey;
    if (objc_getAssociatedObject(c, &keptKey))
        return;
    objc_setAssociatedObject(c, &keptKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SEL set = @selector(setHidden:);
    Method method = class_getInstanceMethod(c, set);
    void (*old)(id, SEL, BOOL) = (void *)method_getImplementation(method);
    class_replaceMethod(c, set, imp_implementationWithBlock(^(UIView *view, BOOL hidden) {
        old(view, set, hidden || objc_getAssociatedObject(view, &hiddenKey));
    }), method_getTypeEncoding(method));
    G16HookLayout(NSStringFromClass(c), ^(UIView *view) {
        UIView *host = view.superview;
        ELG16Glass *glass = view.hidden || !objc_getAssociatedObject(host, &hostKey) ? nil : G16Current(host);
        CGSize a = view.bounds.size, b = glass.bounds.size;
        if (glass && !glass.hidden && glass.style == G16Clear && fabs(a.width - b.width) < 3 && fabs(a.height - b.height) < 3)
            G16HideBackground(view);
    });
}
void G16HideBackground(UIView *view) {
    // Do not hide controls, custom content or the contentView of an effect containing labels.
    if (!view || [view isKindOfClass:UIControl.class] || [view isKindOfClass:ELG16Glass.class])
        return;
    if ([view isKindOfClass:UIVisualEffectView.class] &&
        ((UIVisualEffectView *)view).contentView.subviews.count)
        return;
    if (!view.hidden) {
        if (G16Is(view, @"MTMaterialView")) {
            keepHidden(NSClassFromString(@"MTMaterialView"));
            objc_setAssociatedObject(view.superview, &hostKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        objc_setAssociatedObject(view, &hiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.hidden = YES;
    }
}
BOOL G16HidesBackground(UIView *view) { return view && objc_getAssociatedObject(view, &hiddenKey); }
void G16RestoreBackground(UIView *view) {
    if (objc_getAssociatedObject(view, &hiddenKey)) {
        objc_setAssociatedObject(view, &hiddenKey, nil, OBJC_ASSOCIATION_ASSIGN);
        view.hidden = NO;
    }
}
void G16Round(UIView *view, CGFloat radius) {
    radius = MIN(radius, MIN(view.bounds.size.height, view.bounds.size.width) * 0.5);
    if (radius <= 0)
        return;
    if (view.layer.cornerRadius != radius)
        view.layer.cornerRadius = radius;
    if (![view.layer.cornerCurve isEqual:kCACornerCurveContinuous])
        view.layer.cornerCurve = kCACornerCurveContinuous;
    if (!view.clipsToBounds)
        view.clipsToBounds = YES;
}
ELG16Glass *G16Current(UIView *host) { return objc_getAssociatedObject(host, &glassKey); }
void G16Remove(UIView *host) {
    [G16Current(host) removeFromSuperview];
    objc_setAssociatedObject(host, &glassKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
ELG16Glass *G16Place(UIView *host, G16Style style, CGRect rect, CGFloat radius) {
    if (!host || CGRectIsEmpty(rect) || CGRectIsInfinite(rect) ||
        !isfinite(rect.origin.x + rect.origin.y + rect.size.width + rect.size.height) ||
        rect.size.width < 3 || rect.size.height < 3)
        return nil;
    ELG16Glass *glass = G16Current(host);
    if (!glass || glass.style != style) {
        [glass removeFromSuperview];
        glass = [[ELG16Glass alloc] initWithStyle:style];
        objc_setAssociatedObject(host, &glassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (glass.superview != host) {
        if (style == G16Icon)
            [host addSubview:glass];
        else
            [host insertSubview:glass atIndex:0];
    }
    CGFloat r = MIN(radius, MIN(rect.size.width, rect.size.height) * 0.5);
    [glass place:rect radius:r animate:NO];
    return glass;
}

ELG16Glass *G16PlaceKind(UIView *host, NSInteger kind, CGRect rect, CGFloat radius) {
    ELG16Glass *glass = G16Place(host, G16Clear, rect, radius);
    glass.kind = kind;
    return glass;
}

@interface ELG16Target : NSObject
@property (weak) ELG16Glass *glass;
@end
@implementation ELG16Target
- (void)down:(UIControl *)sender event:(UIEvent *)event {
    UITouch *touch = event.allTouches.anyObject;
    G16BeginButtonMotion(sender, _glass, touch);
    CGPoint p = event.allTouches.anyObject
                    ? [event.allTouches.anyObject locationInView:_glass]
                    : CGPointMake(CGRectGetMidX(_glass.bounds), CGRectGetMidY(_glass.bounds));
    [_glass press:YES at:p];
}
- (void)up:(UIControl *)sender {
    [_glass press:NO at:CGPointZero];
}
@end
// Its capsule has its own way of following the finger from now on.
void G16ForgetControl(UIView *control) { ((ELG16Target *)objc_getAssociatedObject(control, &targetKey)).glass = nil; }
void G16ObserveControl(UIControl *control, UIView *surface) {
    if (![control isKindOfClass:UIControl.class] || ![surface isKindOfClass:ELG16Glass.class])
        return;
    if (G16ObserveLens(control, (ELG16Glass *)surface))
        return;
    ELG16Target *target = objc_getAssociatedObject(control, &targetKey);
    if (!target) {
        target = [ELG16Target new];
        objc_setAssociatedObject(control, &targetKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [control addTarget:target
                      action:@selector(down:event:)
            forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter |
                             UIControlEventTouchDragInside];
        [control addTarget:target
                      action:@selector(up:)
            forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside |
                             UIControlEventTouchCancel | UIControlEventTouchDragExit];
    }
    if (target.glass != surface)
        [target.glass press:NO at:CGPointZero];
    target.glass = (ELG16Glass *)surface;
}

void G16HookLayout(NSString *name, void (^apply)(UIView *)) {
    Class c = NSClassFromString(name);
    if (!c || ![c isSubclassOfClass:UIView.class] || c == UIView.class ||
        objc_getAssociatedObject(c, &layoutKey))
        return;
    SEL selector = @selector(layoutSubviews);
    Method method = class_getInstanceMethod(c, selector);
    if (!method || method_getNumberOfArguments(method) != 2)
        return;
    IMP original = method_getImplementation(method);
    __block BOOL broken = NO;
    IMP replacement = imp_implementationWithBlock(^(UIView *view) {
        ((void (*)(id, SEL))original)(view, selector);
        if (!NSThread.isMainThread || CGRectIsEmpty(view.bounds) ||
            objc_getAssociatedObject(view, &layoutKey))
            return;
        objc_setAssociatedObject(view, &layoutKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        @try {
            if (!broken)
                apply(view);
        } @catch (NSException *problem) { // another iOS, another class behind the same name: it keeps its own looks
            broken = YES;
            NSLog(@"Encore Lite: %@ keeps the looks of this iOS: %@", name, problem);
        } @finally {
            objc_setAssociatedObject(view, &layoutKey, nil, OBJC_ASSOCIATION_ASSIGN);
        }
    });
    // Adding an override first prevents a class that inherits layoutSubviews
    // from accidentally replacing UIView's implementation for every process.
    if (!class_addMethod(c, selector, replacement, method_getTypeEncoding(method)))
        method_setImplementation(method, replacement);
    objc_setAssociatedObject(c, &layoutKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

