#import "G16.h"
#import "G16Hooks.h"

// Table and list metrics of iOS 27.3. UIKit asks one object for nearly all of them, and collection
// view lists share it.
static BOOL grouped(NSInteger style) { return style == UITableViewStyleGrouped || style == UITableViewStyleInsetGrouped; }

// Settings draws cards in a plain grouped table with insets of its own.
static NSInteger styleOf(id view) {
    if (![view isKindOfClass:UITableView.class])
        return UITableViewStyleInsetGrouped;
    UITableView *table = view;
    SEL inset = NSSelectorFromString(@"_sectionContentInset");
    if (table.style == UITableViewStyleGrouped && [table respondsToSelector:inset] &&
        ((UIEdgeInsets(*)(id, SEL))[table methodForSelector:inset])(table, inset).left > 0)
        return UITableViewStyleInsetGrouped;
    return table.style;
}
static void number(Class c, NSString *name, const char *types, CGFloat (^value)(CGFloat native, NSInteger style)) {
    SEL sel = NSSelectorFromString(name);
    if (!G16PosterMethod(c, sel, types))
        return;
    IMP old = class_getMethodImplementation(c, sel);
    size_t arguments = strlen(types) - 1;
    id hook;
    if (arguments == 1 && types[1] == '@')
        hook = ^CGFloat(id owner, id view) {
            NSInteger style = styleOf(view);
            return value(((CGFloat (*)(id, SEL, id))old)(owner, sel, view), style);
        };
    else if (arguments == 2 && types[2] == 'q')
        hook = ^CGFloat(id owner, id view, NSInteger cell) {
            NSInteger style = styleOf(view);
            return value(((CGFloat (*)(id, SEL, id, NSInteger))old)(owner, sel, view, cell), style);
        };
    else if (arguments == 2)
        hook = ^CGFloat(id owner, id font, id traits) {
            return value(((CGFloat (*)(id, SEL, id, id))old)(owner, sel, font, traits), UITableViewStyleInsetGrouped);
        };
    if (hook)
        G16PosterReplace(c, sel, hook);
}
static BOOL returnsInsets(Class c, SEL sel, const char *types) {
    char type[160] = {0};
    Method m = class_getInstanceMethod(c, sel);
    if (!G16PosterMethod(c, sel, types))
        return NO;
    method_getReturnType(m, type, sizeof type);
    return !strcmp(type, @encode(UIEdgeInsets));
}

static void constants(Class c) {
    // A 52 point row and its rule. The rule is a third of a point here, so the row takes the rest.
    CGFloat (^row)(CGFloat, NSInteger) = ^CGFloat(CGFloat native, NSInteger style) {
        return native >= 43 && native < 45 ? 53 - 1. / 3 : native;
    };
    number(c, @"defaultRowHeightForTableView:", "d@", row);
    number(c, @"defaultRowHeightForTableView:cellStyle:", "d@q", row);
    number(c, @"minimumContentViewHeightForFont:traitCollection:", "d@@", row);

    SEL upper = NSSelectorFromString(@"shouldUppercaseHeaderFooterTextForTableStyle:isHeader:");
    if (G16PosterMethod(c, upper, "BqB"))
        G16PosterReplace(c, upper, ^BOOL(id owner, NSInteger style, BOOL header) { return NO; });
    SEL font = NSSelectorFromString(@"defaultHeaderFontForTableViewStyle:");
    if (G16PosterMethod(c, font, "@q")) {
        IMP old = class_getMethodImplementation(c, font);
        G16PosterReplace(c, font, ^id(id owner, NSInteger style) {
            return grouped(style) ? [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]
                                  : ((id (*)(id, SEL, NSInteger))old)(owner, font, style);
        });
    }
    SEL margins = NSSelectorFromString(@"defaultHeaderFooterLayoutMarginsForTableViewStyle:isHeader:isFirstSection:");
    if (returnsInsets(c, margins, "{qBB")) {
        IMP old = class_getMethodImplementation(c, margins);
        G16PosterReplace(c, margins, ^UIEdgeInsets(id owner, NSInteger style, BOOL header, BOOL first) {
            UIEdgeInsets native = ((UIEdgeInsets(*)(id, SEL, NSInteger, BOOL, BOOL))old)(owner, margins, style, header, first);
            // The larger title keeps the old height of the header.
            if (header && grouped(style)) {
                native.top = MAX(0, native.top - 4);
                native.bottom = MAX(0, native.bottom - 2. / 3);
            }
            if (style == UITableViewStyleInsetGrouped) {
                native.left = native.left == 16 ? 20 : native.left;
                native.right = native.right == 16 ? 20 : native.right;
            }
            return native;
        });
    }
    Class header = UITableViewHeaderFooterView.class;
    for (NSString *name in @[ @"_marginWidth", @"_rightMarginWidth" ]) {
        SEL sel = NSSelectorFromString(name);
        if (!G16PosterMethod(header, sel, "d"))
            continue;
        IMP old = class_getMethodImplementation(header, sel);
        G16PosterReplace(header, sel, ^CGFloat(UITableViewHeaderFooterView *v) {
            CGFloat native = ((CGFloat (*)(id, SEL))old)(v, sel);
            UIView *owner = v.superview;
            while (owner && ![owner isKindOfClass:UITableView.class])
                owner = owner.superview;
            return native == 16 && owner && styleOf(owner) == UITableViewStyleInsetGrouped ? 20 : native;
        });
    }
    SEL bounds = NSSelectorFromString(@"_insetsToBounds");
    if (returnsInsets(header, bounds, "{")) {
        IMP old = class_getMethodImplementation(header, bounds);
        G16PosterReplace(header, bounds, ^UIEdgeInsets(UITableViewHeaderFooterView *v) {
            UIEdgeInsets native = ((UIEdgeInsets(*)(id, SEL))old)(v, bounds);
            UIView *owner = v.superview;
            while (owner && ![owner isKindOfClass:UITableView.class])
                owner = owner.superview;
            if (owner && styleOf(owner) == UITableViewStyleInsetGrouped) {
                native.left = native.left == 16 ? 20 : native.left;
                native.right = native.right == 16 ? 20 : native.right;
            }
            return native;
        });
    }
    // Titles made from a configuration get their margins here.
    for (NSString *name in @[ @"UITableViewHeaderFooterView", @"_UITableViewHeaderFooterContentView" ]) {
        Class c = NSClassFromString(name);
        SEL sel = NSSelectorFromString(@"_concreteDefaultLayoutMargins");
        if (!returnsInsets(c, sel, "{"))
            continue;
        IMP old = class_getMethodImplementation(c, sel);
        G16PosterReplace(c, sel, ^UIEdgeInsets(UIView *v) {
            UIEdgeInsets native = ((UIEdgeInsets(*)(id, SEL))old)(v, sel);
            UIView *owner = v.superview;
            while (owner && ![owner isKindOfClass:UITableView.class])
                owner = owner.superview;
            if (owner && styleOf(owner) == UITableViewStyleInsetGrouped) {
                native.left = native.left == 16 ? 20 : native.left;
                native.right = native.right == 16 ? 20 : native.right;
            }
            return native;
        });
    }
    // 20 points inside a card instead of 16. Cells ask for the width of each side.
    CGFloat (^side)(CGFloat, NSInteger) = ^CGFloat(CGFloat native, NSInteger style) {
        return style == UITableViewStyleInsetGrouped && native == 16 ? 20 : native;
    };
    number(c, @"defaultLeadingCellMarginWidthForTableView:", "d@", side);
    number(c, @"defaultTrailingCellMarginWidthForTableView:", "d@", side);
    SEL own = NSSelectorFromString(@"defaultLayoutMarginsForCell:inTableView:");
    if (returnsInsets(c, own, "{@@")) {
        IMP old = class_getMethodImplementation(c, own);
        G16PosterReplace(c, own, ^UIEdgeInsets(id owner, UITableViewCell *cell, UITableView *table) {
            UIEdgeInsets native = ((UIEdgeInsets(*)(id, SEL, id, id))old)(owner, own, cell, table);
            if (styleOf(table) == UITableViewStyleInsetGrouped) {
                native.left = native.left == 16 ? 20 : native.left;
                native.right = native.right == 16 ? 20 : native.right;
            }
            return native;
        });
    }
    SEL first = NSSelectorFromString(@"_concreteDefaultLayoutMargins"), table = NSSelectorFromString(@"_tableView");
    if (returnsInsets(UITableViewCell.class, first, "{") && G16PosterMethod(UITableViewCell.class, table, "@")) {
        IMP old = class_getMethodImplementation(UITableViewCell.class, first);
        G16PosterReplace(UITableViewCell.class, first, ^UIEdgeInsets(UITableViewCell *cell) {
            UIEdgeInsets native = ((UIEdgeInsets(*)(id, SEL))old)(cell, first);
            id owner = ((id (*)(id, SEL))[cell methodForSelector:table])(cell, table);
            if (native.left == 16 && [owner isKindOfClass:UITableView.class] && styleOf(owner) == UITableViewStyleInsetGrouped)
                native.left = G16Is(cell, @"PSTableCell") ? 18 : 20;
            return native;
        });
    }
    SEL corner = NSSelectorFromString(@"_roundedGroupCornerRadius");
    if (G16PosterMethod(UITableViewCell.class, corner, "d")) {
        IMP old = class_getMethodImplementation(UITableViewCell.class, corner);
        G16PosterReplace(UITableViewCell.class, corner, ^CGFloat(UITableViewCell *cell) {
            CGFloat native = ((CGFloat (*)(id, SEL))old)(cell, corner);
            if (native != 10)
                return native;
            cell.layer.cornerCurve = kCACornerCurveContinuous;
            return 26;
        });
    }
    SEL inside = NSSelectorFromString(@"defaultLayoutMarginsInsideSectionForSize:tableStyle:");
    if (returnsInsets(c, inside, "{{q")) {
        IMP old = class_getMethodImplementation(c, inside);
        G16PosterReplace(c, inside, ^UIEdgeInsets(id owner, CGSize size, NSInteger style) {
            UIEdgeInsets native = ((UIEdgeInsets(*)(id, SEL, CGSize, NSInteger))old)(owner, inside, size, style);
            if (style == UITableViewStyleInsetGrouped && native.left == 16)
                native.left = native.right = 20;
            return native;
        });
    }
}

// Rules are a full point of a much lighter color and stop 20 points before the end of a card.
static void separators(void) {
    Class c = NSClassFromString(@"_UITableViewCellSeparatorView");
    SEL sel = @selector(setFrame:);
    if (![c isSubclassOfClass:UIView.class])
        return;
    IMP old = class_getMethodImplementation(c, sel);
    G16PosterReplace(c, sel, ^(UIView *rule, CGRect frame) {
        if (frame.size.height > 0 && frame.size.height <= .5) {
            frame.origin.y -= 1 - frame.size.height;
            frame.size.height = 1;
            UIView *cell = rule.superview;
            CGFloat width = cell.bounds.size.width;
            BOOL card = [cell isKindOfClass:UITableViewCell.class] && cell.superview.superview &&
                        cell.superview.bounds.size.width < cell.superview.superview.bounds.size.width - 20;
            if (card && frame.origin.x >= 16 && fabs(CGRectGetMaxX(frame) - width) < .5)
                frame.size.width -= 20;
        }
        ((void (*)(id, SEL, CGRect))old)(rule, sel, frame);
    });
    // 0.12 instead of 0.29, whatever the color.
    SEL paint = @selector(setBackgroundColor:);
    IMP native = class_getMethodImplementation(c, paint);
    G16PosterReplace(c, paint, ^(UIView *rule, UIColor *color) {
        UIColor *light = color ? [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
            UIColor *now = [color resolvedColorWithTraitCollection:traits];
            return [now colorWithAlphaComponent:CGColorGetAlpha(now.CGColor) * .414];
        }] : nil;
        ((void (*)(id, SEL, id))native)(rule, paint, light);
    });
}

// The system palette of iOS 27: light, dark.
static void palette(void) {
    static const struct {
        const char *name;
        unsigned light, dark;
    } colors[] = {{"systemRedColor", 0xff383c, 0xff4245},    {"systemOrangeColor", 0xff8d28, 0xff9230},
                  {"systemYellowColor", 0xffcc00, 0xffd600}, {"systemGreenColor", 0x34c759, 0x30d158},
                  {"systemMintColor", 0x00c8b3, 0x00dac3},   {"systemTealColor", 0x00c3d0, 0x00d2e0},
                  {"systemCyanColor", 0x00c0e8, 0x3cd3fe},   {"systemBlueColor", 0x0088ff, 0x0091ff},
                  {"systemIndigoColor", 0x6155f5, 0x6d7cff}, {"systemPurpleColor", 0xcb30e0, 0xdb34f2},
                  {"systemPinkColor", 0xff2d55, 0xff375f},   {"systemBrownColor", 0xac7f5e, 0xb78a66},
                  {"_systemInteractionTintColor", 0x0088ff, 0x0091ff},
                  {"_systemDestructiveTintColor", 0xff383c, 0xff4245}};
    Class meta = object_getClass(UIColor.class);
    for (size_t i = 0; i < sizeof colors / sizeof *colors; i++) {
        SEL sel = sel_registerName(colors[i].name);
        if (!G16PosterMethod(meta, sel, "@"))
            continue;
        UIColor *native = ((id (*)(id, SEL))class_getMethodImplementation(meta, sel))(UIColor.class, sel);
        unsigned light = colors[i].light, dark = colors[i].dark;
        UIColor *color = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
            // The high contrast variants stay as they are.
            if (traits.accessibilityContrast == UIAccessibilityContrastHigh)
                return [native resolvedColorWithTraitCollection:traits];
            unsigned c = traits.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : light;
            return [UIColor colorWithRed:(c >> 16) / 255. green:(c >> 8 & 255) / 255. blue:(c & 255) / 255. alpha:1];
        }];
        G16PosterReplace(meta, sel, ^UIColor *(id receiver) { return color; });
    }
}

// Section titles and footers start with the text of the rows. Their label ignores the margins above.
static void sectionTitle(UIView *v) {
    UIView *table = v.superview, *label = G16Find(v, @"_UITableViewHeaderFooterViewLabel", 2);
    while (table && ![table isKindOfClass:UITableView.class])
        table = table.superview;
    if (!label || !table || styleOf(table) != UITableViewStyleInsetGrouped)
        return;
    CGRect frame = label.frame;
    CGFloat width = label.superview.bounds.size.width;
    BOOL rtl = v.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    if (!rtl && fabs(frame.origin.x - 16) < .01)
        frame.origin.x = 20;
    else if (rtl && fabs(CGRectGetMaxX(frame) - width + 16) < .01)
        frame.origin.x -= 4;
    else
        return;
    frame.size.width = MIN(frame.size.width, width - 40);
    label.frame = frame;
}
void G16InstallLists(void) {
    Class c = NSClassFromString(@"UITableConstants_IOS");
    if (c && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone) {
        constants(c);
        separators();
        G16HookLayout(@"UITableViewHeaderFooterView", ^(UIView *v) {
            sectionTitle(v);
            G16SheetInk(v);
        });
    }
    palette();
}
