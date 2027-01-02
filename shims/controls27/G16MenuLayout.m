#import "G16.h"

// UIKit 16 assigns constants directly on three different constraint owners.
// Updating only the metrics object does not affect those layouts.
static Method getter(Class cls, SEL sel, char type) {
    Method method = class_getInstanceMethod(cls, sel);
    if (!method || method_getNumberOfArguments(method) != 2 || method_getTypeEncoding(method)[0] != type)
        return NULL;
    return method;
}
static void constant(id layout, NSString *key, CGFloat value) {
    SEL sel = NSSelectorFromString(key);
    Method method = getter(object_getClass(layout), sel, '@');
    if (!method)
        return;
    NSLayoutConstraint *constraint = ((id (*)(id, SEL))method_getImplementation(method))(layout, sel);
    if ([constraint isKindOfClass:NSLayoutConstraint.class] && constraint.constant != value)
        constraint.constant = value;
}
static CGFloat scaled(UIView *cell, CGFloat value) {
    CGFloat points =
        [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledValueForValue:value
                                                       compatibleWithTraitCollection:cell.traitCollection];
    CGFloat scale = MAX(1, cell.traitCollection.displayScale);
    return round(points * scale) / scale;
}
static void compactLayout(id layout, BOOL medium) {
    UIView *cell = G16Ivar(layout, "_contentView");
    if (!cell || G16Ivar(cell, "_securePasteButtonSlotView") ||
        UIContentSizeCategoryIsAccessibilityCategory(cell.traitCollection.preferredContentSizeCategory))
        return;
    if (!medium) {
        constant(layout, @"firstBaselineConstraint", scaled(cell, G16_MENU_SMALL_FIRST));
        constant(layout, @"minHeightConstraint", scaled(cell, G16_MENU_SMALL_FIRST + G16_MENU_SMALL_LAST));
        return;
    }
    SEL hasTitle = NSSelectorFromString(@"_hasTitle");
    Method method = getter(object_getClass(layout), hasTitle, 'B');
    if (!method)
        return;
    BOOL title = ((BOOL (*)(id, SEL))method_getImplementation(method))(layout, hasTitle);
    BOOL icon = G16Ivar(cell, "_iconImageView") != nil;
    CGFloat first = title ? G16_MENU_MEDIUM_FIRST + (icon ? G16_MENU_MEDIUM_LINE : 0) : 0;
    CGFloat bottom = scaled(cell, G16_MENU_MEDIUM_LAST);
    constant(layout, @"primaryViewCenterYConstraint",
             icon ? scaled(cell, first * G16_MENU_MEDIUM_CENTER) : 0);
    constant(layout, @"topConstraint", scaled(cell, first));
    constant(layout, @"bottomConstraint", bottom);
    constant(layout, @"fittingBottomConstraint", bottom);
    constant(layout, @"minimumHeightConstraint",
             scaled(cell, G16_MENU_MEDIUM_FIRST + G16_MENU_MEDIUM_LINE + G16_MENU_MEDIUM_LAST));
}
static void installCompactLayout(BOOL medium) {
    Class cls =
        NSClassFromString(medium ? @"_UIContextMenuMediumCellLayout" : @"_UIContextMenuSmallCellLayout");
    SEL update = @selector(updateConstraints);
    Method method = getter(cls, update, 'v');
    if (!method)
        return;
    IMP native = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^(id layout) {
        ((void (*)(id, SEL))native)(layout, update);
        compactLayout(layout, medium);
    });
    class_replaceMethod(cls, update, replacement, method_getTypeEncoding(method));
}

static BOOL menuTitle(UIView *view) {
    SEL visible = NSSelectorFromString(@"_isDisplayingTitleLabel");
    Method m = getter(view.class, visible, 'B');
    return m && ((BOOL (*)(id, SEL))method_getImplementation(m))(view, visible);
}
static void titleLayout(void) {
    Class cls = NSClassFromString(@"_UIContextMenuHeaderView");
    SEL margins = @selector(layoutMargins);
    Method m = getter(cls, margins, '{');
    char type[96] = {0};
    if (m)
        method_getReturnType(m, type, sizeof type);
    // Newer UIKit already supplies unscaled directional margins at the call site.
    if (m && !strcmp(type, @encode(UIEdgeInsets)) &&
        !class_getInstanceMethod(cls, NSSelectorFromString(@"unscaledLayoutMargins"))) {
        IMP native = method_getImplementation(m);
        IMP replacement = imp_implementationWithBlock(^UIEdgeInsets(UIView *header) {
            UIEdgeInsets original = ((UIEdgeInsets (*)(id, SEL))native)(header, margins);
            if (!menuTitle(header) || UIContentSizeCategoryIsAccessibilityCategory(
                                          header.traitCollection.preferredContentSizeCategory))
                return original;
            return UIEdgeInsetsMake(scaled(header, G16_MENU_TITLE_TOP), G16_MENU_TITLE_X,
                                    scaled(header, G16_MENU_TITLE_BOTTOM), G16_MENU_TITLE_X);
        });
        class_replaceMethod(cls, margins, replacement, method_getTypeEncoding(m));
    }
    SEL lines = NSSelectorFromString(@"_titleLabelNumberOfLines");
    Method lm = getter(cls, lines, 'Q');
    if (lm) {
        IMP replacement = imp_implementationWithBlock(^NSUInteger(UIView *header) {
            return UIContentSizeCategoryIsAccessibilityCategory(
                       header.traitCollection.preferredContentSizeCategory)
                       ? 0
                       : G16_MENU_HEADER_LINES;
        });
        class_replaceMethod(cls, lines, replacement, method_getTypeEncoding(lm));
    }
}

typedef struct CAPoint3D {
    CGFloat x, y, z;
} G16Point3D;
static void cascade(NSString *key, CGFloat x) {
    Class cls = NSClassFromString(@"_UIContextMenuPlatformMetrics");
    SEL sel = NSSelectorFromString(key);
    Method m = getter(cls, sel, '{');
    if (!m)
        return;
    char type[96];
    method_getReturnType(m, type, sizeof type);
    if (strcmp(type, @encode(G16Point3D)))
        return;
    IMP replacement = imp_implementationWithBlock(^G16Point3D(id metrics) {
        return (G16Point3D){x, G16_MENU_CASCADE_Y, 0};
    });
    class_replaceMethod(cls, sel, replacement, method_getTypeEncoding(m));
}

void G16InstallMenuLayout(void) {
    titleLayout();
    cascade(@"leadingCascadedSubmenuOffset", G16_MENU_CASCADE_LEADING);
    cascade(@"trailingCascadedSubmenuOffset", G16_MENU_CASCADE_TRAILING);
    installCompactLayout(NO);
    installCompactLayout(YES);
}

// The shade lifts around the finger and is whole some way from it.
void G16MenuHighlight(UICollectionViewCell *row);
static char menuTouchKey;
static void G16MenuLight(UIView *row, UIView *shade) {
    UIView *list = row;
    while (list && !G16Is(list, @"_UIContextMenuListView"))
        list = list.superview;
    NSValue *finger = objc_getAssociatedObject(list, &menuTouchKey);
    if (![finger isKindOfClass:NSValue.class]) {
        shade.maskView = nil;
        if ([shade isKindOfClass:UIVisualEffectView.class])
            ((UIVisualEffectView *)shade).contentView.maskView = nil;
        return;
    }
    // The tone comes from a filter on the content of the effect; a mask there leaves it working.
    UIView *host = [shade isKindOfClass:UIVisualEffectView.class] ? ((UIVisualEffectView *)shade).contentView : shade;
    UIView *cover = host.maskView;
    CAGradientLayer *mask = (id)cover.layer.sublayers.firstObject;
    if (![mask isKindOfClass:CAGradientLayer.class]) {
        cover = [[UIView alloc] initWithFrame:shade.bounds];
        mask = [CAGradientLayer layer];
        mask.startPoint = CGPointMake(0, .5);
        mask.endPoint = CGPointMake(1, .5);
        [cover.layer addSublayer:mask];
        cover.layer.cornerCurve = kCACornerCurveContinuous;
        cover.clipsToBounds = YES;
        host.maskView = cover;
    }
    cover.frame = shade.bounds;
    cover.layer.cornerRadius = shade.bounds.size.height / 2;
    CGFloat width = shade.bounds.size.width, x = [shade convertPoint:finger.CGPointValue fromView:list].x;
    NSMutableArray *colors = [NSMutableArray array], *places = [NSMutableArray array];
    for (int i = 0; i <= 12; i++) {
        CGFloat far = fabs(width * i / 12 - x);
        [colors addObject:(id)[UIColor colorWithWhite:0 alpha:MIN(1, .12 + far / 175)].CGColor];
        [places addObject:@(i / 12.)];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    mask.frame = shade.bounds;
    mask.colors = colors;
    mask.locations = places;
    [CATransaction commit];
}
// Older systems shrink a menu while the finger is away from it.
static void steadyMenu(void) {
    static BOOL done;
    Class menu = NSClassFromString(@"_UIContextMenuView");
    SEL set = @selector(setTransform:);
    if (done || !menu)
        return;
    done = YES;
    Method method = class_getInstanceMethod(menu, set);
    void (*old)(id, SEL, CGAffineTransform) = (void *)method_getImplementation(method);
    class_replaceMethod(menu, set, imp_implementationWithBlock(^(UIView *view, CGAffineTransform t) {
        UIView *list = G16Find(view, @"_UIContextMenuListView", 3);
        BOOL held = list && objc_getAssociatedObject(list, &menuTouchKey) != nil;
        old(view, set, held && t.a == t.d && t.a < 1 && t.a > .5 ? CGAffineTransformIdentity : t);
    }), method_getTypeEncoding(method));
}
void G16MenuTouch(UIView *list, UITouch *touch) {
    steadyMenu();
    static CGPoint start;
    CGPoint now = [touch locationInView:nil];
    if (touch.phase == UITouchPhaseBegan)
        start = now;
    // The light goes out once the finger slides.
    BOOL slid = touch && hypot(now.x - start.x, now.y - start.y) > 10;
    objc_setAssociatedObject(list, &menuTouchKey, touch ? (slid ? (id)NSNull.null : [NSValue valueWithCGPoint:[touch locationInView:list]]) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UICollectionView *rows = (UICollectionView *)G16Find(list, @"UICollectionView", 6);
    for (UICollectionViewCell *row in [rows isKindOfClass:UICollectionView.class] ? rows.visibleCells : @[])
        if (row.highlighted)
            G16MenuHighlight(row);
}
void G16MenuHighlight(UICollectionViewCell *row) {
    UIView *cell = G16Find(row, @"_UIContextMenuCellContentView", 3);
    Ivar ivar = class_getInstanceVariable(cell.class, "_layout");
    id layout = ivar && ivar_getTypeEncoding(ivar) && ivar_getTypeEncoding(ivar)[0] == '@'
                    ? object_getIvar(cell, ivar)
                    : nil;
    BOOL medium = [layout isKindOfClass:NSClassFromString(@"_UIContextMenuMediumCellLayout")];
    BOOL small = [layout isKindOfClass:NSClassFromString(@"_UIContextMenuSmallCellLayout")];
    if (!small && !medium) {
        UIView *shade = nil;
        for (UIView *view in row.subviews)
            if ([view isKindOfClass:UIVisualEffectView.class] && view != cell)
                shade = view;
        shade = shade ?: row.selectedBackgroundView;
        if (!shade || row.bounds.size.width < 60)
            return;
        CGRect inside = CGRectInset(row.bounds, 10, 0);
        if (!CGRectEqualToRect(shade.frame, inside))
            shade.frame = inside;
        G16Round(shade, inside.size.height / 2);
        shade.clipsToBounds = YES;
        G16MenuLight(row, shade);
        return;
    }
    CGFloat x = medium ? G16_MENU_MEDIUM_SHAPE_X : G16_MENU_SMALL_SHAPE_X;
    CGFloat y = medium ? G16_MENU_MEDIUM_SHAPE_Y : G16_MENU_SMALL_SHAPE_Y;
    UIView *highlight = row.selectedBackgroundView;
    if (highlight.superview != row || !CGAffineTransformIsIdentity(highlight.transform) ||
        row.bounds.size.height <= 2 * y || row.bounds.size.width <= 2 * x)
        return;
    CGRect target = CGRectInset(row.bounds, x, y);
    if (!CGRectEqualToRect(highlight.frame, target))
        highlight.frame = target;
    G16Round(highlight, G16_MENU_RADIUS);
}
#ifdef G16_HOST_TEST
void G16TestMenuLayout(id layout, BOOL medium) { compactLayout(layout, medium); }
#endif
