#import "G16.h"

// Preserve the field editor, tokens, dictation affordance, delegate and cancel
// button. Only change the frames of standard, full-width phone search bars.
@interface ELG16CloseMark : UIView
@property (weak) UILabel *title;

@end
@implementation ELG16CloseMark
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.opaque = NO;
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}
- (void)drawRect:(CGRect)rect {
    CGFloat x = CGRectGetMidX(self.bounds), y = CGRectGetMidY(self.bounds) + G16_PHONE_LENS_OFFSET;
    CGFloat d = (G16_PHONE_SEARCH_CROSS - 2) / 2;
    CGFloat dy = d + 0.5;
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(x - d, y - dy)];
    [p addLineToPoint:CGPointMake(x + d, y + dy)];
    [p moveToPoint:CGPointMake(x + d, y - dy)];
    [p addLineToPoint:CGPointMake(x - d, y + dy)];
    p.lineWidth = UIAccessibilityIsBoldTextEnabled() ? 2.5 : 2;
    p.lineCapStyle = kCGLineCapRound;
    [UIColor.labelColor setStroke];
    [p stroke];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsDisplay];
}
@end

UIView *G16CrossMark(CGRect frame) { return [[ELG16CloseMark alloc] initWithFrame:frame]; }

@interface ELG16Loupe : UIView
@property (weak) UIImageView *source;
@property UIColor *originalTint;
@end
@implementation ELG16Loupe
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.opaque = NO;
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}
- (void)drawRect:(CGRect)rect {
    // Position the glass and its handle independently. The native handle
    // has a heavier stroke than the ring in the 375 pt reference.
    UIBezierPath *ring = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(5.25, 5.5, 12, 11.9)];
    ring.lineWidth = UIAccessibilityIsBoldTextEnabled() ? 2.25 : 1.9;
    UIBezierPath *handle = [UIBezierPath bezierPath];
    [handle moveToPoint:CGPointMake(15.5, 15.5)];
    [handle addLineToPoint:CGPointMake(19.5, 19.8)];
    handle.lineCapStyle = kCGLineCapRound;
    handle.lineWidth = UIAccessibilityIsBoldTextEnabled() ? 3.1 : 2.7;
    [UIColor.labelColor setStroke];
    [handle stroke];
    [ring stroke];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsDisplay];
}
- (void)removeFromSuperview {
    if ([self.source.tintColor isEqual:UIColor.clearColor])
        self.source.tintColor = self.originalTint;
    [super removeFromSuperview];
}
@end

@interface ELG16SearchState : NSObject
@property (weak) UISearchTextField *field;
@property (weak) UISearchBar *bar;
@property ELG16Loupe *loupe;
@property (weak) UIButton *cancel;
@property (copy) NSString *suppliedLabel;
@property (nonatomic) ELG16CloseMark *mark;
@property BOOL active, embedded;
@property BOOL fitted;
@end
@implementation ELG16SearchState
@end
@interface NSObject (G16SearchFilter)
+ (id)filterWithType:(NSString *)type;
@end
static char stateKey;
static ELG16SearchState *stateFor(UISearchTextField *field) {
    ELG16SearchState *state = objc_getAssociatedObject(field.superview, &stateKey);
    return state.field == field ? state : nil;
}
static void removeCancel(ELG16SearchState *state) {
    if (!state.mark)
        return;
    // The word stays away until the button has left.
    UIView *title = state.mark.title;
    __weak UIButton *button = state.cancel;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        ELG16SearchState *now = objc_getAssociatedObject(button.superview, &stateKey);
        if (!now.mark || now.mark.title != title)
            G16RestoreBackground(title);
    });
    if (state.suppliedLabel && [state.cancel.accessibilityLabel isEqualToString:state.suppliedLabel])
        state.cancel.accessibilityLabel = nil;
    state.suppliedLabel = nil;
    [state.mark removeFromSuperview];
    G16Remove(state.cancel);
    state.mark = nil;
    state.cancel = nil;
}

// A touched field grows by sixteen points with everything in it and is lit under the finger.
void G16ObserveField(UIView *field, ELG16Glass *plate) {
    if (!plate || field.bounds.size.width <= 120)
        return;
    plate.field = YES;
    G16ObservePlate(field, field, plate, 16, nil);
}
static void searchField(UISearchTextField *field) {
    for (UIView *v in field.subviews)
        if (G16Is(v, @"_UISearchBarSearchFieldBackgroundView") ||
            G16Is(v, @"_UITextFieldRoundedRectBackgroundViewNeue"))
            G16HideBackground(v);
    CGFloat height = MIN(48, MAX(field.bounds.size.height, 36));
    CGRect b = CGRectInset(field.bounds, 0, (field.bounds.size.height - height) / 2);
    ELG16Glass *plate = G16Place(field, G16Regular, b, height / 2);
    ELG16SearchState *state = stateFor(field);
    if (state) {
        UIImageView *icon =
            [field.leftView isKindOfClass:UIImageView.class] ? (UIImageView *)field.leftView : nil;
        BOOL stock =
            icon && !icon.hidden && icon.image.isSymbolImage &&
            icon.image.renderingMode != UIImageRenderingModeAlwaysOriginal &&
            ![state.bar imageForSearchBarIcon:UISearchBarIconSearch state:UIControlStateNormal] &&
            !field.tokens.count &&
            !UIContentSizeCategoryIsAccessibilityCategory(field.traitCollection.preferredContentSizeCategory);
        if (!stock || state.loupe.source != icon) {
            [state.loupe removeFromSuperview];
            state.loupe = nil;
        }
        if (stock) {
            if (!state.loupe) {
                state.loupe = [ELG16Loupe new];
                state.loupe.source = icon;
                [field addSubview:state.loupe];
            }
            if (![icon.tintColor isEqual:UIColor.clearColor]) {
                state.loupe.originalTint = icon.tintColor;
                icon.tintColor = UIColor.clearColor;
            }
            BOOL rtl =
                field.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
            CGFloat x =
                rtl ? CGRectGetMaxX(b) - G16_PHONE_SEARCH_ICON_X : CGRectGetMinX(b) + G16_PHONE_SEARCH_ICON_X;
            state.loupe.frame = CGRectMake(x - 12, CGRectGetMidY(b) - 13, 24, 24);
            state.loupe.alpha = icon.alpha;
        }
    }
    if (state.embedded && !field.tokens.count && !field.text.length &&
        field.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
        !UIContentSizeCategoryIsAccessibilityCategory(field.traitCollection.preferredContentSizeCategory)) {
        UILabel *label = (id)G16Find(field, @"UISearchBarTextFieldLabel", 4);
        if ([label isKindOfClass:UILabel.class] && label.font.pointSize == 17 &&
            [label.font.fontName hasPrefix:@".SFUI-"] && [field.placeholder isEqual:label.text]) {
            UIFont *font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
            if (![font isEqual:label.font])
                label.font = font;
            CGFloat scale = MAX(1, field.traitCollection.displayScale);
            CGRect rect = [label convertRect:label.bounds toView:field];
            rect.size.width =
                MIN(ceil([label.text sizeWithAttributes:@{NSFontAttributeName : font}].width * scale) / scale,
                    field.bounds.size.width - 76);
            CGFloat leading = G16_PHONE_SEARCH_TEXT_X - 1 / scale;
            rect.origin.x =
                field.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft
                    ? CGRectGetWidth(field.bounds) - leading - rect.size.width
                    : leading;
            rect = [field convertRect:rect toView:label.superview];
            if (rect.size.width > 0 && !CGRectEqualToRect(rect, label.frame))
                label.frame = rect;
        }
    }
    plate.restingFill = nil;
    G16ObserveField(field, plate);
}

// The close button appears in its place, out of focus at first.
static void focus(UIView *mark, UIButton *button) {
    if (!G16CanMove())
        return;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0;
    fade.toValue = @1;
    fade.beginTime = CACurrentMediaTime() + .12;
    fade.duration = .25;
    fade.fillMode = kCAFillModeBackwards;
    [button.layer addAnimation:fade forKey:@"G16Appear"];
    id blur = [NSClassFromString(@"CAFilter") filterWithType:@"gaussianBlur"];
    if (!blur)
        return;
    [blur setValue:@0 forKey:@"inputRadius"];
    [blur setValue:@"focus" forKey:@"name"];
    mark.layer.filters = @[ blur ];
    CABasicAnimation *sharpen = [CABasicAnimation animationWithKeyPath:@"filters.focus.inputRadius"];
    sharpen.fromValue = @8;
    sharpen.toValue = @0;
    sharpen.beginTime = fade.beginTime;
    sharpen.duration = .35;
    sharpen.fillMode = kCAFillModeBackwards;
    [CATransaction begin];
    __weak UIView *weakMark = mark;
    [CATransaction setCompletionBlock:^{ weakMark.layer.filters = nil; }];
    [mark.layer addAnimation:sharpen forKey:@"G16Focus"];
    [CATransaction commit];
}

// MARK: - The bar at the bottom of the screen

// iOS 27 moves the search field of a navigation controller to the bottom of the screen, and above the
// keyboard while it is in use. The bar stays where UIKit put it in the view hierarchy, so the field, the
// Cancel button and the search controller's transitions are untouched. It only takes no height in the
// navigation bar and gets another frame.
static CGRect keyboard;       // in screen coordinates, empty while there is none
static char itemKey, insetKey;
static NSHashTable<UISearchBar *> *placed;

@interface ELG16WeakItem : NSObject
@property (weak) UINavigationItem *item;
@end
@implementation ELG16WeakItem
@end

static UINavigationBar *barAbove(UIView *view) {
    while (view && ![view isKindOfClass:UINavigationBar.class])
        view = view.superview;
    return (UINavigationBar *)view;
}
static UINavigationController *hostOf(UISearchBar *bar) {
    id owner = barAbove(bar).delegate;
    return [owner isKindOfClass:UINavigationController.class] ? owner : nil;
}
static BOOL floats(UISearchBar *bar) {
    UINavigationItem *item = ((ELG16WeakItem *)objc_getAssociatedObject(bar, &itemKey)).item;
    if (!item || item.searchController.searchBar != bar || UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone)
        return NO;
    if (G16Since(16))
        if (item.preferredSearchBarPlacement != UINavigationItemSearchBarPlacementAutomatic)
            return NO;
    UINavigationController *host = hostOf(bar);
    UITabBarController *tabs = host.tabBarController;
    // Above a tab bar the field keeps its place under the title.
    if (tabs && !tabs.tabBar.hidden && !host.topViewController.hidesBottomBarWhenPushed)
        return NO;
    return bar.traitCollection.verticalSizeClass != UIUserInterfaceSizeClassCompact;
}
// The bar's frame in its superview. The visible field is 48 points tall in the middle of 52.
static CGRect floatFrame(UISearchBar *bar) {
    UIView *page = hostOf(bar).view;
    if (!page.window || !bar.superview)
        return CGRectNull;
    CGFloat bottom = page.safeAreaInsets.bottom, side = bottom > 0 ? 28 : 16;
    CGFloat edge = page.bounds.size.height - side;
    UIToolbar *tools = hostOf(bar).toolbar;
    if (!hostOf(bar).toolbarHidden && tools.window)
        edge = [tools convertPoint:CGPointZero toView:page].y - 8;
    if (!CGRectIsEmpty(keyboard)) {
        CGFloat top = [page convertRect:keyboard fromCoordinateSpace:page.window.screen.coordinateSpace].origin.y;
        if (top - 8 < edge)
            edge = top - 8;
    }
    return [page convertRect:CGRectMake(0, edge - 50, page.bounds.size.width, 52) toView:bar.superview];
}
static void inset(UIViewController *page, CGFloat wanted) {
    CGFloat had = [objc_getAssociatedObject(page, &insetKey) doubleValue];
    if (fabs(had - wanted) < .1)
        return;
    objc_setAssociatedObject(page, &insetKey, @(wanted), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIEdgeInsets insets = page.additionalSafeAreaInsets;
    insets.bottom += wanted - had;
    page.additionalSafeAreaInsets = insets;
}
void G16PlaceSearch(UINavigationBar *navigation) {
    UISearchBar *bar = navigation.topItem.searchController.searchBar;
    if (!bar || barAbove(bar) != navigation || !floats(bar))
        return;
    CGRect frame = floatFrame(bar);
    if (CGRectIsNull(frame))
        return;
    if (!CGRectEqualToRect(bar.frame, frame))
        bar.frame = frame;
    UINavigationController *host = hostOf(bar);
    if (host.topViewController.navigationItem == navigation.topItem)
        inset(host.topViewController, host.view.safeAreaInsets.bottom > 0 ? 42 : 64);
}
// While the field at the bottom is in use, nothing is left of the navigation bar.
BOOL G16SearchHidesBar(UINavigationBar *navigation) {
    UISearchController *controller = navigation.topItem.searchController;
    return (controller.active || controller.searchBar.showsCancelButton) && barAbove(controller.searchBar) == navigation && floats(controller.searchBar);
}
// Grouped lists show their padding above the first group then.
static CGFloat searchHeight(UISearchBar *bar, NSInteger state) {
    UINavigationItem *item = ((ELG16WeakItem *)objc_getAssociatedObject(bar, &itemKey)).item;
    if (!item.searchController.active && !bar.showsCancelButton && state != 3)
        return 0;
    UIScrollView *content = nil;
    if (@available(iOS 15, *))
        content = [hostOf(bar).topViewController contentScrollViewForEdge:NSDirectionalRectEdgeTop];
    UIView *page = hostOf(bar).topViewController.viewIfLoaded;
    if (!content)
        content = (UIScrollView *)([page isKindOfClass:UITableView.class] ? page : G16Find(page, @"UITableView", 4));
    return [content isKindOfClass:UITableView.class] && ((UITableView *)content).style != UITableViewStylePlain ? 35 : 0;
}
static void installFloat(void) {
    placed = [NSHashTable weakObjectsHashTable];
    Class cls = UISearchBar.class;
    SEL height = NSSelectorFromString(@"_updateNavigationBarLayoutInsertDataForSearchBar:collapsibleScopeBar:forLayoutState:");
    Method m = class_getInstanceMethod(cls, height);
    if (!m || method_getNumberOfArguments(m) != 5)
        return;
    void (*update)(id, SEL, id, id, NSInteger) = (void *)method_getImplementation(m);
    class_replaceMethod(cls, height, imp_implementationWithBlock(^(UISearchBar *bar, id data, id scope, NSInteger state) {
                            update(bar, height, data, scope, state);
                            if (!floats(bar))
                                return;
                            for (NSString *key in @[ @"minimumHeight", @"preferredHeight" ])
                                @try {
                                    [data setValue:@(searchHeight(bar, state)) forKey:key];
                                } @catch (NSException *e) {
                                }
                        }), method_getTypeEncoding(m));

    SEL set = @selector(setSearchController:);
    m = class_getInstanceMethod(UINavigationItem.class, set);
    void (*assign)(id, SEL, id) = (void *)method_getImplementation(m);
    class_replaceMethod(UINavigationItem.class, set, imp_implementationWithBlock(^(UINavigationItem *item, UISearchController *controller) {
                            if (controller.searchBar) {
                                ELG16WeakItem *link = [ELG16WeakItem new];
                                link.item = item;
                                objc_setAssociatedObject(controller.searchBar, &itemKey, link, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                                [placed addObject:controller.searchBar];
                            }
                            assign(item, set, controller);
                        }), method_getTypeEncoding(m));

    SEL frame = @selector(setFrame:);
    m = class_getInstanceMethod(cls, frame);
    void (*move)(id, SEL, CGRect) = (void *)method_getImplementation(m);
    class_replaceMethod(cls, frame, imp_implementationWithBlock(^(UISearchBar *bar, CGRect rect) {
                            if (barAbove(bar) && floats(bar)) {
                                CGRect own = floatFrame(bar);
                                rect = CGRectIsNull(own) ? rect : own;
                            }
                            move(bar, frame, rect);
                        }), method_getTypeEncoding(m));

    // The field is far outside of the navigation bar that owns it.
    SEL hit = @selector(hitTest:withEvent:);
    m = class_getInstanceMethod(UINavigationBar.class, hit);
    UIView *(*test)(id, SEL, CGPoint, UIEvent *) = (void *)method_getImplementation(m);
    class_replaceMethod(UINavigationBar.class, hit, imp_implementationWithBlock(^UIView *(UINavigationBar *navigation, CGPoint point, UIEvent *event) {
                            UISearchBar *bar = navigation.topItem.searchController.searchBar;
                            if (bar && !bar.hidden && bar.alpha > .01 && barAbove(bar) == navigation && floats(bar)) {
                                UIView *found = [bar hitTest:[navigation convertPoint:point toView:bar] withEvent:event];
                                if (found && found != bar)
                                    return found;
                            }
                            return test(navigation, hit, point, event);
                        }), method_getTypeEncoding(m));

    [NSNotificationCenter.defaultCenter addObserverForName:UIKeyboardWillChangeFrameNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        CGRect end = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue], screen = UIScreen.mainScreen.bounds;
        keyboard = CGRectGetMinY(end) >= CGRectGetMaxY(screen) - 1 || end.size.height < 100 ? CGRectZero : end;
        NSTimeInterval time = [note.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
        NSUInteger curve = [note.userInfo[UIKeyboardAnimationCurveUserInfoKey] unsignedIntegerValue];
        for (UISearchBar *bar in placed.allObjects) {
            if (!bar.window || !barAbove(bar) || !floats(bar))
                continue;
            [UIView animateWithDuration:time delay:0 options:curve << 16 | UIViewAnimationOptionBeginFromCurrentState animations:^{
                [barAbove(bar) setNeedsLayout];
                [barAbove(bar) layoutIfNeeded];
                bar.frame = bar.frame; // the setter picks the right one
                [G16Find(bar, @"_UISearchBarSearchContainerView", 3) setNeedsLayout];
                [bar layoutIfNeeded];
            } completion:nil];
        }
    }];
}

static void containerLayout(UIView *container) {
    ELG16SearchState *state = objc_getAssociatedObject(container, &stateKey);
    UISearchTextField *field = nil;
    UIButton *cancel = nil;
    for (UIView *child in container.subviews) {
        if ([child isKindOfClass:UISearchTextField.class])
            field = (UISearchTextField *)child;
        else if (G16Is(child, @"UINavigationButton") && [child isKindOfClass:UIButton.class] && !child.hidden)
            cancel = (UIButton *)child;
    }
    UIView *v = container.superview;
    while (v && ![v isKindOfClass:UISearchBar.class])
        v = v.superview;
    UISearchBar *bar = (UISearchBar *)v;
    UIEdgeInsets safe = container.safeAreaInsets;
    CGRect bounds = UIEdgeInsetsInsetRect(container.bounds, UIEdgeInsetsMake(0, safe.left, 0, safe.right));
    CGFloat width = bounds.size.width, height = bounds.size.height;
    BOOL embedded = bar.searchBarStyle == UISearchBarStyleMinimal && width >= 240 && width < 320 &&
                    !bar.showsCancelButton && !field.tokens.count;
    BOOL canStyle =
        field && bar && !field.hidden && (width >= 320 || embedded) && width < 600 && height >= 44 &&
        height <= 88 && CGAffineTransformIsIdentity(field.transform) &&
        (!cancel || ((CGAffineTransformIsIdentity(cancel.transform) || state.cancel == cancel) && !cancel.currentImage)) &&
        ![bar searchFieldBackgroundImageForState:UIControlStateNormal] &&
        !UIContentSizeCategoryIsAccessibilityCategory(container.traitCollection.preferredContentSizeCategory);
    if (!canStyle || state.field != field || state.cancel != cancel) {
        removeCancel(state);
        if (!canStyle || state.field != field) {
            [state.loupe removeFromSuperview];
            G16Current(state.field).restingFill = nil;
            objc_setAssociatedObject(container, &stateKey, nil, OBJC_ASSOCIATION_ASSIGN);
            state = nil;
        }
    }
    if (!canStyle)
        return;
    if (!state) {
        state = [ELG16SearchState new];
        state.field = field;
        state.bar = bar;
        objc_setAssociatedObject(container, &stateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL rtl = bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL active = bar.showsCancelButton && cancel && cancel.currentTitle.length;
    BOOL low = barAbove(bar) && floats(bar);
    state.embedded = embedded || low;
    CGFloat inset = [bar convertPoint:CGPointZero toView:nil].x; // a bar inside other content
    CGFloat side = embedded || inset >= 8 ? 8 : G16_PHONE_SEARCH_MARGIN, size = low ? 48 : G16_PHONE_BUTTON;
    if (low)
        side = active || !CGRectIsEmpty(keyboard) ? 8 : (hostOf(bar).view.safeAreaInsets.bottom > 0 ? 28 : 16);
    CGFloat gap = container.traitCollection.verticalSizeClass == UIUserInterfaceSizeClassCompact
                      ? G16_SEARCH_CANCEL_COMPACT_GAP
                      : (low ? 12 : G16_SEARCH_CANCEL_GAP);
    CGRect rect = CGRectInset(bounds, side, (height - size) / 2);
    BOOL transition = state.fitted && state.active != active;
    state.fitted = YES;
    CGRect close =
        CGRectMake(rtl ? CGRectGetMinX(rect) : CGRectGetMaxX(rect) - size, CGRectGetMinY(rect), size, size);
    if (active) {
        rect.size.width -= size + gap;
        if (rtl)
            rect.origin.x += size + gap;
    }
    if (state.active != active && low) {
        // The buttons above leave or return with the next layout.
        __weak UINavigationBar *navigation = barAbove(bar);
        dispatch_async(dispatch_get_main_queue(), ^{ [navigation setNeedsLayout]; });
    }
    state.active = active;
    if (!CGRectEqualToRect(field.frame, rect))
        field.frame = rect;
    searchField(field);
    if (!active) {
        removeCancel(state);
        return;
    }
    state.cancel = cancel;
    CGPoint middle = CGPointMake(CGRectGetMidX(close), CGRectGetMidY(close));
    if (!CGPointEqualToPoint(cancel.center, middle) || !CGSizeEqualToSize(cancel.bounds.size, close.size)) {
        cancel.bounds = (CGRect){CGPointZero, close.size}; // it may be moving
        cancel.center = middle;
    }
    ELG16Glass *plate = G16Place(cancel, G16Regular, cancel.bounds, size / 2);
    if (!plate)
        return;
    if (!state.mark || state.mark.title != cancel.titleLabel) {
        G16RestoreBackground(state.mark.title);
        [state.mark removeFromSuperview];
        state.mark = [[ELG16CloseMark alloc] initWithFrame:cancel.bounds];
        state.mark.title = cancel.titleLabel;

        [cancel addSubview:state.mark];
    }
    if (!CGRectEqualToRect(state.mark.frame, cancel.bounds))
        state.mark.frame = cancel.bounds;
    G16HideBackground(cancel.titleLabel);
    // A hidden title can remove the automatic accessible name on older UIKit.
    // Preserve explicit app labels, including changes made while searching.
    if (!cancel.accessibilityLabel.length ||
        (state.suppliedLabel && [cancel.accessibilityLabel isEqualToString:state.suppliedLabel])) {
        state.suppliedLabel = cancel.currentTitle;
        cancel.accessibilityLabel = state.suppliedLabel;
    }
    G16ObserveControl(cancel, plate);
    if (transition)
        focus(state.mark, cancel);
}

// Move the glyphs and the actual insertion/caret rectangles together. Leave
// tokenized fields alone because their text position depends on token widths.
static void fieldRect(SEL selector) {
    Class cls = UISearchTextField.class;
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != 3)
        return;
    char type[160];
    method_getReturnType(method, type, sizeof type);
    if (strcmp(type, @encode(CGRect)))
        return;
    method_getArgumentType(method, 2, type, sizeof type);
    if (strcmp(type, @encode(CGRect)))
        return;
    IMP native = method_getImplementation(method);
    IMP hook = imp_implementationWithBlock(^CGRect(UISearchTextField *field, CGRect bounds) {
        CGRect rect = ((CGRect (*)(id, SEL, CGRect))native)(field, selector, bounds);
        if (!stateFor(field) || CGRectIsEmpty(rect) || bounds.size.width < 120 || field.tokens.count)
            return rect;
        BOOL rtl = field.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        if (selector == @selector(leftViewRectForBounds:) ||
            selector == @selector(clearButtonRectForBounds:)) {
            BOOL leading = selector == @selector(leftViewRectForBounds:);
            CGFloat inset = leading ? G16_PHONE_SEARCH_ICON_X : G16_PHONE_SEARCH_CLEAR_X;
            CGFloat center = (leading != rtl) ? CGRectGetMinX(bounds) + inset : CGRectGetMaxX(bounds) - inset;
            CGFloat scale = MAX(1, field.traitCollection.displayScale);
            rect.origin.x = round((center - rect.size.width / 2) * scale) / scale;
            rect.origin.y = floor((CGRectGetMidY(bounds) - rect.size.height / 2) * scale) / scale;
        } else {
            CGFloat shift = G16_PHONE_SEARCH_TEXT_X - (rtl ? CGRectGetMaxX(bounds) - CGRectGetMaxX(rect)
                                                           : CGRectGetMinX(rect) - CGRectGetMinX(bounds));
            if (shift > 0 && rect.size.width > shift + 50) {
                if (!rtl)
                    rect.origin.x += shift;
                rect.size.width -= shift;
            }
        }
        return rect;
    });
    class_replaceMethod(cls, selector, hook, method_getTypeEncoding(method));
}
void G16InstallSearch(void) {
    installFloat();
    fieldRect(@selector(textRectForBounds:));
    fieldRect(@selector(placeholderRectForBounds:));
    fieldRect(@selector(editingRectForBounds:));
    fieldRect(@selector(leftViewRectForBounds:));
    fieldRect(@selector(clearButtonRectForBounds:));
    G16HookLayout(@"UINavigationButton", ^(UIView *view) {
        ELG16SearchState *state = objc_getAssociatedObject(view.superview, &stateKey);
        if (state.cancel == view && state.mark && state.active)
            G16HideBackground(state.mark.title);
    });
    G16HookLayout(@"_UISearchBarSearchContainerView", ^(UIView *view) {
        containerLayout(view);
    });
    G16HookLayout(@"UISearchTextField", ^(UIView *view) {
        searchField((UISearchTextField *)view);
    });
}
