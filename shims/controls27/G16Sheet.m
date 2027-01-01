#import <objc/message.h>
#import "G16.h"
#import "G16Hooks.h"

// Field order of the iOS 16 UIRectCornerRadii aggregate.
typedef struct UIRectCornerRadii {
    CGFloat topLeft, bottomLeft, bottomRight, topRight;
} G16Corners;
@protocol G16SheetInfo <NSObject>
- (CGFloat)_preferredCornerRadius;
- (BOOL)_isEdgeAttached;
- (BOOL)_isInverted;
- (CGFloat)_percentFullScreen;
- (CGFloat)_percentPresented;
- (CGFloat)_depthLevel;
- (UIViewController *)_presentedViewController;
@end

static CGFloat minimumCorner(CGFloat native, CGFloat target, CGFloat weight) {
    // UIKit uses an automatic sentinel for a corner that follows the screen.
    if (!isfinite(native) || native < 0 || native == UISheetPresentationControllerAutomaticDimension)
        return native;
    return native + MAX(0, target - native) * weight;
}

// Adapt the computed output. This keeps the public property automatic, so
// rotations and changes to the active detent can choose a different shape.
void G16InstallSheetCorners(Class cls) {
    if (!cls)
        return;
    for (NSString *key in @[
             @"_preferredCornerRadius", @"_percentPresented", @"_depthLevel", @"_percentFullScreen",
             @"_isEdgeAttached", @"_isInverted", @"_presentedViewController"
         ]) {
        Method m = class_getInstanceMethod(cls, NSSelectorFromString(key));
        char required =
            [key hasPrefix:@"_is"] ? 'B' : ([key isEqual:@"_presentedViewController"] ? '@' : 'd');
        if (!m || method_getNumberOfArguments(m) != 2 || method_getTypeEncoding(m)[0] != required)
            return;
    }
    SEL sel = NSSelectorFromString(@"_cornerRadii");
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != 2)
        return;
    char type[96];
    method_getReturnType(m, type, sizeof type);
    if (strcmp(type, @encode(G16Corners)) && strcmp(type, "{_UIRectCornerRadii=dddd}"))
        return;
    IMP native = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^G16Corners(id<G16SheetInfo> info) {
        G16Corners c = ((G16Corners (*)(id, SEL))native)(info, sel);
        if ([info _preferredCornerRadius] != UISheetPresentationControllerAutomaticDimension)
            return c;
        UIViewController *presented = [info _presentedViewController];
        if (![presented isKindOfClass:UIViewController.class] ||
            [presented isKindOfClass:UIAlertController.class])
            return c;
        CGFloat shown = [info _percentPresented], full = [info _percentFullScreen],
                depth = [info _depthLevel];
        if (!isfinite(shown + full + depth))
            return c;
        CGFloat weight = G16Clamp(shown, 0, 1) * (1 - G16Clamp(full, 0, 1)) * (1 - G16Clamp(depth, 0, 1));
        if (weight <= 0)
            return c;
        BOOL attached = [info _isEdgeAttached], inverted = attached && [info _isInverted];
        CGFloat top = attached ? G16_SHEET_ATTACHED_TOP : G16_SHEET_FLOATING;
        CGFloat bottom = attached ? G16_SHEET_ATTACHED_BOTTOM : G16_SHEET_FLOATING;
        c.topLeft = minimumCorner(c.topLeft, inverted ? bottom : top, weight);
        c.topRight = minimumCorner(c.topRight, inverted ? bottom : top, weight);
        c.bottomLeft = minimumCorner(c.bottomLeft, inverted ? top : bottom, weight);
        c.bottomRight = minimumCorner(c.bottomRight, inverted ? top : bottom, weight);
        return c;
    });
    class_replaceMethod(cls, sel, hook, method_getTypeEncoding(m));
}

// A phone at the medium detent floats eight points from the edges.
// Preserve UIKit's untransformed frame, pan recognizer and detent state.
// Restore our affine adjustment before UIKit starts its next layout.
@interface ELG16SheetState : NSObject
@property (weak) UIView *drop, *body;
@property NSMapTable<UIView *, UIColor *> *fills;
@property CGAffineTransform adjustment;
@property ELG16Glass *panel;
@property UIView *dim;
@property BOOL active, glazed;
- (void)solid;
@end
static NSInteger glassSheets; // lets every list skip the search below while there are none
static char glassBodyKey, tintedKey;
static void relayout(UIView *view, int depth) {
    if (depth && ([view isKindOfClass:UITableView.class] || [view isKindOfClass:UICollectionView.class]))
        for (UIView *row in view.subviews) // cells, section titles and their wrapper
            for (UIView *cell in [@[ row ] arrayByAddingObjectsFromArray:row.subviews])
                [cell setNeedsLayout];
    else if (depth)
        for (UIView *child in view.subviews)
            relayout(child, depth - 1);
}
@implementation ELG16SheetState
// UIKit lays out the sheet as it knows it, on every frame of a drag.
- (void)unscale {
    if (_active && CGAffineTransformEqualToTransform(_drop.transform, _adjustment))
        _drop.transform = CGAffineTransformIdentity;
}
- (void)restore {
    if (!_active)
        return;
    [self unscale];
    UIView *grabber = G16Find(_drop, @"_UIGrabber", 1);
    if (!CGAffineTransformIsIdentity(grabber.transform))
        grabber.transform = CGAffineTransformIdentity;
    _dim.hidden = YES;
    _active = NO;
    [self solid];
}
// Without its glass, but still at its distance from the edges.
- (void)solid {
    for (UIView *view in _fills)
        if ([view.backgroundColor isEqual:UIColor.clearColor])
            view.backgroundColor = [_fills objectForKey:view];
    [_fills removeAllObjects];
    _panel.hidden = YES;
    if (objc_getAssociatedObject(_body, &glassBodyKey)) {
        objc_setAssociatedObject(_body, &glassBodyKey, nil, OBJC_ASSOCIATION_ASSIGN);
        glassSheets--;
        relayout(_body, 6);
    }
}
- (void)dealloc {
    if (_body ? objc_getAssociatedObject(_body, &glassBodyKey) != nil : _glazed)
        glassSheets = MAX(0, glassSheets - 1);
}
@end

// System fills that cover the whole sheet give way to its glass. App colors stay.
static void clearFills(UIView *view, CGSize size, NSMapTable *fills, int depth) {
    UIColor *color = view.backgroundColor;
    BOOL whole = view.bounds.size.width >= size.width - 1 && view.bounds.size.height >= size.height - 1;
    if (!whole || !depth)
        return;
    if ([color isEqual:UIColor.secondarySystemBackgroundColor] || [color isEqual:UIColor.systemBackgroundColor] ||
        [color isEqual:UIColor.systemGroupedBackgroundColor]) {
        [fills setObject:color forKey:view];
        view.backgroundColor = UIColor.clearColor;
    }
    for (UIView *child in view.subviews)
        if (![child isKindOfClass:ELG16Glass.class])
            clearFills(child, size, fills, depth - 1);
}
BOOL G16InGlassSheet(UIView *view) {
    if (glassSheets > 0)
        for (UIView *v = view.superview; v; v = v.superview)
            if (objc_getAssociatedObject(v, &glassBodyKey))
                return YES;
    return NO;
}
// Secondary text, symbols and rules of a row or a section title.
void G16SheetInk(UIView *row) {
    static char inkedKey;
    BOOL inside = G16InGlassSheet(row), had = objc_getAssociatedObject(row, &inkedKey) != nil;
    if (!inside && !had)
        return;
    G16GlassInkInside(row, inside, 5);
    UIView *toggle = G16Find(row, @"UISwitch", 4);
    [toggle setNeedsLayout];
    [toggle.subviews.firstObject setNeedsLayout];
    objc_setAssociatedObject(row, &inkedKey, inside ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
// Cells in a glass sheet shade it by 0.06 instead of covering it.
static void sheetCell(UIView *cell) {
    BOOL tinted = objc_getAssociatedObject(cell, &tintedKey) != nil, inside = NO;
    if (glassSheets > 0)
        for (UIView *v = cell.superview; v && !inside; v = v.superview)
            inside = objc_getAssociatedObject(v, &glassBodyKey) != nil;
    if (!inside && !tinted)
        return;
    UIView *background = G16Find(cell, @"_UISystemBackgroundView", 1), *fill = nil;
    for (UIView *v in background.subviews)
        if (!v.hidden && CGSizeEqualToSize(v.bounds.size, background.bounds.size) && v.backgroundColor)
            fill = v;
    if (!fill)
        return;
    if (!inside) {
        fill.layer.filters = nil;
        fill.backgroundColor = objc_getAssociatedObject(cell, &tintedKey);
        objc_setAssociatedObject(cell, &tintedKey, nil, OBJC_ASSOCIATION_ASSIGN);
        return;
    }
    UIColor *color = [fill.backgroundColor resolvedColorWithTraitCollection:cell.traitCollection];
    UIColor *stock = [UIColor.secondarySystemGroupedBackgroundColor resolvedColorWithTraitCollection:cell.traitCollection];
    if (!tinted && ![color isEqual:stock])
        return; // an app's own color
    if (!tinted)
        objc_setAssociatedObject(cell, &tintedKey, fill.backgroundColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL dark = cell.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    fill.backgroundColor = UIColor.whiteColor;
    fill.layer.filters = @[ G16Vibrant(1, 1, dark ? .06f : -.06f) ];
}
static char sheetState;
// The name of a detent: public since iOS 16, under this one on iOS 15.
static NSString *nameOf(UISheetPresentationControllerDetent *detent) {
    if (G16Since(16))
        return detent.identifier;
    return [detent respondsToSelector:@selector(_identifier)] ? ((NSString * (*)(id, SEL))objc_msgSend)(detent, @selector(_identifier)) : nil;
}

// Where the top edge of a sheet at half height is: learned from the first layout of one that opens there.
static CGFloat halfway(UISheetPresentationController *sheet, UIView *root, UIView *drop) {
    static char middleKey;
    static CGFloat share = .452; // of the height; 367 points on a display of 812
    BOOL offered = NO;
    for (UISheetPresentationControllerDetent *detent in sheet.detents)
        offered |= [nameOf(detent) isEqual:UISheetPresentationControllerDetentIdentifierMedium];
    if (!offered)
        return 0;
    CGFloat height = root.bounds.size.height, top = CGRectGetMinY(drop.frame);
    NSNumber *known = objc_getAssociatedObject(sheet, &middleKey);
    if (!known) {
        NSString *selected = sheet.selectedDetentIdentifier ?: nameOf(sheet.detents.firstObject);
        if ([selected isEqual:UISheetPresentationControllerDetentIdentifierMedium] && top > height * .3 && top < height * .7)
            share = top / height;
        known = @(share);
        objc_setAssociatedObject(sheet, &middleKey, known, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return known.doubleValue * height;
}
static BOOL floatPhoneSheet(UISheetPresentationController *sheet) {
    UIView *root = sheet.containerView;
    UIViewController *vc = sheet.presentedViewController;
    if (!root.window || !vc.viewIfLoaded || [vc isKindOfClass:UIAlertController.class] ||
        root.traitCollection.userInterfaceIdiom != UIUserInterfaceIdiomPhone ||
        root.traitCollection.verticalSizeClass == UIUserInterfaceSizeClassCompact ||
        sheet.preferredCornerRadius != UISheetPresentationControllerAutomaticDimension ||
        sheet.largestUndimmedDetentIdentifier || sheet.detents.count < 1 ||
        UIContentSizeCategoryIsAccessibilityCategory(root.traitCollection.preferredContentSizeCategory))
        return NO;
    SEL sel = NSSelectorFromString(@"dropShadowView");
    if (![sheet respondsToSelector:sel])
        return NO;
    UIView *drop = ((id (*)(id, SEL))[sheet methodForSelector:sel])(sheet, sel);
    if (!G16Is(drop, @"UIDropShadowView") || drop.superview != root || ![vc.view isDescendantOfView:drop] ||
        !CGAffineTransformIsIdentity(drop.transform))
        return NO;
    CGFloat middle = halfway(sheet, root, drop), highest = root.safeAreaInsets.top;
    if (middle <= highest + 60)
        return NO;
    CGFloat w = drop.bounds.size.width, h = drop.bounds.size.height;
    // Eight points from three edges at half height and below. The distance goes to nothing on the way up.
    CGFloat y = CGRectGetMinY(drop.frame), up = G16Clamp((middle - y) / (middle - highest), 0, 1);
    CGFloat inset = G16_SHEET_LEGACY_INSET * (1 - up);
    if (w != root.bounds.size.width || w < 300 || w >= 600 || h < 200 || inset < .05 ||
        CGRectGetMaxY(drop.frame) < CGRectGetMaxY(root.bounds) - 1)
        return NO;
    ELG16SheetState *state = objc_getAssociatedObject(sheet, &sheetState);
    if (!state || state.drop != drop || state.body != vc.view) {
        [state.panel removeFromSuperview];
        [state.dim removeFromSuperview];
        state = [ELG16SheetState new];
        state.drop = drop;
        state.body = vc.view;
        objc_setAssociatedObject(sheet, &sheetState, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat scale = (w - 2 * inset) / w;
    CGFloat projected = scale * h; // the same scale both ways
    state.adjustment = CGAffineTransformMake(scale, 0, 0, projected / h, 0, (h - projected) / 2 - inset);
    drop.transform = state.adjustment;
    UIView *grabber = G16Find(drop, @"_UIGrabber", 1);
    if (grabber && sheet.prefersGrabberVisible && grabber.bounds.size.height == 4) {
        CGFloat ratio = scale / state.adjustment.d;
        grabber.transform = CGAffineTransformMake(1, 0, 0, ratio, 0, 8 * ratio - 7);
    }
    state.active = YES;
    if (!state.dim) {
        state.dim = [UIView new];
        state.dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0];
        state.dim.userInteractionEnabled = NO;
        state.dim.accessibilityElementsHidden = YES;
        [root insertSubview:state.dim belowSubview:drop];
    }
    state.dim.frame = root.bounds;
    state.dim.hidden = NO;
    // Near the top it is a solid page.
    if (UIAccessibilityIsReduceTransparencyEnabled() || up > .62) {
        [state solid];
        return YES;
    }
    if (!state.fills)
        state.fills = [NSMapTable weakToStrongObjectsMapTable];
    clearFills(vc.view, vc.view.bounds.size, state.fills, 9);
    if (!state.fills.count)
        return YES; // an app background of its own covers the sheet
    BOOL first = !objc_getAssociatedObject(vc.view, &glassBodyKey);
    if (first) {
        objc_setAssociatedObject(vc.view, &glassBodyKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        glassSheets++;
        state.glazed = YES;
    }
    if (!state.panel) {
        state.panel = [[ELG16Glass alloc] initWithStyle:G16Panel];
        state.panel.faceShape = G16FloatingSheetFace;
        // Behind the clipped content, so its shadow and contour can reach outside.
        [drop insertSubview:state.panel atIndex:0];
    }
    state.panel.hidden = NO;
    [state.panel place:drop.bounds radius:G16_SHEET_ATTACHED_TOP animate:NO];
    if (first)
        relayout(vc.view, 6);
    return YES;
}
// Sheets no longer push the page behind them back. It keeps its size and only dims, and the sheet
// begins right at the safe area.
static void steadyPresenter(void) {
    Class info = NSClassFromString(@"_UISheetLayoutInfo");
    SEL scales = NSSelectorFromString(@"_shouldScaleDownBehindDescendants");
    if (G16PosterMethod(info, scales, "B"))
        G16PosterReplace(info, scales, ^BOOL(id owner) { return NO; });
    Class metrics = NSClassFromString(@"_UISheetPresentationMetrics");
    SEL top = NSSelectorFromString(@"topOffset");
    if (G16PosterMethod(metrics, top, "d"))
        G16PosterReplace(metrics, top, ^CGFloat(id owner) { return 0; });
}
void G16InstallFloatingSheets(void) {
    steadyPresenter();
    for (NSString *name in @[ @"UITableViewCell", @"UICollectionViewListCell" ])
        G16HookLayout(name, ^(UIView *v) {
            sheetCell(v);
            G16SheetInk(v);
        });
    Class cls = UISheetPresentationController.class;
    for (NSString *method in @[ @"containerViewWillLayoutSubviews", @"containerViewDidLayoutSubviews" ]) {
        SEL sel = NSSelectorFromString(method);
        Method m = class_getInstanceMethod(cls, sel);
        if (!m || method_getNumberOfArguments(m) != 2 || method_getTypeEncoding(m)[0] != 'v')
            continue;
        IMP old = method_getImplementation(m);
        BOOL after = sel == @selector(containerViewDidLayoutSubviews);
        IMP hook = imp_implementationWithBlock(^(UISheetPresentationController *sheet) {
            ELG16SheetState *state = objc_getAssociatedObject(sheet, &sheetState);
            if (!after)
                [state unscale];
            ((void (*)(id, SEL))old)(sheet, sel);
            if (after && !floatPhoneSheet(sheet))
                [state restore];
        });
        class_replaceMethod(cls, sel, hook, method_getTypeEncoding(m));
    }
}
