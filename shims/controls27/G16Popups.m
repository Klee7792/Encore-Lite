#import "G16.h"
#import "G16Hooks.h"
#import "G16ControlPalette.h"

void G16InstallMenuLayout(void);
void G16MenuHighlight(UICollectionViewCell *row);
void G16MenuTouch(UIView *list, UITouch *touch);

static void metric(Class c, NSString *name, CGFloat value) {
    SEL selector = NSSelectorFromString(name);
    Method m = class_getInstanceMethod(c, selector);
    if (!m || method_getNumberOfArguments(m) != 2 || method_getTypeEncoding(m)[0] != 'd')
        return;
    IMP implementation = imp_implementationWithBlock(^CGFloat(id object) {
        return value;
    });
    class_replaceMethod(c, selector, implementation, method_getTypeEncoding(m));
}
static void insets(Class c, NSString *name, NSDirectionalEdgeInsets value) {
    SEL selector = NSSelectorFromString(name);
    Method m = class_getInstanceMethod(c, selector);
    if (!m || method_getNumberOfArguments(m) != 2)
        return;
    char type[128];
    method_getReturnType(m, type, sizeof(type));
    if (strcmp(type, @encode(NSDirectionalEdgeInsets)))
        return;
    IMP implementation = imp_implementationWithBlock(^NSDirectionalEdgeInsets(id obj) {
        return value;
    });
    class_replaceMethod(c, selector, implementation, method_getTypeEncoding(m));
}
// On 16, large rows have their own constraint object. Adjust constants before
// UIKit measures the row, keeping submenus, checkmarks and controls native.
static void installMenuBaselines(void) {
    Class c = NSClassFromString(@"_UIContextMenuLargeCellLayout");
    SEL update = @selector(updateConstraints);
    Method m = class_getInstanceMethod(c, update);
    if (!m || method_getNumberOfArguments(m) != 2 || method_getTypeEncoding(m)[0] != 'v')
        return;
    IMP original = method_getImplementation(m);
    IMP replacement = imp_implementationWithBlock(^(id layout) {
        ((void (*)(id, SEL))original)(layout, update);
        UIView *cell = G16Ivar(layout, "_contentView");
        UIView *labels = G16Ivar(cell, "_labelStackView");
        UILabel *subtitle = (UILabel *)G16Ivar(cell, "_subtitleLabel");
        if (!labels || G16Ivar(cell, "_securePasteButtonSlotView") ||
            UIContentSizeCategoryIsAccessibilityCategory(cell.traitCollection.preferredContentSizeCategory))
            return;
        for (NSLayoutConstraint *constraint in cell.constraints) {
            if (constraint.firstItem != labels || constraint.secondItem != cell || constraint.multiplier != 1)
                continue;
            if (constraint.firstAttribute == NSLayoutAttributeFirstBaseline &&
                constraint.secondAttribute == NSLayoutAttributeTop)
                constraint.constant = G16_MENU_FIRST_BASELINE;
            if (constraint.firstAttribute == NSLayoutAttributeLastBaseline &&
                constraint.secondAttribute == NSLayoutAttributeBottom)
                constraint.constant =
                    -(subtitle && !subtitle.hidden && subtitle.text.length ? G16_MENU_SUBTITLE_BOTTOM
                                                                           : G16_MENU_LAST_BASELINE);
        }
    });
    class_replaceMethod(c, update, replacement, method_getTypeEncoding(m));
}

@interface UIView (G16MenuElement)
- (UIMenuElement *)elementAtIndexPath:(NSIndexPath *)indexPath;
@end
// A vibrant foreground can be fully transparent once the stock effect is
// replaced. Resolve system ink from the element without retaining the action.
static char inkKey;
static void menuInk(UIView *cell, UILabel *title, UIView *image) {
    UIView *row = cell.superview;
    while (row && ![row isKindOfClass:UICollectionViewCell.class])
        row = row.superview;
    UIView *host = row.superview;
    while (host && !G16Is(host, @"_UIContextMenuListView"))
        host = host.superview;
    if (![host respondsToSelector:@selector(elementAtIndexPath:)])
        return;
    UICollectionView *collection = (UICollectionView *)G16Ivar(host, "_collectionView");
    if (![collection isKindOfClass:UICollectionView.class])
        return;
    NSIndexPath *path = [collection indexPathForCell:(UICollectionViewCell *)row];
    if (!path || path.section >= collection.numberOfSections ||
        path.item >= [collection numberOfItemsInSection:path.section])
        return;
    UIMenuElement *item = [host elementAtIndexPath:path];
    if (![item isKindOfClass:UIAction.class] && ![item isKindOfClass:UICommand.class])
        return;
    UIMenuElementAttributes attrs = [(UIAction *)item attributes];
    BOOL disabled = (attrs & UIMenuElementAttributesDisabled) != 0;
    BOOL destructive = (attrs & UIMenuElementAttributesDestructive) != 0;
    UIColor *ink = disabled      ? UIColor.tertiaryLabelColor
                   : destructive ? UIColor.systemRedColor
                                 : UIColor.labelColor;
    ink = [ink resolvedColorWithTraitCollection:host.traitCollection];
    UIColor *current = [title.textColor resolvedColorWithTraitCollection:cell.traitCollection];
    CGFloat white = 0, alpha = 0;
    BOOL neutral = [current getWhite:&white alpha:&alpha] && (white < 0.01 || white > 0.99);
    if (disabled || destructive || neutral || !current || CGColorGetAlpha(current.CGColor) < 0.01 ||
        [title.textColor isEqual:UIColor.labelColor] || objc_getAssociatedObject(title, &inkKey)) {
        objc_setAssociatedObject(title, &inkKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (![title.textColor isEqual:ink])
            title.textColor = ink;
        if (![image.tintColor isEqual:ink])
            image.tintColor = ink;
        G16GlassInk(title, destructive);
        G16GlassInk(image, destructive);
    }
}

static char slotKey;
static void releaseSlot(UIView *cell) {
    NSLayoutConstraint *slot = objc_getAssociatedObject(cell, &slotKey);
    if (slot) {
        slot.active = NO;
        objc_setAssociatedObject(cell, &slotKey, nil, OBJC_ASSOCIATION_ASSIGN);
    }
}
// All rows of a menu line up. One checked row indents every other one.
static BOOL checked(UIView *cell, BOOL own) {
    static char checkedKey;
    UIView *list = cell.superview;
    while (list && ![list isKindOfClass:UICollectionView.class])
        list = list.superview;
    if (!list)
        return own;
    if (own && !objc_getAssociatedObject(list, &checkedKey)) {
        objc_setAssociatedObject(list, &checkedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        for (UICollectionViewCell *row in ((UICollectionView *)list).visibleCells)
            for (UIView *view in @[ row, row.contentView, row.contentView.subviews.firstObject ?: row ])
                [view setNeedsLayout];
    }
    return objc_getAssociatedObject(list, &checkedKey) != nil;
}
static void menuContent(UIView *cell) {
    UIView *labels = G16Ivar(cell, "_labelStackView");
    UIView *image = G16Ivar(cell, "_iconImageView");
    UIView *decoration = G16Ivar(cell, "_decorationImageView");
    UIView *accessory = G16Ivar(cell, "_accessoryButton");
    UILabel *title = (UILabel *)G16Ivar(cell, "_titleLabel");
    if ([title isKindOfClass:UILabel.class])
        menuInk(cell, title, image);
    Class layoutClass = NSClassFromString(@"_UIContextMenuLargeCellLayout");
    Ivar ivar = class_getInstanceVariable(cell.class, "_layout");
    if (labels.superview != cell || ![title isKindOfClass:UILabel.class] ||
        ![title isDescendantOfView:labels] || cell.bounds.size.width < 152 || cell.bounds.size.height < 36 ||
        !CGAffineTransformIsIdentity(labels.transform) ||
        UIContentSizeCategoryIsAccessibilityCategory(cell.traitCollection.preferredContentSizeCategory) ||
        G16Ivar(cell, "_securePasteButtonSlotView") || (accessory && !accessory.hidden) || !ivar ||
        ivar_getTypeEncoding(ivar)[0] != '@' || ![object_getIvar(cell, ivar) isKindOfClass:layoutClass]) {
        releaseSlot(cell);
        return;
    }
    BOOL rtl = cell.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL icon = image && image.superview == cell && !image.hidden && !CGRectIsEmpty(image.bounds);
    BOOL check =
        decoration && decoration.superview == cell && !decoration.hidden && !CGRectIsEmpty(decoration.bounds);
    CGFloat width = cell.bounds.size.width, height = cell.bounds.size.height;
    // A submenu points to the trailing edge now. Only a state mark leads its row.
    BOOL submenu = check && [decoration isKindOfClass:UIImageView.class] &&
                   [((UIImageView *)decoration).image.description containsString:@"chevron"];
    CGFloat leading = G16_MENU_PADDING;
    if (checked(cell, check && !submenu))
        leading += G16_MENU_INDENT;
    CGFloat center = leading + G16_MENU_ICON_BOX / 2 + G16_MENU_ICON_OFFSET;
    if (icon)
        leading += G16_MENU_ICON_BOX + G16_MENU_ICON_OFFSET + G16_MENU_SPACING;
    CGFloat trailing = G16_MENU_PADDING + (submenu ? 15 : 0);
    CGFloat w = width - leading - trailing;
    if (w < 60) {
        releaseSlot(cell);
        return;
    }
    CGFloat x = rtl ? trailing : leading;
    UILabel *subtitle = (UILabel *)G16Ivar(cell, "_subtitleLabel");
    CGFloat last = subtitle && !subtitle.hidden ? G16_MENU_SUBTITLE_BOTTOM : G16_MENU_LAST_BASELINE;
    CGFloat linesHeight = [title sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height;
    if (subtitle && !subtitle.hidden && subtitle.text.length)
        linesHeight += [subtitle sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height;
    if (linesHeight > height || linesHeight <= 0) {
        releaseSlot(cell);
        return;
    }
    CGFloat labelHeight = MIN(MAX(linesHeight, labels.bounds.size.height), height);
    CGFloat y = (height - G16_MENU_FIRST_BASELINE - last) / 2 + G16_MENU_FIRST_BASELINE - title.font.ascender;
    CGFloat scale = MAX(1, cell.traitCollection.displayScale);
    y = round(y * scale) / scale;
    if (labelHeight > title.font.lineHeight + 2)
        y = (height - labelHeight) / 2;
    CGRect target = CGRectMake(x, G16Clamp(y, 0, height - labelHeight), w, labelHeight);
    if (!CGRectEqualToRect(labels.frame, target))
        labels.frame = target;
    BOOL single = title.superview == labels && (!subtitle || subtitle.hidden || !subtitle.text.length);
    BOOL fit = single && cell.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
               [labels isKindOfClass:UIStackView.class] &&
               ((UIStackView *)labels).arrangedSubviews.count == 1;
    NSLayoutConstraint *slot = objc_getAssociatedObject(cell, &slotKey);
    if (slot && (!fit || slot.firstItem != labels)) {
        releaseSlot(cell);
        slot = nil;
    }
    if (single) {
        if (fit) {
            // The old stack measures itself at its intrinsic width. Give
            // the layout engine the same available width as the new row.
            BOOL changed = !slot || slot.constant != w;
            if (!slot) {
                slot = [labels.widthAnchor constraintEqualToConstant:w];
                slot.priority = UILayoutPriorityDefaultHigh + 1;
                objc_setAssociatedObject(cell, &slotKey, slot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                slot.active = YES;
            } else if (slot.constant != w) {
                slot.constant = w;
            }
            if (changed) {
                __weak UIView *weak = cell;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [weak setNeedsLayout];
                });
            }
        }
        CGFloat h = MIN(labelHeight, ceil(linesHeight));
        CGRect text = CGRectMake(0, (labelHeight - h) * 0.5, w, h);
        if (!CGRectEqualToRect(text, title.frame))
            title.frame = text;
    }
    if (icon) {
        CGPoint p = CGPointMake(rtl ? width - center : center, height / 2);
        if (!CGPointEqualToPoint(image.center, p))
            image.center = p;
        UIView *emphasized = G16Ivar(cell, "_emphasizediconImageView");
        if (emphasized.superview == cell)
            emphasized.center = p;
    }
    if (check) {
        CGFloat d = submenu ? width - 31 : 27.5;
        decoration.center = CGPointMake(rtl ? width - d : d, height / 2);
    }
}

static void actionMetrics(Class c, CGFloat height) {
    SEL selector = NSSelectorFromString(@"minimumActionContentSize");
    Method method = class_getInstanceMethod(c, selector);
    if (!method || method_getNumberOfArguments(method) != 2)
        return;
    char encoding[128];
    method_getReturnType(method, encoding, sizeof encoding);
    if (strcmp(encoding, @encode(CGSize)))
        return;
    IMP original = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^CGSize(id style) {
        CGSize size = ((CGSize (*)(id, SEL))original)(style, selector);
        if (!UIContentSizeCategoryIsAccessibilityCategory(
                UIApplication.sharedApplication.preferredContentSizeCategory))
            size.height = height;
        return size;
    });
    class_replaceMethod(c, selector, replacement, method_getTypeEncoding(method));
}
// Set the space before UIKit calculates the scroll view's fitting height. In
// iOS 16 a separator is itself an arranged subview, so include its thickness.
@interface UIView (G16Sequence)
- (id)_visualStyle;
- (UIAlertController *)alertController;
- (id)visualStyle;
@end
@interface NSObject (G16ActionStyle)
- (id)concreteVisualStyle;

@end
// On a phone the 24C64 presentation of an unanchored action sheet uses
// a single vertical alert group. Ask UIKit 16 to build that hierarchy in
// its own style resolver. Do not replace the controller, its public style,
// action targets, or dismissal callbacks.
static char resolvingStyleKey, phoneStyleKey, anchoredKey;
static NSMapTable<UIAlertController *, UIPopoverPresentationController *> *phonePopovers;
static BOOL centeredAlert(UIAlertController *owner) {
    if ([objc_getAssociatedObject(owner, &anchoredKey) boolValue])
        return YES;
    SEL resolved = NSSelectorFromString(@"_resolvedStyle");
    Method method = class_getInstanceMethod(owner.class, resolved);
    if (method && method_getNumberOfArguments(method) == 2 && method_getTypeEncoding(method)[0] == 'q')
        return ((NSInteger (*)(id, SEL))[owner methodForSelector:resolved])(owner, resolved) ==
               UIAlertControllerStyleAlert;
    return owner.preferredStyle == UIAlertControllerStyleAlert;
}
static void phoneSheetStyle(void) {
    Class cls = UIAlertController.class;
    SEL evaluate = NSSelectorFromString(@"_reevaluateResolvedStyle"), style = @selector(preferredStyle);
    Method eval = class_getInstanceMethod(cls, evaluate), get = class_getInstanceMethod(cls, style);
    if (!eval || !get || method_getNumberOfArguments(eval) != 2 || method_getNumberOfArguments(get) != 2 ||
        method_getTypeEncoding(eval)[0] != 'v' || method_getTypeEncoding(get)[0] != 'q')
        return;
    IMP originalEval = method_getImplementation(eval), originalGet = method_getImplementation(get);
    IMP getter = imp_implementationWithBlock(^NSInteger(UIAlertController *c) {
        NSInteger requested = ((NSInteger (*)(id, SEL))originalGet)(c, style);
        if (requested == UIAlertControllerStyleActionSheet && objc_getAssociatedObject(c, &resolvingStyleKey))
            return UIAlertControllerStyleAlert;
        return requested;
    });
    IMP resolver = imp_implementationWithBlock(^(UIAlertController *c) {
        BOOL phone =
            [objc_getAssociatedObject(c, &phoneStyleKey) boolValue] &&
            c.preferredStyle == UIAlertControllerStyleActionSheet &&
            !UIContentSizeCategoryIsAccessibilityCategory(c.traitCollection.preferredContentSizeCategory);
        if (!phone || objc_getAssociatedObject(c, &resolvingStyleKey)) {
            ((void (*)(id, SEL))originalEval)(c, evaluate);
            return;
        }
        objc_setAssociatedObject(c, &resolvingStyleKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        @try {
            ((void (*)(id, SEL))originalEval)(c, evaluate);
        } @finally {
            objc_setAssociatedObject(c, &resolvingStyleKey, nil, OBJC_ASSOCIATION_ASSIGN);
        }
    });
    class_replaceMethod(cls, style, getter, method_getTypeEncoding(get));
    class_replaceMethod(cls, evaluate, resolver, method_getTypeEncoding(eval));
    // Wait until presentation to distinguish a real popover source from
    // an unanchored sheet. Apps may assign the source after adding actions.
    SEL modal = NSSelectorFromString(@"_modalPresentationStyleForResolvedStyle");
    Method mode = class_getInstanceMethod(cls, modal);
    if (mode && method_getNumberOfArguments(mode) == 2 && method_getTypeEncoding(mode)[0] == 'q') {
        IMP prior = method_getImplementation(mode);
        IMP resolve = imp_implementationWithBlock(^NSInteger(UIAlertController *c) {
            NSInteger value = ((NSInteger (*)(id, SEL))prior)(c, modal);
            if ([c isMemberOfClass:cls] &&
                UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
                c.preferredStyle == UIAlertControllerStyleActionSheet &&
                !objc_getAssociatedObject(c, &phoneStyleKey) &&
                !UIContentSizeCategoryIsAccessibilityCategory(c.traitCollection.preferredContentSizeCategory))
                return UIModalPresentationPopover;
            if ([objc_getAssociatedObject(c, &anchoredKey) boolValue])
                return UIModalPresentationPopover;
            return value;
        });
        class_replaceMethod(cls, modal, resolve, method_getTypeEncoding(mode));
    }
    // UIKit 16 returns its alert-specific presentation controller even
    // when the requested modal style is popover on a phone. For a real
    // popover, ask UIViewController for its ordinary presentation object.
    SEL factory = NSSelectorFromString(
        @"_presentationControllerForPresentedController:presentingController:sourceController:");
    Method fm = class_getInstanceMethod(cls, factory),
           um = class_getInstanceMethod(UIViewController.class, factory);
    if (fm && um && method_getNumberOfArguments(fm) == 5 && method_getTypeEncoding(fm)[0] == '@' &&
        !strcmp(method_getTypeEncoding(fm), method_getTypeEncoding(um))) {
        IMP oldFactory = method_getImplementation(fm);
        IMP make = imp_implementationWithBlock(^id(UIAlertController *alert, id shown, id parent, id source) {
            BOOL popover = [alert isMemberOfClass:cls] &&
                           alert.modalPresentationStyle == UIModalPresentationPopover &&
                           alert.preferredStyle == UIAlertControllerStyleActionSheet &&
                           UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone;
            if (popover && ![objc_getAssociatedObject(alert, &phoneStyleKey) boolValue]) {
                UIPopoverPresentationController *pc =
                    [[UIPopoverPresentationController alloc] initWithPresentedViewController:shown
                                                                    presentingViewController:parent];
                pc.popoverLayoutMargins = UIEdgeInsetsMake(8, 8, 8, 8);
                if (!phonePopovers)
                    phonePopovers = [NSMapTable weakToWeakObjectsMapTable];
                [phonePopovers setObject:pc forKey:alert];
                return pc;
            }
            return ((id (*)(id, SEL, id, id, id))oldFactory)(alert, factory, shown, parent, source);
        });
        class_replaceMethod(cls, factory, make, method_getTypeEncoding(fm));
    }
    SEL show = @selector(presentViewController:animated:completion:);
    Class base = UIViewController.class;
    Method pm = class_getInstanceMethod(base, show);
    IMP old = method_getImplementation(pm);
    IMP present = imp_implementationWithBlock(^(UIViewController *vc, UIViewController *next, BOOL animated,
                                                void (^completion)(void)) {
        if ([next isMemberOfClass:cls] &&
            UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
            ((UIAlertController *)next).preferredStyle == UIAlertControllerStyleActionSheet &&
            !UIContentSizeCategoryIsAccessibilityCategory(vc.traitCollection.preferredContentSizeCategory)) {
            UIPopoverPresentationController *popover = [phonePopovers objectForKey:(id)next];
            BOOL anchored = popover.sourceView || popover.barButtonItem;
            objc_setAssociatedObject(next, &anchoredKey, @(anchored), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(next, &phoneStyleKey, @(!anchored), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (popover && !anchored) {
                SEL reset = NSSelectorFromString(@"_setPresentationController:");
                Method rm = class_getInstanceMethod(cls, reset);
                if (rm && method_getNumberOfArguments(rm) == 3 && method_getTypeEncoding(rm)[0] == 'v' &&
                    !next.presentingViewController)
                    ((void (*)(id, SEL, id))[next methodForSelector:reset])(next, reset, nil);
                [phonePopovers removeObjectForKey:(id)next];
            }
            ((void (*)(id, SEL))[next methodForSelector:evaluate])(next, evaluate);
        }
        ((void (*)(id, SEL, id, BOOL, id))old)(vc, show, next, animated, completion);
    });
    class_replaceMethod(base, show, present, method_getTypeEncoding(pm));
    Class pop = UIPopoverPresentationController.class;
    SEL adapt = @selector(adaptivePresentationStyleForTraitCollection:);
    Method am = class_getInstanceMethod(pop, adapt);
    if (am && method_getNumberOfArguments(am) == 3 && method_getTypeEncoding(am)[0] == 'q') {
        IMP prior = method_getImplementation(am);
        IMP hook = imp_implementationWithBlock(
            ^NSInteger(UIPopoverPresentationController *pc, UITraitCollection *traits) {
                if ([objc_getAssociatedObject(pc.presentedViewController, &anchoredKey) boolValue] &&
                    (pc.sourceView.window || pc.barButtonItem) &&
                    traits.verticalSizeClass == UIUserInterfaceSizeClassRegular)
                    return UIModalPresentationNone;
                return ((NSInteger (*)(id, SEL, id))prior)(pc, adapt, traits);
            });
        class_replaceMethod(pop, adapt, hook, method_getTypeEncoding(am));
    }
}
static void sequenceSpacing(void) {
    Class c = NSClassFromString(@"_UIInterfaceActionSeparatableSequenceView");
    SEL rebuild = NSSelectorFromString(@"_reloadStackViewArrangement");
    Method m = class_getInstanceMethod(c, rebuild);
    if (!m || method_getNumberOfArguments(m) != 2 || method_getTypeEncoding(m)[0] != 'v')
        return;
    IMP original = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^(UIView *v) {
        ((void (*)(id, SEL))original)(v, rebuild);
        UIStackView *stack = (UIStackView *)G16Ivar(v, "_stackView");
        if (![stack isKindOfClass:UIStackView.class] || ![v respondsToSelector:@selector(visualStyle)])
            return;
        id style = [v visualStyle];
        if (![style respondsToSelector:@selector(concreteVisualStyle)])
            return;
        BOOL isAlert = [[style concreteVisualStyle]
            isKindOfClass:NSClassFromString(@"UIInterfaceActionConcreteVisualStyle_iOSAlert")];
        UIView *group = v.superview;
        while (group && !G16Is(group, @"_UIAlertControllerInterfaceActionGroupView"))
            group = group.superview;
        UIAlertController *owner =
            [group respondsToSelector:@selector(alertController)] ? [group alertController] : nil;
        if (!owner) {
            for (UIView *part in stack.arrangedSubviews) {
                UIView *action = G16Find(part, @"_UIAlertControllerActionView", 2);
                if ([action respondsToSelector:@selector(alertController)])
                    owner = [action alertController];
                if (owner)
                    break;
            }
        }
        if (!isAlert && ![objc_getAssociatedObject(owner, &anchoredKey) boolValue])
            return;
        if (owner && centeredAlert(owner) &&
            !UIContentSizeCategoryIsAccessibilityCategory(v.traitCollection.preferredContentSizeCategory)) {
            CGFloat p = G16_ALERT_SEQUENCE_INSET;
            stack.insetsLayoutMarginsFromSafeArea = NO;
            stack.layoutMargins = UIEdgeInsetsMake(p, p, p, p);
            stack.layoutMarginsRelativeArrangement = YES;
        }
        CGFloat hairline = 1 / MAX(1, v.traitCollection.displayScale);
        for (UIView *child in stack.arrangedSubviews) {
            if (G16Is(child, @"_UIInterfaceActionVibrantSeparatorView") ||
                G16Is(child, @"_UIInterfaceActionBlendingSeparatorView")) {
                child.alpha = 0;
                for (NSLayoutConstraint *constraint in child.constraints)
                    if (constraint.firstItem == child && !constraint.secondItem &&
                        constraint.firstAttribute == (stack.axis == UILayoutConstraintAxisVertical
                                                          ? NSLayoutAttributeHeight
                                                          : NSLayoutAttributeWidth) &&
                        constraint.constant >= 0 && constraint.constant <= 2)
                        hairline = constraint.constant;
                [stack setCustomSpacing:G16_ALERT_ACTION_SPACING - hairline afterView:child];
            }
        }
    });
    class_replaceMethod(c, rebuild, hook, method_getTypeEncoding(m));
}

// Retain the iOS 16 action stack, its fitting logic and the original buttons.
// Changes to spacing and type must be in place before UIKit measures the text.
// The view of an alert: iOS 15 has one class for all devices.
static NSString *alertView(void) {
    return NSClassFromString(@"_UIAlertControllerPhoneTVMacView") ? @"_UIAlertControllerPhoneTVMacView" : @"_UIAlertControllerView";
}
@interface NSObject (G16AlertDescriptor)
- (id)descriptor;
- (NSInteger)numberOfActions;
- (BOOL)hasTitle;
- (BOOL)hasMessage;
- (BOOL)hasTextfields;
- (BOOL)hasContentViewController;
- (UITraitCollection *)traitCollection;
- (UIFont *)titleLabelFont;
- (UIFont *)messageLabelFont;
@end
static BOOL ordinaryAlert(id style) {
    if (![style respondsToSelector:@selector(descriptor)] ||
        ![style respondsToSelector:@selector(traitCollection)])
        return NO;
    id d = [style descriptor];
    if (![d respondsToSelector:@selector(numberOfActions)] || ![d respondsToSelector:@selector(hasTitle)] ||
        ![d respondsToSelector:@selector(hasMessage)] ||
        ![d respondsToSelector:@selector(hasContentViewController)] || [d hasContentViewController])
        return NO;
    return !UIContentSizeCategoryIsAccessibilityCategory(
        [style traitCollection].preferredContentSizeCategory);
}
static void alertValue(Class cls, NSString *name, CGFloat (^value)(id, CGFloat)) {
    SEL key = NSSelectorFromString(name);
    Method m = class_getInstanceMethod(cls, key);
    if (!m || method_getNumberOfArguments(m) != 2 || method_getTypeEncoding(m)[0] != 'd')
        return;
    IMP original = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^CGFloat(id style) {
        CGFloat before = ((CGFloat (*)(id, SEL))original)(style, key);
        return ordinaryAlert(style) ? value(style, before) : before;
    });
    class_replaceMethod(cls, key, hook, method_getTypeEncoding(m));
}
static void alertTransition(Class c, CGFloat duration) {
    SEL key = NSSelectorFromString(@"transitionDurationForPresentation:ofAlertController:");
    Method m = class_getInstanceMethod(c, key);
    if (!m || method_getNumberOfArguments(m) != 4 || method_getTypeEncoding(m)[0] != 'd')
        return;
    char arg[32];
    method_getArgumentType(m, 2, arg, sizeof arg);
    if (strcmp(arg, @encode(BOOL)))
        return;
    method_getArgumentType(m, 3, arg, sizeof arg);
    if (arg[0] != '@')
        return;
    IMP original = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^CGFloat(id style, BOOL showing, UIAlertController *alert) {
        CGFloat old = ((CGFloat (*)(id, SEL, BOOL, id))original)(style, key, showing, alert);
        return old > 0 && G16CanMove() ? duration : old;
    });
    class_replaceMethod(c, key, hook, method_getTypeEncoding(m));
}
static UIFont *sheetLabelFont(id style, BOOL title, BOOL baseline) {
    id descriptor = [style descriptor];
    UIFontTextStyle text = title ? ([descriptor hasMessage] ? UIFontTextStyleHeadline : UIFontTextStyleBody)
                                 : ([descriptor hasTitle] ? UIFontTextStyleSubheadline : UIFontTextStyleBody);
    UITraitCollection *traits = [style traitCollection];
    UIContentSizeCategory size = traits.preferredContentSizeCategory;
    if (baseline || !size ||
        UIContentSizeCategoryCompareToCategory(size, UIContentSizeCategoryLarge) == NSOrderedAscending)
        traits = [UITraitCollection traitCollectionWithTraitsFromCollections:@[
            traits ?: UITraitCollection.currentTraitCollection,
            [UITraitCollection traitCollectionWithPreferredContentSizeCategory:UIContentSizeCategoryLarge]
        ]];
    return [UIFont preferredFontForTextStyle:text compatibleWithTraitCollection:traits];
}

static void actionSheetLayout(Class sheet) {
    for (NSString *name in @[ @"titleLabelFont", @"messageLabelFont" ]) {
        SEL key = NSSelectorFromString(name);
        Method m = class_getInstanceMethod(sheet, key);
        if (!m || method_getNumberOfArguments(m) != 2 || method_getTypeEncoding(m)[0] != '@')
            continue;
        BOOL title = [name isEqual:@"titleLabelFont"];
        IMP native = method_getImplementation(m);
        IMP hook = imp_implementationWithBlock(^UIFont *(id style) {
            if (!ordinaryAlert(style) || [style class] != sheet)
                return ((id (*)(id, SEL))native)(style, key);
            return sheetLabelFont(style, title, NO);
        });
        class_replaceMethod(sheet, key, hook, method_getTypeEncoding(m));
    }
    alertValue(sheet, @"maximumWidth", ^CGFloat(id style, CGFloat old) {
        return
            [style class] == sheet && [style traitCollection].userInterfaceIdiom == UIUserInterfaceIdiomPhone
                ? G16_SHEET_MAX_WIDTH
                : old;
    });
    for (NSString *name in
         @[ @"marginAboveTitleLabelFirstBaseline", @"marginAboveMessageLabelFirstBaseline" ]) {
        BOOL title = [name isEqual:@"marginAboveTitleLabelFirstBaseline"];
        alertValue(sheet, name, ^CGFloat(id style, CGFloat old) {
            if ([style class] != sheet)
                return old;
            BOOL hasTitle = [[style descriptor] hasTitle];
            CGFloat offset = title || !hasTitle ? G16_SHEET_TITLE_OFFSET : G16_SHEET_MESSAGE_OFFSET;
            return sheetLabelFont(style, title && hasTitle, YES).lineHeight + offset;
        });
    }
    for (NSString *name in @[
             @"marginBelowTitleLabelLastBaseline", @"marginBelowMessageLabelLastBaseline",
             @"marginBelowLastLabelLastBaseline"
         ]) {
        alertValue(sheet, name, ^CGFloat(id style, CGFloat old) {
            if ([style class] != sheet)
                return old;
            id d = [style descriptor];
            BOOL gap = [name isEqual:@"marginBelowLastLabelLastBaseline"]
                           ? [d hasMessage] || [d hasTitle]
                           : [name isEqual:@"marginBelowMessageLabelLastBaseline"] && [d hasTitle];
            return gap ? G16_SHEET_HEADER_GAP : G16_SHEET_TITLE_BOTTOM;
        });
    }
    SEL key = NSSelectorFromString(@"contentInsetsForContainerView:");
    Method m = class_getInstanceMethod(sheet, key);
    if (!m || method_getNumberOfArguments(m) != 3)
        return;
    char type[96];
    method_getReturnType(m, type, sizeof type);
    if (strcmp(type, @encode(UIEdgeInsets)))
        return;
    method_getArgumentType(m, 2, type, sizeof type);
    if (type[0] != '@')
        return;
    IMP native = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^UIEdgeInsets(id style, UIView *container) {
        UIEdgeInsets insets = ((UIEdgeInsets (*)(id, SEL, id))native)(style, key, container);
        if (![container isKindOfClass:UIView.class] || [style class] != sheet || !ordinaryAlert(style) ||
            container.bounds.size.width < 2 * G16_SHEET_INSET + G16_SHEET_MAX_WIDTH)
            return insets;
        // Both frameworks use max(safe, standard) for a full phone window
        // and add the standard inset to the safe area in nested containers.
        BOOL full = container.window &&
                    CGSizeEqualToSize(container.bounds.size, container.window.bounds.size) &&
                    container.traitCollection.userInterfaceIdiom != UIUserInterfaceIdiomCarPlay;
        CGFloat delta = G16_SHEET_INSET - G16_SHEET_LEGACY_INSET;
        CGFloat *values[] = {&insets.top, &insets.left, &insets.bottom, &insets.right};
        for (int i = 0; i < 4; i++)
            *values[i] = full ? MAX(*values[i], G16_SHEET_INSET) : *values[i] + delta;
        return insets;
    });
    class_replaceMethod(sheet, key, hook, method_getTypeEncoding(m));
}

static void alertLayout(Class alert) {
    SEL directions = NSSelectorFromString(@"permittedActionLayoutDirection");
    Method m = class_getInstanceMethod(alert, directions);
    if (m && method_getNumberOfArguments(m) == 2 && method_getTypeEncoding(m)[0] == 'q') {
        IMP original = method_getImplementation(m);
        IMP hook = imp_implementationWithBlock(^NSInteger(id style) {
            NSInteger mask = ((NSInteger (*)(id, SEL))original)(style, directions);
            if (!ordinaryAlert(style))
                return mask;
            // 24B156 permits both axes for a pair. UIKit decides if the titles fit.
            return [[style descriptor] numberOfActions] == 2 ? 3 : mask;
        });
        class_replaceMethod(alert, directions, hook, method_getTypeEncoding(m));
    }
    SEL message = NSSelectorFromString(@"messageLabelFont");
    m = class_getInstanceMethod(alert, message);
    if (m && method_getNumberOfArguments(m) == 2 && method_getTypeEncoding(m)[0] == '@') {
        IMP original = method_getImplementation(m);
        IMP hook = imp_implementationWithBlock(^UIFont *(id style) {
            if (!ordinaryAlert(style))
                return ((id (*)(id, SEL))original)(style, message);
            return
                [UIFont preferredFontForTextStyle:[[style descriptor] hasTitle] ? UIFontTextStyleSubheadline
                                                                                : UIFontTextStyleBody
                    compatibleWithTraitCollection:[style traitCollection]];
        });
        class_replaceMethod(alert, message, hook, method_getTypeEncoding(m));
    }
    alertValue(alert, @"_marginAroundActionGroup", ^CGFloat(id s, CGFloat old) {
        return G16_ALERT_GROUP_MARGIN;
    });
    alertValue(alert, @"textFieldHorizontalMargin", ^CGFloat(id s, CGFloat old) {
        return G16_ALERT_TEXTFIELD_MARGIN;
    });
    alertValue(alert, @"marginAboveTitleLabelFirstBaseline", ^CGFloat(id s, CGFloat old) {
        if (![s respondsToSelector:@selector(titleLabelFont)] || ![[s descriptor] numberOfActions])
            return old;
        return G16_ALERT_TITLE_TOP + [s titleLabelFont].lineHeight;
    });
    alertValue(alert, @"marginAboveMessageLabelFirstBaseline", ^CGFloat(id s, CGFloat old) {
        if (![[s descriptor] hasTitle])
            return old;
        CGFloat scale = [s traitCollection].displayScale;
        return G16_ALERT_HEADER_GAP + [s messageLabelFont].lineHeight - (scale == 3 ? 1 / scale : 0);
    });
    for (NSString *key in @[
             @"marginBelowTitleLabelLastBaseline", @"marginBelowMessageLabelLastBaseline",
             @"marginBelowLastLabelLastBaseline"
         ])
        alertValue(alert, key, ^CGFloat(id s, CGFloat old) {
            // iOS 16 descriptors predate the optional text-field flag.
            id d = [s descriptor];
            if ([d respondsToSelector:@selector(hasTextfields)] && [d hasTextfields])
                return G16_ALERT_FIELD_GAP;
            CGFloat scale = [s traitCollection].displayScale;
            return [[s descriptor] numberOfActions] ? G16_ALERT_HEADER_GAP - (scale == 3 ? 1 / scale : 0)
                                                    : old;
        });
    Class view = NSClassFromString(alertView());
    SEL labelInset = NSSelectorFromString(@"_labelHorizontalInsets");
    m = class_getInstanceMethod(view, labelInset);
    if (m && method_getNumberOfArguments(m) == 2 && method_getTypeEncoding(m)[0] == 'd') {
        IMP original = method_getImplementation(m);
        IMP hook = imp_implementationWithBlock(^CGFloat(UIView *v) {
            id style = [v respondsToSelector:@selector(_visualStyle)] ? [v _visualStyle] : nil;
            UIAlertController *owner =
                [v respondsToSelector:@selector(alertController)] ? [v alertController] : nil;
            if (([style isKindOfClass:alert] && ordinaryAlert(style)) ||
                [objc_getAssociatedObject(owner, &anchoredKey) boolValue])
                return G16_ALERT_LABEL_INSET;
            return ((CGFloat (*)(id, SEL))original)(v, labelInset);
        });
        class_replaceMethod(view, labelInset, hook, method_getTypeEncoding(m));
    }
    alertValue(alert, @"_labelHorizontalInsets", ^CGFloat(id s, CGFloat old) {
        return G16_ALERT_LABEL_INSET;
    });
    Class group = NSClassFromString(@"_UIAlertControllerInterfaceActionGroupView");
    // The old popover inserts one physical separator pixel between
    // header and actions. The new design has only the stack insets.
    SEL separator = NSSelectorFromString(@"_shouldShowSeparatorAboveActionsSequenceView");
    Method line = class_getInstanceMethod(group, separator);
    if (line && method_getNumberOfArguments(line) == 2 && method_getTypeEncoding(line)[0] == 'B') {
        IMP original = method_getImplementation(line);
        IMP hook = imp_implementationWithBlock(^BOOL(UIView *v) {
            UIAlertController *owner =
                [v respondsToSelector:@selector(alertController)] ? [v alertController] : nil;
            if ([objc_getAssociatedObject(owner, &anchoredKey) boolValue])
                return NO;
            return ((BOOL (*)(id, SEL))original)(v, separator);
        });
        class_replaceMethod(group, separator, hook, method_getTypeEncoding(line));
    }
    metric(group, @"_topLevelItemsMargin", G16_ALERT_ITEMS_MARGIN);
    alertTransition(alert, G16_ALERT_DURATION);
    Class sheet = NSClassFromString(@"UIAlertControllerVisualStyleActionSheet");
    actionSheetLayout(sheet);
    alertTransition(sheet, G16_SHEET_DURATION);
    metric(sheet, @"_topItemsViewBottomMargin", G16_SHEET_HEADER_GAP);
}

static void popupMetrics(void) {
    sequenceSpacing();
    Class alert = NSClassFromString(@"UIAlertControllerVisualStyleAlert");
    alertLayout(alert);
    // Leave the system's accessibility widths and container constraints intact.
    SEL width = NSSelectorFromString(@"maximumWidth");
    Method m = class_getInstanceMethod(alert, width);
    if (m && method_getNumberOfArguments(m) == 2 && method_getTypeEncoding(m)[0] == 'd') {
        IMP original = method_getImplementation(m);
        IMP replacement = imp_implementationWithBlock(^CGFloat(id style) {
            CGFloat value = ((CGFloat (*)(id, SEL))original)(style, width);
            if (value <= 0 || value > G16_ALERT_MAX_WIDTH ||
                UIContentSizeCategoryIsAccessibilityCategory(
                    UIApplication.sharedApplication.preferredContentSizeCategory))
                return value;
            return MIN(G16_ALERT_MAX_WIDTH,
                       MAX(value, UIScreen.mainScreen.bounds.size.width - 2 * G16_ALERT_SEQUENCE_INSET));
        });
        class_replaceMethod(alert, width, replacement, method_getTypeEncoding(m));
    }
    metric(alert, @"_topItemsViewBottomMargin", G16_ALERT_HEADER_GAP);
    metric(NSClassFromString(@"UIAlertControllerVisualStyleActionSheet"),
           @"_spacingBetweenDismissButtonAndContent", G16_SHEET_DISMISS_GAP);
    for (NSString *name in @[
             @"UIInterfaceActionConcreteVisualStyle_iOSAlert",
             @"UIInterfaceActionConcreteVisualStyle_iOSSheet"
         ]) {
        Class c = NSClassFromString(name);
        if (!c)
            continue;
        BOOL sheet = [name hasSuffix:@"Sheet"];
        actionMetrics(c, sheet ? G16_SHEET_ACTION_HEIGHT : G16_ALERT_ACTION_HEIGHT);
        metric(c, @"contentCornerRadius", G16_ALERT_RADIUS);
        metric(c, @"actionSectionSpacing", G16_ALERT_GAP);
        metric(c, @"horizontalImageContentSpacing", G16_ALERT_IMAGE_X);
        metric(c, @"verticalImageContentSpacing", G16_ALERT_IMAGE_Y);
    }
}

// Drawing the shadow on the whole list also dims everything sampled
// through the menu. Isolate its exterior with an even-odd mask.
static void menuShadow(UIView *list, CGRect frame) {
    static char shadowKey;
    CALayer *shadow = objc_getAssociatedObject(list, &shadowKey);
    if (!shadow) {
        shadow = [CALayer layer];
        shadow.shadowColor = UIColor.blackColor.CGColor;
        shadow.shadowOpacity = 0.17;
        shadow.shadowRadius = 18;
        shadow.shadowOffset = CGSizeMake(0, 6);
        CAShapeLayer *mask = [CAShapeLayer layer];
        mask.fillRule = kCAFillRuleEvenOdd;
        shadow.mask = mask;
        [list.layer addSublayer:shadow];
        objc_setAssociatedObject(list, &shadowKey, shadow, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    list.layer.shadowOpacity = 0;
    CGRect area = CGRectInset(frame, -72, -72);
    if (!CGRectEqualToRect(area, shadow.frame)) {
        shadow.frame = area;
        shadow.mask.frame = shadow.bounds;
        UIBezierPath *contour = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(shadow.bounds, 72, 72)
                                                           cornerRadius:G16_MENU_RADIUS];
        shadow.shadowPath = contour.CGPath;
        UIBezierPath *outside = [UIBezierPath bezierPathWithRect:shadow.bounds];
        [outside appendPath:contour];
        ((CAShapeLayer *)shadow.mask).path = outside.CGPath;
    }
    [CATransaction commit];
}
@protocol G16DisplayedMenu <NSObject>
- (UIMenu *)displayedMenu;
@end
static void menu(UIView *list) {
    UIView *content = G16Ivar(list, "_clippingView") ?: list;
    UIView *background = G16Ivar(list, "_backgroundView");
    CGRect frame = background ? [background convertRect:background.bounds toView:content] : content.bounds;
    if (CGRectIsEmpty(frame))
        frame = content.bounds;
    if (CGRectGetWidth(frame) < 40)
        return;
    G16Round(content, G16_MENU_RADIUS);
    ELG16Glass *menuFace = G16Place(content, G16Panel, frame, G16_MENU_RADIUS);
    if (menuFace) {
        __weak UIView *weak = list;
        G16ObservePlate(list, list, menuFace, -1, ^(UITouch *touch) { G16MenuTouch(weak, touch); }); // leans, but does not grow
    }
    if (menuFace) {
        menuFace.faceShape = G16MenuFace;
        // The menu for editing the Home Screen is clear glass with white text in both appearances.
        UIMenu *shown = [list respondsToSelector:@selector(displayedMenu)] ? [(id)list displayedMenu] : nil;
        if ([shown.identifier isEqual:@"dev.px86.encore-lite.controls.edit"]) {
            menuFace.kind = 6; // G16KindPlatter
            menuFace.half = 24;
            menuFace.overrides = @{
                @"inputBlurRadius" : @3, @"inputFaceColorMatrixWhite" : @.7, @"inputFaceColorMatrixBlack" : @.15,
                @"inputFaceColorMatrixSaturation" : @1.4
            };
            if (list.overrideUserInterfaceStyle != UIUserInterfaceStyleDark)
                list.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        }
        G16HideBackground(background);
    }
    G16HideBackground(G16Ivar(list, "_shadowView"));
    if (content != list && !list.clipsToBounds)
        menuShadow(list, content.frame);
}
static void contrast(UIView *view, UITraitCollection *traits, UIColor *color) {
    if (![view isKindOfClass:UILabel.class])
        return;
    UILabel *label = (UILabel *)view;
    UIColor *ink = [color resolvedColorWithTraitCollection:traits];
    if (![label.textColor isEqual:ink])
        label.textColor = ink;
    if (![label.highlightedTextColor isEqual:ink])
        label.highlightedTextColor = ink;
    if ([label.layer respondsToSelector:NSSelectorFromString(@"setContentsMultiplyColor:")])
        [label.layer setValue:(__bridge id)[ink colorWithAlphaComponent:1].CGColor
                       forKey:@"contentsMultiplyColor"];
}
static void alertGroup(UIView *group) {
    UIView *background = G16Ivar(group, "_backgroundView");
    CGRect frame = background ? [background convertRect:background.bounds toView:group] : group.bounds;
    if (CGRectIsEmpty(frame))
        frame = group.bounds;
    if (frame.size.width < 80 || frame.size.height < 25 || frame.size.height > group.bounds.size.height + 4)
        return;
    CGFloat radius = MIN(G16_ALERT_RADIUS, frame.size.height / 2);
    UIView *items = G16Ivar(group, "_topLevelItemsView");
    if (items && items.superview == group && frame.size.height <= 64 &&
        fabs(items.bounds.size.height - frame.size.height) < 1 && items.frame.origin.y < 0) {
        items.center = CGPointMake(items.center.x, CGRectGetMidY(frame));
    }
    UIAlertController *owner =
        [group respondsToSelector:@selector(alertController)] ? [group alertController] : nil;
    BOOL anchored = [objc_getAssociatedObject(owner, &anchoredKey) boolValue];
    if (anchored)
        G16Remove(group);
    BOOL first = !G16Current(group);
    if (anchored || G16Place(group, G16Panel, frame, radius)) {
        // UIKit fades what the alert contains but not what lies behind it.
        if (first && !anchored && owner.isBeingPresented && G16CanMove()) {
            CABasicAnimation *appear = [CABasicAnimation animationWithKeyPath:@"opacity"];
            appear.fromValue = @0;
            appear.toValue = @1;
            appear.duration = .3;
            appear.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            [G16Current(group).layer addAnimation:appear forKey:@"G16Appear"];
        }
        G16HideBackground(background);
        G16HideBackground(G16Ivar(group, "_actionSequenceTopSeparatorView"));
        for (UIView *sibling in group.superview.subviews)
            if (G16Is(sibling, @"_UIAlertRimmedBackdropView"))
                G16HideBackground(sibling);
    }
}

@interface UIView (G16Alert)
- (UIAlertAction *)action;
- (UIAlertController *)alertController;
@end

// UIKit can update just the label when an action is disabled or becomes
// preferred. Invalidate the affected representation even when its size is
// unchanged, without retaining the controller or any recycled button.
static char actionViewsKey;
static void updateActions(UIAlertAction *action) {
    NSHashTable *views = objc_getAssociatedObject(action, &actionViewsKey);
    for (UIView *button in views.allObjects)
        if ([button respondsToSelector:@selector(action)] && [button action] == action)
            [button setNeedsLayout];
}
static void actionInk(UIView *button, UIAlertController *owner) {
    if (![owner isKindOfClass:UIAlertController.class] || ![button respondsToSelector:@selector(action)])
        return;
    UIAlertAction *action = [button action];
    if (![action isKindOfClass:UIAlertAction.class])
        return;
    BOOL preferred = action == owner.preferredAction;
    UIColor *ink = !action.enabled                                 ? UIColor.tertiaryLabelColor
                   : preferred                                     ? UIColor.whiteColor
                   : action.style == UIAlertActionStyleDestructive ? UIColor.systemRedColor
                                                                   : UIColor.labelColor;
    UILabel *label = (UILabel *)G16Ivar(button, "_label");
    if (![label isKindOfClass:UILabel.class])
        return;
    // Keep the user's type size and the preferred action's native weight.
    // Ordinary actions on the phone use the medium system face.
    if (!preferred && centeredAlert(owner) && !UIAccessibilityIsBoldTextEnabled() &&
        !UIContentSizeCategoryIsAccessibilityCategory(button.traitCollection.preferredContentSizeCategory) &&
        [label.font.fontName hasPrefix:@".SFUI-"] && label.font.pointSize > 0) {
        CGFloat size = [objc_getAssociatedObject(owner, &anchoredKey) boolValue]
                           ? [UIFont preferredFontForTextStyle:UIFontTextStyleBody
                                 compatibleWithTraitCollection:button.traitCollection]
                                 .pointSize
                           : label.font.pointSize;
        UIFont *face = [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
        if (![label.font isEqual:face])
            label.font = face;
    }
    UIColor *resolved = [ink resolvedColorWithTraitCollection:button.traitCollection];
    if (![label.tintColor isEqual:resolved])
        label.tintColor = resolved;
    contrast(label, button.traitCollection, ink);
    G16GlassInk(label, action.enabled && !preferred && action.style == UIAlertActionStyleDestructive);
}
static void actionChanges(void) {
    Class actionView = NSClassFromString(@"_UIAlertControllerActionView");
    SEL attributes = NSSelectorFromString(@"_updateLabelAttributes");
    Method attrs = class_getInstanceMethod(actionView, attributes);
    if (attrs && method_getNumberOfArguments(attrs) == 2 && method_getTypeEncoding(attrs)[0] == 'v') {
        IMP original = method_getImplementation(attrs);
        IMP hook = imp_implementationWithBlock(^(UIView *button) {
            ((void (*)(id, SEL))original)(button, attributes);
            UIAlertController *owner =
                [button respondsToSelector:@selector(alertController)] ? [button alertController] : nil;
            // UIKit invokes this again after presenting or undimming an
            // alert, without necessarily running another layout pass.
            if (G16Current(button))
                actionInk(button, owner);
            UILabel *label = (UILabel *)G16Ivar(button, "_label");
            if (!owner || !centeredAlert(owner) || ![label isKindOfClass:UILabel.class] ||
                UIContentSizeCategoryIsAccessibilityCategory(
                    button.traitCollection.preferredContentSizeCategory))
                return;
            CGFloat maxWidth = G16_ALERT_MAX_WIDTH - 2 * (G16_ALERT_SEQUENCE_INSET + G16_ALERT_LABEL_INSET);
            if (label.attributedText.size.width > maxWidth) {
                label.numberOfLines = 0;
                label.lineBreakMode = NSLineBreakByWordWrapping;
                label.preferredMaxLayoutWidth = maxWidth;
            }
        });
        class_replaceMethod(actionView, attributes, hook, method_getTypeEncoding(attrs));
    }
    SEL enabled = @selector(setEnabled:);
    Method m = class_getInstanceMethod(UIAlertAction.class, enabled);
    if (m && method_getNumberOfArguments(m) == 3 && method_getTypeEncoding(m)[0] == 'v') {
        IMP original = method_getImplementation(m);
        IMP hook = imp_implementationWithBlock(^(UIAlertAction *action, BOOL flag) {
            BOOL before = action.enabled;
            ((void (*)(id, SEL, BOOL))original)(action, enabled, flag);
            if (before != action.enabled)
                updateActions(action);
        });
        class_replaceMethod(UIAlertAction.class, enabled, hook, method_getTypeEncoding(m));
    }
    SEL preferred = @selector(setPreferredAction:);
    m = class_getInstanceMethod(UIAlertController.class, preferred);
    if (m && method_getNumberOfArguments(m) == 3 && method_getTypeEncoding(m)[0] == 'v') {
        IMP original = method_getImplementation(m);
        IMP hook = imp_implementationWithBlock(^(UIAlertController *controller, UIAlertAction *action) {
            UIAlertAction *before = controller.preferredAction;
            ((void (*)(id, SEL, id))original)(controller, preferred, action);
            if (before != controller.preferredAction) {
                updateActions(before);
                updateActions(controller.preferredAction);
            }
        });
        class_replaceMethod(UIAlertController.class, preferred, hook, method_getTypeEncoding(m));
    }
}
static void alertButton(UIView *button) {
    UIView *ancestor = button.superview;
    while (ancestor && !G16Is(ancestor, @"_UIAlertControllerInterfaceActionGroupView"))
        ancestor = ancestor.superview;
    if (!ancestor || ![ancestor respondsToSelector:@selector(alertController)] ||
        ![button respondsToSelector:@selector(action)])
        return;
    UIAlertController *controller = [ancestor alertController];
    UIAlertAction *action = [button action];
    if (![controller isKindOfClass:UIAlertController.class] || ![action isKindOfClass:UIAlertAction.class])
        return;
    NSHashTable *views = objc_getAssociatedObject(action, &actionViewsKey);
    if (!views) {
        views = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(action, &actionViewsKey, views, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![views containsObject:button])
        [views addObject:button];
    BOOL sheet = !centeredAlert(controller);
    BOOL preferred = controller.preferredAction == action && action.enabled;
    BOOL destructive = action.style == UIAlertActionStyleDestructive;
    BOOL cancel = action.style == UIAlertActionStyleCancel;
    for (UIView *v in button.superview.subviews) {
        if (G16Is(v, @"_UIAlertControlleriOSActionSheetCancelBackgroundView") ||
            G16Is(v, @"_UIAlertControlleriOSMacBackgroundView"))
            G16HideBackground(v);
    }
    CGFloat gap = G16_ALERT_ACTION_SPACING / 2;
    CGRect b = button.bounds;
    if (button.bounds.size.height > G16_ALERT_ACTION_HEIGHT && !sheet)
        b = CGRectInset(b, 0, MIN(gap, (button.bounds.size.height - G16_ALERT_ACTION_HEIGHT) * 0.5));
    if (b.size.width < 32 || b.size.height < 22)
        return;
    if (sheet && !preferred) {
        G16Remove(button);
        if ((cancel || !destructive) && action.enabled)
            contrast(G16Ivar(button, "_label"), ancestor.traitCollection, UIColor.labelColor);
        return;
    }
    BOOL plain = !preferred && G16StandardContrast(button) && !UIAccessibilityIsReduceTransparencyEnabled();
    ELG16Glass *glass = G16Place(button, preferred ? G16Accent : G16Clear, b, b.size.height / 2);
    glass.kind = plain ? G16KindAction : G16KindAutomatic;
    glass.faceShape = sheet ? G16DefaultFace : G16AlertFace;
    UIColor *primary = destructive ? UIColor.systemRedColor : G16ControlAccent(button, button.tintColor);
    UIColor *field = UIColor.tertiarySystemFillColor;
    if (button.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
        G16StandardContrast(button)) {
        BOOL anchored = [objc_getAssociatedObject(controller, &anchoredKey) boolValue];
        if (anchored || UIAccessibilityIsReduceTransparencyEnabled()) {
            field = G16ControlColor(button, anchored ? 0xdddddd : 0xcccccc, 0x404040);
        } else {
            // Standard actions transmit the changing color of the alert
            // beneath them. Preserve that response over non-neutral content.
            BOOL dark = button.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
            field = [UIColor colorWithWhite:dark ? 1 : 0 alpha:dark ? .13 : .133];
        }
        if (preferred && !destructive &&
            [[button.tintColor resolvedColorWithTraitCollection:button.traitCollection]
                isEqual:[UIColor.systemBlueColor resolvedColorWithTraitCollection:button.traitCollection]])
            primary = G16ControlColor(button, 0x0082f8, 0x15a6ff);
    }
    glass.restingFill = preferred ? primary : (plain ? nil : field);
    if (preferred)
        glass.accent = primary;
    actionInk(button, controller);
    if (G16Is(button.superview, @"UIInterfaceActionRepresentationView"))
        G16Round(G16Ivar(button.superview, "_backgroundHighlightView"), b.size.height / 2);
}
// The glass under all of an alert, wherever it was put.
static ELG16Glass *wholeGlass(UIView *view) {
    NSMutableArray *queue = [NSMutableArray arrayWithObject:view];
    for (NSUInteger i = 0; i < queue.count && i < 40; i++) {
        UIView *one = queue[i];
        if ([one isKindOfClass:ELG16Glass.class] && one.bounds.size.width >= view.bounds.size.width - 2 && one.bounds.size.height >= view.bounds.size.height - 2)
            return (ELG16Glass *)one;
        [queue addObjectsFromArray:one.subviews];
    }
    return nil;
}
static void popover(UIView *popover) {
    UIView *content = G16Ivar(popover, "_contentView");
    if (!content || CGRectIsEmpty(content.bounds))
        return;
    // Keep the system arrow and passthrough region intact.
    G16Round(content, G16_MENU_RADIUS);
    CGRect frame = [content convertRect:content.bounds toView:popover];
    ELG16Glass *g = G16Place(popover, G16Panel, frame, G16_MENU_RADIUS);
    UIView *background = G16Ivar(popover, "_backgroundView");
    // Preserve UIKit's arrow mask while removing its redundant backdrop
    // and the old small-radius corners behind the new popover face.
    UIView *panel = G16Find(content, alertView(), 2);
    UIAlertController *owner =
        [panel respondsToSelector:@selector(alertController)] ? [panel alertController] : nil;
    if (g && [objc_getAssociatedObject(owner, &anchoredKey) boolValue] && background.superview == popover) {
        for (UIView *v in popover.subviews)
            if (G16Is(v, @"_UIRoundedRectShadowView"))
                G16HideBackground(v);
        UIPopoverPresentationController *pc = [phonePopovers objectForKey:owner];
        if (pc.sourceView.window == popover.window && popover.window &&
            pc.arrowDirection == UIPopoverArrowDirectionDown && !CGRectIsEmpty(pc.sourceRect) &&
            CGAffineTransformIsIdentity(popover.transform)) {
            CGRect anchor = [pc.sourceView convertRect:pc.sourceRect toView:popover.superview];
            CGFloat scale = MAX(1, popover.traitCollection.displayScale);
            CGFloat tip = round(CGRectGetMinY(anchor) * scale) / scale;
            CGFloat delta = tip - CGRectGetMaxY(popover.frame);
            if (fabs(delta) > 0.01 && fabs(delta) < 1)
                popover.center = CGPointMake(popover.center.x, popover.center.y + delta);
        }
        UIView *effect = G16Find(background, @"UIVisualEffectView", 1);
        if (effect)
            background = effect;
        static char maskKey;
        CAShapeLayer *mask = objc_getAssociatedObject(background, &maskKey);
        if (!background.layer.mask || background.layer.mask == mask) {
            if (!mask) {
                mask = [CAShapeLayer layer];
                mask.fillRule = kCAFillRuleEvenOdd;
                objc_setAssociatedObject(background, &maskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            mask.frame = background.bounds;
            UIBezierPath *arrow = [UIBezierPath bezierPathWithRect:background.bounds];
            [arrow appendPath:[UIBezierPath bezierPathWithRect:[content convertRect:content.bounds
                                                                             toView:background]]];
            mask.path = arrow.CGPath;
            background.layer.mask = mask;
        }
    }
    background = G16Ivar(popover, "_backgroundView");
    if (g && background.superview == popover && content.superview == popover) {
        NSArray *subviews = popover.subviews;
        if ([subviews indexOfObject:g] < [subviews indexOfObject:background])
            [popover insertSubview:g belowSubview:content];
    }
}
static void sheetGrabber(void) {
    Class c = NSClassFromString(@"_UIGrabber");
    SEL selector = NSSelectorFromString(@"_intrinsicSizeWithinSize:");
    Method m = class_getInstanceMethod(c, selector);
    if (!m || method_getNumberOfArguments(m) != 3)
        return;
    char encoding[128];
    method_getReturnType(m, encoding, sizeof encoding);
    if (strcmp(encoding, @encode(CGSize)))
        return;
    method_getArgumentType(m, 2, encoding, sizeof encoding);
    if (strcmp(encoding, @encode(CGSize)))
        return;
    IMP original = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^CGSize(UIView *grabber, CGSize available) {
        CGSize size = ((CGSize (*)(id, SEL, CGSize))original)(grabber, selector, available);
        if (size.width < size.height || size.height > 12)
            return size;
        CGFloat width = available.width > 0 ? MIN(available.width, G16_GRABBER_WIDTH) : G16_GRABBER_WIDTH;
        return CGSizeMake(width, G16_GRABBER_HEIGHT);
    });
    class_replaceMethod(c, selector, hook, method_getTypeEncoding(m));
}

void G16InstallSheetCorners(Class cls);
void G16InstallFloatingSheets(void);
static void sheetController(void) {
    sheetGrabber();
    G16InstallFloatingSheets();
    G16InstallSheetCorners(NSClassFromString(@"_UISheetLayoutInfo"));
}
// The edit menu owns its cells and pagination. Size ordinary text entries
// before pagination so the selected text range and secure paste target stay native.
@interface NSObject (G16EditItem)
- (NSString *)title;
- (UIView *)customView;
- (id)pasteVariant;
- (UIImage *)image;
@end

static BOOL editSignature(Method m, unsigned count, const char *last) {
    if (!m || method_getNumberOfArguments(m) != count)
        return NO;
    char type[128];
    method_getReturnType(m, type, sizeof type);
    if (strcmp(type, @encode(CGSize)))
        return NO;
    for (unsigned i = 2; i + 1 < count; ++i) {
        method_getArgumentType(m, i, type, sizeof type);
        if (type[0] != '@')
            return NO;
    }
    method_getArgumentType(m, count - 1, type, sizeof type);
    return !strcmp(type, last);
}
static void installEditSizing(void) {
    Class list = NSClassFromString(@"_UIEditMenuListView");
    SEL direction = NSSelectorFromString(@"arrowSizeForDirection:");
    Method m = class_getInstanceMethod(list, direction);
    if (editSignature(m, 3, @encode(NSInteger))) {
        IMP hook = imp_implementationWithBlock(^CGSize(id view, NSInteger arrow) {
            return CGSizeMake(G16_EDIT_ARROW, G16_EDIT_ARROW);
        });
        class_replaceMethod(list, direction, hook, method_getTypeEncoding(m));
    }
    SEL fit = NSSelectorFromString(@"_intrinsicHorizontalContentSizeForTraitCollection:containerSize:");
    m = class_getInstanceMethod(list, fit);
    if (editSignature(m, 4, @encode(CGSize))) {
        IMP native = method_getImplementation(m);
        IMP hook = imp_implementationWithBlock(^CGSize(id view, UITraitCollection *traits, CGSize area) {
            if (!UIContentSizeCategoryIsAccessibilityCategory(traits.preferredContentSizeCategory))
                area.width = MIN(area.width, G16_EDIT_MAX_WIDTH);
            return ((CGSize (*)(id, SEL, id, CGSize))native)(view, fit, traits, area);
        });
        class_replaceMethod(list, fit, hook, method_getTypeEncoding(m));
    }
    Class meta = object_getClass(NSClassFromString(@"_UIEditMenuListViewCell"));
    SEL measure = NSSelectorFromString(@"layoutSizeForItem:traitCollection:containerSize:");
    m = class_getInstanceMethod(meta, measure);
    if (!editSignature(m, 5, @encode(CGSize)))
        return;
    IMP native = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^CGSize(Class cls, NSObject *item, UITraitCollection *traits,
                                                   CGSize area) {
        CGSize size = ((CGSize (*)(id, SEL, id, id, CGSize))native)(cls, measure, item, traits, area);
        if (![item respondsToSelector:@selector(title)] || ![item respondsToSelector:@selector(customView)] ||
            ![item respondsToSelector:@selector(pasteVariant)] ||
            ![item respondsToSelector:@selector(image)] || item.customView || item.pasteVariant ||
            item.image || ![item.title isKindOfClass:NSString.class] || !item.title.length ||
            UIContentSizeCategoryIsAccessibilityCategory(traits.preferredContentSizeCategory) ||
            size.width <= 0 || size.height <= 0)
            return size;
        UIFont *font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline
                           compatibleWithTraitCollection:traits];
        CGSize ink = [item.title sizeWithAttributes:@{NSFontAttributeName : font}];
        CGFloat width = round(ink.width) + 2 * G16_EDIT_CELL_X;
        CGFloat height = ceil(font.lineHeight) + 2 * G16_EDIT_CELL_Y;
        if (width <= area.width - 2 * G16_EDIT_SECTION_X && height <= area.height) {
            size.width = MAX(size.width, width);
            size.height = MAX(size.height, height);
        }
        return size;
    });
    class_replaceMethod(meta, measure, hook, method_getTypeEncoding(m));
}
static void editMenu(UIView *list) {
    UIView *container = G16Ivar(list, "_menuContainerView");
    UIView *background = G16Ivar(list, "_backgroundView");
    if (!container || ![container isDescendantOfView:list] || CGRectIsEmpty(container.bounds))
        return;
    CGFloat r = MIN(G16_MENU_RADIUS, CGRectGetHeight(list.bounds) / 2);
    CGRect plate = background && [background isDescendantOfView:list]
                       ? [background convertRect:background.bounds toView:list]
                       : list.bounds;
    if (CGRectIsEmpty(plate) || !isfinite(plate.origin.x + plate.origin.y))
        plate = list.bounds;
    if (!G16Place(list, G16Regular, plate, r))
        return;
    // Some builds host all controls inside the background's contentView.
    // Hiding that ancestor would hide every action and both page buttons.
    if (background && [container isDescendantOfView:background]) {
        if ([background isKindOfClass:UIVisualEffectView.class] && ((UIVisualEffectView *)background).effect)
            ((UIVisualEffectView *)background).effect = nil;
    } else
        G16HideBackground(background);
    G16Round(container, r);
    for (const char **key = (const char *[]){"_leftButton", "_rightButton", NULL}; *key; key++) {
        UIView *button = G16Ivar(list, *key);
        if (![button isKindOfClass:UIControl.class])
            continue;
        UIView *base = G16Ivar(button, "_backgroundView");
        UIView *selected = G16Ivar(button, "_selectedBackgroundView");
        if (base && !CGRectIsEmpty(base.bounds)) {
            CGFloat radius = MIN(base.bounds.size.width, base.bounds.size.height) / 2;
            G16Round(base, radius);
            G16Round(selected, radius);
            if (G16Place(button, G16Regular, [base convertRect:base.bounds toView:button], radius)) {
                G16HideBackground(base);
                G16ObserveControl((UIControl *)button, G16Current(button));
            }
        }
    }
}
// iOS 16 lacks the platform metrics object and the dedicated separator class.
// Use the order of the live cell frames, since pagination and RTL can both
// put the lowest index path on the right. Never insert a view in a paste slot.
static char editRuleKey;
static BOOL standardEditCell(UIView *cell) {
    UIImageView *image = (UIImageView *)G16Ivar(cell, "_imageView");
    return [cell isKindOfClass:UICollectionViewCell.class] && !G16Ivar(cell, "_securePasteButtonSlotView") &&
           !G16Ivar(cell, "_customView") &&
           (!image || image.hidden || ([image isKindOfClass:UIImageView.class] && !image.image)) &&
           [G16Ivar(cell, "_titleLabel") isKindOfClass:UILabel.class];
}
static void legacyEditRules(UIView *collection, BOOL horizontal) {
    NSMutableArray<UIView *> *cells = [NSMutableArray array];
    BOOL hasNativeSeparator = NO;
    for (UIView *part in collection.subviews) {
        UIView *line = objc_getAssociatedObject(part, &editRuleKey);
        if (line)
            line.hidden = YES;
        if (!horizontal || part.hidden || part.alpha == 0 ||
            !CGRectIntersectsRect(collection.bounds, part.frame))
            continue;
        if ([part isKindOfClass:UICollectionViewCell.class])
            [cells addObject:part];
        else if (G16Is(part, @"_UIContextMenuSeparatorView") && part.bounds.size.width <= 2) {
            hasNativeSeparator = YES;
            CGRect frame = part.frame;
            frame.size.height = MAX(0, collection.bounds.size.height - 2 * G16_EDIT_SEPARATOR_Y);
            frame.origin.y = CGRectGetMinY(collection.bounds) + G16_EDIT_SEPARATOR_Y;
            if (!CGRectEqualToRect(part.frame, frame))
                part.frame = frame;
        }
    }
    if (hasNativeSeparator || cells.count < 2)
        return;
    [cells sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@(CGRectGetMinX(a.frame)) compare:@(CGRectGetMinX(b.frame))];
    }];
    for (NSUInteger i = 1; i < cells.count; ++i) {
        UIView *a = cells[i - 1], *b = cells[i];
        if (!standardEditCell(a) || !standardEditCell(b) ||
            fabs(CGRectGetMaxX(a.frame) - CGRectGetMinX(b.frame)) > 2 || fabs(a.center.y - b.center.y) > 1 ||
            a.bounds.size.height <= 2 * G16_EDIT_SEPARATOR_Y)
            continue;
        UIView *line = objc_getAssociatedObject(a, &editRuleKey);
        if (!line) {
            line = [UIView new];
            line.backgroundColor = UIColor.separatorColor;
            line.userInteractionEnabled = NO;
            line.accessibilityElementsHidden = YES;
            [a addSubview:line];
            objc_setAssociatedObject(a, &editRuleKey, line, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        CGFloat px = 1 / MAX(1, collection.traitCollection.displayScale);
        line.frame = CGRectMake(CGRectGetMaxX(a.bounds) - px, CGRectGetMinY(a.bounds) + G16_EDIT_SEPARATOR_Y,
                                px, a.bounds.size.height - 2 * G16_EDIT_SEPARATOR_Y);
        line.hidden = NO;
    }
}
static void legacyEditPage(UIButton *button) {
    if (UIContentSizeCategoryIsAccessibilityCategory(button.traitCollection.preferredContentSizeCategory))
        return;
    UIButtonConfiguration *config = button.configuration;
    NSDirectionalEdgeInsets insets =
        NSDirectionalEdgeInsetsMake(G16_EDIT_PAGE_Y, G16_EDIT_PAGE_X, G16_EDIT_PAGE_Y, G16_EDIT_PAGE_X);
    if (config && !NSDirectionalEdgeInsetsEqualToDirectionalEdgeInsets(config.contentInsets, insets)) {
        config = [config copy];
        config.contentInsets = insets;
        button.configuration = config;
    }
    UIView *divider = G16Ivar(button, "_separatorView");
    if (divider && divider.superview == button && button.bounds.size.height > 2 * G16_EDIT_SEPARATOR_Y) {
        CGRect frame = divider.frame;
        frame.origin.y = G16_EDIT_SEPARATOR_Y;
        frame.size.height = button.bounds.size.height - 2 * G16_EDIT_SEPARATOR_Y;
        if (!CGRectEqualToRect(frame, divider.frame))
            divider.frame = frame;
    }
}
static void legacyEditCollection(UICollectionView *collection) {
    UIView *list = collection.superview;
    while (list && !G16Is(list, @"_UIEditMenuListView"))
        list = list.superview;
    BOOL horizontal = [list respondsToSelector:@selector(axis)] &&
                      [(UIStackView *)list axis] == UILayoutConstraintAxisHorizontal &&
                      !UIContentSizeCategoryIsAccessibilityCategory(
                          collection.traitCollection.preferredContentSizeCategory);
    legacyEditRules(collection, horizontal);
    if (!horizontal)
        return;
    UICollectionViewFlowLayout *flow = (UICollectionViewFlowLayout *)collection.collectionViewLayout;
    if ([flow isKindOfClass:UICollectionViewFlowLayout.class] &&
        flow.scrollDirection == UICollectionViewScrollDirectionHorizontal) {
        UIEdgeInsets margins = flow.sectionInset;
        if (margins.left == 0 && margins.right == 0) {
            margins.left = margins.right = G16_EDIT_SECTION_X;
            flow.sectionInset = margins;
        }
    }
}
#ifdef G16_HOST_TEST
void G16TestLegacyEdit(UIView *collection, UIButton *page, BOOL horizontal) {
    legacyEditRules(collection, horizontal);
    legacyEditPage(page);
}
UIView *G16TestLegacyRule(UIView *cell) { return objc_getAssociatedObject(cell, &editRuleKey); }
#endif

static void installEditMenu(void) {
    installEditSizing();
    Class c = NSClassFromString(@"_UIEditMenuPlatformMetrics");
    if (!c) {
        G16HookLayout(@"_UIEditMenuCollectionView", ^(UIView *view) {
            if ([view isKindOfClass:UICollectionView.class])
                legacyEditCollection((UICollectionView *)view);
        });
        G16HookLayout(@"_UIEditMenuPageButton", ^(UIView *view) {
            if ([view isKindOfClass:UIButton.class])
                legacyEditPage((UIButton *)view);
        });
    }
    metric(c, @"sourceRectMargins", G16_EDIT_SOURCE_GAP);
    metric(c, @"horizontalMenuMaximumWidth", G16_EDIT_MAX_WIDTH);
    metric(c, @"pageButtonAlignmentOffset", G16_EDIT_PAGE_OFFSET);
    metric(c, @"pageButtonOverlapAmount", G16_EDIT_PAGE_OVERLAP);
    metric(c, @"pageButtonVisibilityMultiplier", G16_EDIT_PAGE_VISIBILITY);
    insets(c, @"sectionInsets", NSDirectionalEdgeInsetsMake(0, G16_EDIT_SECTION_X, 0, G16_EDIT_SECTION_X));
    G16HookLayout(@"_UIEditMenuListView", ^(UIView *view) {
        editMenu(view);
    });
    G16HookLayout(@"_UIEditMenuListViewCell", ^(UIView *v) {
        if (![v isKindOfClass:UICollectionViewCell.class] || G16Ivar(v, "_customView") ||
            G16Ivar(v, "_securePasteButtonSlotView"))
            return;
        UICollectionViewCell *cell = (UICollectionViewCell *)v;
        UIView *highlight = cell.selectedBackgroundView;
        if (highlight && v.bounds.size.height > 2 * G16_EDIT_HIGHLIGHT_Y) {
            CGRect b = CGRectInset(v.bounds, 0, G16_EDIT_HIGHLIGHT_Y);
            if (!CGRectEqualToRect(highlight.frame, b))
                highlight.frame = b;
            G16Round(highlight, b.size.height / 2);
        }
    });
    G16HookLayout(@"_UIEditMenuListSeparatorView", ^(UIView *v) {
        UIView *line = G16Find(v, @"UIVisualEffectView", 1);
        if (line && v.bounds.size.width <= 2 && v.bounds.size.height > 2 * G16_EDIT_SEPARATOR_Y) {
            CGRect b = CGRectInset(v.bounds, 0, G16_EDIT_SEPARATOR_Y);
            if (!CGRectEqualToRect(line.frame, b))
                line.frame = b;
        }
    });
}

static void dateInput(UIView *v, const char *key) {
    UIView *background = G16Ivar(v, key);
    if (![background isDescendantOfView:v] || CGRectIsEmpty(background.bounds) ||
        [background isKindOfClass:UIControl.class])
        return;
    G16Round(background, CGRectGetHeight(background.bounds) / 2);
}
static void datePlatter(UIView *view) {
    UIView *background = G16Ivar(view, "_backgroundView");
    UIView *content = G16Ivar(view, "_contentView");
    if ([background isDescendantOfView:view] && !CGRectIsEmpty(background.bounds)) {
        // The older presentation can place the picker inside its backdrop.
        // In that case keep the entire ancestor chain and clip the material.
        G16Round(background, G16_DATE_PLATTER_RADIUS);
        if ([content isDescendantOfView:background]) {
            G16RestoreBackground(background);
            G16Place(background, G16Panel, background.bounds, G16_DATE_PLATTER_RADIUS);
            G16Remove(view);
            return;
        }
        G16Remove(background);
        if (G16Place(view, G16Panel, [background convertRect:background.bounds toView:view],
                     G16_DATE_PLATTER_RADIUS))
            G16HideBackground(background);
    } else {
        G16Round(view, G16_DATE_PLATTER_RADIUS);
        G16Place(view, G16Panel, view.bounds, G16_DATE_PLATTER_RADIUS);
    }
}
#ifdef G16_HOST_TEST
void G16TestDatePlatter(UIView *view) { datePlatter(view); }
void G16TestDateInput(UIView *view, BOOL time) {
    dateInput(view, time ? "_inputBackgroundView" : "_backgroundView");
}
#endif

// Align a pull-down's first action with its invoking popup button. A
// context preview, an overflowing menu or an unrelated source keeps the
// original layout. The menu still owns all row and submenu events.
static UIView *popupSource(UIView *v) {
    while (v && ![v isKindOfClass:UIButton.class])
        v = v.superview;
    UIButton *button = (id)v;
    // Every menu a button opens grows out of the button itself.
    if (button.showsMenuAsPrimaryAction && button.menu)
        return button;
    return nil;
}
// Later UIKit versions interpose a controller between the view and
// its presenter. Track the most recent source per scene through the layout
// arbiter, which receives the targeted preview on both versions.
static NSMapTable<UIWindowScene *, UIView *> *popupSources;
static void observePopupSource(void) {
    Class cls = NSClassFromString(@"_UIContextMenuLayoutArbiter");
    SEL sel = NSSelectorFromString(@"computedLayoutWithInput:");
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != 3 || method_getTypeEncoding(m)[0] != '@')
        return;
    char type[64];
    method_getArgumentType(m, 2, type, sizeof type);
    if (*type != '@')
        return;
    IMP old = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^id(id owner, id input) {
        SEL source = NSSelectorFromString(@"sourcePreview");
        if (NSThread.isMainThread && [input respondsToSelector:source]) {
            UITargetedPreview *preview = ((id (*)(id, SEL))[input methodForSelector:source])(input, source);
            if ([preview isKindOfClass:UITargetedPreview.class]) {
                UIView *v = preview.target.container;
                UIWindowScene *scene = v.window.windowScene;
                if (scene) {
                    UIView *button = popupSource(v) ?: popupSource(preview.view);
                    if (!popupSources)
                        popupSources = [NSMapTable weakToWeakObjectsMapTable];
                    if (button)
                        [popupSources setObject:button forKey:scene];
                    else
                        [popupSources removeObjectForKey:scene];
                }
            }
        }
        return ((id (*)(id, SEL, id))old)(owner, sel, input);
    });
    class_replaceMethod(cls, sel, hook, method_getTypeEncoding(m));
}
// When a popup grows out of its source button, the old background
// otherwise peeks out below the larger menu corners. Keep the button,
// title, accessibility and event delivery intact. Observe attachment
// on a noninteractive child so cancellation restores the source too.
@interface ELG16PopupCover : UIView
@property (nonatomic, weak) ELG16Glass *plate;
@property (nonatomic, weak) UIView *stroke, *source;
@end
@implementation ELG16PopupCover
- (void)restoreSource {
    self.plate.hidden = NO;
    self.source.layer.opacity = 1;
    self.source = nil;
    G16RestoreBackground(self.stroke);
    self.plate = nil;
    self.stroke = nil;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window)
        [self restoreSource];
}
@end
static void coverPopup(UIView *menu, UIView *button) {
    static char key;
    ELG16PopupCover *cover = objc_getAssociatedObject(menu, &key);
    ELG16Glass *glass = button ? G16Current(button) : nil;
    if (cover.plate != glass)
        [cover restoreSource];
    if (!button)
        return;
    if (!cover) {
        cover = [ELG16PopupCover new];
        cover.userInteractionEnabled = NO;
        cover.accessibilityElementsHidden = YES;
        [menu addSubview:cover];
        objc_setAssociatedObject(menu, &key, cover, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // The whole button turns into the menu.
    cover.source = button;
    button.layer.opacity = 0;
    cover.plate = glass;
    glass.hidden = YES;
    UIView *stroke = G16Find(button, @"_UISystemBackgroundStrokeView", 2);
    if (cover.stroke != stroke)
        G16RestoreBackground(cover.stroke);
    cover.stroke = stroke;
    G16HideBackground(stroke);
}
static void fitPullDown(UIView *menuView) {
    if (!menuView.window || !CGAffineTransformIsIdentity(menuView.transform) ||
        menuView.bounds.size.width < 120 || menuView.bounds.size.height < 36 ||
        menuView.traitCollection.userInterfaceIdiom != UIUserInterfaceIdiomPhone)
        return;
    UIView *button = [popupSources objectForKey:menuView.window.windowScene];
    if (!button.window || button.window.windowScene != menuView.window.windowScene)
        return;
    UIView *parent = menuView.superview;
    CGRect from = [button convertRect:button.bounds toView:parent];
    CGRect safe = UIEdgeInsetsInsetRect(parent.bounds, parent.safeAreaInsets);
    CGRect frame = menuView.frame;
    CGFloat scale = MAX(1, menuView.traitCollection.displayScale);
    BOOL rtl = button.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL above = CGRectGetMidY(frame) < CGRectGetMidY(from);
    CGFloat x = rtl ? CGRectGetMaxX(from) - frame.size.width : from.origin.x;
    CGFloat y = above ? CGRectGetMaxY(from) - frame.size.height : from.origin.y;
    if (frame.size.width > safe.size.width - 16 || frame.size.height > safe.size.height ||
        fabs(frame.origin.y - y) > from.size.height + 24 || fabs(frame.origin.x - x) > 24)
        return;
    frame.origin.x =
        round(G16Clamp(x, CGRectGetMinX(safe) + 8, CGRectGetMaxX(safe) - frame.size.width - 8) * scale) /
        scale;
    frame.origin.y = round(y * scale) / scale;
    if (CGRectContainsRect(safe, frame)) {
        if (!CGRectEqualToRect(frame, menuView.frame))
            menuView.frame = frame;
        coverPopup(menuView, CGRectContainsRect(CGRectInset(frame, -0.5, -0.5), from) ? button : nil);
    }
}

static BOOL phoneField(UIView *view) {
    return view.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
           !UIContentSizeCategoryIsAccessibilityCategory(view.traitCollection.preferredContentSizeCategory);
}
static void alertFields(void) {
    Class field = NSClassFromString(@"_UIAlertControllerTextFieldView");
    SEL load = NSSelectorFromString(@"_loadConstraints");
    Method m = class_getInstanceMethod(field, load);
    if (!m || method_getNumberOfArguments(m) != 2 || method_getTypeEncoding(m)[0] != 'v')
        return;
    static char heightKey;
    IMP native = method_getImplementation(m);
    IMP setup = imp_implementationWithBlock(^(UIView *v) {
        ((void (*)(id, SEL))native)(v, load);
        NSLayoutConstraint *height = objc_getAssociatedObject(v, &heightKey);
        if (!phoneField(v)) {
            height.active = NO;
            return;
        }
        if (!height) {
            height = [v.heightAnchor constraintGreaterThanOrEqualToConstant:G16_ALERT_ACTION_HEIGHT];
            height.priority = UILayoutPriorityRequired - 1;
            objc_setAssociatedObject(v, &heightKey, height, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        height.active = YES;
    });
    class_replaceMethod(field, load, setup, method_getTypeEncoding(m));
    SEL font = NSSelectorFromString(@"_textFieldFont");
    Method fm = class_getInstanceMethod(field, font);
    if (fm && method_getNumberOfArguments(fm) == 2 && method_getTypeEncoding(fm)[0] == '@') {
        IMP old = method_getImplementation(fm);
        IMP hook = imp_implementationWithBlock(^UIFont *(UIView *v) {
            return phoneField(v) ? [UIFont preferredFontForTextStyle:UIFontTextStyleBody
                                       compatibleWithTraitCollection:v.traitCollection]
                                 : ((id (*)(id, SEL))old)(v, font);
        });
        class_replaceMethod(field, font, hook, method_getTypeEncoding(fm));
    }
    Class cls = NSClassFromString(@"_UIAlertControllerTextFieldViewController");
    SEL bottom = NSSelectorFromString(@"_bottomMarginForTextFields");
    Method b = class_getInstanceMethod(cls, bottom);
    if (b && method_getNumberOfArguments(b) == 2 && method_getTypeEncoding(b)[0] == 'd') {
        IMP old = method_getImplementation(b);
        IMP hook = imp_implementationWithBlock(^CGFloat(UIViewController *vc) {
            CGFloat value = ((CGFloat (*)(id, SEL))old)(vc, bottom);
            return phoneField(vc.viewIfLoaded) ? 4 - 1 / MAX(1, vc.traitCollection.displayScale) : value;
        });
        class_replaceMethod(cls, bottom, hook, method_getTypeEncoding(b));
    }
    Class style = NSClassFromString(@"UIAlertControllerVisualStyleAlert");
    SEL inset = NSSelectorFromString(@"textFieldContentInset");
    Method sm = class_getInstanceMethod(style, inset);
    char type[96] = {0};
    if (sm && method_getNumberOfArguments(sm) == 2) {
        method_getReturnType(sm, type, sizeof type);
        if (!strcmp(type, @encode(UIEdgeInsets))) {
            IMP old = method_getImplementation(sm);
            IMP hook = imp_implementationWithBlock(^UIEdgeInsets(id s) {
                UIEdgeInsets e = ((UIEdgeInsets (*)(id, SEL))old)(s, inset);
                if (ordinaryAlert(s) && [s traitCollection].userInterfaceIdiom == UIUserInterfaceIdiomPhone)
                    e.top = 12 + 1 / MAX(1, [s traitCollection].displayScale);
                return e;
            });
            class_replaceMethod(style, inset, hook, method_getTypeEncoding(sm));
        }
    }
    G16HookLayout(@"_UIAlertControllerTextField", ^(UIView *v) {
        UIView *field = v.superview;
        while (field && !G16Is(field, @"_UIAlertControllerTextFieldView"))
            field = field.superview;
        if (!field || !phoneField(v) || field.bounds.size.height < 40 || field.bounds.size.width < 100)
            return;
        CGRect rect = CGRectInset(field.bounds, G16_ALERT_TEXTFIELD_MARGIN, 0);
        rect.origin.y = 7;
        rect.size.height -= 13;
        rect = [field convertRect:rect toView:v.superview];
        if (!CGRectEqualToRect(v.frame, rect) && CGAffineTransformIsIdentity(v.transform))
            v.frame = rect;
    });
    G16HookLayout(@"_UIAlertControllerTextFieldView", ^(UIView *v) {
        UITextField *text = (id)G16Find(v, @"_UIAlertControllerTextField", 4);
        if (!phoneField(v) || ![text isKindOfClass:UITextField.class] || v.bounds.size.height < 40 ||
            v.bounds.size.width < 100)
            return;
        UIView *container = text.superview;
        if (container == v || ![container isDescendantOfView:v])
            return;
        G16HideBackground(G16Find(v, @"_UIInterfaceActionVibrantBorderView", 3));
        container.backgroundColor = UIColor.clearColor;
        G16Round(v, v.bounds.size.height / 2);
        BOOL plain = G16StandardContrast(v) && !UIAccessibilityIsReduceTransparencyEnabled();
        UIColor *fill = UIColor.tertiarySystemFillColor;
        if (plain && !G16Since(16)) { // the list around the field is drawn by itself on iOS 15: a layer in it cannot mix with the glass
            plain = NO;
            fill = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
                return t.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:1 alpha:.12] : [UIColor colorWithWhite:0 alpha:.14];
            }];
        }
        v.backgroundColor = plain ? UIColor.clearColor : fill;
        if (plain)
            G16PlaceKind(v, G16KindAction, v.bounds, v.bounds.size.height / 2);
        else
            G16Remove(v);
    });
}

// A standard docked keyboard on the 375 x 812 phone leaves eight
// additional points for the alert on 24C64. Keep the actual keyboard and
// its guide intact, and avoid floating, custom and compact presentations.
static void centerFieldAlert(UIView *v) {
    if (!v.window || !CGSizeEqualToSize(v.window.bounds.size, CGSizeMake(375, 812)) ||
        !CGAffineTransformIsIdentity(v.transform) || !CGRectEqualToRect(v.superview.bounds, v.window.bounds))
        return;
    UIView *guide = G16Find(v.superview, @"_UIKeyboardLayoutAlignmentView", 1);
    if (guide && CGRectEqualToRect(guide.frame, CGRectMake(0, 476, 375, 336)) &&
        CGRectGetMaxY(v.frame) < guide.frame.origin.y - 24) {
        CGFloat mid = (v.window.safeAreaInsets.top + guide.frame.origin.y) / 2;
        if (fabs(v.center.y - mid) < 0.01)
            v.center = CGPointMake(v.center.x, mid + 4);
    }
}

// The calendar: a taller header with its content in the middle, darker weekdays, and the chosen day as
// white on a black circle.
static void calendarPicker(void) {
    static char installed;
    Class header = NSClassFromString(@"_UICalendarHeaderView"), cell = NSClassFromString(@"_UICalendarDateViewCell");
    SEL fits = @selector(sizeThatFits:), ink = NSSelectorFromString(@"_updateLabelColor"), fill = NSSelectorFromString(@"_updateBackgroundView");
    if (![header isSubclassOfClass:UIView.class] || objc_getAssociatedObject(header, &installed))
        return;
    objc_setAssociatedObject(header, &installed, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (G16PosterMethod(header, fits, "{{")) {
        IMP old = class_getMethodImplementation(header, fits);
        G16PosterReplace(header, fits, ^CGSize(UIView *v, CGSize limit) {
            CGSize size = ((CGSize (*)(id, SEL, CGSize))old)(v, fits, limit);
            size.height += 52. / 3;
            return size;
        });
        G16HookLayout(@"_UICalendarHeaderView", ^(UIView *v) {
            // Older code pins its content to the top and to the leading edge.
            CGFloat height = v.bounds.size.height;
            BOOL rtl = v.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
            for (NSString *key in @[ @"_monthYearContainer", @"_monthYearLabel", @"_chevron", @"_previousMonthButton", @"_nextMonthButton" ]) {
                UIView *part = G16Ivar(v, key.UTF8String);
                if (part.superview != v)
                    continue;
                CGPoint center = CGPointMake(part.center.x, height / 2);
                BOOL title = [key hasPrefix:@"_month"] || [key isEqual:@"_chevron"];
                static char movedKey;
                NSNumber *last = objc_getAssociatedObject(part, &movedKey);
                if (title && (!last || fabs(last.doubleValue - part.center.x) > .1)) {
                    center.x += rtl ? -4 : 4;
                    objc_setAssociatedObject(part, &movedKey, @(center.x), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                part.center = center;
            }
        });
    }
    G16HookLayout(@"_UICalendarWeekdayView", ^(UIView *v) {
        Ivar field = class_getInstanceVariable(v.class, "_labels");
        NSArray *labels = field ? object_getIvar(v, field) : nil;
        for (UIView *label in [labels isKindOfClass:NSArray.class] ? labels : v.subviews) {
            // The label can sit in a view of its own that carries the color.
            UILabel *text = [label isKindOfClass:UILabel.class] ? (UILabel *)label : (UILabel *)G16Find(label, @"UILabel", 2);
            text.textColor = UIColor.secondaryLabelColor;
        }
    });
    if (G16PosterMethod(cell, ink, "v") && G16PosterMethod(cell, fill, "v"))
        for (NSString *name in @[ @"_updateLabelColor", @"_updateBackgroundView" ]) {
            SEL sel = NSSelectorFromString(name);
            IMP old = class_getMethodImplementation(cell, sel);
            G16PosterReplace(cell, sel, ^(UICollectionViewCell *day) {
                ((void (*)(id, SEL))old)(day, sel);
                UILabel *label = (UILabel *)G16Ivar(day, "_dayLabel");
                UIView *circle = G16Ivar(day, "_backgroundView");
                if (!day.selected || ![label isKindOfClass:UILabel.class] || circle.hidden)
                    return;
                circle.backgroundColor = UIColor.labelColor;
                label.textColor = UIColor.systemBackgroundColor;
                label.font = [UIFont systemFontOfSize:MIN(label.font.pointSize, 20) weight:UIFontWeightSemibold];
            });
        }
}
void G16InstallPopups(void) {
    Class pc = NSClassFromString(@"_UIAlertControllerPresentationController");
    SEL finished = @selector(containerViewDidLayoutSubviews);
    Method layout = class_getInstanceMethod(pc, finished);
    if (layout && method_getNumberOfArguments(layout) == 2 && method_getTypeEncoding(layout)[0] == 'v') {
        IMP old = method_getImplementation(layout);
        IMP hook = imp_implementationWithBlock(^(UIPresentationController *presentation) {
            ((void (*)(id, SEL))old)(presentation, finished);
            UIAlertController *c = (id)presentation.presentedViewController;
            if ([c isKindOfClass:UIAlertController.class] && c.textFields.count && phoneField(c.viewIfLoaded))
                centerFieldAlert(c.viewIfLoaded);
        });
        class_replaceMethod(pc, finished, hook, method_getTypeEncoding(layout));
    }
    alertFields();
    observePopupSource();
    G16HookLayout(@"_UIContextMenuView", ^(UIView *v) {
        fitPullDown(v);
    });
    phoneSheetStyle();
    Class c = NSClassFromString(@"_UIContextMenuPlatformMetrics");
    if (c) {
        metric(c, @"menuCornerRadius", G16_MENU_RADIUS);
        metric(c, @"menuMaximumHeight", G16_MENU_MAX_HEIGHT);
        metric(c, @"menuMinimumScale", G16_MENU_MIN_SCALE);
        metric(c, @"itemTopToFirstBaseline", G16_MENU_FIRST_BASELINE);
        metric(c, @"itemLastBaselineToBottom", G16_MENU_LAST_BASELINE);
        metric(c, @"itemBaselineToBaseline", G16_MENU_LINE_HEIGHT);
        metric(c, @"itemTopToFirstBaselineWithSubtitle", G16_MENU_FIRST_BASELINE);
        metric(c, @"itemLastBaselineToBottomWithSubtitle", G16_MENU_SUBTITLE_BOTTOM);
        metric(c, @"maximumImageWidth", G16_MENU_ICON_MAX);
        metric(c, @"mediumItemTopToFirstBaseline", G16_MENU_MEDIUM_FIRST);
        metric(c, @"mediumItemLastBaselineToBottom", G16_MENU_MEDIUM_LAST);
        metric(c, @"mediumItemBaselineToBaseline", G16_MENU_MEDIUM_LINE);
        metric(c, @"mediumItemMinimumHorizontalMargin", G16_MENU_MEDIUM_MARGIN);
        metric(c, @"smallItemTopToFirstBaseline", G16_MENU_SMALL_FIRST);
        metric(c, @"smallItemLastBaselineToBottom", G16_MENU_SMALL_LAST);
        metric(c, @"smallItemMinimumHorizontalMargin", G16_MENU_SMALL_MARGIN);
        insets(c, @"cellBackgroundInsets",
               NSDirectionalEdgeInsetsMake(0, G16_MENU_HIGHLIGHT_X, 0, G16_MENU_HIGHLIGHT_X));
        insets(c, @"menuTitlePadding",
               NSDirectionalEdgeInsetsMake(G16_MENU_TITLE_TOP, G16_MENU_TITLE_X, G16_MENU_TITLE_BOTTOM,
                                           G16_MENU_TITLE_X));
        insets(c, @"headerPadding",
               NSDirectionalEdgeInsetsMake(G16_MENU_HEADER_TOP, G16_MENU_TITLE_X, G16_MENU_HEADER_BOTTOM,
                                           G16_MENU_TITLE_X));
        insets(c, @"compactGroupInsets",
               NSDirectionalEdgeInsetsMake(0, G16_MENU_COMPACT_INSET, 0, G16_MENU_COMPACT_INSET));
        metric(c, @"itemSeparatorHeight", G16_MENU_ROW_SEPARATOR);
        metric(c, @"sectionSeparatorHeight", G16_MENU_SEPARATOR_HEIGHT);
        insets(c, @"sectionInsets",
               NSDirectionalEdgeInsetsMake(G16_MENU_SECTION_Y, 0, G16_MENU_SECTION_Y, 0));
        insets(c, @"sectionSeparatorInsets",
               NSDirectionalEdgeInsetsMake(0, G16_MENU_SEPARATOR_X, 0, G16_MENU_SEPARATOR_X));
    }
    popupMetrics();
    actionChanges();
    // Preserve the larger margins UIKit selects for accessibility text.
    Class concrete = NSClassFromString(@"UIInterfaceActionConcreteVisualStyle_iOSAlert");
    SEL margins = NSSelectorFromString(@"contentMargin");
    Method marginMethod = class_getInstanceMethod(concrete, margins);
    if (marginMethod && method_getNumberOfArguments(marginMethod) == 2) {
        char encoding[128];
        method_getReturnType(marginMethod, encoding, sizeof encoding);
        if (!strcmp(encoding, @encode(UIEdgeInsets))) {
            IMP old = method_getImplementation(marginMethod);
            IMP hook = imp_implementationWithBlock(^UIEdgeInsets(id style) {
                if (UIContentSizeCategoryIsAccessibilityCategory(
                        UIApplication.sharedApplication.preferredContentSizeCategory))
                    return ((UIEdgeInsets (*)(id, SEL))old)(style, margins);
                CGFloat p = G16_ALERT_ACTION_MARGIN;
                return UIEdgeInsetsMake(p, p, p, p);
            });
            class_replaceMethod(concrete, margins, hook, method_getTypeEncoding(marginMethod));
        }
    }
    metric(NSClassFromString(@"_UIDatePickerStyle_iOS"), @"overlayPlatterCornerRadius",
           G16_DATE_PLATTER_RADIUS);
    metric(NSClassFromString(@"_UIDatePickerStyle_iOS"), @"compactLabelInputBackgroundCornerRadius",
           G16_DATE_INPUT_RADIUS);
    G16InstallMenuLayout();
    G16InstallMenuMotion();
    installMenuBaselines();
    G16HookLayout(@"_UIContextMenuCellContentView", ^(UIView *v) {
        menuContent(v);
    });
    G16HookLayout(@"_UIContextMenuCell", ^(UIView *v) {
        UICollectionViewCell *row = (UICollectionViewCell *)v;
        if ([row isKindOfClass:UICollectionViewCell.class])
            G16MenuHighlight(row);
    });
    Class alert = NSClassFromString(@"UIAlertControllerVisualStyle");
    if (alert) {
        metric(alert, @"minimumContentHeight", G16_ALERT_MIN_HEIGHT);
        metric(alert, @"_spacingBetweenDismissButtonAndContent", G16_ALERT_GAP);
    }
    G16HookLayout(@"_UIInterfaceActionSeparatableSequenceView", ^(UIView *v) {
        UIView *ancestor = v.superview;
        while (ancestor && !G16Is(ancestor, @"_UIAlertControllerInterfaceActionGroupView"))
            ancestor = ancestor.superview;
        if (!ancestor)
            return;
        UIStackView *stack = (UIStackView *)G16Ivar(v, "_stackView");
        if (![stack isKindOfClass:UIStackView.class])
            return;
        for (UIView *part in stack.subviews)
            if (G16Is(part, @"_UIInterfaceActionVibrantSeparatorView") ||
                G16Is(part, @"_UIInterfaceActionBlendingSeparatorView"))
                part.alpha = 0;
    });
    G16HookLayout(@"_UIContextMenuListView", ^(UIView *v) {
        menu(v);
    });
    G16HookLayout(alertView(), ^(UIView *v) {
        UILabel *title = (UILabel *)G16Ivar(v, "_titleLabel");
        UILabel *message = (UILabel *)G16Ivar(v, "_messageLabel");
        UIAlertController *controller =
            [v respondsToSelector:@selector(alertController)] ? [v alertController] : nil;
        BOOL standard = [controller isKindOfClass:UIAlertController.class] && centeredAlert(controller);
        if (standard && [title isKindOfClass:UILabel.class] && [message isKindOfClass:UILabel.class] &&
            !UIContentSizeCategoryIsAccessibilityCategory(v.traitCollection.preferredContentSizeCategory)) {
            BOOL multiline = title.bounds.size.height > 1.5 * title.font.lineHeight ||
                             message.bounds.size.height > 1.5 * message.font.lineHeight;
            NSTextAlignment align = multiline || (title.text.length && message.text.length)
                                        ? NSTextAlignmentNatural
                                        : NSTextAlignmentCenter;
            if (title.textAlignment != align)
                title.textAlignment = align;
            if (message.textAlignment != align)
                message.textAlignment = align;
        }
        if ([objc_getAssociatedObject(controller, &anchoredKey) boolValue]) {
            UIVisualEffectView *effect = (id)title.superview.superview;
            if ([effect isKindOfClass:UIVisualEffectView.class] &&
                [effect.effect isKindOfClass:UIVibrancyEffect.class])
                effect.effect = nil;
        }
        contrast(title, v.traitCollection, UIColor.labelColor);
        UIColor *secondary = UIColor.secondaryLabelColor;
        if (v.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone && G16StandardContrast(v)) {
            BOOL dark = v.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
            secondary = [UIColor colorWithWhite:dark ? 1 : 0 alpha:dark ? .39 : .45];
        }
        contrast(message, v.traitCollection, title.text.length ? secondary : UIColor.labelColor);
        contrast(G16Ivar(v, "_detailMessageLabel"), v.traitCollection, secondary);
        ELG16Glass *face = standard ? wholeGlass(v) : nil;
        if (face)
            G16ObservePlate(v, v, face, 0, nil);
    });
    // A pressed action grows lighter. It used to get a dark box.
    G16HookLayout(@"_UIAlertControlleriOSHighlightedBackgroundView", ^(UIView *v) {
        UIView *button = G16Find(v.superview, @"_UIAlertControllerActionView", 2);
        ELG16Glass *glass = button ? G16Current(button) : nil;
        if (glass && !glass.hidden)
            v.alpha = 0;
    });
    Class pressed = NSClassFromString(@"_UIAlertControllerActionView");
    SEL press = @selector(setHighlighted:);
    Method feedback = class_getInstanceMethod(pressed, press);
    if (feedback) {
        void (*was)(id, SEL, BOOL) = (void *)method_getImplementation(feedback);
        class_replaceMethod(pressed, press, imp_implementationWithBlock(^(UIView *view, BOOL on) {
            was(view, press, on);
            G16Current(view).faint = on;
        }), method_getTypeEncoding(feedback));
    }
    // The row under the finger lies in a capsule of its own.
    Class menuRow = NSClassFromString(@"_UIContextMenuCell");
    SEL lit = @selector(setHighlighted:);
    Method shine = class_getInstanceMethod(menuRow, lit);
    if (shine) {
        void (*was)(id, SEL, BOOL) = (void *)method_getImplementation(shine);
        class_replaceMethod(menuRow, lit, imp_implementationWithBlock(^(UICollectionViewCell *row, BOOL on) {
            was(row, lit, on);
            G16MenuHighlight(row);
        }), method_getTypeEncoding(shine));
    }
    G16HookLayout(@"_UIAlertControllerInterfaceActionGroupView", ^(UIView *v) {
        alertGroup(v);
    });
    G16HookLayout(@"_UIAlertControllerActionView", ^(UIView *v) {
        alertButton(v);
    });
    G16HookLayout(@"_UIPopoverView", ^(UIView *v) {
        popover(v);
    });
    calendarPicker();
    G16HookLayout(@"_UIDatePickerOverlayPlatterView", ^(UIView *v) {
        datePlatter(v);
    });
    G16HookLayout(@"_UIDatePickerCompactDateLabel", ^(UIView *view) {
        dateInput(view, "_backgroundView");
        view.layer.cornerRadius = view.bounds.size.height / 2;
    });
    G16HookLayout(@"_UIDatePickerCompactTimeLabel", ^(UIView *view) {
        dateInput(view, "_inputBackgroundView");
        view.layer.cornerRadius = view.bounds.size.height / 2;
    });
    installEditMenu();
    sheetController();
}
