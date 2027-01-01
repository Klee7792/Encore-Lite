#import "G16ControlPalette.h"

void G16InstallBars(void);
void G16InstallCompact(void);
void G16InstallBattery(void);
void G16InstallKeyboard(void);
void G16InstallPopups(void);
void G16InstallLists(void);

static void configuredButton(SEL selector) {
    // Limit changes to stock factory defaults. The app can still replace the style.
    Class meta = object_getClass(UIButtonConfiguration.class);
    Method method = class_getInstanceMethod(meta, selector);
    if (!method || method_getNumberOfArguments(method) != 2)
        return;
    IMP original = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^UIButtonConfiguration *(Class receiver) {
        UIButtonConfiguration *configuration = ((id (*)(id, SEL))original)(receiver, selector);
        configuration.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        if (selector == @selector(grayButtonConfiguration) ||
            selector == @selector(borderedButtonConfiguration))
            configuration.baseForegroundColor = UIColor.labelColor;
        // iOS 27 keeps these flat. Only bars, menus and glass buttons are glass.
        return configuration;
    });
    class_replaceMethod(meta, selector, replacement, method_getTypeEncoding(method));
}

// Keep UIKit's title, symbol, selection state, menu, primary action and hit area.
// The provider owns the background and can recreate it during a state change.
@interface ELG16ButtonPlate : NSObject
@property (weak) ELG16Glass *glass;
@property (weak) UIView *effect;
@end
@implementation ELG16ButtonPlate
@end
static char buttonPlateKey;
static void buttonSurface(id provider) {
    UIButton *button = (UIButton *)G16Ivar(provider, "_button");
    if (![button isKindOfClass:UIButton.class])
        return;
    UIView *bg = G16Ivar(provider, "_backgroundView");
    UIButtonConfiguration *config = button.configuration;
    UIBackgroundConfiguration *appearance = config.background;
    BOOL popup = button.changesSelectionAsPrimaryAction;
    if (G16Since(16))
        popup |= config.indicator == UIButtonConfigurationIndicatorPopup;
    BOOL menu = button.menu && button.showsMenuAsPrimaryAction && popup;
    BOOL factory = config.cornerStyle == UIButtonConfigurationCornerStyleCapsule &&
                   (appearance.strokeWidth == 0.67 || appearance.strokeWidth == 1) &&
                   [appearance.strokeColor isEqual:[UIColor colorWithWhite:1 alpha:0.38]];
    if (config.cornerStyle == UIButtonConfigurationCornerStyleCapsule) {
        // The corners stop growing at half the height of one line: only taller buttons show it.
        CGFloat most = config.buttonSize == UIButtonConfigurationSizeLarge    ? 25
                       : config.buttonSize == UIButtonConfigurationSizeMedium ? 17
                                                                              : 14;
        for (UIView *part in bg.subviews)
            if (part.layer.cornerRadius > most && part.bounds.size.height > 2 * most + 1) {
                part.layer.cornerRadius = most;
                part.layer.cornerCurve = kCACornerCurveContinuous;
            }
    }
    ELG16ButtonPlate *state = objc_getAssociatedObject(provider, &buttonPlateKey);
    BOOL eligible = config && (factory || menu) && !appearance.customView && !appearance.image &&
                    button.bounds.size.height >= 20 && button.bounds.size.height <= 96 &&
                    button.bounds.size.width >= 20 && [button isMemberOfClass:UIButton.class] &&
                    ![button backgroundImageForState:UIControlStateNormal] &&
                    ![button.superview isKindOfClass:UINavigationBar.class] &&
                    ![button.superview isKindOfClass:UIToolbar.class];
    UIView *effect = eligible && factory && bg.superview == button ? G16Ivar(bg, "_visualEffectView") : nil;
    if (state.effect != effect)
        G16RestoreBackground(state.effect);
    if (state && (!eligible || state.glass.superview != button)) {
        UIView *oldHost = state.glass.superview;
        if (oldHost && G16Current(oldHost) == state.glass)
            G16Remove(oldHost);
        objc_setAssociatedObject(provider, &buttonPlateKey, nil, OBJC_ASSOCIATION_ASSIGN);
        state = nil;
    }
    if (!eligible || (G16Current(button) && G16Current(button) != state.glass))
        return;

    // _UISystemBackgroundView assumes all its children implement UIKit's
    // private corner-mask protocol during configuration updates. Keep the
    // glass as a sibling instead, below the original title and menu indicator.
    CGRect frame = bg.superview == button && !CGRectIsEmpty(bg.bounds) ? bg.frame : button.bounds;
    UIColor *color = [appearance.backgroundColor resolvedColorWithTraitCollection:button.traitCollection];
    BOOL solid = bg.superview == button && color && CGColorGetAlpha(color.CGColor) >= 0.98;
    // UIKit substitutes a translucent fill while a prominent button is
    // highlighted. Keep the same plate, material and spring until release.
    BOOL tracking = (button.tracking || button.highlighted) && state.glass.superview == button;
    if (tracking)
        solid = state.glass.style == G16Icon;
    ELG16Glass *g =
        G16Place(button, solid ? G16Icon : G16Regular, frame, MIN(frame.size.width, frame.size.height) / 2);
    if (!g)
        return;
    if (bg.superview == button) {
        NSUInteger a = [button.subviews indexOfObject:g], b = [button.subviews indexOfObject:bg];
        if (solid && a != b + 1)
            [button insertSubview:g aboveSubview:bg];
        if (!solid && a > b)
            [button insertSubview:g belowSubview:bg];
    }
    if (!state) {
        state = [ELG16ButtonPlate new];
        objc_setAssociatedObject(provider, &buttonPlateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // With a visual effect UIKit may draw the entire fill into the effect
    // view. Keep the resolved fill when suppressing the redundant blur.
    if (!tracking)
        g.restingFill = solid && effect ? G16ControlAccent(button, appearance.backgroundColor) : nil;
    state.glass = g;
    state.effect = effect;
    G16HideBackground(effect);
    CGFloat alpha = button.enabled ? 1 : 0.55;
    if (fabs(g.alpha - alpha) > 1e-6)
        g.alpha = alpha;
    G16ObserveControl(button, g);
}
static void configuredButtonLayout(void) {
    Class c = NSClassFromString(@"UIButtonConfigurationVisualProvider");
    SEL layout = @selector(layoutSubviews);
    Method m = class_getInstanceMethod(c, layout);
    if (!m || method_getNumberOfArguments(m) != 2 || method_getTypeEncoding(m)[0] != 'v')
        return;
    IMP native = method_getImplementation(m);
    static char updating;
    IMP replacement = imp_implementationWithBlock(^(id provider) {
        ((void (*)(id, SEL))native)(provider, layout);
        if (!NSThread.isMainThread || objc_getAssociatedObject(provider, &updating))
            return;
        objc_setAssociatedObject(provider, &updating, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        @try {
            buttonSurface(provider);
        } @finally {
            objc_setAssociatedObject(provider, &updating, nil, OBJC_ASSOCIATION_ASSIGN);
        }
    });
    class_replaceMethod(c, layout, replacement, method_getTypeEncoding(m));
}

static UIColor *segmentFace(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return traits.userInterfaceStyle == UIUserInterfaceStyleDark
                   ? [UIColor colorWithRed:.922 green:.922 blue:.961 alpha:.3]
                   : UIColor.whiteColor;
    }];
}
static void segment(UISegmentedControl *control) {
    if (!control.numberOfSegments || control.bounds.size.height < 20)
        return;
    if ([control backgroundImageForState:UIControlStateNormal barMetrics:UIBarMetricsDefault])
        return;
    UIView *selection = G16Ivar(control, "_selectionImageView");
    UIView *back = G16Ivar(control, "_backdropView");
    if (!selection && !back)
        return;
    for (UIView *v in control.subviews) {
        if ([v isKindOfClass:UIImageView.class] && v != selection && !G16Is(v, @"UISegment") &&
            v.frame.size.height >= control.bounds.size.height * 0.65)
            G16HideBackground(v);
    }
    G16HideBackground(back);
    G16Round(control, control.bounds.size.height / 2);
    ELG16Glass *base = G16Place(control, G16Regular, control.bounds, control.bounds.size.height / 2);
    base.restingFill = G16StandardContrast(control) ? UIColor.tertiarySystemFillColor : nil;
    if (base && selection.superview == control &&
        [control.subviews indexOfObject:base] > [control.subviews indexOfObject:selection])
        [control insertSubview:base belowSubview:selection];
    if (!selection || CGRectIsEmpty(selection.bounds))
        return;
    // Keep UIKit's selection view attached to its own drag and selection animations.
    if ([selection isKindOfClass:UIImageView.class])
        selection.layer.contents = nil;
    CGFloat inset =
        control.bounds.size.height >= G16_SEGMENT_HEIGHT ? G16_SEGMENT_INSET : G16_PLAIN_SEGMENT_INSET;
    CGFloat dy = (selection.bounds.size.height - control.bounds.size.height) / 2 + inset;
    CGRect frame = CGRectInset(selection.bounds, MAX(0, dy), dy);
    // Legacy segment images reserve a separator pixel. Remove that inset
    // only for equal-width segments, retaining UIKit's animated position.
    BOOL equal = !control.apportionsSegmentWidthsByContent;
    for (NSUInteger i = 0; equal && i < control.numberOfSegments; ++i)
        if ([control widthForSegmentAtIndex:i] > 0)
            equal = NO;
    if (equal && selection.superview == control && CGAffineTransformIsIdentity(selection.transform)) {
        CGFloat slot = control.bounds.size.width / control.numberOfSegments;
        CGFloat left = CGRectGetMinX(selection.frame);
        CGFloat target = round(left / slot) * slot + inset;
        if (fabs(left + frame.origin.x - target) <= 2 && fabs(slot - 2 * inset - frame.size.width) <= 2) {
            frame.origin.x = target - left;
            frame.size.width = slot - 2 * inset;
        }
    }
    ELG16Glass *glass = G16Place(selection, control.selectedSegmentTintColor ? G16Accent : G16Selection, frame,
                               frame.size.height / 2);
    glass.accent = control.selectedSegmentTintColor;
    glass.restingFill =
        !glass.accent && G16StandardContrast(control) ? segmentFace() : nil;
    G16ObserveControl(control, glass);
    // After a tap the lens lifts on its way to the new segment.
    static char shownKey;
    NSNumber *shown = objc_getAssociatedObject(control, &shownKey);
    NSInteger index = control.selectedSegmentIndex;
    objc_setAssociatedObject(control, &shownKey, @(index), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (shown && shown.integerValue != index && index >= 0 && shown.integerValue >= 0 && control.window && G16CanMove() &&
        !UIAccessibilityIsReduceTransparencyEnabled() && !glass.pressed) {
        [glass press:YES at:CGPointMake(CGRectGetMidX(glass.bounds), CGRectGetMidY(glass.bounds))];
        __weak ELG16Glass *lens = glass;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.24 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!control.tracking)
                [lens press:NO at:CGPointZero];
        });
    }
}

// The older artwork has baked-in shadow margins. Change the native resting
// centers as well as the intrinsic size so the touch animation has correct ends.
static void switchMetrics(void) {
    Class element = NSClassFromString(@"UISwitchModernVisualElement");
    if (!element)
        return;
    Class meta = object_getClass(element);
    SEL size = NSSelectorFromString(@"preferredContentSize");
    SEL position = NSSelectorFromString(@"_knobPositionOn:pressed:forBounds:");
    Method s = class_getInstanceMethod(meta, size), p = class_getInstanceMethod(element, position);
    if (!s || !p || method_getNumberOfArguments(s) != 2 || method_getNumberOfArguments(p) != 5)
        return;
    char type[128];
    method_getReturnType(s, type, sizeof type);
    if (strcmp(type, @encode(CGSize)))
        return;
    method_getReturnType(p, type, sizeof type);
    if (strcmp(type, @encode(CGPoint)))
        return;
    method_getArgumentType(p, 4, type, sizeof type);
    if (strcmp(type, @encode(CGRect)))
        return;
    IMP oldSize = method_getImplementation(s), oldPosition = method_getImplementation(p);
    IMP newSize = imp_implementationWithBlock(^CGSize(Class receiver) {
        if (receiver != element)
            return ((CGSize (*)(id, SEL))oldSize)(receiver, size);
        return CGSizeMake(G16_SWITCH_WIDTH, G16_SWITCH_HEIGHT);
    });
    IMP newPosition = imp_implementationWithBlock(^CGPoint(UIView *receiver, BOOL on, BOOL pressed,
                                                           CGRect bounds) {
        CGPoint pt =
            ((CGPoint (*)(id, SEL, BOOL, BOOL, CGRect))oldPosition)(receiver, position, on, pressed, bounds);
        if (receiver.class != element || fabs(bounds.size.width - G16_SWITCH_WIDTH) > 0.5 ||
            fabs(bounds.size.height - G16_SWITCH_HEIGHT) > 0.5)
            return pt;
        BOOL rtl =
            receiver.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        return CGPointMake(CGRectGetMinX(bounds) + ((on != rtl) ? G16_SWITCH_TRAILING : G16_SWITCH_LEADING),
                           CGRectGetMinY(bounds) + G16_SWITCH_CENTER_Y);
    });
    class_replaceMethod(meta, size, newSize, method_getTypeEncoding(s));
    class_replaceMethod(element, position, newPosition, method_getTypeEncoding(p));
}

static char sliderImageKey;
// Track explicit changes even when a custom image has the same size as a stock one.
static void recordTrack(SEL selector, NSUInteger bit) {
    Method m = class_getInstanceMethod(UISlider.class, selector);
    if (!m)
        return;
    IMP old = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^(UISlider *slider, UIImage *image, UIControlState state) {
        ((void (*)(id, SEL, id, UIControlState))old)(slider, selector, image, state);
        if (state != UIControlStateNormal)
            return;
        NSUInteger mask = [objc_getAssociatedObject(slider, &sliderImageKey) unsignedIntegerValue];
        mask = image ? (mask | bit) : (mask & ~bit);
        objc_setAssociatedObject(slider, &sliderImageKey, @(mask), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [slider setNeedsLayout];
    });
    class_replaceMethod(UISlider.class, selector, hook, method_getTypeEncoding(m));
}
static BOOL standardTrack(UIImage *image) {
    return !image || (CGSizeEqualToSize(image.size, CGSizeMake(9, 4)) &&
                      [image isKindOfClass:NSClassFromString(@"_UIResizableImage")]);
}

BOOL G16StockSliderTrack(UISlider *s) {
    BOOL customTrack = [objc_getAssociatedObject(s, &sliderImageKey) unsignedIntegerValue] ||
                       !standardTrack([s minimumTrackImageForState:UIControlStateNormal]) ||
                       !standardTrack([s maximumTrackImageForState:UIControlStateNormal]);
    return !customTrack;
}

static void sliderSize(void) {
    SEL size = @selector(intrinsicContentSize);
    Method m = class_getInstanceMethod(UISlider.class, size);
    if (!m)
        return;
    IMP old = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^CGSize(UISlider *s) {
        CGSize original = ((CGSize (*)(id, SEL))old)(s, size);
        if (s.class != UISlider.class || original.height <= 0 || original.height > G16_SLIDER_HEIGHT ||
            [s thumbImageForState:UIControlStateNormal] ||
            [objc_getAssociatedObject(s, &sliderImageKey) unsignedIntegerValue])
            return original;
        CGFloat images = MAX(s.minimumValueImage.size.height, s.maximumValueImage.size.height);
        return CGSizeMake(original.width, MAX(G16_SLIDER_HEIGHT, images));
    });
    class_replaceMethod(UISlider.class, size, hook, method_getTypeEncoding(m));
}

// Keep the legacy track clipping views and all native value animations.
// The old stretchable bitmap can stop three points short of the outer
// edge. Use a solid fill only for the two stock track images.
static void stockTrack(UIView *part, UIColor *ink) {
    static char saved;
    id old = objc_getAssociatedObject(part, &saved);
    if (!ink && !old)
        return;
    if (ink && !old)
        objc_setAssociatedObject(part, &saved, part.backgroundColor ?: NSNull.null,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (UIView *view in part.subviews)
        if ([view isKindOfClass:UIImageView.class]) {
            if (ink)
                G16HideBackground(view);
            else
                G16RestoreBackground(view);
        }
    if (!ink) {
        part.backgroundColor = old == NSNull.null ? nil : old;
        objc_setAssociatedObject(part, &saved, nil, OBJC_ASSOCIATION_ASSIGN);
    } else if (![part.backgroundColor isEqual:ink])
        part.backgroundColor = ink;
}
static void slider(UIView *visual) {
    UISlider *s = (UISlider *)G16Ivar(visual, "_slider");
    if (![s isKindOfClass:UISlider.class])
        s = (UISlider *)visual.superview;
    if (![s isKindOfClass:UISlider.class])
        return;
    UIView *thumb = G16Ivar(visual, "_thumbViewNeue") ?: G16Ivar(visual, "_thumbView");
    if (!thumb)
        thumb = G16Find(visual, @"UISliderImageView", 1);
    if (!thumb)
        return;
    UIView *inner = G16Ivar(visual, "_innerThumbView") ?: G16Find(thumb, @"UIImageView", 1);
    if (thumb.bounds.size.width < 12 || [s thumbImageForState:UIControlStateNormal]) {
        stockTrack(G16Ivar(visual, "_minTrackClipView"), nil);
        stockTrack(G16Ivar(visual, "_maxTrackClipView"), nil);
        if (G16Current(thumb)) {
            G16Remove(thumb);
            G16RestoreBackground(inner);
            [thumb setNeedsDisplay];
        }
        return;
    }
    BOOL customTrack = !G16StockSliderTrack(s);
    CGFloat h = MIN(G16_THUMB_HEIGHT, thumb.bounds.size.height), w = G16_THUMB_WIDTH;
    CGRect frame =
        CGRectInset(thumb.bounds, (thumb.bounds.size.width - w) / 2, (thumb.bounds.size.height - h) / 2);
    if (thumb.superview == visual && CGAffineTransformIsIdentity(thumb.transform)) {
        CGFloat correction = CGRectGetMidY(visual.bounds) - thumb.center.y;
        if (fabs(correction) <= 1)
            frame.origin.y += correction;
        if (!customTrack && !s.minimumValueImage && !s.maximumValueImage && s.maximumValue > s.minimumValue &&
            visual.bounds.size.width > w) {
            CGFloat value = ((double)s.value - s.minimumValue) / ((double)s.maximumValue - s.minimumValue);
            if (s.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)
                value = 1 - value;
            // The lens origin rounds to a whole point even at 3x. The
            // track split continues to follow the unrounded thumb center.
            CGFloat x = round((visual.bounds.size.width - w) * G16Clamp(value, 0, 1));
            // Bound the correction to the difference between old and new knobs.
            // This leaves custom track rects and in-flight animations alone.
            if (fabs(x - CGRectGetMinX(thumb.frame) - frame.origin.x) <= 4)
                frame.origin.x = x - CGRectGetMinX(thumb.frame);
        }
    }
    ELG16Glass *glass = G16Place(thumb, G16Lens, frame, h / 2);
    if (!glass)
        return;
    if ([thumb isKindOfClass:UIImageView.class])
        thumb.layer.contents = nil;
    if (inner != thumb && [inner isDescendantOfView:thumb])
        G16HideBackground(inner);
    glass.accent = s.thumbTintColor;
    glass.restingFill = s.thumbTintColor ?: UIColor.whiteColor;
    G16ObserveControl(s, glass);
    for (NSString *side in @[ @"_minTrackClipView", @"_maxTrackClipView" ]) {
        UIView *part = G16Ivar(visual, side.UTF8String);
        static char rounding;
        NSValue *previous = objc_getAssociatedObject(part, &rounding);
        if (previous && customTrack) {
            part.layer.cornerRadius = previous.CGSizeValue.width;
            part.clipsToBounds = previous.CGSizeValue.height != 0;
            objc_setAssociatedObject(part, &rounding, nil, OBJC_ASSOCIATION_ASSIGN);
        }
        if (customTrack || !part || part.bounds.size.height < 1 || part.bounds.size.height > 8) {
            stockTrack(part, nil);
            continue;
        }
        if (!previous)
            objc_setAssociatedObject(
                part, &rounding,
                [NSValue valueWithCGSize:CGSizeMake(part.layer.cornerRadius, part.clipsToBounds)],
                OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (part.bounds.size.height < 6) {
            part.bounds = CGRectMake(0, 0, part.bounds.size.width, 6);
            for (UIView *image in part.subviews)
                if ([image isKindOfClass:UIImageView.class]) {
                    CGRect track = image.frame;
                    track.origin.y = 0;
                    track.size.height = 6;
                    image.frame = track;
                }
        }
        // Keep the native split anchored to the moving thumb. Expand only
        // the outer edge of each stock track to the measured end margins.
        BOOL minimum = [side isEqual:@"_minTrackClipView"];
        BOOL rtl = s.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        BOOL left = minimum != rtl;
        UIImage *end = minimum ? s.minimumValueImage : s.maximumValueImage;
        CGFloat margin = end ? end.size.width + G16_SLIDER_IMAGE_GAP : 0;
        if (part.superview == visual && CGAffineTransformIsIdentity(part.transform)) {
            CGRect track = part.frame;
            CGFloat edge = left ? CGRectGetMinX(track) : visual.bounds.size.width - CGRectGetMaxX(track);
            CGFloat extra = edge - margin;
            if (fabs(extra) > 0.01 && fabs(extra) <= G16_SLIDER_IMAGE_GAP && track.size.width + extra > 0) {
                if (left)
                    track.origin.x -= extra;
                track.size.width += extra;
                part.frame = track;
                for (UIView *image in part.subviews)
                    if ([image isKindOfClass:UIImageView.class]) {
                        CGRect r = image.frame;
                        if (!left)
                            r.origin.x -= extra;
                        r.size.width += extra;
                        image.frame = r;
                    }
            }
        }
        BOOL stock = [s isMemberOfClass:UISlider.class] && G16StandardContrast(s) && !s.minimumValueImage &&
                     !s.maximumValueImage && s.enabled;
        UIColor *ink = minimum ? G16ControlAccent(s, s.minimumTrackTintColor ?: s.tintColor)
                               : (s.maximumTrackTintColor ?: G16ControlColor(s, 0xe6e6e6, 0x191919));
        stockTrack(part, stock ? ink : nil);
        G16Round(part, 3);
    }
}
// UIKit gives the knob a new picture when it is touched. An empty one of the same size keeps its layout.
@interface ELG16KnobView : UIImageView
@end
@implementation ELG16KnobView
- (void)setImage:(UIImage *)image {
    static NSCache *empty;
    if (!empty)
        empty = [NSCache new];
    if (image) {
        NSString *key = [NSStringFromCGSize(image.size) stringByAppendingString:NSStringFromUIEdgeInsets(image.capInsets)];
        UIImage *blank = [empty objectForKey:key];
        if (!blank) {
            UIGraphicsBeginImageContextWithOptions(image.size, NO, image.scale);
            blank = UIGraphicsGetImageFromCurrentImageContext();
            UIGraphicsEndImageContext();
            blank = [[blank resizableImageWithCapInsets:image.capInsets resizingMode:image.resizingMode] imageWithAlignmentRectInsets:image.alignmentRectInsets];
            [empty setObject:blank forKey:key];
        }
        image = blank;
    }
    [super setImage:image];
}
@end
static BOOL plainSwitch(UISwitch *toggle) { return G16StandardContrast(toggle) && [toggle isMemberOfClass:UISwitch.class]; }
static void wellColor(void) {
    Class c = NSClassFromString(@"UISwitchModernVisualElement");
    SEL sel = NSSelectorFromString(@"_wellColorOn:");
    Method m = class_getInstanceMethod(c, sel);
    if (!m || method_getNumberOfArguments(m) != 3 || method_getTypeEncoding(m)[0] != '@')
        return;
    id (*old)(id, SEL, BOOL) = (void *)method_getImplementation(m);
    class_replaceMethod(c, sel, imp_implementationWithBlock(^id(UIView *element, BOOL on) {
                            UIView *up = element.superview;
                            if (!on && [up isMemberOfClass:UISwitch.class] && plainSwitch((UISwitch *)up) && !G16InGlassSheet(up))
                                return G16Well(.298, .298);
                            return old(element, sel, on);
                        }), method_getTypeEncoding(m));
}
static void switchElement(UIView *element) {
    UIImageView *knob = (UIImageView *)G16Ivar(element, "_knobView");
    if (![knob isKindOfClass:UIImageView.class] || knob.bounds.size.width < 16)
        return;
    UIView *parent = element.superview;
    while (parent && ![parent isKindOfClass:UISwitch.class])
        parent = parent.superview;
    if (!parent)
        return;
    if (fabs(element.bounds.size.width - G16_SWITCH_WIDTH) < 0.5 &&
        fabs(element.bounds.size.height - G16_SWITCH_HEIGHT) < 0.5) {
        for (UIView *well in element.subviews) {
            if (well != knob && CGRectEqualToRect(well.frame, element.bounds) && well.layer.cornerRadius > 0)
                well.layer.cornerRadius = G16_SWITCH_HEIGHT / 2;
        }
        // Some legacy builds lay out the initial state before consulting the position provider.
        UISwitch *toggle = (UISwitch *)parent;
        if (!toggle.tracking && !toggle.highlighted && !knob.layer.animationKeys.count) {
            // Legacy gradient wells sometimes keep their off color when state
            // changes without an animation. Do not interfere with a live drag.
            static char wellKey;
            UIView *well = G16Ivar(element, "_switchWellView");
            for (UIView *part in element.subviews)
                if (part.layer.cornerRadius > 10 && part != knob)
                    part.layer.cornerCurve = kCACornerCurveContinuous;
            if (well && [well isDescendantOfView:element] && !well.layer.animationKeys.count) {
                UIColor *onColor = toggle.onTintColor ?: UIColor.systemGreenColor;
                // The green lies in a view of its own above, so this one is always the empty track.
                BOOL rest = plainSwitch(toggle);
                // In a glass sheet the empty track shades the glass.
                BOOL glassy = rest && G16InGlassSheet(toggle), dark = toggle.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
                well.layer.filters = glassy ? @[ G16Vibrant(1, 1, dark ? .2f : -.3f) ] : nil;
                UIColor *target = glassy ? UIColor.whiteColor : rest ? G16Well(.298, .298) : onColor;
                NSArray *saved = objc_getAssociatedObject(well, &wellKey);
                if ((toggle.on || rest) && ![well.backgroundColor isEqual:target]) {
                    UIColor *normal = saved && [saved[1] isEqual:well.backgroundColor]
                                          ? saved[0]
                                          : (well.backgroundColor ?: UIColor.clearColor);
                    objc_setAssociatedObject(well, &wellKey, @[ normal, target ],
                                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    well.backgroundColor = target;
                } else if (!toggle.on && !rest && saved) {
                    if ([well.backgroundColor isEqual:saved[1]])
                        well.backgroundColor = saved[0];
                    objc_setAssociatedObject(well, &wellKey, nil, OBJC_ASSOCIATION_ASSIGN);
                }
            }
            BOOL rtl =
                element.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
            CGPoint center = CGPointMake((toggle.on != rtl) ? G16_SWITCH_TRAILING : G16_SWITCH_LEADING,
                                         G16_SWITCH_CENTER_Y);
            center = [element convertPoint:center toView:knob.superview];
            if (!CGPointEqualToPoint(knob.center, center))
                knob.center = center;
        }
    }
    CGFloat height = MIN(G16_THUMB_HEIGHT, knob.bounds.size.height);
    CGFloat width = MIN(G16_THUMB_WIDTH, parent.bounds.size.width * G16_THUMB_WIDTH / G16_SWITCH_WIDTH);
    CGRect frame = CGRectInset(knob.bounds, (knob.bounds.size.width - width) / 2,
                               (knob.bounds.size.height - height) / 2);
    ELG16Glass *glass = G16Place(knob, G16Lens, frame, height / 2);
    if (glass && object_getClass(knob) == UIImageView.class) {
        object_setClass(knob, ELG16KnobView.class);
        knob.image = knob.image;
    }
    glass.flat = YES;
    // Its lens shows a little more of the track than it covers.
    glass.overrides = @{@"inputEncoreWarp1" : @4.7, @"inputEncoreWarpHeight1" : @36};
    glass.accent = ((UISwitch *)parent).thumbTintColor;
    glass.restingFill = glass.accent ?: UIColor.whiteColor;
    G16ObserveControl((UIControl *)parent, glass);
}
static void pageControl(UIPageControl *control) {
    Ivar provider = class_getInstanceVariable(control.class, "_visualProvider");
    if (!provider || !ivar_getTypeEncoding(provider) || ivar_getTypeEncoding(provider)[0] != '@')
        return;
    UIView *background = G16Ivar(object_getIvar(control, provider), "_backgroundView");
    if (!background || ![background isDescendantOfView:control] ||
        ![background isKindOfClass:UIVisualEffectView.class])
        return;
    UIView *content = ((UIVisualEffectView *)background).contentView;
    if (control.backgroundStyle == UIPageControlBackgroundStyleMinimal || control.numberOfPages < 2 ||
        content.bounds.size.height < 12) {
        G16Remove(content);
        return;
    }
    // The system owns the page dots, scrub gesture and background visibility.
    ELG16Glass *g = G16Place(content, G16Clear, content.bounds, content.bounds.size.height / 2);
    g.restingFill = G16StandardContrast(control) ? G16ControlColor(control, 0xf5f5f5, 0x202020) : nil;
    G16ObserveControl(control, g);
}

// The 27 table-cell and collection-list implementations share a default
// radius. Preserve UIKit's native corner selection, backgrounds, separators
// and clipping. Custom values (including 0) must win over the default.
static BOOL listGetter(id object, SEL getter, char encoding) {
    Method method = class_getInstanceMethod(object_getClass(object), getter);
    return method && method_getNumberOfArguments(method) == 2 &&
           method_getTypeEncoding(method)[0] == encoding;
}
static CGFloat listRadius(id object, SEL sel) {
    return ((CGFloat (*)(id, SEL))[object methodForSelector:sel])(object, sel);
}
// iOS 27's sliders fill their frame. Older ones stand out of it by two points at each end.
static void sliderFrame(void) {
    SEL sel = @selector(alignmentRectInsets);
    Method m = class_getInstanceMethod(UISlider.class, sel);
    if (!m || m == class_getInstanceMethod(UIControl.class, sel))
        return;
    IMP old = method_getImplementation(m);
    class_replaceMethod(UISlider.class, sel, imp_implementationWithBlock(^UIEdgeInsets(UISlider *s) {
        UIEdgeInsets native = ((UIEdgeInsets(*)(id, SEL))old)(s, sel);
        return [s isMemberOfClass:UISlider.class] && MAX(fabs(native.left), fabs(native.right)) <= 3 ? UIEdgeInsetsZero : native;
    }), method_getTypeEncoding(m));
}
static void groupedLists(void) {
    Class table = UITableView.class;
    SEL radius = NSSelectorFromString(@"_sectionCornerRadius");
    Method tm = class_getInstanceMethod(table, radius);
    if (tm && method_getNumberOfArguments(tm) == 2 && method_getTypeEncoding(tm)[0] == 'd') {
        IMP old = method_getImplementation(tm);
        IMP replacement = imp_implementationWithBlock(^CGFloat(UITableView *view) {
            CGFloat setting = ((CGFloat (*)(id, SEL))old)(view, radius);
            if (setting == -1 && view.style == UITableViewStyleInsetGrouped)
                return G16_GROUP_RADIUS;
            return setting;
        });
        class_replaceMethod(table, radius, replacement, method_getTypeEncoding(tm));
    }
    Class c = NSClassFromString(@"_UICollectionViewListLayoutSection");
    SEL effective = NSSelectorFromString(@"_effectiveCornerRadius");
    Method m = class_getInstanceMethod(c, effective);
    Ivar config = class_getInstanceVariable(c, "_configuration");
    if (!config || !ivar_getTypeEncoding(config) || ivar_getTypeEncoding(config)[0] != '@' || !m ||
        method_getNumberOfArguments(m) != 2 || method_getTypeEncoding(m)[0] != 'd')
        return;
    IMP old = method_getImplementation(m);
    IMP replacement = imp_implementationWithBlock(^CGFloat(id section) {
        CGFloat native = ((CGFloat (*)(id, SEL))old)(section, effective);
        id style = object_getIvar(section, config);
        SEL mode = NSSelectorFromString(@"appearanceStyle"), corner = NSSelectorFromString(@"cornerRadius");
        if (!listGetter(style, mode, 'q') || !listGetter(style, corner, 'd'))
            return native;
        NSInteger appearance = ((NSInteger (*)(id, SEL))[style methodForSelector:mode])(style, mode);
        if (appearance != UICollectionLayoutListAppearanceInsetGrouped ||
            listRadius(style, corner) != CGFLOAT_MAX)
            return native;
        return G16_GROUP_RADIUS;
    });
    class_replaceMethod(c, effective, replacement, method_getTypeEncoding(m));
}
// Round the existing colored background, leaving UIKit's button, hit testing,
// swipe threshold, action menu and full-swipe confirmation behavior intact.
static char swipeShapeKey;
static void swipeButton(UIButton *button) {
    UIView *bg = G16Ivar(button, "_backgroundView");
    if (!bg || bg.superview != button || !CGAffineTransformIsIdentity(bg.transform))
        return;
    CGRect b = button.bounds;
    CGFloat w = CGRectGetWidth(b), h = CGRectGetHeight(b);
    BOOL icon = button.currentImage && !button.currentTitle.length;
    BOOL roomy = w >= 36 && h >= 36 && w <= G16_SWIPE_MAX_WIDTH && h <= 2 * G16_SWIPE_MAX_HEIGHT;
    NSArray *saved = objc_getAssociatedObject(bg, &swipeShapeKey);
    BOOL original = CGRectEqualToRect(bg.frame, b) ||
                    (saved && CGRectEqualToRect(bg.frame, [saved.lastObject CGRectValue]));
    if (!roomy || !original ||
        UIContentSizeCategoryIsAccessibilityCategory(button.traitCollection.preferredContentSizeCategory)) {
        if (saved) {
            if (original)
                bg.frame = b;
            bg.layer.cornerRadius = [saved[0] doubleValue];
            bg.layer.cornerCurve = saved[1];
            bg.clipsToBounds = [saved[2] boolValue];
            G16Remove(bg);
            objc_setAssociatedObject(bg, &swipeShapeKey, nil, OBJC_ASSOCIATION_ASSIGN);
        }
        return;
    }
    CGFloat height = MIN(G16_SWIPE_MAX_HEIGHT, h + G16_SWIPE_HEIGHT_DELTA);
    CGFloat width = w - G16_SWIPE_BUTTON_GAP;
    if (icon) {
        width = height = MIN(width, MIN(height, G16_SWIPE_ICON_LIMIT));
    } else if (!button.currentImage) {
        UILabel *title = (UILabel *)G16Find(button, @"UILabel", 1);
        if (title && title.textAlignment != NSTextAlignmentCenter)
            title.textAlignment = NSTextAlignmentCenter;
    }
    if (!saved)
        saved = @[
            @(bg.layer.cornerRadius), bg.layer.cornerCurve ?: kCACornerCurveCircular, @(bg.clipsToBounds)
        ];
    CGRect surface = CGRectInset(b, (w - width) / 2, (h - height) / 2);
    if (saved.count == 3 || !CGRectEqualToRect(surface, [saved.lastObject CGRectValue])) {
        objc_setAssociatedObject(bg, &swipeShapeKey,
                                 @[ saved[0], saved[1], saved[2], [NSValue valueWithCGRect:surface] ],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!CGRectEqualToRect(bg.frame, surface))
        bg.frame = surface;
    CGFloat r = MIN(height, width) / 2;
    G16Round(bg, r);
    ELG16Glass *rim = G16Place(bg, G16Icon, bg.bounds, r);
    G16ObserveControl(button, rim);
}
static void swipeMetrics(void) {
    Class style = NSClassFromString(@"UISwipeActionVisualStyle_iOS");
    NSDictionary *values = @{
        @"defaultButtonWidth" : @(G16_SWIPE_BUTTON_WIDTH),
        @"maxButtonWidth" : @(G16_SWIPE_MAX_WIDTH),
        @"minFontSize" : @(G16_SWIPE_MIN_FONT),
        @"maxFontSize" : @(G16_SWIPE_MAX_FONT),
        @"horizontalPadding" : @(G16_SWIPE_HORIZONTAL_PAD),
        @"iconToTitleSpacing" : @(G16_SWIPE_ICON_SPACING)
    };
    for (NSString *name in values) {
        SEL selector = NSSelectorFromString(name);
        Method method = class_getInstanceMethod(style, selector);
        if (!method || method_getNumberOfArguments(method) != 2 || method_getTypeEncoding(method)[0] != 'd')
            continue;
        IMP original = method_getImplementation(method);
        CGFloat v = [values[name] doubleValue];
        IMP hook = imp_implementationWithBlock(^CGFloat(id obj) {
            if (object_getClass(obj) != style ||
                UIContentSizeCategoryIsAccessibilityCategory(
                    UIApplication.sharedApplication.preferredContentSizeCategory))
                return ((CGFloat (*)(id, SEL))original)(obj, selector);
            return v;
        });
        class_replaceMethod(style, selector, hook, method_getTypeEncoding(method));
    }
    // UIButton.imageView can recursively lay out a swipe button. Assign
    // symbol defaults when the image is supplied, outside layoutSubviews.
    Class cls = NSClassFromString(@"UISwipeActionStandardButton");
    SEL imageSelector = @selector(setImage:forState:);
    Method imageMethod = class_getInstanceMethod(cls, imageSelector);
    if ([cls isSubclassOfClass:UIButton.class] && imageMethod &&
        method_getNumberOfArguments(imageMethod) == 4) {
        IMP old = method_getImplementation(imageMethod);
        IMP hook = imp_implementationWithBlock(^(UIButton *button, UIImage *image, UIControlState state) {
            if (image.isSymbolImage && ![button preferredSymbolConfigurationForImageInState:state]) {
                UIImageSymbolConfiguration *configuration =
                    [UIImageSymbolConfiguration configurationWithPointSize:G16_SWIPE_SYMBOL_SIZE
                                                                    weight:UIImageSymbolWeightRegular
                                                                     scale:UIImageSymbolScaleMedium];
                [button setPreferredSymbolConfiguration:configuration forImageInState:state];
            }
            ((void (*)(id, SEL, id, UIControlState))old)(button, imageSelector, image, state);
        });
        class_replaceMethod(cls, imageSelector, hook, method_getTypeEncoding(imageMethod));
    }
    G16HookLayout(@"UISwipeActionStandardButton", ^(UIView *v) {
        if ([v isKindOfClass:UIButton.class])
            swipeButton((UIButton *)v);
    });
}

// The close button is a bare cross in a 44 point target.
static void closeButton(void) {
    Class meta = object_getClass(UIButton.class);
    SEL sel = @selector(buttonWithType:);
    Method m = class_getInstanceMethod(meta, sel);
    if (!m || method_getNumberOfArguments(m) != 3)
        return;
    IMP old = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^UIButton *(Class receiver, UIButtonType type) {
        if (type != UIButtonTypeClose || receiver != UIButton.class)
            return ((id (*)(id, SEL, NSInteger))old)(receiver, sel, type);
        UIButtonConfiguration *plain = UIButtonConfiguration.plainButtonConfiguration;
        plain.image = [UIImage systemImageNamed:@"xmark"];
        plain.preferredSymbolConfigurationForImage =
            [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium scale:UIImageSymbolScaleLarge];
        plain.baseForegroundColor = UIColor.labelColor;
        plain.contentInsets = NSDirectionalEdgeInsetsZero;
        UIButton *button = [UIButton buttonWithConfiguration:plain primaryAction:nil];
        button.accessibilityLabel = [[NSBundle bundleForClass:UIButton.class] localizedStringForKey:@"Close" value:@"Close" table:nil];
        return button;
    });
    class_replaceMethod(meta, sel, hook, method_getTypeEncoding(m));
}
void G16InstallUIKit(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        G16InstallBars();
        G16InstallPopups();
        if (G16Flags & G16Controls) {
            G16InstallCompact();
            G16InstallBattery();
            G16InstallKeyboard();
            G16InstallKeys();
            G16InstallSpotlight();
            G16InstallSafari();
            swipeMetrics();
            wellColor();
            switchMetrics();
            sliderSize();
            recordTrack(@selector(setMinimumTrackImage:forState:), 1);
            recordTrack(@selector(setMaximumTrackImage:forState:), 2);
            configuredButton(@selector(tintedButtonConfiguration));
            configuredButton(@selector(grayButtonConfiguration));
            configuredButton(@selector(filledButtonConfiguration));
            configuredButton(@selector(borderedButtonConfiguration));
            configuredButton(@selector(borderedTintedButtonConfiguration));
            configuredButton(@selector(borderedProminentButtonConfiguration));
            configuredButtonLayout();
            G16HookLayout(@"UIPageControl", ^(UIView *v) {
                pageControl((UIPageControl *)v);
            });
            G16HookLayout(@"UISegmentedControl", ^(UIView *v) {
                segment((UISegmentedControl *)v);
            });
            G16HookLayout(@"_UISlideriOSVisualElement", ^(UIView *v) {
                slider(v);
            });
            G16HookLayout(@"UISwitchModernVisualElement", ^(UIView *v) {
                switchElement(v);
            });
            groupedLists();
            sliderFrame();
            G16InstallLists();
            closeButton();
        }
    });
}
